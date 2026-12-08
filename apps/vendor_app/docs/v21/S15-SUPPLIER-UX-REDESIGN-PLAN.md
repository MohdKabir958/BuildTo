# Splyzo Supplier — full UX redesign and evidence plan

Baseline: `43c84bea851acf5a8a01b27f37d8d94fdc8497a8`, PR #121. Date: 2026-12-08.
Status: **source inventory and structural scan completed; detailed interaction audit, redesign implementation, verification and release remain open.** No screenshot or test is claimed from an unbuilt APK.

## Scope and constraints

All 118 tracked Dart source files in apps/vendor_app/lib were fetched at the baseline and inspected by a structural scan (classes, dialog sites, entry points and UI label extraction for the 46 V2.1 files). This is not a human line-by-line or executed flow review. The 72 remaining Dart files include main.dart and legacy vendor/restaurant functionality. main.dart and buildto-supplier-test-apk.yml explicitly select BUILDTO_SUPPLIER_V21=true for the staging APK; do not redesign legacy food workflows or delete them as a shortcut. Preserve the separate legacy and preview builds. Inventory includes 66 tracked test-directory files and 34 Android-directory files; those counts are not test execution or full source review.

Preserve approved navy/orange brand, real catalog imagery and the supplied splash asset. No business logic cuts, invented metrics, API contracts, role escalation, money/quantity approximations or weakened idempotency. Do not touch hosted data, environment configuration or old test database branches for UI work. PR #121 stays open until exact-head checks and release authorization.

## Design system and information architecture (decisions before implementation)

One navigation bar: Home / Orders / Catalog / Stock / More. Home: compact action/alert strip, four useful tappable metrics, recent orders; no repeated navigation list. More: simple grouped tasks, dedicated detail destinations and Back. Keep business names, not internal identifiers, in the main header; access status and sign-out remain available. Main lists use a compact title/refresh, search/filter when appropriate, meaningful primary action above list, and predictable list/detail flow.

Design tokens remain centralized: 8/12/16/24 dp spacing, restrained cards, white canvas surfaces on light background, navy primary actions, orange accent, clear icon plus text status. One prominent primary action per task; secondary actions outlined or text; destructive actions separated and confirmed. 48dp minimum touch targets, scalable text, semantic labels, keyboard-safe scroll and bottom action safe areas. At narrow width or large text, reflow instead of clipping. No promotional hero on operational screens. Use product photos where verified and clear name/unit/price. Long forms use grouped steps with progress, back, local validation, one footer Save/Continue and discard confirmation. Short forms use a consistent scrollable sheet with a pinned action if safe. Keep selected values and validation after interruption; never default a destructive selection or quantity. Make optional fields explicit; use human names first, codes only as secondary detail if needed to disambiguate. Plain English e.g. "Price requests", "Stock held for orders", "Delivery fee", "Reason", "Payment statement", "Try again". Preserve accurate legal terms GSTIN, OTP, GST invoice and payment evidence distinctions, with short explanations.

Lifecycle policy: one native neutral launch followed by full-width supplied artwork displayed 1–2 seconds after the first rendered frame; never replay on resume. Ordinary focus changes must not reconstruct the navigator. Full background revalidation retains mounted route/forms while blocking private interaction; confirmed identity/supplier/role changes or revocation clear protected data. SDK event ordering must be checked; do not suppress genuine sign-out. Save retry intent across uncertain responses; never replay a mutation with a new idempotency key. Distinguish in-memory resume preservation from OS process death; only implement durable draft recovery with per-account isolation, no secrets/private document bytes persisted casually, and explicit clearing after completion/sign-out. Test Android screenshot capture itself, notification shade, OTP app, photo/document picker, app switch, lock/unlock, network loss and process recreation.

## Screen and workflow redesign matrix

