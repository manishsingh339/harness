#!/usr/bin/env bash
# wall-guard.sh — the authoritative wall (PreToolUse hook). Tier-0, fail-closed.
#
# Contract:
#   stdin  = the PreToolUse hook JSON ({ tool_name, tool_input:{...} }).
#   DENY   = print "WALL: <reason>" to stderr and exit 2  (exit 2 is the stable deny signal).
#   ALLOW  = exit 0 (defer to the normal permission system).
#
# Fail-closed by construction: the EXIT trap denies unless a decision was reached, so a
# crash / syntax error / signal can never silently "allow". Matching is done in case/if
# (non-zero from a miss is normal and must NOT deny) — never `set -e` / an ERR trap here.
#
# This is increment 1: the core money/irreversibility denies + correct git-push targeting.
# The guarded-profile default-deny egress and MCP allowlist are enforced in settings.json.

decided=0
_final(){ decided=1; exit "$1"; }
allow(){ _final 0; }
deny(){ printf 'WALL: %s\n' "$1" >&2; _final 2; }
trap '[ "$decided" = 1 ] || { printf "WALL: guard fault (fail-closed deny)\n" >&2; exit 2; }' EXIT
trap 'exit 2' INT TERM

command -v jq >/dev/null 2>&1 || deny "missing dependency 'jq' (fail-closed). Install jq and retry."

