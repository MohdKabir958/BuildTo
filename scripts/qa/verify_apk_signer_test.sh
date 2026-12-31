#!/usr/bin/env bash
# Fixture tests for verify_apk_signer.sh. Fake apksigner binaries print
# canned `verify --print-certs` output; no Android SDK or real APK needed.
# Run: bash scripts/qa/verify_apk_signer_test.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATE="${SCRIPT_DIR}/verify_apk_signer.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

APK="${WORK}/fixture.apk"
printf 'not a real apk; the fake apksigner never reads it\n' >"$APK"

# 64-hex fixture fingerprints (first and second signer).
SIGNER1="0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF"
SIGNER2="FEDCBA9876543210FEDCBA9876543210FEDCBA9876543210FEDCBA9876543210"
SIGNER1_COLON_LOWER="01:23:45:67:89:ab:cd:ef:01:23:45:67:89:ab:cd:ef:01:23:45:67:89:ab:cd:ef:01:23:45:67:89:ab:cd:ef"

PASS=0
FAIL=0

# make_apksigner NAME EXIT_CODE -- body on stdin is the fake's stdout script
# output lines; stderr lines come from FAKE_STDERR when set by the caller.
make_apksigner() {
  local name="$1" code="$2"
  local path="${WORK}/${name}"
  {
    echo '#!/usr/bin/env bash'
    echo 'cat <<FAKE_OUT'
    cat
    echo 'FAKE_OUT'
    if [ -n "${FAKE_STDERR:-}" ]; then
      printf 'echo %s >&2\n' "$(printf '%q' "$FAKE_STDERR")"
    fi
    echo "exit ${code}"
  } >"$path"
  chmod +x "$path"
  printf '%s' "$path"
}

# run_gate APKSIGNER EXPECTED -> sets RC, OUT, and per-run output/summary files
run_gate() {
  local apksigner="$1" expected="$2"
  GITHUB_OUTPUT="${WORK}/github_output.txt"
  GITHUB_STEP_SUMMARY="${WORK}/github_summary.md"
  : >"$GITHUB_OUTPUT"
  : >"$GITHUB_STEP_SUMMARY"
  export GITHUB_OUTPUT GITHUB_STEP_SUMMARY
  OUT="$(APKSIGNER_BIN="$apksigner" bash "$GATE" "$APK" "$expected" "SPLYZO_TEST_STAGING_SIGNER_SHA256" 2>&1)"
  RC=$?
}

check() { # check DESCRIPTION CONDITION_RESULT(0/1)
  if [ "$2" -eq 0 ]; then
    PASS=$((PASS + 1))
    echo "ok - $1"
  else
    FAIL=$((FAIL + 1))
    echo "FAIL - $1"
    echo "----- gate output -----"
    echo "$OUT"
    echo "------------------------"
  fi
}

contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }

GOOD="$(make_apksigner apksigner-good 0 <<EOF
Verifies
Verified using v2 scheme (APK Signature Scheme v2): true
Signer #1 certificate DN: CN=Android Debug, O=Android, C=US
Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
Signer #1 certificate SHA-1 digest: 0011223344556677889900112233445566778899
EOF
)"

# 1. Pinned match (expected in colon/lowercase form) passes as PINNED.
run_gate "$GOOD" "$SIGNER1_COLON_LOWER"
[ "$RC" -eq 0 ] && contains "$OUT" "Signer status: PINNED" && contains "$(cat "$GITHUB_OUTPUT")" "signer_status=PINNED" && contains "$(cat "$GITHUB_OUTPUT")" "signer_sha256=${SIGNER1}" && contains "$(cat "$GITHUB_OUTPUT")" "signer_variable=SPLYZO_TEST_STAGING_SIGNER_SHA256"
check "pinned match passes and reports PINNED" $?

# 2. Unset expected passes staging but is labelled UNPINNED everywhere and
#    never claims the signer identity was verified.
run_gate "$GOOD" ""
[ "$RC" -eq 0 ] && contains "$OUT" "::warning::Signer UNPINNED" && contains "$(cat "$GITHUB_OUTPUT")" "signer_status=UNPINNED" && contains "$(cat "$GITHUB_STEP_SUMMARY")" "APK signer: UNPINNED"
check "unset variable passes as UNPINNED with warning, output and summary" $?

# 3. Pinned mismatch fails.
run_gate "$GOOD" "$SIGNER2"
[ "$RC" -ne 0 ] && contains "$OUT" "Signer mismatch" && contains "$OUT" "SPLYZO_TEST_STAGING_SIGNER_SHA256"
check "pinned mismatch fails closed" $?