| ID | Source / business purpose | Current evidence / target design | Required positive, negative and edge verification |
|---|---|---|---|
| UX01 | main.dart, native Clerk activity, auth gate/controller/port, release policy | Separate V2.1 entry; prior resume correction still needs real device validation; native event snapshot can arrive not-ready. Welcome, sign in/create account, clear recovery; preserve shell and form on same session. | Cold/warm launch, OTP success/wrong/expired/cancel, no internet, retry, user change, 401/403, sign-out, same session event, screenshot, long background, process kill, no duplicate splash. |
| UX02 | supplier_shell, business menu | Five-tab IndexedStack, More task menu, but multiple access actions and some old wording. Stable tab selection, clear Back and account switch. | All five tabs, each More destination, Back from details, large text, role denied, switch business, sign-out confirmation. |
| UX03 | onboarding flow, registration wizard, evidence sheet, models/API | Four-step registration and application review; legal/display names, GST and evidence wording still formal; pending state must not imply access. | Required/optional fields, GST variants, address/PIN, duplicate application, upload valid/invalid/oversize/cancel, pending/rejected/resubmit/approved, draft after OTP/app switch, role change. |
| UX04 | dashboard, models/repository | Current compact overview (43c84be) already removes quick-access duplication; count bounds must remain honest. Empty state and alert/metric paths need visual review. | Empty/populated/partial API result, 100+ counts, refresh, tap all metrics, request navigation, denied/failed reads, 320dp and large text. |
| UX05 | catalog view, exact product picker, search sheet, listing editor | Current compact catalog; long single editor and technical exact-option wording, photo crop/slot counters. Separate product/category selection and clear details, price, advanced fields; shared masters read-only. | Existing variant vs new proposal, parent/child, required typed specs, valid/invalid prices and units, photo picker cancel/return, 12-slot capacity, retries, edit conflict, viewer denied, old API fallback. |
| UX06 | listing details, quantity price editor, photo review | Multiple edit actions, tier terminology. Product-centric detail with photo, status, price and a contextual Edit; quantity discounts and photo review separate. | Save/reload, tier minimums/duplicates/decimal validation, draft/pending/approved/rejected/archive, photo approval/replacement/revocation, stale versions, unknown write. |
| UX07 | inventory view/models/repository | Stock action currently uses long dropdown and signed correction input. Search actual product name + unit, show available balance, choose add/remove/correct or move, quantity and note; confirm exact change. | Add/remove/correct stock, two warehouses, insufficient/free vs held stock, zero/invalid decimal, same destination, no active warehouse/product, conflict/timeout/retry, movement history, denied role. |
| UX08 | delivery view and freight editor | Manage area already consolidated but delivery rates and tariff fields are technical. Area cards with service status, fee summary; focused edit dialogs, clear free-delivery rules. | Approved areas only, pause/reactivate, minimum, flat/handling/free thresholds, freight quote-only, invalid inputs, duplicate area, no areas, failure/role denial. |
| UX09 | availability view, checkout requests | Separate hours, closures, delivery estimate and requests; terms ETA/SLA/revisions unclear. Plain time pickers, current status, review state, explicit confirm/withdraw. | Open/closed, overnight hours, urgent closure, future window, overlapping ranges, stale versions, retry exact same request ID, old backend, expired/customer request. |
| UX10 | order queue and detail | Order status, funding and stock required; choose next action based on actual order. Show product names, units, customer order reference, total and delivery details before controls. | Accept funded/COD eligible, refuse unpaid only, reject unavailable stock, payment state, duplicate retry, pagination, denied role; never fake cancellation/refund. |
| UX11 | shipment planning, state transitions, OTP and exception dialogs | Long shipment form and SKU-first labels. Plan packing/delivery with per-line quantities and warehouse; one allowed next step; clear partial/rejected handover and support review. | Split allocations, reserved stock, pack/dispatch/out-for-delivery, correct/wrong/expired OTP, exceptions, partial/full rejection, approved replacement, cancelled replacement, custody and quantity guardrails, retries. |
| UX12 | RFQ list/details/editor | Price requests, quote line form, delivery calculation and version history. Short instructions, product match and price by line, review total, explicit submit. | Invitation scope, each requested line, invalid quantities/price, delivery choices, exact offer/stock selection, revised provisional quote, payment recovery, stale/uncertain submission, forbidden role. |
| UX13 | returns/reviews | Returns and review tabs, receipt confirmation form. Use order and product names; distinguish received goods, pending review and refund. | Approved return, partial/missing/damaged quantities, receipt reconciliation, no automatic refund/stock, rejected return, reviews empty/approved, repeat action, permission. |
| UX14 | finance, statements, beneficiaries, payouts, invoices, COD and credit note | Long finance page with multiple independent reads. Separate money overview, payment statements, bank transfers and order documents; clearly mark provider-processed not bank confirmed. | Read roles, independent endpoint failures, precise ₹, masked accounts, no settlement, COD proof/receipt, duplicate invoice/credit, full/partial return, provider pending/failed/processed, no fabricated payout. |
| UX15 | shared design components/theme, all dialogs and list states | Current components cover basic cards/buttons/status/skeleton but no enforced form footer or shared async pattern. Standardize patterns through each actual screen rather than theme-only change. | Every screen 320/360/393/412dp, text scale 1/1.5/2, TalkBack/focus, keyboard/insets, scroll, empty/loading/partial/error, long names and amounts, confirmation/cancel and retry. |

