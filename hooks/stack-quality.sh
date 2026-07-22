#!/usr/bin/env bash
# stack-quality.sh — PostToolUse: fast, stack-aware FORMAT of the edited file.
# Advisory only: ALWAYS exits 0 (never blocks mid-refactor). Warn-and-skip if the
# formatter isn't installed. Lint/typecheck are deliberately NOT here — they run at Stop.
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
. "$here/detect-stack.sh"

payload="$(cat 2>/dev/null)"
command -v jq >/dev/null 2>&1 || exit 0
file="$(printf '%s' "$payload" | jq -r '.tool_input.file_path // .tool_input.path // empty' 2>/dev/null)"
[ -n "$file" ] && [ -f "$file" ] || exit 0

# never touch generated / vendored / VCS paths
case "$file" in
  */node_modules/*|*/.next/*|*/dist/*|*/build/*|*/__pycache__/*|*/ios/*|*/android/*|*/.git/*) exit 0 ;;
esac

read -r stack root _pm < <(detect_stack "$file")
warn(){ printf 'harness: %s\n' "$*" >&2; }

case "$stack" in
  web|mobile)
    if command -v npx >/dev/null 2>&1; then
      ( cd "$root" && npx --no-install prettier --write "$file" >/dev/null 2>&1 ) \
        || warn "prettier unavailable — skipped format of $file"
    else warn "npx not found — skipped format of $file"; fi ;;
  python)
    if command -v ruff >/dev/null 2>&1; then
      ruff format "$file" >/dev/null 2>&1 || warn "ruff format skipped $file"
    elif command -v uvx >/dev/null 2>&1; then
      uvx ruff format "$file" >/dev/null 2>&1 || true
    else warn "ruff not found — skipped format of $file"; fi ;;
esac
exit 0
