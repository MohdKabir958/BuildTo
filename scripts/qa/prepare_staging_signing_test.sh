#!/usr/bin/env bash
# Fixture tests for prepare_staging_signing.sh. No real keystore: a fake
# base64 blob plus a stub keytool. Run: bash scripts/qa/prepare_staging_signing_test.sh
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PREP="${SCRIPT_DIR}/prepare_staging_signing.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
check() { if [ "$2" -eq 0 ]; then PASS=$((PASS+1)); echo "ok - $1";
  else FAIL=$((FAIL+1)); echo "FAIL - $1"; fi; }
contains() { case "$1" in *"$2"*) return 0;; *) return 1;; esac; }

# Stub keytool: succeeds unless STUB_KEYTOOL_FAIL=1. Records argv to prove
# passwords never appear on the command line.
cat >"$TMP/keytool" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$STUB_KEYTOOL_ARGV"
[ "${STUB_KEYTOOL_FAIL:-0}" = "1" ] && exit 1
exit 0
EOF
chmod +x "$TMP/keytool"
B64="$(printf 'fake-keystore-bytes' | base64 | tr -d '\n')"
PIN="0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF"

run_prep() { # extra env assignments as arguments
  rm -f "$TMP/env" "$TMP/out"
  OUT="$(env -i PATH="$PATH" HOME="$TMP" RUNNER_TEMP="$TMP" \
    GITHUB_ENV="$TMP/env" GITHUB_OUTPUT="$TMP/out" \
    KEYTOOL_BIN="$TMP/keytool" STUB_KEYTOOL_ARGV="$TMP/argv" \
    EXPECTED_SIGNER_VARIABLE="SPLYZO_STAGING_SIGNER_SHA256" "$@" \
    bash "$PREP" 2>&1)"; RC=$?
}

# 1. No secrets, no pin: honest UNPINNED, no keystore path published.
run_prep
[ "$RC" -eq 0 ] && contains "$OUT" "UNPINNED" \
  && contains "$(cat "$TMP/out")" "signing_mode=unpinned" \
  && [ ! -f "$TMP/env" ]
check "no secrets/no pin passes as unpinned without keystore" $?

# 2. Pin without keystore secrets fails early.
run_prep EXPECTED_SIGNER_SHA256="$PIN"
[ "$RC" -ne 0 ] && contains "$OUT" "can never match"
check "pin without keystore secrets fails closed" $?

# 3. Partial secrets fail naming the missing ones (names, not values).
run_prep SPLYZO_STAGING_KEYSTORE_BASE64="$B64" EXPECTED_SIGNER_SHA256="$PIN"
[ "$RC" -ne 0 ] && contains "$OUT" "SPLYZO_STAGING_KEY_ALIAS" \
  && ! contains "$OUT" "$B64"
check "partial secrets fail closed without leaking values" $?

# 4. Full secrets without pin fail (stable signer must be verified).
run_prep SPLYZO_STAGING_KEYSTORE_BASE64="$B64" \
  SPLYZO_STAGING_KEYSTORE_PASSWORD="store-pass" \
  SPLYZO_STAGING_KEY_ALIAS="splyzo-staging" \
  SPLYZO_STAGING_KEY_PASSWORD="key-pass"
[ "$RC" -ne 0 ] && contains "$OUT" "must be pinned"
check "keystore secrets without pin fail closed" $?

# 5. Full secrets + pin: decodes mode-600 keystore, publishes path/mode,
#    passwords never on keytool argv or in output.
run_prep SPLYZO_STAGING_KEYSTORE_BASE64="$B64" \
  SPLYZO_STAGING_KEYSTORE_PASSWORD="store-pass" \
  SPLYZO_STAGING_KEY_ALIAS="splyzo-staging" \
  SPLYZO_STAGING_KEY_PASSWORD="key-pass" \
  EXPECTED_SIGNER_SHA256="$PIN"
KS="$TMP/splyzo-staging.keystore"
[ "$RC" -eq 0 ] && [ -s "$KS" ] \
  && [ "$(stat -c '%a' "$KS")" = "600" ] \
  && contains "$(cat "$TMP/env")" "SPLYZO_STAGING_KEYSTORE_PATH=${KS}" \
  && contains "$(cat "$TMP/out")" "signing_mode=shared" \
  && ! contains "$(cat "$TMP/argv")" "store-pass" \
  && ! contains "$OUT" "store-pass" && ! contains "$OUT" "key-pass"
check "full secrets+pin prepare shared keystore mode 600" $?

# 6. Bad base64 fails and leaves no keystore file behind.
rm -f "$KS"
run_prep SPLYZO_STAGING_KEYSTORE_BASE64="!!!not-base64!!!" \
  SPLYZO_STAGING_KEYSTORE_PASSWORD="store-pass" \
  SPLYZO_STAGING_KEY_ALIAS="splyzo-staging" \
  SPLYZO_STAGING_KEY_PASSWORD="key-pass" \
  EXPECTED_SIGNER_SHA256="$PIN"
[ "$RC" -ne 0 ] && [ ! -f "$KS" ]
check "invalid base64 fails closed, no file left" $?

# 7. keytool rejecting alias/passwords fails closed.
run_prep STUB_KEYTOOL_FAIL=1 \
  SPLYZO_STAGING_KEYSTORE_BASE64="$B64" \
  SPLYZO_STAGING_KEYSTORE_PASSWORD="wrong" \
  SPLYZO_STAGING_KEY_ALIAS="splyzo-staging" \
  SPLYZO_STAGING_KEY_PASSWORD="key-pass" \
  EXPECTED_SIGNER_SHA256="$PIN"
[ "$RC" -ne 0 ] && contains "$OUT" "keytool rejected" && [ ! -f "$KS" ]
check "keytool rejection fails closed, keystore removed" $?

echo "prepare_staging_signing tests: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
