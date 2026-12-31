# Splyzo staging APK signer: UNPINNED -> PINNED

Both staging APK workflows (customer + supplier) build Flutter
**profile** APKs. With no signing secrets set they use the ephemeral CI
debug key: every run has a different signer, artifacts are labelled
**UNPINNED**, and testers must uninstall before reinstalling. That is
honest but not stable.

## Wiring already in place (no secret needed to merge)

- `scripts/qa/prepare_staging_signing.sh` runs before each build. With
  the four secrets + pin variable set it decodes the shared keystore to
  runner temp (mode 600), validates alias/passwords with keytool
  (passwords via env, never argv/logs), and exports only the keystore
  path. Partial secrets, pin-without-keystore, and
  keystore-without-pin all fail before building.
- Both apps' Gradle `profile` build type signs with the shared staging
  keystore when all four `SPLYZO_STAGING_*` env values are present
  (partial env fails the build); otherwise it keeps the debug signer.
  Release signing (`ANDROID_KEYSTORE_*`) is separate and unchanged.
- `scripts/qa/verify_apk_signer.sh` then verifies exactly one signer
  and, when the pin variable is set, that it matches — status PINNED
  in the artifact name, README and step summary.

## Decision needed from Kabir (exact)

Create **one shared staging keystore** (not the production/release
keystore), keep the file + passwords somewhere safe outside GitHub,
then set in the repo (Settings -> Secrets and variables -> Actions):

Secrets:
- `SPLYZO_STAGING_KEYSTORE_BASE64` — base64 of the keystore file
  (`base64 -w0 splyzo-staging.keystore`)
- `SPLYZO_STAGING_KEYSTORE_PASSWORD`
- `SPLYZO_STAGING_KEY_ALIAS`
- `SPLYZO_STAGING_KEY_PASSWORD`

Variable:
- `SPLYZO_STAGING_SIGNER_SHA256` — certificate SHA-256 fingerprint,
  from `keytool -list -v -keystore splyzo-staging.keystore -alias <alias>`
  (the `SHA256:` line). This one variable pins both apps; the per-app
  `SPLYZO_CUSTOMER_STAGING_SIGNER_SHA256` /
  `SPLYZO_SUPPLIER_STAGING_SIGNER_SHA256` variables still override it
  if the apps ever split signers.

Set secrets and variable together: either half alone fails CI by
design (see fail-closed rules above). After the first PINNED run,
testers uninstall the old UNPINNED build once; later PINNED builds
install over each other.

Nobody should generate this keystore in CI or commit it: whoever holds
it can sign staging builds that testers' phones accept as updates.
