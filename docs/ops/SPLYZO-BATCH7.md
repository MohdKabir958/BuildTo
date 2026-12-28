# Splyzo Batch 7 — Neo PR141 blocker fixes (2026-12-28)

Local-first bulk: all fixes committed locally, one push, PR #141 merge end.

## Fixed
- Backend: integration-gate DB guard/cleanup/exact counts, optionCount
  unfiltered by search/category/supplier, cursor pagination default
  {items,nextCursor} (supplier orders, support, refunds, customer orders;
  addresses 30-cap), COD child DTO + parent paymentStatus, snapshot DTO
  ABSENT/INVALID, audit actual roles repo-wide, featured/best-selling
  offerMeta + priceTiers + one tier policy, address-scoped similar/options,
  OpenAPI route-inventory diff + boundary tests, offers 51-cap test.
- Customer/shared UI: 256 trilingual strings, countdown/busy/status
  canonical, pagination load-more, COD child row, notice localization +
  deepLinks, atomic reorder, address similar, GPS fingerprint/editor,
  banner 320px/large-text, language save revert/retry.
- Vendor: first-screen language picker, save revert/retry, notice
  localization + strict deepLink, orders pagination, B4 spinners, badge cap.
- Admin: inbox bell/drawer + deepLink initialId, stale copy removed,
  legacy CSS/Toast removed, supplier cursor/search, truncation banners,
  COD-voided cancel notice.
- CI/APK: duplicate debug APK jobs removed, symbols uploaded, size MB +
  signer printed, 80 MB ceiling, concurrency, strict analyze, OTP env
  drift fixed, per-app UI-literal ratchet (customer 473 / vendor 599).

## Honest gaps
- Dart tests written, not run locally (no Flutter SDK matching pubspec);
  CI on PR #141 is the proof. Backend DB tests need *_test Postgres in CI.
- APKs debug-signed ephemeral key; shared staging keystore = Kabir secret.
- Phone screenshots/banner visual + exact UI replication: Kabir/Neo device
  test pending. Push/FCM not wired (Firebase ownership decision).
- 16 backend workflows still duplicate full suite (documented, not removed).
- Decisions pending Kabir: Bamrauli PIN(s), GST/no-GST docs, commission %,
  accept deadline, delivery charge/minimum, COD limit, support number,
  contact timing, Firebase, production Clerk/Razorpay/hosting/legal/store.