# 4. CORE REGRESSION: apksigner fails but still prints a digest. The old
#    `apksigner ... | grep ... || true` pipeline passed this. Must fail,
#    surface apksigner's stderr, and publish no signer output.
FAKE_STDERR="DOES NOT VERIFY: fixture signature failure" \
  BAD="$(make_apksigner apksigner-bad 3 <<EOF
Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
EOF
)"
unset FAKE_STDERR
run_gate "$BAD" "$SIGNER1"
[ "$RC" -ne 0 ] && contains "$OUT" "apksigner verify FAILED" && contains "$OUT" "DOES NOT VERIFY" && [ ! -s "$GITHUB_OUTPUT" ]
check "apksigner failure fails closed even when a digest is printed" $?

# 5. No Signer #1 line (only Signer #2) fails: first signer is required.
NO_FIRST="$(make_apksigner apksigner-no-first 0 <<EOF
Verifies
Signer #2 certificate SHA-256 digest: $(printf '%s' "$SIGNER2" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$NO_FIRST" ""
[ "$RC" -ne 0 ] && contains "$OUT" "Extra signer"
check "missing Signer #1 digest fails closed" $?

# 6. Malformed (short) first-signer digest fails.
SHORT="$(make_apksigner apksigner-short 0 <<'EOF'
Verifies
Signer #1 certificate SHA-256 digest: abc123
EOF
)"
run_gate "$SHORT" ""
[ "$RC" -ne 0 ] && contains "$OUT" "malformed" && [ ! -s "$GITHUB_OUTPUT" ]
check "malformed signer digest fails closed" $?

# 7. Malformed expected variable fails (not silently treated as unset).
run_gate "$GOOD" "not-a-fingerprint"
[ "$RC" -ne 0 ] && contains "$OUT" "is set but is not a 64-hex"
check "malformed pinned variable fails closed" $?

# 8. Missing/non-executable apksigner fails; there is no keytool fallback.
run_gate "${WORK}/no-such-apksigner" ""
[ "$RC" -ne 0 ] && contains "$OUT" "not executable"
check "missing apksigner fails closed" $?

# 9. Exactly one signer: an extra Signer #2 is rejected outright, even
#    when Signer #1 matches the pin. Verifying only the first signer
#    while an unchecked extra signer rides along is not verification.
TWO="$(make_apksigner apksigner-two 0 <<EOF
Verifies
Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
Signer #2 certificate SHA-256 digest: $(printf '%s' "$SIGNER2" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$TWO" "$SIGNER1"
[ "$RC" -ne 0 ] && contains "$OUT" "Extra signer" && [ ! -s "$GITHUB_OUTPUT" ]
check "two signers: extra Signer #2 rejected even when Signer #1 is pinned" $?
run_gate "$TWO" ""
[ "$RC" -ne 0 ] && contains "$OUT" "Extra signer"
check "two signers: extra Signer #2 rejected even when UNPINNED" $?

# 10. Missing APK fails before apksigner is consulted.
OUT="$(APKSIGNER_BIN="$GOOD" bash "$GATE" "${WORK}/missing.apk" "" "SPLYZO_TEST_STAGING_SIGNER_SHA256" 2>&1)"
RC=$?
[ "$RC" -ne 0 ] && contains "$OUT" "APK not found"
check "missing APK fails closed" $?


# 11. Newer apksigner per-scheme format: V2/V3 lines, same digest, passes.
SCHEMES="$(make_apksigner apksigner-schemes 0 <<EOF
Verifies
V2 Signer: certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
V3 Signer: certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$SCHEMES" "$SIGNER1"
[ "$RC" -eq 0 ] && contains "$OUT" "PINNED"
check "per-scheme V2/V3 signer format passes" $?

# 12. Extra signer with the SAME digest as Signer #1 still rejects:
#     exactly one signer means one signer, not one unique digest.
SAME_TWO="$(make_apksigner apksigner-same-two 0 <<EOF
Verifies
Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
Signer #2 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$SAME_TWO" "$SIGNER1"
[ "$RC" -ne 0 ] && contains "$OUT" "Extra signer"
check "extra signer with same digest rejected" $?

