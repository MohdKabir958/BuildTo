# Splyzo Batch 5 backend — supplier alerts, contact, funded cancel/refund

Decisions applied: dynamic admin settings (accept deadline is admin-configured,
snapshotted per order), COD first, supplier timing/contact after order,
simple words, no demo/hardcoded data.

## Notifications (in-app only, no push claim)

Outbox handlers fan out to active supplier OWNER / MANAGER / FULFILLMENT
members. Payloads carry IDs only — no names, phones, addresses or amounts.
Event keys are deterministic, and each recipient notice is idempotent on the
event key, so replay cannot duplicate.

- `SUPPLIER_ORDER_READY_TO_ACCEPT` — per supplier child when funded
  (COD selected or Razorpay capture verified).
- `CHECKOUT_DELIVERY_REQUESTED` — per supplier when a checkout quote needs a
  delivery window. Stale (expired/consumed quote) notices are skipped.
- `CHECKOUT_DELIVERY_CONFIRMED` / `CHECKOUT_DELIVERY_REVOKED` — customer and
  supplier team; superseded state is skipped.
- `SUPPLIER_ORDER_ACCEPTED` / `SUPPLIER_ORDER_REJECTED` — customer.
- `SUPPLIER_ORDER_CANCELLED` — customer and supplier team (admin cancel or
  accept-deadline expiry).

`GET /api/v2/me/notifications` now also returns `unreadCount`.

## Order DTOs and contact privacy

- Supplier orders: `placedAt`, `acceptBy` (funding anchor + snapshot accept
  minutes; funding = COD selection time or verified capture time, **not**
  placedAt), `deliveryWindow`, `canReject`, and `customerContact` only for
  OWNER/MANAGER/FULFILLMENT and only while funded and the child is live.
- Customer orders: per supplier `deliveryWindow`, and `supplierContact`
  (name + phone) only after that supplier child is CONFIRMED or later.

## Funded reject, admin cancel, expiry, refund

One shared core (`order-cancellation.ts`) for supplier funded reject, admin
child cancel (`POST /api/v2/admin/orders/{orderId}/supplier-orders/{supplierOrderId}/cancel`,
OWNER/OPERATIONS admin) and accept-deadline expiry recovery (server loop):

- Only `PENDING_ACCEPTANCE` children. Committed stock is restored to on-hand
  with a compensating stock movement; unpaid holds are released.
- Captured money reserves a `RefundRequest` for exactly the child total,
  linked by the new `supplierOrderId` column (migration
  `20261228_splyzo_batch5_refund_supplier_order`). Exactly one of
  return/supplier-order link is enforced by DB guard. Finance approves
  independently (maker cannot approve); execution stays manual/external —
  no automatic refund is claimed. COD has no captured money, so no refund
  request; the COD due simply ends with the cancelled child.
- Parent status is derived from children by the existing DB trigger
  (PARTIALLY_CANCELLED / CANCELLED).

## Reassignment

**Reassign = cancel + refund + customer reorders.** A supplier order is never
moved to another supplier: `SupplierOrder.supplierId` is immutable (DB
trigger), and price/freight/tax/stock snapshots belong to the original
supplier. Admin cancel response states this explicitly.

## Freight guard

A rate with `vehicleClass` set is a freight tariff even when all per-unit
prices are zero and no capacity is configured. Flat-rate eligibility
(checkout, delivery preview, home, nearby, offer availability, featured)
now requires `vehicleClass IS NULL`, and supplier coverage reports
`quoteRequired: true` for vehicle-class rates.

## Stock reservation locking

`reserveStock` locks candidate inventory balance rows (`FOR UPDATE`, stable
warehouse order) before computing availability, so concurrent checkouts
cannot plan against the same unreserved quantity.

## Neo PR137/130/138 corrections (backend part)

- **No-address price/ADD leak closed**: public catalog products/detail/
  options/similar/offers/listings and wishlist return `fromPrice/unitPrice:
  null`, `priceStatus: ADDRESS_REQUIRED`, `canAdd: false`,
  `requiresAddress: true`. Price only on address-scoped surfaces
  (`/me/catalog/products`, home featured/deals/best-selling).
- **Supplier filter**: `GET /me/catalog/products?addressId=&supplierId=`
  (cursor bound to address+supplier+category+search; replay in another
  scope = 400 INVALID_CURSOR) and `GET /me/catalog/suppliers?addressId=`
  lists only suppliers eligible at that address. Address cards'
  `eligibleOffers` now carry `supplierName`, `deliveryFeePaise`,
  `minimumPaise` for the ADD nearby-eligible sheet.
- **GPS privacy** (migration `20261228_splyzo_batch5_address_gps`):
  coordinates require `gpsConsent: true`, `gpsAccuracyM <= 500`, fresh
  `gpsCapturedAt` (<=24h, not future). PIN/locality/city change without a
  new capture clears GPS; soft-delete clears GPS; pre-existing coordinates
  without consent evidence were cleared by the migration.
- **Snapshot invalid fails closed**: present-but-invalid
  `marketplaceSettings` snapshot -> accept 409
  `MARKETPLACE_SETTINGS_SNAPSHOT_INVALID`, expiry sweep skips (no cancel,
  no refund) instead of falling back to current settings.
- **Atomic reorder**: `POST /orders/{orderId}/reorder`
  `{expectedVersion, addressId}` replaces the cart in one transaction
  after per-line address eligibility recheck; any failure leaves the cart
  unchanged (422), version conflict 409.

## UI parts for next UI PR (not in this backend PR)

Stale catalog reset on address change; ADD nearby-eligible sheet UI (data
ready above); GPS capture UI sending accuracy/consent/capturedAt + clear
on permission revoke; language body/first-launch picker; busy/pending
distinct states; support/notifications/COD inbox deepLink wiring;
Fresh Green banner contrast + screenshots.
