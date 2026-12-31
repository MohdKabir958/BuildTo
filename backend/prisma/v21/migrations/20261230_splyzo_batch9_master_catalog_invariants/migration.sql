-- Splyzo Batch 9 (Neo PR145): master-catalog invariants.
-- 1. Sourcing requests record which supplier asked (originSupplierId);
--    customerId stays the acting user, assignedSupplierId stays the admin's
--    later assignment decision. The three identities are never conflated.
-- 2. Legacy listings that must not be customer-visible are forced OFF
--    (active=false, publishedAt=null, version bumped) with an audit row and
--    outbox event per listing, instead of staying visible until toggled:
--    a. non-APPROVED rows that are somehow active/published,
--    b. rows whose master product has no approved gallery photo,
--    d. rows whose publish terms are no longer valid: supplier not
--       approved/suspended, master product/category/family inactive, no
--       approved photo, selling unit inactive or not allowed in the
--       category, taxable rate without a verified regular GST
--       registration, invalid pack/min/step/max or tax rate,
--       non-positive price / MRP below the selling price, an invalid
--       quantity-tier set (staged/future tiers included), or a
--       partial/future publish state.
--       APPROVED rows are covered in every visibility state, including
--       fully off (inactive) legacy rows.
--    c. duplicate offers for one supplier+product (any unit), collapsed
--       only AFTER invalid rows are off, keeping the oldest valid offer.
--    Invalid/duplicate APPROVED rows are DEMOTED to DRAFT (audited):
--    a forced-off APPROVED legacy row must not lift admin locks or
--    win toggle-target selection; the supplier re-toggles the DRAFT
--    under current terms when the blocker is fixed.
--    Cart lines and order snapshots are untouched: history is preserved,
--    a cart line on a forced-off listing reads unavailable at checkout.
-- 3. A partial unique index then makes one-visible-offer-per
--    supplier+product a database invariant, not just application logic.
-- Rollback: drop the index/columns; forced-off/demoted listings stay
-- off until the supplier re-toggles them (audit rows explain why).
-- No listing data is deleted.
-- OPS / OFFLINE NOTE: run in a write-freeze window. The table locks
-- below block writes to catalog/listing/tier/photo/sourcing tables
-- for the whole transaction (reads continue); do not run while
-- suppliers are toggling or admins are approving photos, or those
-- writes will queue behind the locks until commit.
BEGIN;

LOCK TABLE "SupplierListing","SupplierPriceTier","Category","Product",
 "ProductFamily","Supplier","ProductGalleryImage","CatalogImage",
 "UnitOfMeasure","CategoryAllowedUnit","ProductSourcingRequest"
 IN SHARE ROW EXCLUSIVE MODE;

ALTER TABLE "ProductSourcingRequest"
 ADD COLUMN IF NOT EXISTS "originSupplierId" UUID;
ALTER TABLE "ProductSourcingRequest"
 ADD COLUMN IF NOT EXISTS "originType" VARCHAR(20);
-- Legacy rows keep originType NULL (reads UNKNOWN, never CUSTOMER);
-- only rows that already name an origin supplier are backfilled.
UPDATE "ProductSourcingRequest" SET "originType"='SUPPLIER'
 WHERE "originSupplierId" IS NOT NULL AND "originType" IS NULL;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint
  WHERE conname='ProductSourcingRequest_originSupplierId_fkey') THEN
  ALTER TABLE "ProductSourcingRequest"
   ADD CONSTRAINT "ProductSourcingRequest_originSupplierId_fkey"
   FOREIGN KEY ("originSupplierId") REFERENCES "Supplier"("id")
   ON DELETE RESTRICT ON UPDATE CASCADE;
 END IF;
END $$;
CREATE INDEX IF NOT EXISTS "ProductSourcingRequest_originSupplierId_status_idx"
 ON "ProductSourcingRequest"("originSupplierId","status");
