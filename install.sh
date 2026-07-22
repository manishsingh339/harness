#!/usr/bin/env bash
# install.sh — install the harness into ~/.claude (symlinks + merged settings + checksum baseline).
# Refuses to install a guard that fails its own corpus. Idempotent.
set -u
root="$(cd "$(dirname "$0")" && pwd)"
dest="$HOME/.claude"

echo "harness install → $dest"

command -v jq     >/dev/null 2>&1 || { echo "ABORT: jq is required." >&2; exit 1; }
command -v shasum >/dev/null 2>&1 || { echo "ABORT: shasum is required." >&2; exit 1; }

# 0) gate: the wall must pass its own corpus before we activate it
if ! bash "$root/hooks/wall-selftest.sh" >/dev/null 2>&1; then
  echo "ABORT: wall-selftest failed — refusing to install a broken guard:" >&2
  bash "$root/hooks/wall-selftest.sh" >&2
  exit 1
fi
echo "  ✓ wall-selftest passed"

mkdir -p "$dest/hooks" "$dest/bin"

# 1) symlink hooks + bin
for f in "$root"/hooks/*.sh; do ln -sfn "$f" "$dest/hooks/$(basename "$f")"; done
for f in "$root"/bin/*;     do [ -f "$f" ] && ln -sfn "$f" "$dest/bin/$(basename "$f")"; done
echo "  ✓ symlinked hooks + bin"

# 2) merge harness settings into ~/.claude/settings.json (arrays concatenated; existing kept)
s="$dest/settings.json"
h="$root/settings.json"
if [ -f "$s" ]; then
  cp "$s" "$s.harness-bak.$(date +%s)"
  merged="$(jq -n --slurpfile cur "$s" --slurpfile add "$h" '
    ($cur[0] // {}) as $c | ($add[0] // {}) as $x |
    $c
    | .permissions.allow = (((.permissions.allow // []) + ($x.permissions.allow // [])) | unique)
    | .permissions.deny  = (((.permissions.deny  // []) + ($x.permissions.deny  // [])) | unique)
    | .hooks = ( (.hooks // {}) as $ch | ($x.hooks // {}) as $xh
                 | reduce ($xh | keys[]) as $k ($ch; .[$k] = (((.[$k] // []) + $xh[$k]) | unique)) )
  ')"
  if [ -z "$merged" ] || ! printf '%s' "$merged" | jq -e . >/dev/null 2>&1; then
    echo "ABORT: settings merge produced invalid JSON — your settings.json is unchanged (backup kept)." >&2
    exit 1
  fi
  printf '%s\n' "$merged" > "$s"
  echo "  ✓ merged settings (backup: $(ls -t "$s".harness-bak.* | head -1))"
else
  # strip the _comment key on a fresh install
  jq 'del(._comment)' "$h" > "$s"
  echo "  ✓ wrote settings.json"
fi

# 3) checksum-at-load baseline (guarded/T2 tamper detection)
( cd "$root" && shasum -a 256 hooks/*.sh settings.json ) > "$dest/.harness-manifest.sha256"
echo "  ✓ wrote checksum manifest (.harness-manifest.sha256)"

# 4) prove it
echo
bash "$root/bin/harness-doctor"