## Implementation order

1. Freeze baseline, write audit and acceptance matrix (this file). Detailed interaction review must include all dialogs, navigation and repository calls for each row. Keep an evidence log with exact file, issue, changed commit, test and screenshot. Do not check an entire row off for label changes alone.
2. Fix lifecycle/splash and common navigation/form patterns, including secure account boundary. Verify these before wide UI replacement.
3. Implement onboarding, home, catalog and stock end-to-end; next orders/shipments, then More/delivery/hours/requests/quotes/returns/finance. Preserve complete business workflows and role visibility; use real records or clearly marked test fixtures. Review each row against baseline and screenshot reference before marking implementation done.
4. Run one coordinated batch of checks on the final candidate (user's free Actions budget: do not re-enable per-commit workflows). Pinned Flutter 3.44.9, format check, analyze, full V2.1 tests, legacy regression as appropriate, contract guard, relevant backend tests. If formatter changes source, commit canonical output and recheck the exact resulting head. Do not claim locally formatted code from CI working-copy edits.
5. Extend visual coverage to populated and empty, dialogs and failure states, small/large phones, large text. Existing supplier_visual_review_test.dart captures only ten screens at 393x852 and many fixture responses are empty; it cannot certify all journeys. Capture actual renders and inspect them, not illustrative mockups.
6. Build signed-as-staging ARM64 APK using the explicit V2.1 flag; preserve SHA, checksum, install evidence and backend capability compatibility. Real device/emulator pass of all rows and 14 approved cross-system acceptance cases; verify one real test order in all three surfaces. Test APK cold launch, screenshots, app switch, OTP, image selection, scroll and keyboard; compare against supplied screenshots. Final merge/deploy only after agreed release gates.

## Evidence and blockers at baseline

- Structural scan fetched all 118 source files; manual line-by-line interaction and full test-source review still open.
- No Flutter/Dart/adb in current execution environment and direct Git clone DNS unavailable. GitHub connector can read and commit; current APK workflow supports manual dispatch, but connector does not expose dispatch. Existing workflow runs must not be attributed to a different SHA.
- No device/emulator evidence or fresh APK from baseline. No claim of complete redesign, passed tests or visual approval.
- Exact staging backend compatibility and live database schema must be verified before release; do not use a UI change to bypass authorization or validation.
- Design choices in this plan: preserve five-tab navigation and brand, use one primary action, retain conditional quote request summary and adapt to large text; these are engineering decisions, not stakeholder visual sign-off.

## Source inventory

| Path | Bytes at baseline | Coverage |
|---|---:|---|
| `lib/config/api_config.dart` | 978 | Legacy source fetched / structural scan |
| `lib/main.dart` | 15219 | Entry point inspected |
| `lib/models/dish_category.dart` | 2053 | Legacy source fetched / structural scan |
| `lib/models/dish_model.dart` | 4329 | Legacy source fetched / structural scan |
| `lib/models/order_model.dart` | 16171 | Legacy source fetched / structural scan |
| `lib/models/partner_session.dart` | 9588 | Legacy source fetched / structural scan |
| `lib/models/payout_account.dart` | 10173 | Legacy source fetched / structural scan |
| `lib/models/settlement.dart` | 7764 | Legacy source fetched / structural scan |
| `lib/screens/application_status_screen.dart` | 16425 | Legacy source fetched / structural scan |
| `lib/screens/kitchen_queue.dart` | 16170 | Legacy source fetched / structural scan |
| `lib/screens/login_screen.dart` | 23027 | Legacy source fetched / structural scan |
| `lib/screens/payout_details_screen.dart` | 22964 | Legacy source fetched / structural scan |
| `lib/screens/product_inventory_screen.dart` | 34479 | Legacy source fetched / structural scan |
| `lib/screens/sales_analytics.dart` | 15512 | Legacy source fetched / structural scan |
| `lib/screens/settlements_screen.dart` | 20812 | Legacy source fetched / structural scan |
| `lib/screens/signup_screen.dart` | 32408 | Legacy source fetched / structural scan |
| `lib/screens/stock_manager.dart` | 18233 | Legacy source fetched / structural scan |
| `lib/screens/store_profile_screen.dart` | 7707 | Legacy source fetched / structural scan |
| `lib/screens/vendor_home.dart` | 36674 | Legacy source fetched / structural scan |
| `lib/screens/vendor_home_screen.dart` | 27 | Legacy source fetched / structural scan |
| `lib/services/audio_alert_service.dart` | 5331 | Legacy source fetched / structural scan |
| `lib/services/failure_messages.dart` | 5786 | Legacy source fetched / structural scan |
| `lib/services/location/campus_geo.dart` | 1890 | Legacy source fetched / structural scan |
| `lib/services/location/location_capture.dart` | 8679 | Legacy source fetched / structural scan |
| `lib/services/location/location_scope.dart` | 1835 | Legacy source fetched / structural scan |
| `lib/services/location/vendor_location_api.dart` | 5185 | Legacy source fetched / structural scan |
| `lib/services/menu_stock_controller.dart` | 9044 | Legacy source fetched / structural scan |
| `lib/services/order_queue_controller.dart` | 21496 | Legacy source fetched / structural scan |
| `lib/services/order_queue_service.dart` | 2235 | Legacy source fetched / structural scan |
| `lib/services/order_socket.dart` | 4537 | Legacy source fetched / structural scan |
| `lib/services/partner_auth_service.dart` | 13195 | Legacy source fetched / structural scan |
| `lib/services/payout/payout_api.dart` | 9053 | Legacy source fetched / structural scan |
| `lib/services/payout/payout_controller.dart` | 3267 | Legacy source fetched / structural scan |
| `lib/services/payout/settlements_controller.dart` | 3855 | Legacy source fetched / structural scan |
| `lib/services/product_api.dart` | 2195 | Legacy source fetched / structural scan |
| `lib/services/push/device_registry.dart` | 2094 | Legacy source fetched / structural scan |
| `lib/services/push/firebase_push_messaging.dart` | 2383 | Legacy source fetched / structural scan |
| `lib/services/push/local_alarm_notifications.dart` | 5360 | Legacy source fetched / structural scan |
| `lib/services/push/push_background.dart` | 2814 | Legacy source fetched / structural scan |
| `lib/services/push/push_controller.dart` | 16328 | Legacy source fetched / structural scan |
| `lib/services/push/push_message.dart` | 3119 | Legacy source fetched / structural scan |
| `lib/services/push/push_permissions.dart` | 1692 | Legacy source fetched / structural scan |
| `lib/services/push/push_ports.dart` | 3692 | Legacy source fetched / structural scan |
| `lib/services/support_contact.dart` | 2028 | Legacy source fetched / structural scan |
| `lib/services/vendor_api_service.dart` | 4143 | Legacy source fetched / structural scan |
| `lib/services/vendor_backend.dart` | 14568 | Legacy source fetched / structural scan |
| `lib/session/session_controller.dart` | 11509 | Legacy source fetched / structural scan |
| `lib/v21/api/supplier_v21_api.dart` | 11362 | V2.1 source fetched / structural scan |
| `lib/v21/api/supplier_v21_models.dart` | 2455 | V2.1 source fetched / structural scan |
| `lib/v21/auth/supplier_auth_controller.dart` | 17631 | V2.1 source fetched / structural scan |
| `lib/v21/auth/supplier_auth_gate.dart` | 23633 | V2.1 source fetched / structural scan |
| `lib/v21/auth/supplier_clerk_port.dart` | 1384 | V2.1 source fetched / structural scan |
| `lib/v21/auth/supplier_release_policy.dart` | 2006 | V2.1 source fetched / structural scan |
| `lib/v21/business/supplier_business_view.dart` | 8986 | V2.1 source fetched / structural scan |
| `lib/v21/care/supplier_care_repository.dart` | 8564 | V2.1 source fetched / structural scan |
| `lib/v21/care/supplier_care_view.dart` | 15263 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/catalog_search_sheet.dart` | 3667 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_catalog_details.dart` | 18057 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_catalog_editor.dart` | 34772 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_catalog_models.dart` | 17010 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_catalog_repository.dart` | 13820 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_catalog_view.dart` | 12590 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_exact_product_picker.dart` | 4176 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_photo_picker_activity.dart` | 516 | V2.1 source fetched / structural scan |
| `lib/v21/catalog/supplier_photo_review_view.dart` | 9531 | V2.1 source fetched / structural scan |
| `lib/v21/dashboard/supplier_dashboard_models.dart` | 6714 | V2.1 source fetched / structural scan |
| `lib/v21/dashboard/supplier_dashboard_repository.dart` | 3168 | V2.1 source fetched / structural scan |
| `lib/v21/dashboard/supplier_dashboard_view.dart` | 13956 | V2.1 source fetched / structural scan |
| `lib/v21/delivery/supplier_availability_view.dart` | 24277 | V2.1 source fetched / structural scan |
| `lib/v21/delivery/supplier_checkout_requests_view.dart` | 9348 | V2.1 source fetched / structural scan |
| `lib/v21/delivery/supplier_delivery_models.dart` | 4254 | V2.1 source fetched / structural scan |
| `lib/v21/delivery/supplier_delivery_repository.dart` | 8708 | V2.1 source fetched / structural scan |
| `lib/v21/delivery/supplier_delivery_view.dart` | 31867 | V2.1 source fetched / structural scan |
| `lib/v21/design/buildto_components.dart` | 7295 | V2.1 source fetched / structural scan |
| `lib/v21/design/buildto_theme.dart` | 6642 | V2.1 source fetched / structural scan |
| `lib/v21/finance/supplier_finance_repository.dart` | 15614 | V2.1 source fetched / structural scan |
| `lib/v21/finance/supplier_finance_view.dart` | 29767 | V2.1 source fetched / structural scan |
| `lib/v21/inventory/supplier_inventory_models.dart` | 5140 | V2.1 source fetched / structural scan |
| `lib/v21/inventory/supplier_inventory_repository.dart` | 6373 | V2.1 source fetched / structural scan |
| `lib/v21/inventory/supplier_inventory_view.dart` | 28771 | V2.1 source fetched / structural scan |
| `lib/v21/onboarding/supplier_application_models.dart` | 10302 | V2.1 source fetched / structural scan |
| `lib/v21/onboarding/supplier_applications_api.dart` | 4041 | V2.1 source fetched / structural scan |
| `lib/v21/onboarding/supplier_evidence_link_sheet.dart` | 6316 | V2.1 source fetched / structural scan |
| `lib/v21/onboarding/supplier_onboarding_flow.dart` | 23568 | V2.1 source fetched / structural scan |
| `lib/v21/onboarding/supplier_registration_wizard.dart` | 15449 | V2.1 source fetched / structural scan |
| `lib/v21/orders/supplier_orders_repository.dart` | 8229 | V2.1 source fetched / structural scan |
| `lib/v21/orders/supplier_orders_view.dart` | 17116 | V2.1 source fetched / structural scan |
| `lib/v21/rfq/supplier_rfq_models.dart` | 10792 | V2.1 source fetched / structural scan |
| `lib/v21/rfq/supplier_rfq_repository.dart` | 3634 | V2.1 source fetched / structural scan |
| `lib/v21/rfq/supplier_rfq_view.dart` | 31222 | V2.1 source fetched / structural scan |
| `lib/v21/screens/supplier_shell.dart` | 25701 | V2.1 source fetched / structural scan |
| `lib/v21/shipments/supplier_shipments_repository.dart` | 17172 | V2.1 source fetched / structural scan |
| `lib/v21/shipments/supplier_shipments_view.dart` | 32035 | V2.1 source fetched / structural scan |
| `lib/widgets/add_dish_modal.dart` | 13231 | Legacy source fetched / structural scan |
| `lib/widgets/first_run_card.dart` | 4946 | Legacy source fetched / structural scan |
| `lib/widgets/group_note.dart` | 2793 | Legacy source fetched / structural scan |
| `lib/widgets/incoming_order_dialog.dart` | 34526 | Legacy source fetched / structural scan |
| `lib/widgets/location_flow.dart` | 5890 | Legacy source fetched / structural scan |
| `lib/widgets/location_sheet.dart` | 23490 | Legacy source fetched / structural scan |
| `lib/widgets/order_cancelled_notice.dart` | 2453 | Legacy source fetched / structural scan |
| `lib/widgets/order_card.dart` | 25853 | Legacy source fetched / structural scan |
| `lib/widgets/payout_banner.dart` | 3108 | Legacy source fetched / structural scan |
| `lib/widgets/push_status_cards.dart` | 6714 | Legacy source fetched / structural scan |
| `lib/widgets/stock_card.dart` | 21380 | Legacy source fetched / structural scan |
| `lib/widgets/ui/big_nav.dart` | 760 | Legacy source fetched / structural scan |
| `lib/widgets/ui/choice_chip.dart` | 2612 | Legacy source fetched / structural scan |
| `lib/widgets/ui/confirm_sheet.dart` | 2648 | Legacy source fetched / structural scan |
| `lib/widgets/ui/countdown_ring.dart` | 1854 | Legacy source fetched / structural scan |
| `lib/widgets/ui/dish_status_chip.dart` | 2632 | Legacy source fetched / structural scan |
| `lib/widgets/ui/field_block.dart` | 2463 | Legacy source fetched / structural scan |
| `lib/widgets/ui/hour_chart.dart` | 4258 | Legacy source fetched / structural scan |
| `lib/widgets/ui/phone_input.dart` | 1191 | Legacy source fetched / structural scan |
| `lib/widgets/ui/settlement_status_chip.dart` | 2268 | Legacy source fetched / structural scan |
| `lib/widgets/ui/stock_switch.dart` | 3536 | Legacy source fetched / structural scan |
| `lib/widgets/ui/store_status_hero.dart` | 2633 | Legacy source fetched / structural scan |
| `lib/widgets/ui/support_email_link.dart` | 1239 | Legacy source fetched / structural scan |
| `lib/widgets/ui/ui.dart` | 253 | Legacy source fetched / structural scan |
| `lib/widgets/ui/vendor_ui.dart` | 7370 | Legacy source fetched / structural scan |