# 13. Per-scheme extra signer (V2 Signer #2) rejects; V3.1 single
#     signer passes (newer apksigner format).
SCHEME_TWO="$(make_apksigner apksigner-scheme-two 0 <<EOF
Verifies
V2 Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
V2 Signer #2 certificate SHA-256 digest: $(printf '%s' "$SIGNER2" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$SCHEME_TWO" "$SIGNER1"
[ "$RC" -ne 0 ] && contains "$OUT" "Extra signer"
check "per-scheme V2 Signer #2 rejected" $?
V31="$(make_apksigner apksigner-v31 0 <<EOF
Verifies
V3.1 Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$V31" "$SIGNER1"
[ "$RC" -eq 0 ] && contains "$OUT" "PINNED"
check "V3.1 single signer format passes" $?

# 14. Schemes disagreeing on the signer digest reject (two signers
#     hiding across schemes), and an unrecognised digest line (source
#     stamp) rejects instead of being ignored.
DISAGREE="$(make_apksigner apksigner-disagree 0 <<EOF
Verifies
V2 Signer: certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
V3 Signer: certificate SHA-256 digest: $(printf '%s' "$SIGNER2" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$DISAGREE" "$SIGNER1"
[ "$RC" -ne 0 ] && contains "$OUT" "exactly one unique signer"
check "schemes with different signer digests rejected" $?
STAMP="$(make_apksigner apksigner-stamp 0 <<EOF
Verifies
Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
Source Stamp Signer certificate SHA-256 digest: $(printf '%s' "$SIGNER2" | tr '[:upper:]' '[:lower:]')
EOF
)"
run_gate "$STAMP" "$SIGNER1"
[ "$RC" -ne 0 ] && contains "$OUT" "Extra signer"
check "unrecognised extra digest line rejected, not ignored" $?

# 15. Set-but-blank pin (whitespace-only / colons-only) is malformed,
#     never masked as unset/UNPINNED.
run_gate "$GOOD" "   "
[ "$RC" -ne 0 ] && contains "$OUT" "is set but is not a 64-hex" && [ ! -s "$GITHUB_OUTPUT" ]
check "whitespace-only pinned variable fails, not UNPINNED" $?
run_gate "$GOOD" "::"
[ "$RC" -ne 0 ] && contains "$OUT" "is set but is not a 64-hex"
check "colons-only pinned variable fails, not UNPINNED" $?

# 16. DOES NOT VERIFY text fails even when apksigner exits 0.
FAKE_STDERR="DOES NOT VERIFY: fixture" \
  LYING="$(make_apksigner apksigner-lying 0 <<EOF
Signer #1 certificate SHA-256 digest: $(printf '%s' "$SIGNER1" | tr '[:upper:]' '[:lower:]')
EOF
)"
unset FAKE_STDERR
run_gate "$LYING" "$SIGNER1"
[ "$RC" -ne 0 ] && contains "$OUT" "DOES NOT VERIFY" && [ ! -s "$GITHUB_OUTPUT" ]
check "DOES NOT VERIFY verdict fails despite exit 0" $?

# 17. Unwritable GITHUB_OUTPUT fails the gate instead of publishing
#     empty outputs for downstream steps to mask.
GITHUB_OUTPUT="${WORK}/no-such-dir/output.txt"
GITHUB_STEP_SUMMARY="${WORK}/github_summary.md"
: >"$GITHUB_STEP_SUMMARY"
export GITHUB_OUTPUT GITHUB_STEP_SUMMARY
OUT="$(APKSIGNER_BIN="$GOOD" bash "$GATE" "$APK" "$SIGNER1" "SPLYZO_TEST_STAGING_SIGNER_SHA256" 2>&1)"
RC=$?
[ "$RC" -ne 0 ] && contains "$OUT" "Could not write signer outputs"
check "unwritable GITHUB_OUTPUT fails closed" $?

# 18. Empty APK and invalid variable-name label fail closed.
: >"${WORK}/empty.apk"
OUT="$(APKSIGNER_BIN="$GOOD" bash "$GATE" "${WORK}/empty.apk" "" "SPLYZO_TEST_STAGING_SIGNER_SHA256" 2>&1)"
RC=$?
[ "$RC" -ne 0 ] && contains "$OUT" "APK is empty"
check "empty APK fails closed" $?
OUT="$(APKSIGNER_BIN="$GOOD" bash "$GATE" "$APK" "" "not a variable" 2>&1)"
RC=$?
[ "$RC" -ne 0 ] && contains "$OUT" "not a valid repo variable name"
check "invalid variable-name label fails closed" $?

echo "verify_apk_signer tests: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
