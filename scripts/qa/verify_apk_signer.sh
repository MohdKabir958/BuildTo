#!/usr/bin/env bash
# Fail-closed APK signer gate for the Splyzo staging APK workflows.
#
# Usage:
#   verify_apk_signer.sh APK_PATH EXPECTED_SHA256_OR_EMPTY VARIABLE_NAME
#
# What this proves, and what it does not:
#   * apksigner verify MUST succeed. If apksigner exits non-zero (bad or
#     unreadable signature) this script fails, even if apksigner printed a
#     certificate digest before failing. There is no keytool fallback: APKs
#     are v2/v3-signed, not JAR-signed, so keytool -jarfile cannot read the
#     signer, and a masked fallback only hid the real apksigner error.
#   * The FIRST signer ("Signer #1") SHA-256 certificate digest is parsed
#     exactly; a digest from any other signer, or a malformed digest, fails.
#   * If EXPECTED_SHA256 is set (the repo variable named by VARIABLE_NAME),
#     it must be a 64-hex fingerprint and must match the first signer
#     exactly (case/colon/space-insensitive), otherwise the job fails.
#     Status is then PINNED.
#   * If EXPECTED_SHA256 is empty, the signer identity is NOT verified
#     against anything: the build is signed with an ephemeral CI debug key.
#     The job still passes (staging only), but the status is UNPINNED and
#     is labelled as such in the log warning, the step summary, the
#     artifact name and the install README. Nothing may claim the signer
#     was "verified" in this state; apksigner only proved the APK's
#     signature is internally valid for whatever key signed it.
#
# Pinning note: setting the repo variable alone does not create a stable
# signer. Until a shared staging keystore actually signs these profile
# builds, every run gets a new ephemeral key, so a pinned variable will
# (correctly) fail the mismatch check. Pin only once shared-keystore
# signing exists.
#
# Outputs (when the GitHub env vars are present):
#   GITHUB_OUTPUT: signer_sha256, signer_status (PINNED|UNPINNED)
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
OUT_FILE="$(mktemp)"
ERR_FILE="$(mktemp)"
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

# --- Parse the FIRST signer exactly ----------------------------------------
# apksigner formats vary by build-tools version: older prints
# "Signer #1 certificate SHA-256 digest: <hex>", newer prints one line per
# scheme, e.g. "V2 Signer: certificate SHA-256 digest: <hex>". Collect the
# unique first-signer digests; exactly one unique digest is required, so a
# multi-scheme APK signed by one key passes and two different first-signer
# digests fail closed.
FIRST_DIGESTS="$(awk '/^(Signer #1|V[0-9]+ Signer( #1)?):? certificate SHA-256 digest: / {print $NF}' "$OUT_FILE" | tr -d ': ' | tr '[:lower:]' '[:upper:]' | sort -u)"
if [ -z "$FIRST_DIGESTS" ]; then FIRST_SIGNER_LINES=0; else FIRST_SIGNER_LINES="$(printf '%s\n' "$FIRST_DIGESTS" | wc -l | tr -d ' ')"; fi
if [ "$FIRST_SIGNER_LINES" -ne 1 ]; then
  fail "Expected exactly one unique first-signer certificate SHA-256 digest in apksigner output for ${APK_PATH}, found ${FIRST_SIGNER_LINES}. Failing closed."
fi
SIGNER_COUNT="$FIRST_SIGNER_LINES"
SIGNER="$FIRST_DIGESTS"
if ! printf '%s' "$SIGNER" | grep -Eq '^[0-9A-F]{64}$'; then
  fail "First signer SHA-256 digest is malformed for ${APK_PATH}: '${SIGNER}' (expected 64 hex characters). Failing closed."
fi
echo "First signer SHA-256: ${SIGNER} (unique first-signer digests reported by apksigner: ${SIGNER_COUNT}; pin applies to first signer)"

# --- Pin check --------------------------------------------------------------
EXPECTED="$(printf '%s' "$EXPECTED_RAW" | tr -d ':[:space:]' | tr '[:lower:]' '[:upper:]')"
if [ -n "$EXPECTED" ]; then
  if ! printf '%s' "$EXPECTED" | grep -Eq '^[0-9A-F]{64}$'; then
    fail "Repo variable ${VARIABLE_NAME} is set but is not a 64-hex SHA-256 fingerprint: '${EXPECTED_RAW}'. Fix or unset ${VARIABLE_NAME}; failing closed."
  fi
  if [ "$SIGNER" != "$EXPECTED" ]; then
    fail "Signer mismatch for ${APK_PATH}: first signer is ${SIGNER}, but repo variable ${VARIABLE_NAME} pins ${EXPECTED}. Failing closed."
  fi
  STATUS="PINNED"
  echo "Signer status: PINNED (first signer matches repo variable ${VARIABLE_NAME})."
else
  STATUS="UNPINNED"
  echo "::warning::Signer UNPINNED: repo variable ${VARIABLE_NAME} is not set, so the signer identity is NOT verified against a pinned fingerprint. This staging APK is signed with an ephemeral CI debug key; uninstall any previous build before reinstalling. Set ${VARIABLE_NAME} only once a shared staging keystore signs these builds."
  echo "Signer status: UNPINNED (repo variable ${VARIABLE_NAME} unset; ephemeral CI debug key, staging only)."
fi

# --- Publish outputs / summary ---------------------------------------------
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "signer_sha256=${SIGNER}"
    echo "signer_status=${STATUS}"
  } >>"$GITHUB_OUTPUT"
fi
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## APK signer: ${STATUS}"
    echo ""
    echo "- APK: \`${APK_PATH}\`"
    echo "- First signer SHA-256: \`${SIGNER}\`"
    if [ "$STATUS" = "PINNED" ]; then
      echo "- Pin: matches repo variable \`${VARIABLE_NAME}\`."
    else
      echo "- Pin: **UNPINNED** — repo variable \`${VARIABLE_NAME}\` is unset. Signer identity is not verified against a pinned fingerprint; ephemeral CI debug key, staging only, uninstall before reinstall."
    fi
  } >>"$GITHUB_STEP_SUMMARY"
fi