-- Full-decode/sanitize proof for gallery photos. Legacy APPROVED
-- rows have no proof (NULL) and stop being customer photo proof
-- below until an admin re-verifies (re-approve sanitizes+stamps)
-- or re-uploads the photo.
ALTER TABLE "CatalogImage"
 ADD COLUMN IF NOT EXISTS "decodeVerifiedAt" TIMESTAMPTZ(3);

-- a. Admin-decision rows must never be active/published.
WITH candidates AS (
 SELECT id,"supplierId","productId","unitCode",status,active,"publishedAt",version
 FROM "SupplierListing"
 WHERE "deletedAt" IS NULL AND status<>'APPROVED'
   AND (active OR "publishedAt" IS NOT NULL)
), updated AS (
 UPDATE "SupplierListing" l
 SET active=false,"publishedAt"=NULL,version=l.version+1,"updatedAt"=NOW()
 FROM candidates c WHERE l.id=c.id
 RETURNING l.id,l."supplierId"
), audited AS (
 INSERT INTO "AuditEvent"(id,"actorSupplierId","actorRole",action,"entityType",
  "entityId","beforeState","afterState")
 SELECT gen_random_uuid(),c."supplierId",'SYSTEM_MIGRATION','MASTER_FORCED_OFF','SupplierListing',
  c.id::text,
  jsonb_build_object('status',c.status,'active',c.active,
   'publishedAt',c."publishedAt",'version',c.version,
   'productId',c."productId",'unitCode',c."unitCode"),
  jsonb_build_object('active',false,'publishedAt',NULL,
   'version',c.version+1,'reason','ADMIN_DECISION')
 FROM candidates c JOIN updated u ON u.id=c.id
 RETURNING id
)
INSERT INTO "OutboxEvent"(id,"eventKey","aggregateType","aggregateId","eventType",payload)
SELECT gen_random_uuid(),'catalog:'||gen_random_uuid()::text,'SupplierListing',u.id::text,
 'MASTER_FORCED_OFF',
 jsonb_build_object('listingId',u.id::text,'reason','ADMIN_DECISION')
FROM updated u;

-- b. No approved master photo, no visible offer.
WITH candidates AS (
 SELECT l.id,l."supplierId",l."productId",l."unitCode",l.status,l.active,
  l."publishedAt",l.version
 FROM "SupplierListing" l
 WHERE l."deletedAt" IS NULL AND (l.active OR l."publishedAt" IS NOT NULL)
   AND NOT EXISTS (
    SELECT 1 FROM "ProductGalleryImage" g
    JOIN "CatalogImage" i ON i.id=g."imageId" AND i."reviewStatus"='APPROVED'
     AND i."decodeVerifiedAt" IS NOT NULL
    WHERE g."productId"=l."productId")
), updated AS (
 UPDATE "SupplierListing" l
 SET active=false,status=CASE WHEN l.status='APPROVED' THEN 'DRAFT' ELSE l.status END,"publishedAt"=NULL,version=l.version+1,"updatedAt"=NOW()
 FROM candidates c WHERE l.id=c.id
 RETURNING l.id,l."supplierId"
), audited AS (
 INSERT INTO "AuditEvent"(id,"actorSupplierId","actorRole",action,"entityType",
  "entityId","beforeState","afterState")
 SELECT gen_random_uuid(),c."supplierId",'SYSTEM_MIGRATION','MASTER_FORCED_OFF','SupplierListing',
  c.id::text,
  jsonb_build_object('status',c.status,'active',c.active,
   'publishedAt',c."publishedAt",'version',c.version,
   'productId',c."productId",'unitCode',c."unitCode"),
  jsonb_build_object('active',false,'publishedAt',NULL,
   'version',c.version+1,'reason','LEGACY_NO_PHOTO',
   'status',CASE WHEN c.status='APPROVED' THEN 'DRAFT' ELSE c.status END)
 FROM candidates c JOIN updated u ON u.id=c.id
 RETURNING id
)
INSERT INTO "OutboxEvent"(id,"eventKey","aggregateType","aggregateId","eventType",payload)
SELECT gen_random_uuid(),'catalog:'||gen_random_uuid()::text,'SupplierListing',u.id::text,
 'MASTER_FORCED_OFF',
 jsonb_build_object('listingId',u.id::text,'reason','LEGACY_NO_PHOTO')
