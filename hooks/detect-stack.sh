#!/usr/bin/env bash
# detect-stack.sh — resolve which stack a file belongs to, repo-generic.
# Shared source of truth for the quality hooks and the wall.
#
# Usage:
#   detect-stack.sh <path>                 -> prints: "<stack> <pkg_root> <pkg_manager>"
#   source detect-stack.sh; detect_stack <path>
#
# stack ∈ { web | mobile | python | unknown }.  Marker walk, deepest wins.
# Extension gates the search so a monorepo (web + mobile + api share TS) never cross-fires.

pm_node() {
  if   [ -f "$1/pnpm-lock.yaml" ];   then echo pnpm
  elif [ -f "$1/yarn.lock" ];        then echo yarn
  elif [ -f "$1/bun.lockb" ];        then echo bun
  elif [ -f "$1/package-lock.json" ];then echo npm
  else echo pnpm; fi
}
pm_python() {
  if   [ -f "$1/uv.lock" ];     then echo uv
  elif [ -f "$1/poetry.lock" ]; then echo poetry
  else echo pip; fi
}

detect_stack() {
  local f="$1" cur ext lc
  [ -n "$f" ] || { echo "unknown . -"; return; }
  cur="$(cd "$(dirname "$f")" 2>/dev/null && pwd)" || { echo "unknown . -"; return; }
  ext="${f##*.}"; lc="$(printf '%s' "$ext" | tr 'A-Z' 'a-z')"

  case "$lc" in
    py)
      while :; do
        if [ -f "$cur/pyproject.toml" ] || [ -f "$cur/setup.cfg" ] || [ -f "$cur/requirements.txt" ]; then
          echo "python $cur $(pm_python "$cur")"; return; fi
        [ "$cur" = "/" ] && break
        cur="$(dirname "$cur")"
      done ;;
    ts|tsx|js|jsx|mjs|cjs)
      while :; do
        if [ -f "$cur/app.json" ] || [ -f "$cur/app.config.ts" ] || [ -f "$cur/app.config.js" ] \
           || [ -f "$cur/eas.json" ] || [ -f "$cur/metro.config.js" ]; then
          echo "mobile $cur $(pm_node "$cur")"; return; fi
        if ls "$cur"/next.config.* >/dev/null 2>&1; then
          echo "web $cur $(pm_node "$cur")"; return; fi
        if [ -f "$cur/package.json" ]; then
          if grep -Eq '"(expo|react-native)"[[:space:]]*:' "$cur/package.json"; then
            echo "mobile $cur $(pm_node "$cur")"; return; fi
          echo "web $cur $(pm_node "$cur")"; return; fi
        [ "$cur" = "/" ] && break
        cur="$(dirname "$cur")"
      done ;;
  esac

  echo "unknown . -"
}

# run directly?
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  detect_stack "$1"
fi
