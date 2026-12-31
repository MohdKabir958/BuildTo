#!/usr/bin/env bash
# Fail-closed APK signer gate for the Splyzo staging APK workflows.
# Shared by the customer and supplier staging workflows: one gate, one
# meaning of PINNED/UNPINNED for both apps.
#
# Usage:
#   verify_apk_signer.sh APK_PATH EXPECTED_SHA256_OR_EMPTY VARIABLE_NAME
#
# VARIABLE_NAME names the repo variable EXPECTED_SHA256 came from (the
# per-app pin, or the shared SPLYZO_STAGING_SIGNER_SHA256 fallback when
# the per-app variable is unset), so every log/README/summary label
# names the variable that actually supplied the pin.
#
# What this proves, and what it does not:
#   * apksigner verify MUST succeed. If apksigner exits non-zero (bad or
#     unreadable signature) this script fails, even if apksigner printed a
#     certificate digest before failing. Output saying DOES NOT VERIFY
#     also fails, whatever the exit code. There is no keytool fallback:
#     APKs are v2/v3-signed, not JAR-signed, so keytool -jarfile cannot
#     read the signer, and a masked fallback only hid the real error.
#   * Exactly ONE signer is allowed. The first signer ("Signer #1", or
#     the per-scheme "V2/V3/V3.1 Signer" lines for that same signer)
#     must report exactly one unique 64-hex SHA-256 certificate digest.
#     Any extra signer (Signer #2+, V* Signer #2+, a second digest
#     across schemes, or any unrecognised certificate SHA-256 digest
#     line) fails closed: verifying only the first signer while an
#     unchecked extra signer rides along is not verification.
#   * If EXPECTED_SHA256 is set (the repo variable named by
#     VARIABLE_NAME), it must be a 64-hex fingerprint and must match the
#     single signer exactly (case/colon/space-insensitive), otherwise
#     the job fails. Status is then PINNED. A variable that is set but
#     blank/junk (whitespace-only, colons-only, not 64 hex) is
#     malformed and fails; it is never silently treated as unset.
#   * Only a truly empty EXPECTED_SHA256 (variable unset) is UNPINNED:
#     the signer identity is NOT verified against anything and the
#     build is signed with an ephemeral CI debug key. The job still
#     passes (staging only), but the status is UNPINNED and is labelled
#     as such in the log warning, the step summary, the artifact name
#     and the install README. Nothing may claim the signer was
#     "verified" in this state; apksigner only proved the APK's
#     signature is internally valid for whatever key signed it.
#   * Nothing is published on failure: GITHUB_OUTPUT/GITHUB_STEP_SUMMARY
#     are written only after every check passes, and a failed write
#     fails the gate instead of leaving empty outputs to be masked
#     downstream.
#
# Pinning note: setting a repo variable alone does not create a stable
# signer. Until a shared staging keystore actually signs these profile
# builds, every run gets a new ephemeral key, so a pinned variable will
# (correctly) fail the mismatch check. Pin only once shared-keystore
# signing exists; then the shared SPLYZO_STAGING_SIGNER_SHA256 variable
# pins both apps, and a per-app variable overrides it for that app.
#
# Outputs (when the GitHub env vars are present):
#   GITHUB_OUTPUT: signer_sha256, signer_status (PINNED|UNPINNED),
#     signer_variable (the VARIABLE_NAME that supplied the pin)
#   GITHUB_STEP_SUMMARY: a signer status section.
# APKSIGNER_BIN may point at a specific apksigner (used by the tests).
set -uo pipefail

fail() {
  echo "::error::$*" >&2
  exit 1
}

if [ "$#" -ne 3 ]; then
  echo "Usage: $0 APK_PATH EXPECTED_SHA256_OR_EMPTY VARIABLE_NAME" >&2
  exit 2
fi
APK_PATH="$1"
EXPECTED_RAW="$2"
VARIABLE_NAME="$3"

[ -n "$APK_PATH" ] || fail "APK path argument is empty."
[ -f "$APK_PATH" ] || fail "APK not found: ${APK_PATH}"
[ -s "$APK_PATH" ] || fail "APK is empty: ${APK_PATH}"
[ -n "$VARIABLE_NAME" ] || fail "Variable-name argument is empty."
# The label must be a real variable name; anything else would mislabel
# which pin was (or was not) checked.
printf '%s' "$VARIABLE_NAME" | grep -Eq '^[A-Z][A-Z0-9_]*$' \
  || fail "Variable-name argument is not a valid repo variable name: '${VARIABLE_NAME}'. Failing closed."