FROM updated u;

-- d. Invalid publish terms must not stay visible, partially published,
-- future-dated, or resurrect later. Full legacy picture: APPROVED rows
-- are candidates in EVERY visibility state (visible, active-but-
-- unpublished, published-but-inactive, and fully off), because a fully
-- off APPROVED row with invalid GST/price/unit/photo/tiers still lifts
-- admin locks and re-publishes on the next toggle. Non-APPROVED rows are
-- candidates when active/published (block a covers the rest). A fully
-- off row already audited at its current version is not re-audited, so
-- re-running this block (sliced tests) is idempotent. This block runs
-- BEFORE duplicate collapse: collapsing first could kill the valid
-- duplicate and then force off the invalid canonical row, losing the
-- only sellable offer.
WITH RECURSIVE visible_categories(id) AS (
 SELECT id FROM "Category" WHERE active AND "parentId" IS NULL
 UNION
 SELECT c.id FROM "Category" c
 JOIN visible_categories v ON c."parentId"=v.id WHERE c.active
), candidates AS (
 SELECT l.id,l."supplierId",l."productId",l."unitCode",l.status,l.active,
  l."publishedAt",l.version,
  CASE
   WHEN s.approval<>'APPROVED' OR s."suspendedAt" IS NOT NULL
    THEN 'SUPPLIER_SUSPENDED'
   WHEN NOT p.active OR p."categoryId" NOT IN (SELECT id FROM visible_categories)
     OR (p."familyId" IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM "ProductFamily" f WHERE f.id=p."familyId" AND f.active))
    THEN 'PRODUCT_DEACTIVATED'
   WHEN NOT EXISTS (
     SELECT 1 FROM "ProductGalleryImage" g
     JOIN "CatalogImage" i ON i.id=g."imageId" AND i."reviewStatus"='APPROVED'
     AND i."decodeVerifiedAt" IS NOT NULL
     WHERE g."productId"=l."productId")
    THEN 'LEGACY_NO_PHOTO'
   WHEN NOT EXISTS (SELECT 1 FROM "UnitOfMeasure" u
     WHERE u.code=l."unitCode" AND u.active)
     OR (EXISTS (SELECT 1 FROM "CategoryAllowedUnit" a
       WHERE a."categoryId"=p."categoryId" AND a.active
         AND EXISTS (SELECT 1 FROM "UnitOfMeasure" au
          WHERE au.code=a."unitCode" AND au.active))
      AND NOT EXISTS (SELECT 1 FROM "CategoryAllowedUnit" a
       WHERE a."categoryId"=p."categoryId" AND a.active
         AND a."unitCode"=l."unitCode"))
    THEN 'CATEGORY_UNIT_REMOVED'
   WHEN l."taxRateBps">0 AND NOT (
     s."gstRegistration"='REGULAR' AND s."verifiedAt" IS NOT NULL
     AND s.gstin IS NOT NULL AND s.gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9]Z[A-Z0-9]$')
    THEN 'GST_UNVERIFIED'
   WHEN l."packSize"<=0 OR l."packSize"='Infinity'::numeric OR l."packSize"='NaN'::numeric
     OR l."minOrderQty"<=0 OR l."minOrderQty"='Infinity'::numeric OR l."minOrderQty"='NaN'::numeric
     OR l."stepQty"<=0 OR l."stepQty"='Infinity'::numeric OR l."stepQty"='NaN'::numeric
     OR (l."maxOrderQty" IS NOT NULL
      AND (l."maxOrderQty"<l."minOrderQty"
       OR l."maxOrderQty"='Infinity'::numeric OR l."maxOrderQty"='NaN'::numeric))
    THEN 'INVALID_QUANTITY_TERMS'
   WHEN l."taxRateBps" NOT BETWEEN 0 AND 10000
    THEN 'INVALID_TAX_RATE'
   WHEN l."unitPrice"<=0 OR l."unitPrice"='Infinity'::numeric OR l."unitPrice"='NaN'::numeric
     OR (l."mrpPaise" IS NOT NULL
      AND (l."mrpPaise"<=0 OR l."mrpPaise" < l."unitPrice"*100))
    THEN 'INVALID_PRICE'
   WHEN EXISTS (
     SELECT 1 FROM (
      SELECT t."minQty",t."pricePerUnit",t."effectiveFrom",t."effectiveUntil",
       LAG(t."minQty") OVER w AS prev_min,
       LAG(t."pricePerUnit") OVER w AS prev_price,
       COUNT(*) OVER () AS tier_count
      FROM "SupplierPriceTier" t
      WHERE t."listingId"=l.id
       AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">NOW())
      WINDOW w AS (ORDER BY t."minQty",t."effectiveFrom" DESC,t.id)
     ) x
     WHERE x.tier_count>12 OR x."minQty"<l."minOrderQty"
      OR x."minQty"<=0 OR x."minQty"='Infinity'::numeric OR x."minQty"='NaN'::numeric
      OR x."effectiveFrom">NOW()
      OR (x."effectiveUntil" IS NOT NULL
       AND x."effectiveUntil"<=x."effectiveFrom")
      OR x."pricePerUnit"<=0 OR x."pricePerUnit">l."unitPrice"
      OR x."pricePerUnit"='Infinity'::numeric OR x."pricePerUnit"='NaN'::numeric
      OR (x.prev_min IS NOT NULL
       AND (x."minQty"<=x.prev_min OR x."pricePerUnit">x.prev_price)))
    THEN 'INVALID_PRICE_TIERS'
   ELSE 'LEGACY_PARTIAL_PUBLISH'
  END AS reason
 FROM "SupplierListing" l
 JOIN "Supplier" s ON s.id=l."supplierId"
 JOIN "Product" p ON p.id=l."productId"
 WHERE l."deletedAt" IS NULL
   AND (l.status='APPROVED' OR l.active OR l."publishedAt" IS NOT NULL)
   AND (
    (
    s.approval<>'APPROVED' OR s."suspendedAt" IS NOT NULL
    OR NOT p.active
    OR p."categoryId" NOT IN (SELECT id FROM visible_categories)
    OR (p."familyId" IS NOT NULL AND NOT EXISTS (
     SELECT 1 FROM "ProductFamily" f WHERE f.id=p."familyId" AND f.active))
    OR NOT EXISTS (
     SELECT 1 FROM "ProductGalleryImage" g
     JOIN "CatalogImage" i ON i.id=g."imageId" AND i."reviewStatus"='APPROVED'
     AND i."decodeVerifiedAt" IS NOT NULL
     WHERE g."productId"=l."productId")
    OR NOT EXISTS (SELECT 1 FROM "UnitOfMeasure" u
      WHERE u.code=l."unitCode" AND u.active)
    OR (EXISTS (SELECT 1 FROM "CategoryAllowedUnit" a
       WHERE a."categoryId"=p."categoryId" AND a.active
         AND EXISTS (SELECT 1 FROM "UnitOfMeasure" au
          WHERE au.code=a."unitCode" AND au.active))
     AND NOT EXISTS (SELECT 1 FROM "CategoryAllowedUnit" a
      WHERE a."categoryId"=p."categoryId" AND a.active
        AND a."unitCode"=l."unitCode"))
    OR (l."taxRateBps">0 AND NOT (
     s."gstRegistration"='REGULAR' AND s."verifiedAt" IS NOT NULL
     AND s.gstin IS NOT NULL AND s.gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9]Z[A-Z0-9]$'))
    OR l."taxRateBps" NOT BETWEEN 0 AND 10000
    OR l."packSize"<=0 OR l."packSize"='Infinity'::numeric OR l."packSize"='NaN'::numeric
    OR l."minOrderQty"<=0 OR l."minOrderQty"='Infinity'::numeric OR l."minOrderQty"='NaN'::numeric
    OR l."stepQty"<=0 OR l."stepQty"='Infinity'::numeric OR l."stepQty"='NaN'::numeric
    OR (l."maxOrderQty" IS NOT NULL
     AND (l."maxOrderQty"<l."minOrderQty"
      OR l."maxOrderQty"='Infinity'::numeric OR l."maxOrderQty"='NaN'::numeric))
    OR l."unitPrice"<=0 OR l."unitPrice"='Infinity'::numeric OR l."unitPrice"='NaN'::numeric
    OR (l."mrpPaise" IS NOT NULL
     AND (l."mrpPaise"<=0 OR l."mrpPaise" < l."unitPrice"*100))
    OR EXISTS (
     SELECT 1 FROM (
      SELECT t."minQty",t."pricePerUnit",t."effectiveFrom",t."effectiveUntil",
       LAG(t."minQty") OVER w AS prev_min,
       LAG(t."pricePerUnit") OVER w AS prev_price,
       COUNT(*) OVER () AS tier_count
      FROM "SupplierPriceTier" t
      WHERE t."listingId"=l.id
       AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">NOW())
      WINDOW w AS (ORDER BY t."minQty",t."effectiveFrom" DESC,t.id)
     ) x
     WHERE x.tier_count>12 OR x."minQty"<l."minOrderQty"
      OR x."minQty"<=0 OR x."minQty"='Infinity'::numeric OR x."minQty"='NaN'::numeric
      OR x."effectiveFrom">NOW()
      OR (x."effectiveUntil" IS NOT NULL
       AND x."effectiveUntil"<=x."effectiveFrom")
      OR x."pricePerUnit"<=0 OR x."pricePerUnit">l."unitPrice"
      OR x."pricePerUnit"='Infinity'::numeric OR x."pricePerUnit"='NaN'::numeric
      OR (x.prev_min IS NOT NULL
       AND (x."minQty"<=x.prev_min OR x."pricePerUnit">x.prev_price)))
   )
    OR (l.status='APPROVED' AND (
     (l.active AND l."publishedAt" IS NULL)
     OR (NOT l.active AND l."publishedAt" IS NOT NULL)
     OR l."publishedAt">NOW()))
   )
   AND NOT (
    NOT l.active AND l."publishedAt" IS NULL
    AND EXISTS (SELECT 1 FROM "AuditEvent" ae
     WHERE ae."entityType"='SupplierListing' AND ae."entityId"=l.id::text
      AND ae.action='MASTER_FORCED_OFF'
      AND ae."afterState"->>'version' ~ '^[0-9]+$'
      AND (ae."afterState"->>'version')::int=l.version
      AND ae."afterState"->>'status'='DRAFT'
      AND ae."afterState"->>'reason' IS NOT NULL))
), updated AS (
 UPDATE "SupplierListing" l
 SET active=false,status=CASE WHEN l.status='APPROVED' THEN 'DRAFT' ELSE l.status END,"publishedAt"=NULL,version=l.version+1,"updatedAt"=NOW()
 FROM candidates c WHERE l.id=c.id
 RETURNING l.id,l."supplierId"
), audited AS (
 INSERT INTO "AuditEvent"(id,"actorSupplierId","actorRole",action,"entityType",
  "entityId","beforeState","afterState")
 SELECT gen_random_uuid(),c."supplierId",'SYSTEM_MIGRATION','MASTER_FORCED_OFF','SupplierListing',
  c.id::text,
  jsonb_build_object('status',c.status,'active',c.active,
   'publishedAt',c."publishedAt",'version',c.version,
   'productId',c."productId",'unitCode',c."unitCode"),
  jsonb_build_object('active',false,'publishedAt',NULL,
   'version',c.version+1,'reason',c.reason,
   'status',CASE WHEN c.status='APPROVED' THEN 'DRAFT' ELSE c.status END)
 FROM candidates c JOIN updated u ON u.id=c.id
 RETURNING id
)
INSERT INTO "OutboxEvent"(id,"eventKey","aggregateType","aggregateId","eventType",payload)
SELECT gen_random_uuid(),'catalog:'||gen_random_uuid()::text,'SupplierListing',u.id::text,
 'MASTER_FORCED_OFF',
 jsonb_build_object('listingId',u.id::text,'reason',c.reason)
