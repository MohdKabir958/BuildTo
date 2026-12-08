# Supplier UX redesign — evidence checkpoint

Date: 2026-12-08. Scope: PR #121. Baseline: 43c84bea851acf5a8a01b27f37d8d94fdc8497a8.

This is a progress ledger, **not release approval**. See S15-SUPPLIER-UX-REDESIGN-PLAN.md for full acceptance criteria.

| Scope | Evidence | Status |
|---|---|---|
| Source inventory | 118/118 lib Dart files retrieved at baseline; 46 V2.1, 72 entry/legacy. 66 tracked test-directory files and 34 Android-directory files identified. | Structural scan done, detailed manual line/interaction audit incomplete |
| Plan | 53048ac3f8874cb07737ff58a34d756ec26ea4d4, 15 workstreams, full file manifest, constraints and release gates | Committed |
| UX01-02, lifecycle | 3237ce9b9d2285146a45a974a0cee00bf51ceb0f: hold mounted drafts during inconclusive native SDK states; validate actual account before unblocking; unique tab keys; stable applications API instance; controller/widget tests. Shared SDK tests added in this checkpoint. | Implemented candidate; not executed, Android screenshot cause not confirmed |
| UX07, inventory | b45310b68295143e6b22503c8c6c524eb26cc231: dedicated stock form, searchable product with name/unit/SKU disambiguation, explicit adjustment direction, exact quantity validation, confirmation, immutable attempt and same-ID retry; stock page action priority and history naming. | Implemented candidate; not executed |
| UX03-06, UX08-15 | Earlier candidate changes present in baseline (compact home/catalog, menu, banners and labels, onboarding/form/splash adjustments). No claim these meet full acceptance matrix. | Detailed workflow review, redesign and evidence remain open |
| Test source coverage | 29 V2.1 Dart test files retrieved after stock change. Static declaration scan: 98 unit test and 43 widget test call sites (141 total, loops can expand); not passed tests. | Source inventory only |
| Test gaps | Existing visual suite covers 10 primarily empty/fake states at 393×852. Missing complete populated form/flow and actual Android interruption coverage. Existing repository tests validate contracts but do not certify screen UX. | Open |
| Build and device | No Flutter/Dart/adb available here, direct git clone failed DNS. Exact head b45310b had zero pull-request or workflow-dispatch runs at inspection; Vercel status pending, not a Flutter check. | Blocked |
| Release | No current APK, no actual device screenshots, no final head verification, no merge/deploy/hosted changes performed. | Open |

Next acceptance gate is the actual completed redesign candidate, then one coordinated pinned Flutter batch and real Android evidence. Never count a written test or source inspection as an executed pass. Do not re-enable per-commit CI to manufacture progress or merge an unverified candidate.

## Follow-up checkpoint — 2026-12-08

- `c73149d` / `1961905`: UX05–06 product creation/editing now uses a dedicated page, non-cropped previews, a pinned Save action, explicit discard confirmation, input validation before photo upload, and immutable same-key retry for uncertain creates. Product details show name, price, approval and relevant actions before secondary terms; bulk discount terminology simplified. Source tests updated and exact retry scenario added. No test execution or visual approval.
- `7e640e8` and this follow-up: UX11 planning uses product names, units and explicit quantities, checks quantity bounds before sending, hides duplicate promotional header, locks pending/uncertain writes, refreshes after uncertain close, and keeps delivery OTP controls protected while checking. Added phone-sized widget scenario for blank, excessive and valid quantities. Backend authorization/allocation remains authoritative. No test execution or visual approval.
- Unfinished: detailed interaction audit and full redesign acceptance for all 15 workstreams, including onboarding/evidence, all product/photo/bulk-discount states, delivery/availability, quotes, returns and finance, process-death recovery, visual coverage and cross-system acceptance. Do not promote these candidates as a full redesign.
- Verification still blocked: no local Flutter/Dart/Android toolchain, no Git checkout access, no exact-head workflow runs, no dispatch action exposed by the connected GitHub interface. No APK or actual updated device screenshot is available. Existing staging and unrelated backend changes preserved; no merge or deployment.
