#!/usr/bin/env bash
# affected-tests.sh — Stop hook: typecheck + lint + affected tests for the touched packages.
# Prefers the build tool's OWN affected query (turbo/nx) so consumers of a changed shared package
# are included, not just the changed package; else a per-stack fallback. Bans --passWithNoTests.
# Honors stop_hook_active (no loop); blocks (decision:block) on a real failure; no-op-safe outside
# a project so it never disturbs a non-app repo.
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
. "$here/detect-stack.sh"

payload="$(cat 2>/dev/null)"
command -v jq  >/dev/null 2>&1 || exit 0
command -v git >/dev/null 2>&1 || exit 0
[ "$(printf '%s' "$payload" | jq -r '.stop_hook_active // false' 2>/dev/null)" = "true" ] && exit 0

root="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$root" || exit 0
base="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')"; base="${base:-main}"
mb="$(git merge-base HEAD "origin/$base" 2>/dev/null || git merge-base HEAD "$base" 2>/dev/null || echo HEAD)"
changed="$( { git diff --name-only "$mb"...HEAD; git diff --name-only; git diff --name-only --staged; } 2>/dev/null | sort -u )"
[ -n "$changed" ] || exit 0

export CI=true FORCE_COLOR=0
block(){ printf '{"decision":"block","reason":"%s"}\n' "$1"; exit 0; }

# --- deeper affected-set via the build tool (includes consumers of a changed shared package) ---
if [ -f turbo.json ] && command -v turbo >/dev/null 2>&1; then
  turbo run typecheck lint test --filter="...[$mb]" --continue >/dev/null 2>&1 || block "turbo affected (typecheck/lint/test) failed — run it to see which package."
  exit 0
fi
if [ -f nx.json ] && command -v nx >/dev/null 2>&1; then
  nx affected -t typecheck lint test --base="$mb" >/dev/null 2>&1 || block "nx affected (typecheck/lint/test) failed."
  exit 0
fi

# --- per-stack fallback (single-package repos / no monorepo tool) ---
stacks="$(printf '%s\n' "$changed" | while IFS= read -r f; do [ -n "$f" ] && detect_stack "$f" | awk '{print $1}'; done | sort -u | grep -v '^unknown$')"
[ -n "$stacks" ] || exit 0
fail=0; report=""
add(){ report="${report} | $1"; }
for s in $stacks; do
  case "$s" in
    web|mobile)
      command -v npx >/dev/null 2>&1 || continue
      [ -f package.json ] || continue
      if npx --no-install tsc --noEmit >/dev/null 2>&1; then add "$s:tsc ok"; else add "$s:tsc FAIL"; fail=1; fi
      if [ -f eslint.config.js ] || [ -f eslint.config.mjs ] || [ -f .eslintrc.js ] || [ -f .eslintrc.json ]; then
        if npx --no-install eslint . --max-warnings=0 >/dev/null 2>&1; then add "$s:eslint ok"; else add "$s:eslint FAIL"; fail=1; fi
      fi
      if jq -e '.scripts.test' package.json >/dev/null 2>&1; then
        if npm test --silent -- --passWithNoTests=false >/dev/null 2>&1; then add "$s:tests ok"; else add "$s:tests FAIL"; fail=1; fi
      fi ;;
    python)
      if command -v ruff >/dev/null 2>&1; then
        if ruff check . >/dev/null 2>&1; then add "py:ruff ok"; else add "py:ruff FAIL"; fail=1; fi
      fi
      if command -v uv >/dev/null 2>&1; then
        if uv run pytest -q >/dev/null 2>&1; then add "py:pytest ok"; else add "py:pytest FAIL"; fail=1; fi
      elif command -v pytest >/dev/null 2>&1; then
        if pytest -q >/dev/null 2>&1; then add "py:pytest ok"; else add "py:pytest FAIL"; fail=1; fi
      fi ;;
  esac
done
[ "$fail" = 1 ] && block "affected checks failed —$report"
exit 0
