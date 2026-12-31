#!/usr/bin/env bash
# Shared staging-keystore wiring for the customer + supplier staging APK
# workflows. One shared keystore signs both profile builds so the signer
# is stable and pinnable (SPLYZO_STAGING_SIGNER_SHA256); until Kabir
# creates that keystore and sets the secrets below, builds stay honestly
# UNPINNED on the ephemeral CI debug key. This script never generates a
# keystore and never prints secret values.
#
# Inputs (env):
#   SPLYZO_STAGING_KEYSTORE_BASE64   secret: base64 of the .jks/.keystore
#   SPLYZO_STAGING_KEYSTORE_PASSWORD secret
#   SPLYZO_STAGING_KEY_ALIAS         secret (alias name)
#   SPLYZO_STAGING_KEY_PASSWORD      secret
#   EXPECTED_SIGNER_SHA256           pin variable value (may be empty)
#   EXPECTED_SIGNER_VARIABLE         pin variable name, for messages
# Outputs:
#   GITHUB_ENV: SPLYZO_STAGING_KEYSTORE_PATH (decoded file, mode 600,
#     under RUNNER_TEMP) — only in shared mode. Passwords/alias are NOT
#     copied to GITHUB_ENV; the build step reads them from secrets env.
#   GITHUB_OUTPUT: signing_mode=shared|unpinned
# Fail-closed rules: partial secret set, pin without keystore secrets
# (ephemeral key can never match), keystore secrets without a pin
# (stable signer would go unverified), undecodable/empty keystore, or
# keytool rejecting alias/passwords all fail before building.
# KEYTOOL_BIN may point at a specific keytool (used by the tests).
set -uo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

names=(SPLYZO_STAGING_KEYSTORE_BASE64 SPLYZO_STAGING_KEYSTORE_PASSWORD
       SPLYZO_STAGING_KEY_ALIAS SPLYZO_STAGING_KEY_PASSWORD)
present=0; missing=""
for n in "${names[@]}"; do
  if [ -n "${!n:-}" ]; then present=$((present+1)); else missing="${missing} ${n}"; fi
done
pin="${EXPECTED_SIGNER_SHA256:-}"
pin_var="${EXPECTED_SIGNER_VARIABLE:-SPLYZO_STAGING_SIGNER_SHA256}"

publish() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "signing_mode=$1" >>"$GITHUB_OUTPUT" \
      || fail "Could not write signing_mode to GITHUB_OUTPUT; failing closed."
  fi
}

if [ "$present" -eq 0 ]; then
  [ -z "$pin" ] || fail "Repo variable ${pin_var} pins a signer but the shared staging keystore secrets are not set, so this build would use an ephemeral debug key that can never match the pin. Set the SPLYZO_STAGING_KEYSTORE_* secrets (shared staging keystore) or unset ${pin_var}."
  echo "::warning::Shared staging keystore secrets not set: profile build will use the ephemeral CI debug key and the signer stays UNPINNED. Create one shared staging keystore, set SPLYZO_STAGING_KEYSTORE_BASE64/_PASSWORD, SPLYZO_STAGING_KEY_ALIAS, SPLYZO_STAGING_KEY_PASSWORD secrets and the ${pin_var} variable (certificate SHA-256) to pin both apps."
  publish unpinned
  exit 0
fi
[ "$present" -eq 4 ] || fail "Partial shared staging keystore secrets: missing${missing}. Set all four SPLYZO_STAGING_* signing secrets or none; failing closed."
[ -n "$pin" ] || fail "Shared staging keystore secrets are set but repo variable ${pin_var} is unset: a stable signer must be pinned and verified, not silently trusted. Set ${pin_var} to the keystore certificate SHA-256 fingerprint."

dest_dir="${RUNNER_TEMP:-$(mktemp -d)}"
mkdir -p "$dest_dir" || fail "Could not create keystore directory ${dest_dir}."
dest="${dest_dir}/splyzo-staging.keystore"
# umask + chmod: decoded keystore is readable only by the runner user.
(umask 077; printf '%s' "$SPLYZO_STAGING_KEYSTORE_BASE64" | base64 -d >"$dest") \
  || { rm -f "$dest"; fail "SPLYZO_STAGING_KEYSTORE_BASE64 is not valid base64; failing closed."; }
[ -s "$dest" ] || { rm -f "$dest"; fail "Decoded staging keystore is empty; failing closed."; }
chmod 600 "$dest"

keytool="${KEYTOOL_BIN:-keytool}"
if command -v "$keytool" >/dev/null 2>&1; then
  # Validates store password, alias and key password before building.
  # Passwords pass via env: references, never on the command line.
  SPLYZO_KS_PASS="$SPLYZO_STAGING_KEYSTORE_PASSWORD" \
  SPLYZO_KEY_PASS="$SPLYZO_STAGING_KEY_PASSWORD" \
  "$keytool" -list -keystore "$dest" -alias "$SPLYZO_STAGING_KEY_ALIAS" \
    -storepass:env SPLYZO_KS_PASS -keypass:env SPLYZO_KEY_PASS >/dev/null 2>&1 \
    || { rm -f "$dest"; fail "keytool rejected the shared staging keystore/alias/passwords; check SPLYZO_STAGING_KEYSTORE_PASSWORD, SPLYZO_STAGING_KEY_ALIAS and SPLYZO_STAGING_KEY_PASSWORD. Failing closed."; }
else
  echo "::warning::keytool not found; keystore alias/passwords will be validated by Gradle at signing time."
fi

if [ -n "${GITHUB_ENV:-}" ]; then
  echo "SPLYZO_STAGING_KEYSTORE_PATH=${dest}" >>"$GITHUB_ENV" \
    || fail "Could not write SPLYZO_STAGING_KEYSTORE_PATH to GITHUB_ENV; failing closed."
fi
echo "Shared staging keystore ready (alias from secret, file mode 600); profile build will sign with it and the signer gate will verify pin ${pin_var}."
publish shared
