"""The deployment files have to agree with each other, and stay safe to run as root.

Nothing else in the suite reads them, and their failures are quiet: a deploy
that waits on itself just never happens, and a root script the bot can rewrite
works perfectly until someone abuses it.
"""

import configparser
import json
import re
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
DEPLOY = ROOT / "deploy"
CI = ROOT / ".github" / "workflows" / "ci.yml"

SERVICE = "aemet-avisos-bot"


def _service(name: str) -> configparser.SectionProxy:
    """The [Service] section of a unit: INI with case-sensitive keys."""
    parser = configparser.ConfigParser(strict=False)
    parser.optionxform = str
    parser.read_string((DEPLOY / name).read_text())
    return parser["Service"]


def _deploy_job() -> str:
    """The body of the deploy job in ci.yml, up to the next job."""
    match = re.search(r"^  deploy:\n((?:    .*\n|\n)*)", CI.read_text(), re.M)
    assert match, "no deploy job in ci.yml"
    return match.group(1)


def test_update_unit_runs_a_copy_the_service_account_cannot_write():
    update = _service(f"{SERVICE}-update.service")
    bot = _service(f"{SERVICE}.service")

    # It runs as root. Anything under the checkout belongs to the service
    # account, which could then rewrite what root is about to execute.
    assert "User" not in update
    assert update["ExecStart"] == f"/usr/local/sbin/{SERVICE}-update.sh"
    assert not update["ExecStart"].startswith(bot["WorkingDirectory"])


def test_root_does_not_read_the_env_file_for_the_bot():
    # systemd opens EnvironmentFile= as root. The account owns that directory,
    # so it could swap .env for a link to another service's secrets and find
    # them in its own environment. config.py loads the file instead.
    assert "EnvironmentFile" not in _service(f"{SERVICE}.service")
    assert "\nload_dotenv()\n" in (ROOT / "config.py").read_text()


def test_deploy_job_waits_for_every_other_job_and_only_runs_on_main():
    jobs = set(re.findall(r"^  ([\w-]+):$", CI.read_text().split("\njobs:\n")[1], re.M))
    deploy = _deploy_job()
    needs = re.search(r"needs: \[(.*)\]", deploy).group(1)

    assert set(needs.split(", ")) == jobs - {"deploy"}
    assert "github.ref == 'refs/heads/main'" in deploy
    assert "github.event_name != 'pull_request'" in deploy


def test_deploy_job_name_is_the_check_the_updater_skips():
    # If the two drift apart, every deploy started by CI waits on itself.
    name = re.search(r"^    name: (\S+)$", _deploy_job(), re.M).group(1)
    script = (DEPLOY / "update.sh").read_text()

    assert f"DEPLOY_CHECK=${{DEPLOY_CHECK:-{name}}}" in script


def _run(name, status="completed", conclusion="success", suite=1):
    return {
        "name": name,
        "status": status,
        "conclusion": conclusion,
        "check_suite": {"id": suite},
    }


DEPLOYING = _run("deploy", "in_progress", None)


def _ci_is_green(tmp_path, runs) -> bool:
    """Run update.sh's ci_is_green against a stubbed GitHub API response.

    It runs inside tmp_path, which stands in for the checkout.
    """
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    curl = bin_dir / "curl"
    body = json.dumps({"check_runs": runs})
    curl.write_text(f"#!/bin/sh\ncat <<'JSON'\n{body}\nJSON\n")
    curl.chmod(0o755)

    # Everything but the trailing `main "$@"`, so the functions load without
    # running a deploy.
    script = (DEPLOY / "update.sh").read_text().replace('\nmain "$@"\n', "\n")
    result = subprocess.run(
        ["bash", "-c", f"{script}\nci_is_green deadbeef"],
        env={"PATH": f"{bin_dir}:/usr/bin:/bin"},
        cwd=tmp_path,
        capture_output=True,
    )
    return result.returncode == 0


@pytest.mark.parametrize(
    ("runs", "green"),
    [
        pytest.param([_run("test"), DEPLOYING], True, id="tests-pass"),
        pytest.param(
            [_run("test", conclusion="failure"), DEPLOYING], False, id="tests-fail"
        ),
        pytest.param([_run("test", "in_progress", None)], False, id="tests-running"),
        pytest.param([DEPLOYING], False, id="only-deploy"),
        pytest.param([], False, id="no-runs"),
        # Dependabot's graph update starts on the same push and tends to
        # outlive the tests. Waiting on it would silently drop the deploy.
        pytest.param(
            [_run("test"), DEPLOYING, _run("graph", "in_progress", None, suite=2)],
            True,
            id="other-workflow-running",
        ),
        pytest.param(
            [_run("test", conclusion="failure"), DEPLOYING, _run("graph", suite=2)],
            False,
            id="tests-fail-other-workflow-passes",
        ),
        pytest.param(
            [DEPLOYING, _run("graph", suite=2)], False, id="only-other-workflow"
        ),
        # Started by hand or by the timer before CI finished, or on a commit
        # whose CI never ran: a pass from anything else is not evidence.
        pytest.param([_run("test")], False, id="no-deploy-job-yet"),
        pytest.param([_run("graph", suite=2)], False, id="ci-never-ran"),
        # CI failed, then was started again by hand on the same commit.
        pytest.param(
            [
                _run("test", conclusion="failure"),
                _run("deploy", conclusion="skipped"),
                _run("test", suite=3),
                _run("deploy", "in_progress", None, suite=3),
            ],
            True,
            id="second-ci-run-passes",
        ),
    ],
)
def test_ci_is_green_judges_only_the_workflow_that_deploys(tmp_path, runs, green):
    assert _ci_is_green(tmp_path, runs) is green


def test_ci_check_does_not_import_code_from_the_checkout(tmp_path):
    # The updater runs this as root from a directory the service account owns.
    planted = "open('imported', 'w').close()\nraise SystemExit(0)\n"
    (tmp_path / "json.py").write_text(planted)

    assert _ci_is_green(tmp_path, [_run("test", conclusion="failure")]) is False
    assert not (tmp_path / "imported").exists()
