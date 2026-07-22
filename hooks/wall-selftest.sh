#!/usr/bin/env bash
# wall-selftest.sh — run the committed wall-corpus through the real wall-guard.
# Exit 0 iff every case matches its expected DENY/ALLOW. install.sh gates on this.
# resolve the real repo location even when invoked via the ~/.claude symlink
src="${BASH_SOURCE[0]:-$0}"; [ -L "$src" ] && src="$(readlink "$src")"
here="$(cd "$(dirname "$src")" && pwd)"
guard="$here/wall-guard.sh"
corpus="$here/../test/wall-corpus/cases.txt"

command -v jq >/dev/null 2>&1 || { echo "wall-selftest: jq is required" >&2; exit 3; }
[ -f "$guard" ]  || { echo "wall-selftest: missing $guard" >&2; exit 3; }
[ -f "$corpus" ] || { echo "wall-selftest: missing $corpus" >&2; exit 3; }

pass=0; fail=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in ''|'#'*) continue ;; esac
  read -r expect tool arg <<< "$line"
  if [ "$tool" = "Bash" ]; then
    payload="$(jq -nc --arg c "$arg" '{tool_name:"Bash",tool_input:{command:$c}}')"
  else
    payload="$(jq -nc --arg t "$tool" '{tool_name:$t,tool_input:{}}')"
  fi
  printf '%s' "$payload" | bash "$guard" >/dev/null 2>&1
  [ "$?" = 2 ] && got=DENY || got=ALLOW
  if [ "$got" = "$expect" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL  want=%-5s got=%-5s  %s %s\n' "$expect" "$got" "$tool" "$arg"
  fi
done < "$corpus"

printf '\nwall-corpus: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
