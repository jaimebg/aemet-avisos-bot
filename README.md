<p align="center">
  <h1 align="center">🌦️ AEMET Avisos Bot</h1>
  <p align="center">
    A Telegram bot that delivers <a href="https://www.aemet.es">AEMET</a> weather alerts
    for Spain's autonomous communities straight to your chat.
  </p>
  <p align="center">
    <a href="https://github.com/jaimebg/aemet-avisos-bot/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/jaimebg/aemet-avisos-bot/actions/workflows/ci.yml/badge.svg"></a>
    <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-yellow.svg"></a>
    <a href="https://www.python.org/downloads/"><img alt="Python 3.10+" src="https://img.shields.io/badge/Python-3.10%2B-blue.svg"></a>
    <a href="https://t.me/BotFather"><img alt="Built for Telegram" src="https://img.shields.io/badge/Platform-Telegram-26A5E4.svg"></a>
    <img alt="4 lightweight dependencies" src="https://img.shields.io/badge/dependencies-4-brightgreen.svg">
  </p>
</p>

---

## ✨ What is this?

AEMET Avisos Bot polls the official [AEMET RSS feeds](https://www.aemet.es/es/rss_info/avisos/), watches for new weather warnings (🟡 yellow, 🟠 orange, 🔴 red), and pushes them to every subscriber in real time. Subscribe once, get alerted forever — no apps, no websites, no noise.

## 🚀 Features

- 📡 **Live AEMET alerts** for all 19 autonomous communities and cities, fetched concurrently over async HTTP with bounded concurrency and automatic retries
- 🔔 **Push notifications** to Telegram the moment a new warning is published
- 🎚️ **Severity levels** — 🟡 yellow / 🟠 orange / 🔴 red with one-tap links to details
- 🔕 **Per-user severity filtering** — set a minimum level with `/nivel` to stop yellow (or yellow+orange) warnings from reaching you
- 🔺 **Escalation notifications** — if AEMET upgrades an alert you already received (e.g. yellow → red), you're notified again
- 🕒 **Validity windows** — an alert message shows exactly when it starts and ends, with its time zone (CEST, WEST…), when AEMET publishes one; expired alerts are never sent or shown
- 📢 **On-demand lookup** — `/avisos` shows what's active right now in your regions, without waiting for the next push, and says so when AEMET can't be reached instead of reporting a false all-clear
- 🔁 **Retries for missed deliveries** — if an alert reaches some subscribers but fails transiently for others, those others get it on a later cycle
- 🩺 **Outage alarm** — if no region can be read for several cycles in a row (AEMET down, or its pages changed), the bot logs an error and can tell an admin chat
- 👥 **Per-user subscriptions** — follow as many regions as you want (the bot works in private chats; in a group it asks you to message it directly)
- 🧠 **Smart deduplication** — stable alert IDs survive AEMET's GUID churn, so you never get duplicate notifications
- 🧹 **Self-cleaning** — subscribers who block the bot are forgotten automatically, and old alert records age out on a schedule
- 🗄️ **Zero-config SQLite storage** — no database server needed, with in-place schema migrations
- ⚡ **Lightweight** — 4 dependencies, runs happily on a Raspberry Pi

## 📋 Requirements

- Python 3.10+
- A Telegram bot token from [@BotFather](https://t.me/BotFather)

## ⚙️ Installation

```bash
git clone https://github.com/jaimebg/aemet-avisos-bot.git
cd aemet-avisos-bot
pip install -r requirements.txt
cp .env.example .env
# edit .env and drop in your TELEGRAM_TOKEN
```

## ▶️ Usage

```bash
python bot.py
```

Open Telegram, find your bot, and hit `/start`. Done — pick your regions with `/suscribir` and the alerts start rolling in.

## 🤖 Commands

| Command | Description |
|---|---|
| `/start` | Welcome message and setup instructions |
| `/suscribir` | Subscribe to an autonomous community |
| `/desuscribir` | Remove a subscription |
| `/mis_avisos` | List your active subscriptions |
| `/avisos` | Show alerts currently active in your subscribed regions |
| `/nivel` | Choose your minimum severity level (mute yellow or yellow+orange warnings) |
| `/ayuda` | Show help |

## 🔧 Configuration

All settings live in `.env`:

| Variable | Description | Default |
|---|---|---|
| `TELEGRAM_TOKEN` | Your bot token from @BotFather | — (required) |
| `POLL_INTERVAL_SECONDS` | How often the RSS feeds are polled (must be at least `60`) | `300` |
| `DATABASE_PATH` | Path to the SQLite database | `subscriptions.db` |
| `SEEN_RETENTION_DAYS` | Days a delivered alert is remembered before it's pruned | `7` |
| `CLEANUP_INTERVAL_SECONDS` | Minimum seconds between two prunings of old seen alerts | `3600` |
| `HTTP_TIMEOUT_SECONDS` | Timeout in seconds for each HTTP request to AEMET | `20` |
| `HTTP_MAX_CONCURRENCY` | Maximum concurrent HTTP requests to AEMET across all regions | `8` |
| `HTTP_MAX_RETRIES` | Retries after a failed request (network error or 5xx response) | `2` |
| `ADMIN_CHAT_ID` | Telegram chat that is told when AEMET has been unreadable for a while, and when it recovers. Send the bot a message and look up your chat id with @userinfobot, for example | `0` (off) |
| `FEED_FAILURE_ALERT_CYCLES` | Consecutive poll cycles with no readable region before that alarm fires | `3` |

## 🧪 Development

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements-dev.txt
pip install --no-deps -e .
```

Dependencies are declared in `pyproject.toml` and pinned in two lock files: `requirements.txt` (runtime, used by Docker and the systemd deployer) and `requirements-dev.txt` (adds the test tools). After changing `pyproject.toml`, regenerate both with [uv](https://docs.astral.sh/uv/):

```bash
uv pip compile pyproject.toml --universal --python-version 3.10 -o requirements.txt
uv pip compile pyproject.toml --extra dev --universal --python-version 3.10 -o requirements-dev.txt
```

Add `--upgrade` to move every pin to its latest release.

Run the test suite and the linter before opening a pull request:

```bash
pytest
ruff check .
ruff format --check .
```

CI (`.github/workflows/ci.yml`) runs the same checks against the pinned lock on Python 3.10 through 3.13 for every push to `main` and every pull request, checks that the lock files still match `pyproject.toml`, and runs a `docker build` of the image.

## 📦 Deployment

### Docker

```bash
docker build -t aemet-avisos-bot .
docker run -d --name aemet-avisos-bot \
  --env-file .env \
  -e DATABASE_PATH=/data/subscriptions.db \
  -v aemet-data:/data \
  --restart unless-stopped \
  aemet-avisos-bot
```

The image writes its database to `/data/subscriptions.db` and declares `/data` as a volume, so mount a named volume (or bind mount) there to persist it across container restarts and rebuilds. The explicit `-e DATABASE_PATH=...` is there on purpose: `.env.example` defaults `DATABASE_PATH` to the bare-metal-friendly `subscriptions.db`, and any `DATABASE_PATH` supplied via `--env-file` would otherwise override the image's default and point the bot outside the mounted volume.

### Docker Compose

```bash
cp .env.example .env   # add your TELEGRAM_TOKEN
docker compose up -d
```

`docker-compose.yml` builds the image, loads `.env` for `TELEGRAM_TOKEN` and the rest, pins `DATABASE_PATH` to `/data/subscriptions.db` (for the same reason as above — so a `DATABASE_PATH` line in `.env` can't redirect it outside the volume), persists `/data` in the `aemet-data` named volume, restarts the container unless it's explicitly stopped, and caps container logs at 10 MB × 3 files.

### systemd (Raspberry Pi / bare metal)

```bash
git clone https://github.com/jaimebg/aemet-avisos-bot.git /opt/aemet-avisos-bot
cd /opt/aemet-avisos-bot
python -m venv .venv
.venv/bin/pip install -r requirements.txt
cp .env.example .env
chmod 600 .env
# edit .env and drop in your TELEGRAM_TOKEN

sudo useradd -r -s /usr/sbin/nologin aemetbot
sudo chown -R aemetbot:aemetbot /opt/aemet-avisos-bot

sudo cp deploy/aemet-avisos-bot.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now aemet-avisos-bot
```

The unit runs as the unprivileged `aemetbot` user, restarts automatically on failure, and locks down the filesystem (`ProtectSystem=strict`) with a single writable exception for `/opt/aemet-avisos-bot` — where `subscriptions.db` (the default `DATABASE_PATH`, resolved relative to `WorkingDirectory`) lives.

### Updating a running deployment

`deploy/update.sh` moves the server from the version it is running to the tip of the deployment branch. It runs as a oneshot unit, started by CI on every push to `main` (see [Deploying on push](#deploying-on-push)), by a timer, or by hand.

Install it once, alongside the unit above:

```bash
src=$(mktemp -d)
git clone --depth 1 https://github.com/jaimebg/aemet-avisos-bot.git "$src"
less "$src/deploy/update.sh"   # you are about to let root run this
sudo install -o root -g root -m 755 "$src/deploy/update.sh" /usr/local/sbin/aemet-avisos-bot-update.sh
sudo install -o root -g root -m 644 "$src/deploy/aemet-avisos-bot-update.service" /etc/systemd/system/
sudo systemctl daemon-reload
```

The unit runs that root-owned copy, not the script in `/opt/aemet-avisos-bot`. It runs as root, and `aemetbot` can write to that checkout: running it from there would let anyone who broke into the bot take over the server at the next update. That is also why the files come from a fresh clone. **Never install them from the checkout**, where even `git status` can be made to lie.

The price is that a deploy doesn't update the updater: when `deploy/update.sh` or the unit changes, run this block again. Do it too if your unit still points to `/opt/aemet-avisos-bot/deploy/update.sh`, before you turn on deploying on push, because the old script waits for the deploy job that starts it.

To deploy by hand:

```bash
sudo systemctl start aemet-avisos-bot-update.service   # deploy now
journalctl -u aemet-avisos-bot-update -n 20            # what it did
```

Each run fetches the branch and stops there unless there is something to do. When it finds a new commit it checks that **the commit's CI has passed**, installs that commit's pinned dependencies, fast-forwards to it, and restarts the bot — in that order, so a red build never reaches the server and a failed install never leaves new code sitting on old dependencies.

The last fully deployed commit is recorded in the git ref `refs/deploy/current`, written only after the restart succeeds. A run that fails half-way therefore doesn't count as done: the next run tries the whole deployment again.

It is deliberately conservative and **fails closed**. An unreachable GitHub API, a commit with no CI results, a red build, or a checkout that has diverged locally all leave the running version alone rather than guessing. An unreachable API also fails the unit, so you know to run it again. A run that finds nothing new prints nothing at all, so the journal only ever contains real deployments.

#### Deploying on push

The `deploy` job in [`ci.yml`](.github/workflows/ci.yml) runs after every other job passes on a push to `main`, and connects over SSH to start the unit above. It holds no power beyond that: its key is pinned on the server to a single forced command, and sudo lets that account start this one unit and nothing else.

```bash
# On the server, once. `ghdeploy` is a dedicated account with no other use.
sudo useradd -r -m -s /bin/bash ghdeploy
sudo install -o ghdeploy -g ghdeploy -m 700 -d /home/ghdeploy/.ssh
echo 'command="sudo /usr/bin/systemctl start aemet-avisos-bot-update.service",no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty ssh-ed25519 AAAA… aemet-avisos-bot deploy' \
  | sudo tee -a /home/ghdeploy/.ssh/authorized_keys
echo 'ghdeploy ALL=(root) NOPASSWD: /usr/bin/systemctl start aemet-avisos-bot-update.service' \
  | sudo tee -a /etc/sudoers.d/ghdeploy
```

The repository needs four secrets: `DEPLOY_SSH_KEY` (the private half of that key), `DEPLOY_HOST`, `DEPLOY_USER` and `DEPLOY_KNOWN_HOSTS` (the server's `known_hosts` line, so the job refuses to talk to any other machine). In a fork, also change the repository name in the job's `if` and in `API_REPO`, or the job is always skipped.

The updater still checks CI itself, skipping only the `deploy` job that is running it. So two quick pushes cannot ship an untested commit: if the branch tip has moved on to a commit whose tests are still running, the earlier deploy leaves the server alone and the later one ships it.

#### Deploying on a timer

If you would rather give GitHub no credentials at all, a timer ships alongside the service and is **not enabled by default**. The server then checks for updates every five minutes and accepts no inbound connection:

```bash
sudo install -o root -g root -m 644 "$src/deploy/aemet-avisos-bot-update.timer" /etc/systemd/system/   # $src: the fresh clone from above
sudo systemctl daemon-reload
sudo systemctl enable --now aemet-avisos-bot-update.timer

systemctl list-timers aemet-avisos-bot-update.timer   # when it next runs
sudo systemctl disable --now aemet-avisos-bot-update.timer   # back to manual
```

Change the interval by editing `OnUnitActiveSec` in the timer file. Nothing else differs: the timer runs exactly the same service, with the same safety rules.

#### Configuration

Tune the updater with a drop-in (`sudo systemctl edit aemet-avisos-bot-update.service`):

| Variable | Meaning | Default |
|---|---|---|
| `REPO_DIR` | Checkout to update | `/opt/aemet-avisos-bot` |
| `BRANCH` | Branch to deploy | `main` |
| `SERVICE` | Unit to restart | `aemet-avisos-bot` |
| `RUN_AS` | Account owning the checkout | `aemetbot` |
| `API_REPO` | `owner/name` used for the CI lookup | `jaimebg/aemet-avisos-bot` |
| `REQUIRE_GREEN_CI` | Set to `0` to deploy without consulting CI | `1` |
| `DEPLOY_CHECK` | Name of the CI job that triggers the updater. Its workflow is what counts as CI; the job itself is skipped | `deploy` |

The updater runs as root so it can restart the unit, and drops to `RUN_AS` for every write to the checkout — git refuses to work in a repository owned by another user, so all of its commands go through that account.

#### Rolling back

There is no rollback command; `git` is the rollback. To get a bad release off the server right now:

```bash
sudo -u aemetbot git -C /opt/aemet-avisos-bot checkout <good-commit>
sudo systemctl restart aemet-avisos-bot
```

**This is a stopgap, not a pin.** The updater compares the branch against `refs/deploy/current`, not against the checkout, so it leaves your rollback alone only until the branch gets a new commit. At that point it fast-forwards the server to the tip, carrying whatever that tip contains. Use the pause to fix forward: revert the offending commit on the branch and let that deploy. If the server must hold still whatever lands on the branch, stop the updater from running.

> **The database is not backed up before an update.** The schema migration runs once and is idempotent afterwards, so the exposure is small, but `subscriptions.db` holds every user's subscriptions — copy it somewhere safe before a release you have doubts about.

## 🏗️ How it works

```
AEMET RSS ──► rss_parser.py ──► dedupe ──► database.py ──► handlers.py ──► Telegram
 (per-region      (async httpx,     (stable     (SQLite:         (severity      (eligible
  RSS feeds,       bounded           alert IDs)  subscriptions,    filter,        subscribers
  poll every N     concurrency,                  seen alerts +     escalation     notified)
  seconds)         retries)                      levels, prefs)    handling)
```

1. `bot.py` schedules a polling job every `POLL_INTERVAL_SECONDS` (plus a periodic sweep that prunes old seen-alert records).
2. `rss_parser.py` discovers each region's per-zone feeds and fetches them concurrently over async HTTP — bounded concurrency, automatic retries with backoff — normalizing AEMET's ever-changing GUIDs into stable IDs and extracting each alert's severity, zone and validity window.
3. `database.py` tracks subscriptions, which alerts have already been seen (and at what severity), and each user's minimum-level preference.
4. New alerts — and alerts AEMET has escalated to a higher severity since they were first seen — are formatted (HTML-escaped, with severity emoji, region, validity window and a link) and sent only to subscribers whose `/nivel` preference allows that severity; subscribers who have blocked the bot are forgotten automatically. An alert that reached nobody isn't recorded, so the next cycle retries it for everyone; one that reached some subscribers is recorded, and the ones it missed transiently are queued and retried while the alert is still active. `/avisos` runs the same fetch-and-filter pipeline on demand for a single user.

## 🤝 Contributing

Found a bug? Want a new feature? All contributions are welcome:

1. Fork the repo
2. Create a feature branch (`git checkout -b feature/awesome-thing`)
3. Commit your changes
4. Push and open a Pull Request

Spanish speakers, English speakers, weather nerds — everyone is welcome. 🌍

## 📄 License

Released under the [MIT License](LICENSE). Free to use, modify, and share.

---

<p align="center">
  Made with ☀️🌧️⚡ for everyone who checks the sky before leaving home.
</p>