FROM updated u JOIN candidates c ON c.id=u.id;

-- c. Collapse duplicate offers per supplier+product (all units), AFTER
-- invalid rows are forced off/demoted above. Ranking: sellable terms
-- first (so this block sliced on its own never keeps an invalid
-- canonical row over a valid duplicate), then ON/APPROVED (the
-- aligned duplicate ordering picker/bounded/source/target use),
-- then createdAt,id. Partial (active-but-unpublished or
-- published-but-inactive) and future-published valid duplicates are
-- explicit candidates here and collapse behind a sellable ON row;
-- in the full migration block d has already forced off/demoted
-- partial/future APPROVED rows, and a lone partial row is block d's
-- job, not a duplicate.
WITH RECURSIVE visible_categories(id) AS (
 SELECT id FROM "Category" WHERE active AND "parentId" IS NULL
 UNION
 SELECT c.id FROM "Category" c
 JOIN visible_categories v ON c."parentId"=v.id WHERE c.active
), ranked AS (
 SELECT l.id,l."supplierId",l."productId",l."unitCode",l.status,l.active,
  l."publishedAt",l.version,
  ROW_NUMBER() OVER (PARTITION BY l."supplierId",l."productId"
   ORDER BY (
    s.approval<>'APPROVED' OR s."suspendedAt" IS NOT NULL
    OR NOT p.active
    OR p."categoryId" NOT IN (SELECT id FROM visible_categories)
    OR (p."familyId" IS NOT NULL AND NOT EXISTS (
     SELECT 1 FROM "ProductFamily" f WHERE f.id=p."familyId" AND f.active))
    OR NOT EXISTS (
     SELECT 1 FROM "ProductGalleryImage" g
     JOIN "CatalogImage" i ON i.id=g."imageId" AND i."reviewStatus"='APPROVED'
     AND i."decodeVerifiedAt" IS NOT NULL
     WHERE g."productId"=l."productId")
    OR NOT EXISTS (SELECT 1 FROM "UnitOfMeasure" u
      WHERE u.code=l."unitCode" AND u.active)
    OR (EXISTS (SELECT 1 FROM "CategoryAllowedUnit" a
       WHERE a."categoryId"=p."categoryId" AND a.active
         AND EXISTS (SELECT 1 FROM "UnitOfMeasure" au
          WHERE au.code=a."unitCode" AND au.active))
     AND NOT EXISTS (SELECT 1 FROM "CategoryAllowedUnit" a
      WHERE a."categoryId"=p."categoryId" AND a.active
        AND a."unitCode"=l."unitCode"))
    OR (l."taxRateBps">0 AND NOT (
     s."gstRegistration"='REGULAR' AND s."verifiedAt" IS NOT NULL
     AND s.gstin IS NOT NULL AND s.gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9]Z[A-Z0-9]$'))
    OR l."taxRateBps" NOT BETWEEN 0 AND 10000
    OR l."packSize"<=0 OR l."packSize"='Infinity'::numeric OR l."packSize"='NaN'::numeric
    OR l."minOrderQty"<=0 OR l."minOrderQty"='Infinity'::numeric OR l."minOrderQty"='NaN'::numeric
    OR l."stepQty"<=0 OR l."stepQty"='Infinity'::numeric OR l."stepQty"='NaN'::numeric
    OR (l."maxOrderQty" IS NOT NULL
     AND (l."maxOrderQty"<l."minOrderQty"
      OR l."maxOrderQty"='Infinity'::numeric OR l."maxOrderQty"='NaN'::numeric))
    OR l."unitPrice"<=0 OR l."unitPrice"='Infinity'::numeric OR l."unitPrice"='NaN'::numeric
    OR (l."mrpPaise" IS NOT NULL
     AND (l."mrpPaise"<=0 OR l."mrpPaise" < l."unitPrice"*100))
    OR EXISTS (
     SELECT 1 FROM (
      SELECT t."minQty",t."pricePerUnit",t."effectiveFrom",t."effectiveUntil",
       LAG(t."minQty") OVER w AS prev_min,
       LAG(t."pricePerUnit") OVER w AS prev_price,
       COUNT(*) OVER () AS tier_count
      FROM "SupplierPriceTier" t
      WHERE t."listingId"=l.id
       AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">NOW())
      WINDOW w AS (ORDER BY t."minQty",t."effectiveFrom" DESC,t.id)
     ) x
     WHERE x.tier_count>12 OR x."minQty"<l."minOrderQty"
      OR x."minQty"<=0 OR x."minQty"='Infinity'::numeric OR x."minQty"='NaN'::numeric
      OR x."effectiveFrom">NOW()
      OR (x."effectiveUntil" IS NOT NULL
       AND x."effectiveUntil"<=x."effectiveFrom")
      OR x."pricePerUnit"<=0 OR x."pricePerUnit">l."unitPrice"
      OR x."pricePerUnit"='Infinity'::numeric OR x."pricePerUnit"='NaN'::numeric
      OR (x.prev_min IS NOT NULL
       AND (x."minQty"<=x.prev_min OR x."pricePerUnit">x.prev_price)))
   ) ASC,
    (l.active AND l."publishedAt" IS NOT NULL AND l."publishedAt"<=NOW()) DESC,
    (l.status='APPROVED') DESC,
    l."createdAt",l.id) AS rn
 FROM "SupplierListing" l
 JOIN "Supplier" s ON s.id=l."supplierId"
 JOIN "Product" p ON p.id=l."productId"
 WHERE l."deletedAt" IS NULL AND l.status='APPROVED'
   AND (l.active OR l."publishedAt" IS NOT NULL)
), candidates AS (SELECT * FROM ranked WHERE rn>1), updated AS (
 UPDATE "SupplierListing" l
 SET active=false,status=CASE WHEN l.status='APPROVED' THEN 'DRAFT' ELSE l.status END,"publishedAt"=NULL,version=l.version+1,"updatedAt"=NOW()
 FROM candidates c WHERE l.id=c.id
 RETURNING l.id,l."supplierId"
), audited AS (
 INSERT INTO "AuditEvent"(id,"actorSupplierId","actorRole",action,"entityType",
  "entityId","beforeState","afterState")
 SELECT gen_random_uuid(),c."supplierId",'SYSTEM_MIGRATION','MASTER_FORCED_OFF','SupplierListing',
  c.id::text,
  jsonb_build_object('status',c.status,'active',c.active,
   'publishedAt',c."publishedAt",'version',c.version,
   'productId',c."productId",'unitCode',c."unitCode"),
  jsonb_build_object('active',false,'publishedAt',NULL,
   'version',c.version+1,'reason','DUPLICATE_COLLAPSED','status','DRAFT')
 FROM candidates c JOIN updated u ON u.id=c.id
 RETURNING id
)
INSERT INTO "OutboxEvent"(id,"eventKey","aggregateType","aggregateId","eventType",payload)
SELECT gen_random_uuid(),'catalog:'||gen_random_uuid()::text,'SupplierListing',u.id::text,
 'MASTER_FORCED_OFF',
 jsonb_build_object('listingId',u.id::text,'reason','DUPLICATE_COLLAPSED')
FROM updated u JOIN candidates c ON c.id=u.id;

CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"
 ON "SupplierListing"("supplierId","productId")
 WHERE active AND status='APPROVED' AND "publishedAt" IS NOT NULL
   AND "deletedAt" IS NULL;

COMMIT;
