-- Splyzo Batch 9 (Neo PR145): master-catalog invariants.
-- 1. Sourcing requests record which supplier asked (originSupplierId);
--    customerId stays the acting user, assignedSupplierId stays the admin's
--    later assignment decision. The three identities are never conflated.
-- 2. Legacy listings that must not be customer-visible are forced OFF
--    (active=false, publishedAt=null, version bumped) with an audit row and
--    outbox event per listing, instead of staying visible until toggled:
--    a. non-APPROVED rows that are somehow active/published,
--    b. APPROVED rows whose master product has no approved gallery photo,
--    c. duplicate visible rows for one supplier+product (any unit); the
--       oldest (createdAt,id) stays as the canonical offer,
--    d. rows whose publish terms are no longer valid: supplier not
--       approved/suspended, master product/category/family inactive,
--       selling unit inactive or not allowed in the category, taxable
--       rate without a verified regular GST registration, or a
--       non-positive price / MRP below the selling price. Leaving any of
--       these merely read-hidden would let it resurrect untouched when
--       the supplier/unit/GST state flips back.
--    Cart lines and order snapshots are untouched: history is preserved,
--    a cart line on a forced-off listing reads unavailable at checkout.
-- 3. A partial unique index then makes one-visible-offer-per
--    supplier+product a database invariant, not just application logic.
-- Rollback: drop the index/column; forced-off listings stay off until the
-- supplier re-toggles them (audit rows explain why). No data is deleted.
BEGIN;

ALTER TABLE "ProductSourcingRequest" ADD COLUMN "originSupplierId" UUID;
ALTER TABLE "ProductSourcingRequest"
 ADD CONSTRAINT "ProductSourcingRequest_originSupplierId_fkey"
 FOREIGN KEY ("originSupplierId") REFERENCES "Supplier"("id")
 ON DELETE RESTRICT ON UPDATE CASCADE;
CREATE INDEX "ProductSourcingRequest_originSupplierId_status_idx"
 ON "ProductSourcingRequest"("originSupplierId","status");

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
    WHERE g."productId"=l."productId")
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
   'version',c.version+1,'reason','LEGACY_NO_PHOTO')
 FROM candidates c JOIN updated u ON u.id=c.id
 RETURNING id
)
INSERT INTO "OutboxEvent"(id,"eventKey","aggregateType","aggregateId","eventType",payload)
SELECT gen_random_uuid(),'catalog:'||gen_random_uuid()::text,'SupplierListing',u.id::text,
 'MASTER_FORCED_OFF',
 jsonb_build_object('listingId',u.id::text,'reason','LEGACY_NO_PHOTO')
FROM updated u;

-- c. Collapse duplicate visible offers per supplier+product (all units).
WITH ranked AS (
 SELECT l.id,l."supplierId",l."productId",l."unitCode",l.status,l.active,
  l."publishedAt",l.version,
  ROW_NUMBER() OVER (PARTITION BY l."supplierId",l."productId"
   ORDER BY l."createdAt",l.id) AS rn
 FROM "SupplierListing" l
 WHERE l."deletedAt" IS NULL AND l.active AND l.status='APPROVED'
   AND l."publishedAt" IS NOT NULL
), candidates AS (SELECT * FROM ranked WHERE rn>1), updated AS (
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
   'version',c.version+1,'reason','DUPLICATE_COLLAPSED')
 FROM candidates c JOIN updated u ON u.id=c.id
 RETURNING id
)
INSERT INTO "OutboxEvent"(id,"eventKey","aggregateType","aggregateId","eventType",payload)
SELECT gen_random_uuid(),'catalog:'||gen_random_uuid()::text,'SupplierListing',u.id::text,
 'MASTER_FORCED_OFF',
 jsonb_build_object('listingId',u.id::text,'reason','DUPLICATE_COLLAPSED')
FROM updated u;

-- d. Invalid publish terms must not stay visible or resurrect later.
WITH RECURSIVE visible_categories(id) AS (
 SELECT id FROM "Category" WHERE active AND "parentId" IS NULL
 UNION ALL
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
   ELSE 'INVALID_PRICE'
  END AS reason
 FROM "SupplierListing" l
 JOIN "Supplier" s ON s.id=l."supplierId"
 JOIN "Product" p ON p.id=l."productId"
 WHERE l."deletedAt" IS NULL AND (l.active OR l."publishedAt" IS NOT NULL)
   AND (
    s.approval<>'APPROVED' OR s."suspendedAt" IS NOT NULL
    OR NOT p.active
    OR p."categoryId" NOT IN (SELECT id FROM visible_categories)
    OR (p."familyId" IS NOT NULL AND NOT EXISTS (
     SELECT 1 FROM "ProductFamily" f WHERE f.id=p."familyId" AND f.active))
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
    OR l."unitPrice"<=0
    OR (l."mrpPaise" IS NOT NULL
     AND (l."mrpPaise"<=0 OR l."mrpPaise" < l."unitPrice"*100))
   )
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
   'version',c.version+1,'reason',c.reason)
 FROM candidates c JOIN updated u ON u.id=c.id
 RETURNING id
)
INSERT INTO "OutboxEvent"(id,"eventKey","aggregateType","aggregateId","eventType",payload)
SELECT gen_random_uuid(),'catalog:'||gen_random_uuid()::text,'SupplierListing',u.id::text,
 'MASTER_FORCED_OFF',
 jsonb_build_object('listingId',u.id::text,'reason',c.reason)
FROM updated u JOIN candidates c ON c.id=u.id;

CREATE UNIQUE INDEX "SupplierListing_one_visible_offer_per_product"
 ON "SupplierListing"("supplierId","productId")
 WHERE active AND status='APPROVED' AND "publishedAt" IS NOT NULL
   AND "deletedAt" IS NULL;

COMMIT;