# ---- protected-ref + git-push targeting -------------------------------------
is_protected() {   # 0 = protected
  case "$1" in
    main|master)            return 0 ;;
    release/*)              return 0 ;;
    prod|prod-*|prod/*)     return 0 ;;
    v[0-9]*)                return 0 ;;   # tag-like ref -> human-only
  esac
  return 1
}

check_git_push() {   # echoes a deny reason, or nothing to allow
  set -f
  local c=" ${1#*git push} " tok dst seen_remote=0
  case "$c" in
    *' --force '*|*' -f '*|*'--force-with-lease'*|*'--force-if-includes'*)
      echo "force-push is human-only"; return ;;
  esac
  case "$c" in
    *' --tags '*|*'--follow-tags'*|*' --mirror '*|*' --all '*)
      echo "tag/all/mirror push is human-only"; return ;;
  esac
  for tok in $c; do
    case "$tok" in -*) continue ;; esac              # flag
    if [ "$seen_remote" = 0 ]; then seen_remote=1; continue; fi   # remote or URL
    dst="${tok#*:}"; case "$tok" in *:*) : ;; *) dst="$tok" ;; esac
    dst="${dst#+}"; dst="${dst#refs/heads/}"
    dst="${dst%%[!A-Za-z0-9._/-]*}"   # trim trailing shell metachars: main) main' main;
    if is_protected "$dst"; then echo "push to protected ref '$dst' is human-only"; return; fi
  done
  echo ""   # feature-branch push -> allow (server-side rules are the backstop for bare pushes)
}

# ---- read the tool call -----------------------------------------------------
payload="$(cat)"
get(){ printf '%s' "$payload" | jq -r "$1" 2>/dev/null || printf ''; }
tool="$(get '.tool_name // empty')"
[ -n "$tool" ] || deny "unparseable hook payload (fail-closed)"

# ---- MCP tools: deny the deploy / spend / dispatcher / url-taking classes ----
case "$tool" in
  mcp__*)
    case "$tool" in
      *deploy_to_vercel*|*__buy_*|*run_gcloud_command*|*__execute_*|*_tool|*web_fetch*|*get_access_to_*|*_url|*import-*-from-url*)
        deny "MCP tool '$tool' is deploy/spend/dispatcher/url-class — human-only." ;;
    esac
    allow ;;   # other reads pass here; settings.json enforces the default-deny allowlist
esac

[ "$tool" = "Bash" ] || allow    # non-Bash tools (Read/Edit/Write/…) are not the wall's job

cmd="$(get '.tool_input.command // empty')"
[ -n "$cmd" ] || allow
low="$(printf '%s' "$cmd" | tr 'A-Z' 'a-z')"

# Re-interpreters (sh -c / bash -c / eval) can quote-hide a denied command, so they stay
# denied — run the inner command directly. Plain command substitution $(...) / backticks are
# common and benign for a fallible agent; the dangerous-pattern checks below still scan the
# WHOLE command (incl. inside $(...)), and git-push targets are trimmed of shell metachars so
# a hidden `x=$(git push origin main)` is still caught.
case "$cmd" in
  *'sh -c'*|*'bash -c'*|*'zsh -c'*|*'eval '*)
    deny "re-interpreted command (sh -c / bash -c / eval) can hide a denied command — run it directly." ;;
esac

# git push (targeting resolved above). Fall through on allow so a dangerous command in the
# same compound line (e.g. `vercel --prod && git push origin feat`) is still caught below.
case "$cmd" in
  *'git push'*) r="$(check_git_push "$cmd")"; [ -n "$r" ] && deny "$r" ;;
esac

# PR / merge — the human handoff boundary
case "$low" in
  *'gh pr create'*|*'gh pr merge'*|*'gh api'*) deny "opening/merging a PR is human-only." ;;
esac
case "$cmd" in *'git merge'*) deny "merge is human-only (server-side rules own main)." ;; esac

# deploy / publish
case "$low" in
  *'vercel deploy'*|*'vercel --prod'*|*'vercel promote'*|*'vercel rollback'*|*'vc --prod'*|*'npx vercel'*|*'pnpm dlx vercel'*|*'bunx vercel'*)
    deny "Vercel deploy is human-only." ;;
esac
case "$low" in
  *'npm publish'*|*'pnpm publish'*|*'yarn publish'*|*'npm run deploy'*|*'yarn deploy'*|*'pnpm deploy'*|*'twine upload'*|*'cargo publish'*|*'gem push'*|*'flit publish'*|*'poetry publish'*)
    deny "publish is human-only." ;;
esac
case "$low" in
  *'gcloud run deploy'*|*'gcloud app deploy'*|*'gcloud functions deploy'*|*'gcloud builds submit'*|*'firebase deploy'*|*'wrangler deploy'*|*'wrangler publish'*|*'netlify deploy'*|*'fly deploy'*|*'flyctl deploy'*|*'serverless deploy'*|*'sam deploy'*|*'docker push'*|*'fastlane '*)
    deny "deploy is human-only." ;;
esac
case "$low" in
  *'eas submit'*|*'eas update --branch production'*|*'eas build --profile production'*)
    deny "EAS release is human-only." ;;
esac

# deferred execution / persistence — would run later, outside the wall
case "$low" in
  *'launchctl load'*|*'launchctl bootstrap'*|*'launchctl enable'*|*'launchctl kickstart'*|*'crontab '*|*'systemsetup '*)
    deny "scheduling/persistence would run later outside the wall — human-only." ;;
esac
# at/atq/batch ONLY as a command at the start of a segment — not the word "at" in prose/paths
printf '%s' "$low" | grep -Eq '(^|[|;&][[:space:]]*)(at|atq|batch)[[:space:]]' \
  && deny "scheduling (at/batch) would run later outside the wall — human-only."

# destructive datastore ops
case "$low" in
  *'drop table'*|*'drop database'*|*'truncate table'*|*'flushall'*|*'flushdb'*|*'bq rm'*|*'bq load'*|*'bq cp'*)
    deny "destructive datastore op is human-only." ;;
esac
case "$low" in
  *'delete from '*) case "$low" in *' where '*) : ;; *) deny "unbounded DELETE is human-only." ;; esac ;;
esac

# self-protection — block only WRITES that TARGET the harness's own guard/config.
# Naming a protected path in a read/add (e.g. `git add hooks/wall-guard.sh`, `cat settings.json`)
# is fine; only a write-primitive aimed at one is denied. grep matches per-line, so a `>` on a
# different line (an email trailer, `2>&1`) can't trip an unrelated protected-path mention.
if printf '%s' "$cmd" | grep -Eq '(>>?|(^|[[:space:]])(tee|rm|mv|cp|install|ln|chmod|chflags|truncate)[[:space:]]|(^|[[:space:]])(sed|perl)[[:space:]]+-i)[^|;&]*(\.claude/|wall-guard|wall-selftest|detect-stack|harness-doctor|harness/hooks/|harness/settings\.json|\.harness-manifest)'; then
  deny "writing to the harness config/guard is not allowed."
fi

allow
