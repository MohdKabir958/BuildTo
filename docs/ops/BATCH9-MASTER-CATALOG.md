# Batch 9 — Master catalog lock + supplier toggle (backend)

Kabir's lock: **admin creates products, photos and categories; a supplier
only toggles admin master products on/off and sets their own commercial
terms** (price, quantities, tax). Enforced server-side, not just in UI.
Neo PR #145 blockers B1–B7/B9 (backend side) are implemented here; the
vendor app must consume the flat picker fields, accept `id:null` /
`myListing:null` on OFF-never-listed, and may omit `expectedVersion` /
`unitCode` on OFF.

## API contract

- `POST /api/v2/suppliers/:supplierId/listings` — requires `productId` of an
  active master product. `productName`, `categoryId`, `imageUrl`,
  `description`, `specification` → `422 MASTER_CATALOG_ONLY`. `sku` optional,
  server-generated (`<NAME>-<UNIT>-<nonce>`) when omitted. Still creates a
  `PENDING` listing for admin review (legacy path). One offer per supplier+product in every state: create with any
  existing row (`APPROVED`/`DRAFT`/`PENDING`/`REJECTED`/`SUSPENDED`/
  `ARCHIVED`, any unit) is `409`; the way back is the existing row
  (edit/submit, toggle, finish review), never a second row. Submit
  likewise cannot duplicate `PENDING` beside `APPROVED`/`PENDING`, and
  editing/tiering `DRAFT`/`REJECTED` beside `APPROVED` is `409`.
  Editing `PENDING` stays allowed (version bump invalidates admin
  claims); staged tiers activate only on admin approval or
  replace-while-ON, never unseen on toggle. (Locked-row create remains → `409`.
- `PATCH .../listings/:listingId` — same master fields → 422; commercial
  fields only. Editing a customer-visible approved offer re-checks the
  photo gate and taxable-GST verification. Submit-for-review requires an
  approved gallery photo.
- Supplier product-photo routes **removed entirely** (404). Admin gallery
  (`/admin/catalog/products/:id/gallery`) and admin review of legacy photos
  (`/admin/catalog/photos*`) stay; EXIF-stripping sanitizer unchanged.
  Legacy `MediaAsset` catalog media is gallery-only truth: uploading with
  purpose `CATALOG_IMAGE` and the old admin link
  `PUT /admin/catalog/products/:id/images/:mediaId` both return
  `410 LEGACY_CATALOG_MEDIA_GONE` with no mutation (never APPROVED plus a
  catalog URL that 404s); DELETE on that path remains historical cleanup.
  Customer photo proof everywhere (cards, detail, offers, cart, deals,
  category covers) is the approved gallery / admin-created category
  cover only — a legacy `imageUrl` alone is not proof in backend or apps.
- `GET /api/v2/suppliers/:supplierId/master-products?search&categoryId&cursor&limit&selectedOnly`
  — name-ordered keyset pagination with truthful
  `nextCursor/hasMore/truncated`. Each item carries **both** shapes:
  flat vendor fields (`categoryId/categoryName/categorySlug`,
  `brandId/brandName/brandSlug` — explicit nulls when no brand,
  `imageUrl`, `hasPhoto`) and nested mirrors (`category`, `brand`,
  `coverImageId/coverImageUrl`, `hasApprovedPhoto`), plus `productActive`,
  `allowedUnitCodes`, `defaultTaxRateBps`, `gstVerified`, and `myListing`
  (unit, pack/step/min/max, price, `mrpPaise`, tax, status, version,
  `availableQty`, `stockStatus`, `readiness`), `myListings` (the same
  state **per unit row**, so a unit switch claims the target row's
  version and prefills its terms) and item `readiness`. The page carries
  `supplierReadiness`. Readiness is server truth: blockers cover photo,
  product/category/family, unit, price/MRP/tiers, admin lock, GST, stock,
  service area (valid PIN + coherent geo tier: boundary, centre+radius
  with matching PostGIS centre, or postal-only), flat rate overlap,
  hours and policy — the vendor never guesses "Selling" client-side.
  `selectedOnly=true` is the supplier "My Products" list: it shows every
  ON product **even if** the master/category/family was deactivated or the
  photo revoked, so the supplier can always switch it off. A suspended or
  unapproved supplier member can still read the picker/selected list and
  toggle OFF; ON stays denied (404) by the permission layer.
  `categoryId` filters the whole subtree in both modes (selected mode
  includes deactivated branches). `myListings` is bounded to 50 rows
  per product (ON first, then most recently touched) with
  `myListingsTruncated`; `allowedUnitCodes` capped at 100 with
  `allowedUnitCodesTruncated`.
- `PUT /api/v2/suppliers/:supplierId/master-products/:productId/toggle`
  body `{on, unitCode?, packSize, minOrderQty, stepQty, maxOrderQty,
  unitPrice, mrpPaise, taxRateBps, taxInclusive, expectedVersion?,
  expectedListingId?}`.
  `expectedVersion:null` means omitted and is only valid for first ON
  when no listing row exists; with any existing row it is a
  `409 LISTING_VERSION_CONFLICT`, never a blind overwrite. The exact claim is `expectedListingId`+`expectedVersion`
  naming the source (`myListing`) or target (`myListings`) row. A bare
  version is accepted only when it matches exactly one of source/target
  (ON) or only the primary row (OFF); matching both distinct rows is a
  collision `409`, as is a claim against a non-existent row.
  `unitCode` may be null or omitted on OFF.
  - **One visible offer per supplier+product across ALL units** (B3):
    toggling ON collapses every other unit/duplicate row off with audit;
    OFF switches every unit and duplicate off. A partial unique index
    enforces this in the database.
  - `on=true`: supplier APPROVED and not suspended, master + category
    ancestry + family active, **approved gallery photo required**
    (`422 MASTER_PHOTO_REQUIRED`), unit active and category-allowed,
    price > 0, `max >= min`, existing price tiers must not exceed the new
    price. Admin decisions are respected (B4): `REJECTED` (with no
    reusable row), `SUSPENDED` or `ARCHIVED` siblings block toggle ON
    (`409`), and a `PENDING` row blocks instant approval until admin
    review finishes. Upserts to `APPROVED/active/publishedAt=now`.
    Audit `MASTER_TOGGLE_ON`.
  - `on=false`: product-level OFF (all units/duplicates),
    `active=false, publishedAt=null`, audit `MASTER_TOGGLE_OFF` per row.
    Idempotent: already-off is a no-op; never-listed returns `id:null`,
    `myListing:null`, `on:false`. Both directions return the listing DTO
    + `on` + `myListing` + `myListings` + `readiness`.
  - Unit-switch CAS: claim the held row's exact id+version. Backend
    conflicts on stale/colliding/blind claims. One visible offer per
    supplier+product is also the customer dedupe rule: canonical
    dedupe in SQL before every cap/cursor (cards, offers, own-approved,
    address/featured/deals), `offerCount`/`supplierCount` are true
    deduped totals, canonical = oldest discovered-eligible row, never
    cheapest unit, never a JS slice of a capped duplicate list.
  - Terms truth (B7): explicit MRP zero or below the selling price →
    `422 MRP_BELOW_PRICE`; a stale carried MRP/max overtaken by a price/min
    rise is cleared instead of trapping the supplier; pack/step/max/MRP
    carry over from the existing listing. GST: a new toggle defaults to
    18% **only** for a verified REGULAR GST supplier, otherwise 0; an
    explicit taxable rate without verified REGULAR GSTIN →
    `422 GST_SUPPLIER_UNVERIFIED`. `readiness` reports supplier
    approval/suspension, GST verification, stock, service-area count,
    flat delivery-rate count, store-hours state, blockers and
    `customerVisibleNow` — ON with no stock/closed hours/no delivery
    setup is allowed but truthfully reported as not customer-visible.
    One shared publish-terms predicate (pack/min/step/max, price/MRP,
    tax range, tiers incl. staged/future) and one shared geo/postal
    coherence predicate drive readiness, create, edit, tier replace,
    submit, admin approve/`canApprove`, toggle, checkout and address
    matching, so no surface disagrees.
- Missing product: `POST /api/v2/suppliers/:supplierId/sourcing`
  `{materialName, brandText?, notes?/note?, ...}` (Idempotency-Key
  required). Identity is separated (B6): `customerId` is the acting user,
  `originSupplierId` is the supplier that asked, `assignedSupplierId`
  stays null until admin assignment. Membership check, identity,
  idempotency, creation, notice and audit happen in one transaction;
  supplier idempotency is scoped per supplier and separated from the
  customer path. Admin list/detail/review expose `originType`,
  `originSupplierId`, `originSupplierName`; `brandText` and the note are
  preserved for admin. No second inbox.
- Customer eligibility: address offers/catalog, featured, daily deals,
  best-selling, nearby suppliers, cart, checkout, wishlist and offer
  availability all require listing `active + APPROVED + publishedAt`,
  **approved gallery photo on the master**, stock ≥ minimum order, open
  operating hours, flat delivery rate/service area, approved unsuspended
  supplier, and active master/category/family. Legacy duplicate visible
  rows collapse to the oldest row per supplier+product on every read path.

## Forced-off policy (B5) — no silent resurrection

Legacy visible-but-invalid offers are switched off **in the database**,
not merely hidden by read filters, so reactivating a master/supplier can
never silently resurrect them. Each forced-off writes a
`MASTER_FORCED_OFF` audit row (before/after/reason) and an outbox event.
Triggers: product deactivation, category deactivation (whole subtree),
family deactivation, category selling-unit removal, last approved gallery
photo removed/revoked/gallery-save, and supplier leaving `APPROVED`
(suspension/rejection). Cart lines on a forced-off/archived listing read
unavailable and fail checkout; order name/SKU/price snapshots are never
rewritten.

Gallery rows flag provenance (`source`:
`LEGACY_SUPPLIER`/`ADMIN`/`UNKNOWN`, `legacySupplierPhoto`, uploader
supplier name) and the admin gallery UI shows it — an admin-approved
legacy supplier photo may stay customer-visible by admin decision, but
is never presented as admin-uploaded.

## Legacy DRAFT photos (B9)

Supplier upload routes are gone, so every `DRAFT` catalog image is legacy.
Nothing is auto-deleted. The admin queue (`GET /admin/catalog/photos`)
stays backend-supported and reports provenance per row: `source`
(`LEGACY_SUPPLIER`/`LEGACY_ADMIN`/`LEGACY_UNKNOWN`), `attached`,
`canApprove`, `canReject`, `uploadedByUserId`, plus bounded
supplier/product/gallery/category-cover details with truncated flags.
`canApprove` matches review enforcement (independent reviewer, attached
via gallery/proposed/category cover, proposed gallery not full); admin
listing `canApprove` is batched/bounded with sibling-lock/terms. Admin may adopt/approve a legacy draft (independent
reviewer required for supplier uploads) or reject/detach it; the queue
drains to empty by decision, not deletion. Losing the last approved photo
forces that product's offers off (above).

## Schema / migration

Migration `20261230_splyzo_batch9_master_catalog_invariants`:

- Adds `ProductSourcingRequest.originSupplierId` (FK, index).
- Forces off, with per-listing audit/outbox mapping: (1) non-`APPROVED`
  active/published rows (`ADMIN_DECISION`), (2) active/published rows
  whose product has no approved gallery photo (`LEGACY_NO_PHOTO`),
  (3) invalid publish terms in every visibility state for `APPROVED`
  rows — supplier/product/category/family/photo/unit/GST/price/MRP,
  invalid quantity-tier sets, partial or future publish states —
  including fully-off inactive legacy rows, and only then
  (4) duplicate offers per supplier+product, keeping the oldest
  **valid** offer (`DUPLICATE_COLLAPSED`). Collapse after invalid-row
  removal means a valid duplicate is never killed for an invalid
  canonical row.
- Creates partial unique index
  `SupplierListing_one_visible_offer_per_product` on
  `("supplierId","productId")` where active + APPROVED + published +
  not deleted.
- Rollback: drop the index and `originSupplierId` column; forced-off
  listings stay off until a supplier re-toggles (that is the point — no
  resurrection). No data is deleted by the migration.
- Approved legacy `MediaAsset` catalog images are **not** gallery photos
  and do not satisfy the photo gate; media-only masters need an admin
  gallery upload before their offers can be visible (staging check below).

### Staging data checks (read-only, run before deploy)

```sql
-- duplicate visible offers the migration will collapse (keep oldest)
SELECT "supplierId","productId",COUNT(*) FROM "SupplierListing"
WHERE active AND status='APPROVED' AND "publishedAt" IS NOT NULL
  AND "deletedAt" IS NULL
GROUP BY 1,2 HAVING COUNT(*) > 1;

-- visible offers the migration will force off (no approved gallery photo)
SELECT l.id,l."supplierId",l."productId" FROM "SupplierListing" l
WHERE l.active AND l.status='APPROVED' AND l."publishedAt" IS NOT NULL
  AND l."deletedAt" IS NULL AND NOT EXISTS (
  SELECT 1 FROM "ProductGalleryImage" g
  JOIN "CatalogImage" i ON i.id=g."imageId"
  WHERE g."productId"=l."productId" AND i."reviewStatus"='APPROVED');

-- active masters a supplier cannot toggle on yet (no approved photo;
-- includes media-only masters that need a gallery upload)
SELECT p.id,p.code,p.name FROM "Product" p
WHERE p.active AND NOT EXISTS (
  SELECT 1 FROM "ProductGalleryImage" g
  JOIN "CatalogImage" i ON i.id=g."imageId"
  WHERE g."productId"=p.id AND i."reviewStatus"='APPROVED');

-- invalid publish terms migration forces off (pack/step/min/max, tax,
-- staged/future tiers); APPROVED rows in every visibility state
SELECT l.id,l."supplierId",l."productId",l."unitCode"
FROM "SupplierListing" l
WHERE l."deletedAt" IS NULL AND l.status='APPROVED'
  AND (l."packSize"<=0 OR l."minOrderQty"<=0 OR l."stepQty"<=0
   OR (l."maxOrderQty" IS NOT NULL AND l."maxOrderQty"<l."minOrderQty")
   OR l."taxRateBps" NOT BETWEEN 0 AND 10000
   OR EXISTS (SELECT 1 FROM "SupplierPriceTier" t
    WHERE t."listingId"=l.id AND t."effectiveUntil" IS NULL
     AND (t."effectiveFrom">NOW() OR t."minQty"<l."minOrderQty"
      OR t."pricePerUnit"<=0 OR t."pricePerUnit">l."unitPrice")));

-- duplicate PENDING/APPROVED states create/submit must no longer add to
SELECT "supplierId","productId",status,COUNT(*) FROM "SupplierListing"
WHERE "deletedAt" IS NULL AND status IN ('PENDING','APPROVED')
GROUP BY 1,2,3 HAVING COUNT(*) > 1;

-- galleries past 12-photo cap; category covers in legacy queue
SELECT "productId",COUNT(*) FROM "ProductGalleryImage"
GROUP BY 1 HAVING COUNT(*) > 12;
SELECT COUNT(*) FROM "CatalogImage" i WHERE i."reviewStatus"='DRAFT'
  AND EXISTS (SELECT 1 FROM "Category" c WHERE c."imageId"=i.id);

-- NaN terms/tiers the migration now forces off (Infinity alone missed)
SELECT id,"supplierId","productId" FROM "SupplierListing"
WHERE "packSize"='NaN'::numeric OR "minOrderQty"='NaN'::numeric
   OR "stepQty"='NaN'::numeric OR "unitPrice"='NaN'::numeric
   OR "maxOrderQty"='NaN'::numeric;
SELECT "listingId" FROM "SupplierPriceTier"
WHERE "minQty"='NaN'::numeric OR "pricePerUnit"='NaN'::numeric;

-- negative delivery fees/minimums (pre-constraint legacy rows): these
-- are no delivery rate on every surface, readiness included
SELECT r.id,r."supplierId" FROM "SupplierDeliveryRate" r
WHERE r."baseFeePaise"<0 OR r."handlingFeePaise"<0
   OR r."freeAbovePaise"<0;
SELECT id,"supplierId" FROM "SupplierServiceArea" WHERE "minimumPaise"<0;

-- undecodable gallery/legacy photos (header sniff; admin must reject
-- or remove, canApprove is false and preview refuses)
SELECT id,"mimeType",octet_length(bytes) FROM "CatalogImage"
WHERE octet_length(bytes)=0 OR octet_length(bytes)>8388608
   OR "mimeType" NOT IN ('image/jpeg','image/png','image/webp',
    'image/gif','image/bmp');

-- legacy DRAFT photos awaiting admin decision (queue must drain to 0)
SELECT COUNT(*) FROM "CatalogImage" WHERE "reviewStatus"='DRAFT';
```

### Staging deploy + rollback plan

1. Run the checks above; admin adds approved gallery photos to active
   masters that lack one (especially media-only masters), reviews the
   legacy DRAFT queue, and notes duplicate/no-photo counts the migration
   will force off.
2. Deploy backend with `prisma migrate deploy` (migration above), then
   verify the partial unique index exists and forced-off audit rows
   cover every pre-deploy check (block d also forces fully-off APPROVED
   invalid rows, so audit count is a superset, grouped by reason).
3. Smoke: supplier master list (flat fields) → toggle on (no
   `expectedVersion`) → customer address offers → COD order → toggle off
   (no `unitCode`) → offer gone; OFF never-listed returns `id:null`.
4. Rollback: redeploy previous backend, drop the partial unique index and
   `originSupplierId` column if required. Forced-off listings stay off
   until re-toggled; audit/outbox rows are inert data. Supplier photo
   routes returning on rollback is the behavior change to announce.

## Tests

Proof truth: the DB suites below are **not** unit proof and do not pass
by being listed here. They require the disposable integration database
(loopback `buildto_v21_test` plus the explicit allowlist env in
`integration-db.cjs`); without it they fail closed at the gate, they are
not silently skipped. Contract/unit suites run without a database.
Record the actual command output (pass/fail/skip counts) in the PR;
never claim a suite green from this document.

- `backend/v21/test/neo-pr145-backend.test.cjs` — DB behavioural suite
  B1–B7/B9 (picker flat contract, first-ON null version, OFF all
  units/duplicates + DB unique index, admin locks, legacy no-photo
  invisibility, forced-off/no-resurrect, cart/order snapshots, sourcing
  origin/replay, legacy photo queue, suspension forced-off + OFF while
  suspended).
- `backend/v21/test/neo-pr145-backend-r2.test.cjs` — DB suite: GST
  defaults, readiness, unit-switch CAS (stale/blind 409, switch-back
  with held source version succeeds), legacy media direct-404.
- `backend/v21/test/neo-pr145-contract.test.cjs` +
  `fixtures/master-catalog-contract.json` — shared wire contract fixture
  (backend/vendor), gallery provenance and legacy-media 410 OpenAPI
  shape checks (no DB).
- `backend/v21/test/neo-pr145-r2-contract.test.cjs` — migration and
  gallery-only customer card contract (no DB).
- `backend/v21/test/media-storage.test.cjs` — real `registerMedia`
  legacy-media 410/no-public-route proof (no DB; not a stub route).
- `backend/v21/test/batch9-master-catalog.test.cjs` — original Batch 9
  E2E (DB). `business-completion.test.cjs` — legacy media 410 (DB).
- `openapi-parity.test.cjs`, `listing-create-contract.test.cjs`,
  `catalog.test.cjs`, `v11-photo-moderation.test.cjs`.
- `neo-pr145-backend-r4.test.cjs` — DB: exact id+version CAS collision
  (ON/OFF), canonical dedupe cap/cursor/offerCount, create/submit/edit/
  tier review states, shared readiness terms, selected subtree +
  bounded myListings, canApprove category/gallery, migration tiers.
  `neo-pr145-r4-contract.test.cjs` — wire/migration/staging proof.
- Vendor: `supplier_catalog_widget_test.dart` (unit-switch CAS wire,
  readiness Selling truth), `supplier_catalog_repository_test.dart`
  (gallery-cover provenance/unknown photo). Customer:
  `customer_batch9_test.dart` (legacy any-image not proof, dedupe one
  offer per supplier across units). Admin:
  `CatalogBatch9.test.tsx` (gallery provenance flag, canApprove gate).
- Fixtures seeding approved listings now attach an approved gallery photo
  via `approveProductPhoto` in `integration-db.cjs`, matching production.

## Neo r7 round (duplicate/invalid/cap truth)

- One shared sellable predicate (`sellableListingSql`: terms incl. NaN,
  tiers, active + category-allowed unit, taxable GST proof, approved
  gallery photo) now judges canonical dedupe and every read surface;
  an older invalid duplicate (bad tiers, disallowed unit, unverified
  taxable GST, NaN terms) can no longer suppress a newer sellable
  offer. One shared flat-rate predicate (`flatRateSql`: no negative
  base/handling/free-above/service-area minimum, no freight shape)
  judges readiness, home, checkout, featured, delivery preview and
  offer availability alike.
- Toggle target prefers ON, then APPROVED, then sellable, then oldest;
  an older DRAFT duplicate never beats the approved row. An exact
  id+version claim on a duplicate that is ON or in the requested unit
  is relevant (no 409 loop); unrelated sibling claims still conflict.
  Invalid legacy tiers on the toggle target are retired in the same
  transaction, audited, and disclosed as `priceTiersRetired` (the
  toggle sheet has no tier editor; valid tiers are kept).
- Admin approval can no longer collapse a live APPROVED offer:
  approving a PENDING/SUSPENDED duplicate beside one 409s with
  `LISTING_ALREADY_APPROVED` and `canApprove` says so. A PENDING
  duplicate still locks writes (reprice/edit/tier/unit-switch) until
  review finishes, but readiness reports the live approved row as
  selling; editing the PENDING row beside an APPROVED sibling is
  blocked the same way.
- Vendor decodes invalid legacy duplicate terms instead of blanking
  the picker (`termsValid` false, check-terms copy, OFF always works),
  prefers ON/APPROVED rows for a unit, and discloses
  `myListingsTruncated`/`allowedUnitCodesTruncated` instead of
  silently capping. Category subtree recursion is cycle-safe and
  fails closed past its cap; allowed-unit pairs are exact, not a
  capped category×unit scan.
- Gallery replies carry the true `totalCount`, all `imageIds` (cap
  10000, `idsTruncated` past it) and per-entry `decodable`; the admin
  UI shows the true count, can clean a legacy >12 gallery down to 12,
  and an undecodable legacy photo has `canApprove=false`, a damaged
  warning, and no preview. Migration term/tier checks reject NaN as
  well as Infinity.
- `neo-pr145-backend-r7.test.cjs` — DB: dedupe invalid-older classes,
  exact duplicate claim + tier retirement, APPROVED/DRAFT/PENDING
  truth, negative-fee readiness, gallery true count/undecodable/>12
  cleanup. Record its actual pass/fail/skip output in the PR body;
  skipped CI checks (contract/staging smoke) must be named there, not
  hidden, and staging bodies updated only from a real staging run.
