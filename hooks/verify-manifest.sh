#!/usr/bin/env bash
# verify-manifest.sh — SessionStart: checksum-at-load (guarded / T2 tamper detection).
# Compares the installed guard/hook/settings files against the signed-at-install baseline
# and WARNS on drift. (A drift is expected during harness development, when you edit the
# repo files directly — re-run install.sh to re-baseline. Real enforcement/denial is a
# later T2 step; for now this surfaces "the guard changed since install".)
dest="$HOME/.claude"
manifest="$dest/.harness-manifest.sha256"
[ -f "$manifest" ] || exit 0
command -v shasum >/dev/null 2>&1 || exit 0

# The manifest was recorded relative to the harness repo root; resolve it via the symlink.
guard="$dest/hooks/wall-guard.sh"
[ -e "$guard" ] || exit 0
root="$(cd "$(dirname "$(readlink "$guard" 2>/dev/null || echo "$guard")")/.." && pwd)"

drift="$( cd "$root" 2>/dev/null && shasum -a 256 -c "$manifest" 2>/dev/null | grep -v ': OK$' )"
if [ -n "$drift" ]; then
  printf 'harness: ⚠ guard/config changed since install (checksum drift):\n%s\n' "$drift" >&2
  printf 'harness: if intentional, re-run install.sh to re-baseline.\n' >&2
fi
exit 0
