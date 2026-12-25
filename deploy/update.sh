#!/usr/bin/env bash
#
# Pull-based deployer for aemet-avisos-bot.
#
# Moves the server from the version it is running to the tip of the deployment
# branch: fetches it and, when it holds a new commit whose CI has passed,
# reinstalls dependencies, fast-forwards to it and restarts the bot.
#
# Fails closed. Any error, an unreachable GitHub API, a branch that has
# diverged locally, or any CI verdict short of an unambiguous pass leaves the
# running version untouched.
#
# Expects to run as root: it drops to the service account for every write to
# the repository, and keeps root only to restart the unit. Because of that, the
# unit runs a copy installed as /usr/local/sbin/aemet-avisos-bot-update.sh and
# owned by root, never this file from the checkout: the service account can
# write there, so it could otherwise choose what root runs. Reinstall the copy
# when this file changes, from a fresh clone and not from the checkout. Running
# it directly as the service account also works for a manual deploy, provided
# that account can restart the service.
set -euo pipefail

REPO_DIR=${REPO_DIR:-/opt/aemet-avisos-bot}
BRANCH=${BRANCH:-main}
SERVICE=${SERVICE:-aemet-avisos-bot}
RUN_AS=${RUN_AS:-aemetbot}
API_REPO=${API_REPO:-jaimebg/aemet-avisos-bot}
# Set to 0 to deploy whatever is on the branch without consulting CI.
REQUIRE_GREEN_CI=${REQUIRE_GREEN_CI:-1}
# The CI job that triggers this script. It is still running while the script
# checks CI, so counting it would make every triggered deploy wait on itself.
DEPLOY_CHECK=${DEPLOY_CHECK:-deploy}

# Records the last commit that was fully deployed: dependencies installed,
# checkout moved and service restarted. It is written only after all three
# succeed, so a run that dies half-way is retried by the next one instead of
# being mistaken for finished because HEAD already moved.
DEPLOYED_REF=refs/deploy/current

log() { printf '%s\n' "$*"; }

# Run a command as the service account, so repository files never end up owned
# by root. A no-op when we are already that account.
as_service_account() {
    if [ "$(id -un)" = "$RUN_AS" ]; then
        "$@"
    else
        runuser -u "$RUN_AS" -- "$@"
    fi
}

restart_service() {
    if [ "$(id -u)" -eq 0 ]; then
        systemctl restart "$SERVICE"
    else
        sudo -n systemctl restart "$SERVICE"
    fi
}

# Whether CI passed for a commit. What counts as CI is the workflow run that the
# deploy job belongs to, found through its check suite, minus that job itself:
# other apps and GitHub's own jobs (Dependabot's dependency graph update, for
# one) record check runs on the same commit and are often still going when the
# tests finish. A commit with no deploy job recorded counts as not green: its CI
# has not finished, or never ran, and a pass from anything else says nothing
# about the code. A run whose deploy job was skipped only counts when there is no
# other, so running CI again on the same commit can turn a failure around.
ci_is_green() {
    local sha=$1 body
    if ! body=$(curl --fail --silent --show-error --max-time 30 --retry 3 \
        -H 'Accept: application/vnd.github+json' \
        "https://api.github.com/repos/${API_REPO}/commits/${sha}/check-runs?per_page=100"); then
        # Not a verdict, so not the quiet exit a red build gets: fail the unit,
        # and with it the deploy job, or nobody would know to try again.
        log "Could not read check runs from the GitHub API. Nothing deployed."
        exit 1
    fi

    # -I keeps the working directory off Python's import path. This runs as root
    # inside a checkout the service account can write to, so without it a
    # json.py dropped there would be imported, and run, as root.
    printf '%s' "$body" | DEPLOY_CHECK="$DEPLOY_CHECK" python3 -I -c '
import json
import os
import sys

try:
    runs = json.load(sys.stdin).get("check_runs") or []
except ValueError:
    sys.exit(1)

deploy_check = os.environ["DEPLOY_CHECK"]


def suite(run):
    return (run.get("check_suite") or {}).get("id")


deploys = [run for run in runs if run.get("name") == deploy_check]
ran = [run for run in deploys if run.get("conclusion") != "skipped"]
ci_suites = {suite(run) for run in ran or deploys}
runs = [
    run for run in runs
    if suite(run) in ci_suites and run.get("name") != deploy_check
]

if not runs:
    sys.exit(1)

sys.exit(0 if all(
    run.get("status") == "completed"
    and run.get("conclusion") in ("success", "skipped")
    for run in runs
) else 1)
'
}

# The last fully deployed commit. Before the first run that records one, the
# checked-out commit is the best available answer.
deployed_commit() {
    as_service_account git rev-parse --verify --quiet "${DEPLOYED_REF}^{commit}" \
        || as_service_account git rev-parse HEAD
}

# Install the dependencies of a commit that is not checked out yet. Done before
# the checkout moves, so a failed install leaves code and dependencies matching.
install_requirements() {
    # All of it happens inside one service-account shell, so root never opens,
    # deletes or evaluates a path that account had a say in.
    # --no-cache-dir: ProtectSystem=strict leaves the account's home, where pip
    # keeps its cache, read-only.
    # shellcheck disable=SC2016  # expanded by the inner shell
    as_service_account sh -c '
        set -e
        reqs=$(mktemp)
        trap "rm -f \"$reqs\"" EXIT
        git show "$1:requirements.txt" >"$reqs"
        .venv/bin/pip install --quiet --no-cache-dir --requirement "$reqs"
    ' sh "$1"
}

main() {
    cd "$REPO_DIR"

    as_service_account git fetch --quiet origin "$BRANCH"

    # Every git call goes through the service account, including the read-only
    # ones: git refuses to operate on a repository owned by another user
    # ("dubious ownership"), and this script normally runs as root.
    local current target
    current=$(deployed_commit)
    target=$(as_service_account git rev-parse "origin/${BRANCH}")

    # Nothing new. Stay silent, or the journal fills with one entry per run.
    [ "$current" = "$target" ] && exit 0

    log "origin/${BRANCH} is at ${target:0:7}; deployed version is ${current:0:7}."

    if [ "$REQUIRE_GREEN_CI" = "1" ] && ! ci_is_green "$target"; then
        log "CI for ${target:0:7} has not passed. Keeping ${current:0:7}."
        exit 0
    fi

    install_requirements "$target"
    # --ff-only so a locally diverged checkout aborts the deploy rather than
    # silently creating a merge commit on the server. Merging onto a checkout
    # an interrupted run already advanced is a harmless no-op.
    as_service_account git merge --ff-only "$target"
    restart_service
    as_service_account git update-ref "$DEPLOYED_REF" "$target"

    log "Deployed ${target:0:7}."
}

main "$@"
