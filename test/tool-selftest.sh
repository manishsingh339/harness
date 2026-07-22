#!/usr/bin/env bash
# tool-selftest.sh — regression tests for the local safety tools (verify-env, db-sentinel).
here="$(cd "$(dirname "$0")" && pwd)"; bin="$here/../bin"
pass=0; fail=0
ok(){ pass=$((pass+1)); printf '  ok  %s\n' "$1"; }
no(){ fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }

echo "verify-env (credential neutralization):"
out="$(PGPASSWORD=secret FOO_TOKEN=sk_live_x DATABASE_URL=postgres://prod-host/db \
       LOCAL_URL=postgres://localhost/db SAFE=sk_test_ok NPM_TOKEN=npm_abc \
       bash "$bin/verify-env" -- env)"
printf '%s\n' "$out" | grep -q '^PGPASSWORD='     && no "PGPASSWORD leaked"        || ok "dropped PGPASSWORD"
printf '%s\n' "$out" | grep -q 'sk_live_x'        && no "sk_live token leaked"     || ok "dropped sk_live_ token"
printf '%s\n' "$out" | grep -q 'prod-host'        && no "prod DATABASE_URL leaked" || ok "dropped prod DATABASE_URL"
printf '%s\n' "$out" | grep -q '^SAFE=sk_test_ok' && ok "kept sk_test_ (test cred)"    || no "wrongly dropped sk_test_"
printf '%s\n' "$out" | grep -q '^NPM_TOKEN='      && ok "kept NPM_TOKEN (install cred)" || no "wrongly dropped NPM_TOKEN"
printf '%s\n' "$out" | grep -q 'localhost/db'     && ok "kept local *_URL"          || no "wrongly dropped local *_URL"
printf '%s\n' "$out" | grep -q 'CLOUDSDK_CONFIG=' && ok "redirected CLOUDSDK_CONFIG" || no "missing CLOUDSDK_CONFIG override"

echo "db-sentinel (ephemeral proof):"
if command -v sqlite3 >/dev/null 2>&1; then
  tmp="$(mktemp -d)"; edb="$tmp/eph.db"; ndb="$tmp/nomarker.db"
  sqlite3 "$ndb" "CREATE TABLE t(x);" >/dev/null 2>&1
  bash "$bin/db-sentinel" plant "$edb" >/dev/null 2>&1
  bash "$bin/db-sentinel" check "$edb" >/dev/null 2>&1 && ok "planted sqlite passes"        || no "planted sqlite failed"
  bash "$bin/db-sentinel" check "$ndb" >/dev/null 2>&1 && no "no-marker DB passed"          || ok "no-marker DB refused"
  bash "$bin/db-sentinel" check "postgres://prod.example.com/db" >/dev/null 2>&1 && no "non-local host passed" || ok "non-local host refused"
  PROD_DATABASE_URL="$edb" bash "$bin/db-sentinel" check "$edb" >/dev/null 2>&1 && no "prod-url match passed" || ok "prod-url match refused"
  bash "$bin/db-sentinel" guard "$edb" -- true >/dev/null 2>&1 && ok "guard runs on ephemeral"   || no "guard blocked ephemeral"
  bash "$bin/db-sentinel" guard "$ndb" -- true >/dev/null 2>&1 && no "guard ran on no-marker"     || ok "guard blocked no-marker"
  rm -rf "$tmp"
else
  echo "  (sqlite3 not found — skipping db-sentinel tests)"
fi

printf '\ntool-selftest: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