# --- Locate apksigner (no silent fallback) ---------------------------------
APKSIGNER="${APKSIGNER_BIN:-}"
if [ -n "$APKSIGNER" ]; then
  [ -x "$APKSIGNER" ] || fail "APKSIGNER_BIN is set but not executable: ${APKSIGNER}"
else
  if command -v apksigner >/dev/null 2>&1; then
    APKSIGNER="$(command -v apksigner)"
  else
    for root in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Android/Sdk"; do
      [ -n "$root" ] || continue
      # Highest build-tools version wins; glob order is not version order.
      candidate=""
      for path in "$root"/build-tools/*/apksigner; do
        [ -x "$path" ] || continue
        if [ -z "$candidate" ] || [ "$(printf '%s\n%s\n' "$candidate" "$path" | sort -V | tail -1)" = "$path" ]; then
          candidate="$path"
        fi
      done
      if [ -n "$candidate" ]; then
        APKSIGNER="$candidate"
        break
      fi
    done
  fi
  [ -n "$APKSIGNER" ] || fail "apksigner not found (looked on PATH and under ANDROID_HOME/ANDROID_SDK_ROOT/\$HOME/Android/Sdk build-tools). Signer cannot be checked; failing closed."
fi
echo "Using apksigner: ${APKSIGNER}"

# --- Run apksigner; its exit code is the gate ------------------------------
OUT_FILE="$(mktemp)" || fail "Could not create a temp file for apksigner output; failing closed."
ERR_FILE="$(mktemp)" || fail "Could not create a temp file for apksigner stderr; failing closed."
trap 'rm -f "$OUT_FILE" "$ERR_FILE"' EXIT

if ! "$APKSIGNER" verify --print-certs "$APK_PATH" >"$OUT_FILE" 2>"$ERR_FILE"; then
  echo "::error::apksigner verify FAILED for ${APK_PATH}; signer gate fails closed. apksigner output follows." >&2
  echo "--- apksigner stdout ---" >&2
  cat "$OUT_FILE" >&2
  echo "--- apksigner stderr ---" >&2
  cat "$ERR_FILE" >&2
  exit 1
fi
echo "--- apksigner verify --print-certs ${APK_PATH} ---"
cat "$OUT_FILE"
if [ -s "$ERR_FILE" ]; then
  echo "--- apksigner stderr (exit 0) ---" >&2
  cat "$ERR_FILE" >&2
fi
# Exit 0 with a DOES NOT VERIFY verdict is a contradiction; never let
# the exit code mask the verdict text (or vice versa).
if grep -qi 'DOES NOT VERIFY' "$OUT_FILE" "$ERR_FILE"; then
  fail "apksigner output says DOES NOT VERIFY for ${APK_PATH} despite exit 0; signer gate fails closed."
fi

# --- Exactly one signer, parsed exactly ------------------------------------
# apksigner formats vary by build-tools version: older prints
# "Signer #1 certificate SHA-256 digest: <hex>", newer prints one line
# per scheme for the same signer, e.g. "V2 Signer: certificate SHA-256
# digest: <hex>", "V3.1 Signer #1 certificate SHA-256 digest: <hex>".
# Collect EVERY certificate SHA-256 digest line. Lines for the single
# first signer are allowed and must agree on one unique digest; every
# other digest line (extra signer, source stamp, unrecognised format)
# is an extra signer this gate did not verify, so it fails closed.
DIGEST_LINES="$(grep -E 'certificate SHA-256 digest:' "$OUT_FILE" || true)"
if [ -z "$DIGEST_LINES" ]; then
  fail "No signer certificate SHA-256 digest in apksigner output for ${APK_PATH}; expected exactly one signer. Failing closed."
fi
FIRST_DIGESTS=""
EXTRA_LINES=""
while IFS= read -r line; do
  digest="$(printf '%s' "$line" | awk '{print $NF}' | tr -d ': ' | tr '[:lower:]' '[:upper:]')"
  if printf '%s' "$line" | grep -Eq '^(Signer #1|V[0-9]+(\.[0-9]+)? Signer( #1)?):? certificate SHA-256 digest: '; then
    FIRST_DIGESTS="${FIRST_DIGESTS}${digest}
"
  else
    EXTRA_LINES="${EXTRA_LINES}${line}
"
  fi
done <<EOF
$DIGEST_LINES
EOF
if [ -n "$EXTRA_LINES" ]; then
  fail "Extra signer certificate SHA-256 digest line(s) in apksigner output for ${APK_PATH}; exactly one signer is allowed and extra signers are not verified by this gate. Failing closed. Extra line(s): ${EXTRA_LINES}"
fi
# An extra signer named anywhere (even without a digest line) is still
# an extra signer; do not let a missing digest line hide it.
if grep -Eq '(^| )Signer #([2-9]|[0-9]{2,})( |:)' "$OUT_FILE"; then
  fail "apksigner output names an extra signer (Signer #2 or higher) for ${APK_PATH}; exactly one signer is allowed. Failing closed."
fi
UNIQUE_DIGESTS="$(printf '%s' "$FIRST_DIGESTS" | sort -u)"
if [ -z "$UNIQUE_DIGESTS" ]; then DIGEST_COUNT=0; else DIGEST_COUNT="$(printf '%s\n' "$UNIQUE_DIGESTS" | wc -l | tr -d ' ')"; fi
if [ "$DIGEST_COUNT" -ne 1 ]; then
  fail "Expected exactly one unique signer certificate SHA-256 digest in apksigner output for ${APK_PATH}, found ${DIGEST_COUNT}. Failing closed."
fi
SIGNER="$UNIQUE_DIGESTS"
if ! printf '%s' "$SIGNER" | grep -Eq '^[0-9A-F]{64}$'; then
  fail "Signer SHA-256 digest is malformed for ${APK_PATH}: '${SIGNER}' (expected 64 hex characters). Failing closed."
fi
echo "Signer SHA-256: ${SIGNER} (exactly one signer; unique signer digests reported by apksigner: ${DIGEST_COUNT})"

# --- Pin check --------------------------------------------------------------
# Truly empty = variable unset = UNPINNED. Non-empty raw that
# normalises to empty/invalid (whitespace-only, colons-only, junk) is a
# set-but-malformed pin and fails; it must not mask as UNPINNED.
if [ -z "$EXPECTED_RAW" ]; then
  STATUS="UNPINNED"
  echo "::warning::Signer UNPINNED: repo variable ${VARIABLE_NAME} is not set, so the signer identity is NOT verified against a pinned fingerprint. This staging APK is signed with an ephemeral CI debug key; uninstall any previous build before reinstalling. Set ${VARIABLE_NAME} only once a shared staging keystore signs these builds."
  echo "Signer status: UNPINNED (repo variable ${VARIABLE_NAME} unset; ephemeral CI debug key, staging only)."
else
  EXPECTED="$(printf '%s' "$EXPECTED_RAW" | tr -d ':[:space:]' | tr '[:lower:]' '[:upper:]')"
  if ! printf '%s' "$EXPECTED" | grep -Eq '^[0-9A-F]{64}$'; then
    fail "Repo variable ${VARIABLE_NAME} is set but is not a 64-hex SHA-256 fingerprint: '${EXPECTED_RAW}'. Fix or unset ${VARIABLE_NAME}; failing closed."
  fi
  if [ "$SIGNER" != "$EXPECTED" ]; then
    fail "Signer mismatch for ${APK_PATH}: signer is ${SIGNER}, but repo variable ${VARIABLE_NAME} pins ${EXPECTED}. Failing closed."
  fi
  STATUS="PINNED"
  echo "Signer status: PINNED (signer matches repo variable ${VARIABLE_NAME})."
fi

# --- Publish outputs / summary (write failure fails the gate) --------------
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "signer_sha256=${SIGNER}"
    echo "signer_status=${STATUS}"
    echo "signer_variable=${VARIABLE_NAME}"
  } >>"$GITHUB_OUTPUT" || fail "Could not write signer outputs to GITHUB_OUTPUT (${GITHUB_OUTPUT}); failing closed instead of publishing empty outputs."
fi
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## APK signer: ${STATUS}"
    echo ""
    echo "- APK: \`${APK_PATH}\`"
    echo "- Signer SHA-256: \`${SIGNER}\` (exactly one signer)"
    if [ "$STATUS" = "PINNED" ]; then
      echo "- Pin: matches repo variable \`${VARIABLE_NAME}\`."
    else
      echo "- Pin: **UNPINNED** — repo variable \`${VARIABLE_NAME}\` is unset. Signer identity is not verified against a pinned fingerprint; ephemeral CI debug key, staging only, uninstall before reinstall."
    fi
  } >>"$GITHUB_STEP_SUMMARY" || fail "Could not write signer summary to GITHUB_STEP_SUMMARY (${GITHUB_STEP_SUMMARY}); failing closed."
fi
