#!/usr/bin/env bash
# affected-tests.sh — Stop hook: run the affected-package typecheck/tests when the agent
# finishes. Honors stop_hook_active (no loop). No-ops safely outside a git repo / when no
# runner is present. Blocks (decision:block) on a real failure so the agent keeps working.
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
. "$here/detect-stack.sh"

payload="$(cat 2>/dev/null)"
command -v jq  >/dev/null 2>&1 || exit 0
command -v git >/dev/null 2>&1 || exit 0
[ "$(printf '%s' "$payload" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "true" ] && exit 0

root="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$root" || exit 0

base="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')"
base="${base:-main}"
mb="$(git merge-base HEAD "origin/$base" 2>/dev/null || git merge-base HEAD "$base" 2>/dev/null || echo HEAD)"
changed="$( { git diff --name-only "$mb"...HEAD; git diff --name-only; git diff --name-only --staged; } 2>/dev/null | sort -u )"
[ -n "$changed" ] || exit 0

stacks="$(printf '%s\n' "$changed" | while IFS= read -r f; do
  [ -n "$f" ] && detect_stack "$f" | awk '{print $1}'
done | sort -u | grep -v '^unknown$')"
[ -n "$stacks" ] || exit 0

fail=0; report=""
add(){ report="${report} | $1"; }
for s in $stacks; do
  case "$s" in
    web|mobile)
      if [ -f package.json ] && command -v npx >/dev/null 2>&1; then
        if npx --no-install tsc --noEmit >/dev/null 2>&1; then add "$s:tsc ok"; else add "$s:tsc FAIL"; fail=1; fi
      fi ;;
    python)
      if command -v uv >/dev/null 2>&1; then
        if uv run pytest -q >/dev/null 2>&1; then add "$s:pytest ok"; else add "$s:pytest FAIL"; fail=1; fi
      elif command -v pytest >/dev/null 2>&1; then
        if pytest -q >/dev/null 2>&1; then add "$s:pytest ok"; else add "$s:pytest FAIL"; fail=1; fi
      fi ;;
  esac
done

if [ "$fail" = 1 ]; then
  printf '{"decision":"block","reason":"affected-tests failed —%s. Fix before finishing."}\n' "$report"
fi
exit 0
