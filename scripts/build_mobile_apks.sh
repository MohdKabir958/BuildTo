#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${API_BASE_URL:?Set the staging HTTPS origin without /api}"
: "${CLERK_PUBLISHABLE_KEY:?Set the matching public Clerk test key}"
[[ "$API_BASE_URL" == https://* && "$API_BASE_URL" != */api ]] || exit 1
[[ "$CLERK_PUBLISHABLE_KEY" == pk_test_* ]] || exit 1
export CLERK_PUBLISHABLE_KEY GROZO_AUTH_MODE=clerk-test ORG_GRADLE_PROJECT_disableFirebase=true
mkdir -p "$ROOT_DIR/build/apks"
for app in customer vendor; do
  (
    cd "$ROOT_DIR/apps/${app}_app"
    flutter pub get --enforce-lockfile
    flutter build apk --debug --target-platform android-arm64 --split-per-abi --dart-define=AUTH_MODE=clerk-test --dart-define="BUILDTO_V21_API_BASE_URL=$API_BASE_URL"
    cp build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk "$ROOT_DIR/build/apks/Splyzo-${app}-staging.apk"
  )
done
