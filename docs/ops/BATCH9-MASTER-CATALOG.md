# Batch 9 — Master catalog lock + supplier toggle (backend)

Kabir's lock: **admin creates products, photos and categories; a supplier
only toggles admin master products on/off and sets their own commercial
terms** (price, quantities, tax). Enforced server-side, not just in UI.

## API contract

- `POST /api/v2/suppliers/:supplierId/listings` — requires `productId` of an
  active master product. `productName`, `categoryId`, `imageUrl`,
  `description`, `specification` → `422 MASTER_CATALOG_ONLY`. `sku` optional,
  server-generated (`<NAME>-<UNIT>-<nonce>`) when omitted. Still creates a
  `PENDING` listing for admin review (legacy path).
- `PATCH .../listings/:listingId` — same master fields → 422; commercial
  fields only.
- Supplier product-photo routes **removed entirely**:
  `POST/GET /suppliers/:id/product-photos`, `/page`, `/:imageId`,
  `/:imageId/preview`, `/:imageId/submit`, `DELETE /:imageId` → 404.
  Admin gallery (`/admin/catalog/products/:id/gallery`) and admin review of
  legacy photos (`/admin/catalog/photos*`) stay; EXIF-stripping sanitizer
  unchanged.
- `GET /api/v2/suppliers/:supplierId/master-products?search&categoryId&cursor&limit&selectedOnly`
  — active masters in active categories (ancestry-checked), name-ordered
  keyset pagination with truthful `nextCursor/hasMore/truncated`, gallery
  cover id/url, `hasApprovedPhoto`, category/brand, `allowedUnitCodes`
  (category rule, or all active units when no rule — same semantics as the
  write path), and `myListing` toggle state. `selectedOnly=true` is the
  supplier "My Products" list.
- `PUT /api/v2/suppliers/:supplierId/master-products/:productId/toggle`
  body `{on, unitCode, packSize, minOrderQty, stepQty, maxOrderQty,
  unitPrice, mrpPaise, taxRateBps, taxInclusive, expectedVersion?}`.
  - `on=true`: supplier must be APPROVED and not suspended (permission layer
    denies suspended/unapproved suppliers with 404), master + category
    ancestry + family active, an **approved gallery photo must exist**
    (`422 MASTER_PHOTO_REQUIRED`), unit active and category-allowed,
    price > 0, `max >= min`, existing price tiers must not exceed the new
    price. Upserts the supplier+product+unit listing to
    `APPROVED/active/publishedAt=now` — no separate review, because product,
    category and photo are already admin-approved. Audit `MASTER_TOGGLE_ON`.
    An admin-`SUSPENDED` listing cannot be toggled back on (409).
  - `on=false`: `active=false, publishedAt=null`, audit `MASTER_TOGGLE_OFF`.
    Idempotent: already-off is a no-op (no version bump, no audit spam);
    no listing at all returns the same DTO keys with null identity and
    `on=false`. Returns listing DTO + `on` in both directions.
- Missing product: `POST /api/v2/suppliers/:supplierId/sourcing`
  `{materialName, notes?, ...}` (Idempotency-Key required) verifies supplier
  membership and writes into the existing sourcing queue admins already
  review at `GET /api/v2/admin/catalog/sourcing`. No second inbox.
- Customer eligibility was verified, not changed: address offers/catalog
  already require listing `active + APPROVED + publishedAt`, stock ≥ minimum
  order, open operating hours, flat delivery rate/service area, approved
  unsuspended supplier, and active master/category/family. Toggle OFF,
  stock 0 and closed store therefore all hide the offer (covered by
  `batch9-master-catalog.test.cjs`).

## Schema / migration decision: no DDL

No Prisma schema change and no migration in this slice.

- A `@@unique([supplierId, productId, unitCode])` was considered and
  rejected for now: legacy data may already hold duplicates (different SKUs
  / pack sizes for the same unit), so the migration could fail on staging,
  and it would outlaw legitimate legacy rows before they are mapped. The
  toggle instead collapses duplicates deterministically: it updates the
  oldest supplier+product+unit row and switches the rest off, so exactly
  one toggled offer per unit is ever customer-visible. Revisit the unique
  index after the duplicate report below is empty on staging.
- Existing supplier-created products: they are ordinary `Product` rows.
  Inactive ones stay invisible and cannot be toggled on (422); admin either
  activates them as masters (with category + approved gallery photo) or
  leaves them inactive. Nothing is deleted by this change.
- Existing listings keep working: APPROVED/active ones stay customer-visible
  under the same eligibility rules; PENDING ones can still be admin-reviewed;
  toggling a product with an existing listing updates that listing in place.
- Orders/cart: order items and cart lines reference listings and carry
  name/SKU/price snapshots, so toggling off or remapping a master never
  rewrites history. A toggled-off listing in a cart fails checkout
  eligibility like any unpublished listing.

### Staging data checks (read-only, run before deploy)

```sql
-- duplicate supplier+product+unit listings (toggle collapses these)
SELECT "supplierId","productId","unitCode",COUNT(*)
FROM "SupplierListing" WHERE "deletedAt" IS NULL
GROUP BY 1,2,3 HAVING COUNT(*) > 1;

-- active masters a supplier cannot toggle on yet (no approved photo)
SELECT p.id,p.code,p.name FROM "Product" p
WHERE p.active AND NOT EXISTS (
  SELECT 1 FROM "ProductGalleryImage" g
  JOIN "CatalogImage" i ON i.id=g."imageId"
  WHERE g."productId"=p.id AND i."reviewStatus"='APPROVED');

-- supplier-created products still inactive (admin: adopt as master or leave)
SELECT p.id,p.code,p.name FROM "Product" p
WHERE NOT p.active AND EXISTS (
  SELECT 1 FROM "AuditEvent" a
  WHERE a."entityType"='Product' AND a."entityId"=p.id::text
    AND a.action='SUPPLIER_PRODUCT_CREATED');

-- legacy supplier photos awaiting admin review
SELECT COUNT(*) FROM "CatalogImage"
WHERE "reviewStatus"='DRAFT' AND "uploadedBySupplierId" IS NOT NULL;
```

### Staging deploy + rollback plan

1. Run the checks above on staging; admin adds approved gallery photos to
   active masters that lack one, adopts or leaves inactive supplier
   products, reviews the legacy photo queue.
2. Deploy backend (no `prisma migrate deploy` needed — no migration).
3. Smoke: supplier master list → toggle on → customer address offers →
   COD order → toggle off → offer gone; supplier create/photo attempts 422/404.
4. Rollback is code-only: redeploy the previous backend build. No DDL to
   reverse. Listings created/approved by toggle remain valid APPROVED
   listings under the old code; `MASTER_TOGGLE_ON/OFF` audit rows and
   sourcing suggestions are inert data. Supplier photo routes returning on
   rollback is the only behavior change to announce.

## Tests

- `backend/v21/test/batch9-master-catalog.test.cjs` — DB E2E above
  (explicit integration-DB allowlist guard via `integration-db.cjs`).
- `listing-create-contract.test.cjs` — parser + OpenAPI master lock.
- `openapi-parity.test.cjs` — photo routes absent, toggle/list/sourcing typed.
- `catalog.test.cjs`, `v11-photo-moderation.test.cjs` — updated from
  supplier-create/photo flows to master-lock + admin-gallery/legacy-review.
