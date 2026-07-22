# harness

A personal, repo-generic **Claude Code development harness**. Your AI agent runs the full inner
development loop autonomously, while **you** keep sole control of pull request, merge, and deploy.
It installs at user scope (`~/.claude`) and travels across machines.

Threat model: a *fallible-not-malicious* agent on your *own trusted* repos. The priority is
**money / irreversibility safety + loop reliability**, not defending against a hostile agent.

---

## What it does

- **The wall** — a fail-closed `PreToolUse` guard that runs before every command in every session.
  It **denies** the irreversible / money actions — push to `main`, `vercel --prod` / deploy /
  publish, prod-DB drops, scheduling (`at`/`crontab`/`launchctl`), and edits to its own config —
  and **allows** feature-branch pushes and ordinary dev commands. 70 committed deny/allow cases.
- **Quality loop** — stack-aware **format** on every edit (`PostToolUse`) and a
  **typecheck / lint / affected-tests gate** when the agent finishes (`Stop`).
- **Checksum-at-load** — warns at session start if the guard/config changed since install.
- **Local verify safety** — `verify-env` strips prod credentials from a verify run; `db-sentinel`
  refuses a destructive DB op unless it can *prove* the database is disposable.
- **Agents** — `verifier`, `test-runner`, `handoff-prep` definitions.

---

## Requirements

- **Claude Code**
- **`jq`** — *required*: the wall fails **closed** (denies everything) without it
- `git`, `bash`, `shasum`
- optional: `sqlite3` (for `db-sentinel` tests), `docker` (for the throwaway test DB)

> Validated on **macOS**. Linux should work (portable bash), but is untested — if `shasum` is
> missing, install it or ask for a `sha256sum` fallback.

---

## Install

```sh
brew install jq                                      # macOS   (apt-get install jq on Linux)
git clone git@github.com:manishsingh339/harness.git ~/tools/harness
cd ~/tools/harness && bash install.sh                # symlinks into ~/.claude, merges settings, runs doctor
echo 'export PATH="$HOME/.claude/bin:$PATH"' >> ~/.zshrc   # optional: bin tools on PATH
harness-doctor                                       # expect: Tier-0 OK · wall-corpus 70/70
```

`install.sh` symlinks `hooks/` and `bin/` into `~/.claude`, merges its hooks + permission rules
into your existing `~/.claude/settings.json` (backing it up first), and writes a checksum baseline.

> **Keep the clone where it is.** The install symlinks point at it; moving or deleting it breaks
> the wall — and the wall fails *closed*, so a broken guard denies every command.

---

## Using it

Nothing per-project is required — open Claude Code in any repo with the supported stacks
(**Next.js + Express**, **FastAPI**, **Expo / React Native**) and it works automatically:
`detect-stack` picks the toolchain, edits get formatted, and finishing runs the affected tests.

Day-to-day:

- You and the agent work on **feature branches**. `git push origin main`, deploys, publishes, and
  prod-DB drops are **denied** — *you* open the PR, merge, and deploy.
- Make sure the project has its own `prettier` / `eslint` / `ruff`; otherwise the format/test hooks
  simply warn-and-skip (they never require global tools).

### Safe local verify (optional)

```sh
cp verify/docker-compose.example.yml verify/docker-compose.yml
docker compose -f verify/docker-compose.yml up -d
db-sentinel plant "postgres://test:test@localhost:55432/app_test"
verify-env -- npm run test:integration                        # prod creds stripped
db-sentinel guard "$TEST_DATABASE_URL" -- npm run db:reset     # runs only if proven disposable
docker compose -f verify/docker-compose.yml down -v
```

Config env vars: `PROD_DATABASE_URL`, `HARNESS_PROD_URLS`, `HARNESS_EPHEMERAL_HOSTS`.

---

## Commands (`~/.claude/bin`)

| Command | What it does |
|---|---|
| `harness-doctor` | Health check + live must-DENY / must-ALLOW canaries |
| `verify-env -- <cmd>` | Run a command with prod credentials neutralized (keeps test/install creds) |
| `db-sentinel {plant\|check\|guard} <url>` | Prove a datastore is disposable before a destructive op |
| `harness-abort` | Reset the working tree to the last-green checkpoint (preserves `.env`) |

---

## Layout

```
hooks/    detect-stack · wall-guard · stack-quality · affected-tests · verify-manifest · wall-selftest
bin/      harness-doctor · verify-env · db-sentinel · harness-abort
agents/   verifier · test-runner · handoff-prep
test/     wall-corpus (70 deny/allow cases) · tool-selftest
verify/   docker-compose scaffold + usage
settings.json · install.sh
```

Run the self-tests anytime:

```sh
bash hooks/wall-selftest.sh     # 70 / 70
bash test/tool-selftest.sh      # 13 / 13
```

---

## Update / uninstall

```sh
# update
cd ~/tools/harness && git pull && bash install.sh        # re-symlink + re-baseline

# uninstall — run in YOUR terminal (the wall would block these inside a Claude Code session)
cp "$(ls -t ~/.claude/settings.json.harness-bak.* | head -1)" ~/.claude/settings.json
rm ~/.claude/hooks/{detect-stack,wall-guard,stack-quality,affected-tests,verify-manifest,wall-selftest}.sh
rm ~/.claude/bin/{harness-doctor,verify-env,db-sentinel,harness-abort}
rm ~/.claude/.harness-manifest.sha256
```

---

## Limits (today)

- The wall is **user-scope (global)** — it applies to every repo. A per-repo `fast` opt-down is
  not built yet.
- `verifier` has *instructions* but no runtime — booting the real app to verify isn't automatic yet.
- Cloud-side controls (server-side branch/tag rulesets, sandboxed cloud identity, deploy
  attestation) are designed but not provisioned — this build focuses on the **local** loop.
