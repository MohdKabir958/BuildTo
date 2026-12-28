# Splyzo Batch 6 — final staging gate (2026-12-28)

## What Batch 6 adds

- **E2E staging gate** `backend/v21/test/batch6-integration-staging-gate.test.cjs`:
  admin creates dynamic city/PIN area (Prayagraj/Bamrauli 211012 in the
  fixture only — nothing hard-coded in app logic), supplier onboards,
  documents verified, admin approves, supplier delivery area + flat rate +
  schedule, catalog product, listing approved, stock receipt, nearby
  customer (211012) sees eligible offer, wrong-PIN customer (211001) does
  not see product/supplier, ADD selects supplier listing, COD order,
  supplier alert in inbox, accept, shipment OTP delivery, COD cash record,
  finance verify with balanced ledger. Global settings/commission restored
  after the run. DB-backed integration gate with fake identity — not a
  live Clerk/staging-URL smoke test.
- **Address-scoped product offers**
  `GET /api/v2/me/catalog/products/:productId/offers?addressId=` — eligible
  suppliers only for that address (service area, cheapest flat rate, open
  hours, stock ≥ minimum), priced DTO, no supplier contact before order.
  Customer product page fetches this instead of stale card offers.
- **Language deeper:** 256 strings (Batch 7 count; was 198 at Batch 6 merge) (Hindi / Roman Hinglish / simple
  English). Vendor welcome/sign-in first screen and customer notification
  re-wording localized. Hard-coded UI-literal ratchet in CI (Batch 7): AST-style
  counter `scripts/qa/dart_literals.py`, per-app ceilings customer 473 /
  vendor 599, must only shrink. Body text in catalog/workspace/orders/checkout/RFQ is
  still partly English — not claimed complete.
- **Push honesty:** FCM sending is NOT wired. No google-services.json, no
  Firebase init, no backend sender; `pushDeliveryEnabled:false`. Alerts are
  in-app inbox + polling while the app is open. Manifest comments corrected
  so no closed-app push claim is made. Real push needs Firebase project
  ownership decision + google-services.json in CI + backend sender.
- **APK size:** staging customer/supplier workflows build profile APKs
  (`--profile --tree-shake-icons --obfuscate --split-debug-info`); Batch 7
  removed duplicate debug APK jobs, prints size MB + signer SHA-256 in the
  artifact README, fails over 80 MB, uploads symbols. Builds are
  debug-signed with an ephemeral CI key — uninstall before reinstall until
  Kabir provides a shared staging keystore secret.

## UI replication status

See `SPLYZO-UI-REPLICATION.md`. Fresh Green skin/tokens/widgets match
TechGetSolution; layouts are BuildTo real screens, not pixel copies.
Auth/onboarding, product detail, checkout, tracking, supplier dashboard/
finance/profile still need device screenshots with real fonts for pixel
spacing. Phone visual test by Kabir/Neo is still pending — do not label
exact replication until that passes.

## Decisions still Kabir's

Bamrauli PIN(s) for real launch data, GST mandatory / no-GST documents,
final commission % (0% temporary setting exists), accept deadline value,
delivery charge/minimum, COD limit/token, contact before/after order +
support number, Firebase ownership, production Clerk/Razorpay/hosting/
legal/Play Store. Staging APKs + admin portal are test builds, not
production release.
