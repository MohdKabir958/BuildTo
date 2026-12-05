-- Reviewed return/exchange terms, immutable order snapshots; no policy seeded.
BEGIN;
CREATE TABLE "ReturnPolicyVersion" (
 "id" UUID NOT NULL,
 "scopeKey" VARCHAR(80) NOT NULL,
 "scope" VARCHAR(16) NOT NULL,
 "categoryId" UUID,
 "listingId" UUID,
 "platformVersionId" UUID,
 "version" INTEGER NOT NULL,
 "title" VARCHAR(160) NOT NULL,
 "returnsAllowed" BOOLEAN NOT NULL,
 "exchangeAllowed" BOOLEAN NOT NULL,
 "windowDays" INTEGER,
 "conditions" VARCHAR(4000) NOT NULL,
 "exclusions" VARCHAR(4000) NOT NULL,
 "supportInstructions" VARCHAR(1000) NOT NULL,
 "reviewStatus" VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
 "reviewedByUserId" UUID,
 "reviewedAt" TIMESTAMPTZ(3),
 "effectiveFrom" TIMESTAMPTZ(3),
 "revokedByUserId" UUID,
 "revokedAt" TIMESTAMPTZ(3),
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 "updatedAt" TIMESTAMPTZ(3) NOT NULL,
 CONSTRAINT "ReturnPolicyVersion_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "ReturnPolicyVersion_categoryId_fkey" FOREIGN KEY ("categoryId") REFERENCES "Category"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ReturnPolicyVersion_listingId_fkey" FOREIGN KEY ("listingId") REFERENCES "SupplierListing"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ReturnPolicyVersion_platformVersionId_fkey" FOREIGN KEY ("platformVersionId") REFERENCES "ReturnPolicyVersion"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ReturnPolicyVersion_reviewedByUserId_fkey" FOREIGN KEY ("reviewedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ReturnPolicyVersion_revokedByUserId_fkey" FOREIGN KEY ("revokedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "return_policy_scope_valid" CHECK (
  ("scope"='PLATFORM' AND "scopeKey"='PLATFORM' AND "categoryId" IS NULL AND "listingId" IS NULL AND "platformVersionId" IS NULL)
  OR ("scope"='CATEGORY' AND "categoryId" IS NOT NULL AND "scopeKey"='CATEGORY:'||"categoryId"::text AND "listingId" IS NULL AND "platformVersionId" IS NOT NULL AND "platformVersionId"<>id)
  OR ("scope"='LISTING' AND "listingId" IS NOT NULL AND "scopeKey"='LISTING:'||"listingId"::text AND "categoryId" IS NULL AND "platformVersionId" IS NOT NULL AND "platformVersionId"<>id)),
 CONSTRAINT "return_policy_terms_valid" CHECK ("version">0 AND length(trim(title))>0 AND length(trim(conditions))>0 AND length(trim(exclusions))>0 AND length(trim("supportInstructions"))>0
  AND (("returnsAllowed" OR "exchangeAllowed") AND "windowDays" IS NOT NULL AND "windowDays">=0 OR (NOT "returnsAllowed" AND NOT "exchangeAllowed") AND "windowDays" IS NULL)),
 CONSTRAINT "return_policy_review_valid" CHECK (
  ("reviewStatus"='DRAFT' AND "reviewedByUserId" IS NULL AND "reviewedAt" IS NULL AND "effectiveFrom" IS NULL AND "revokedByUserId" IS NULL AND "revokedAt" IS NULL)
  OR ("reviewStatus"='REJECTED' AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "effectiveFrom" IS NULL AND "revokedByUserId" IS NULL AND "revokedAt" IS NULL)
  OR ("reviewStatus"='APPROVED' AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "effectiveFrom" IS NOT NULL AND "effectiveFrom">="reviewedAt" AND "revokedByUserId" IS NULL AND "revokedAt" IS NULL)
  OR ("reviewStatus"='REVOKED' AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "effectiveFrom" IS NOT NULL AND "effectiveFrom">="reviewedAt" AND "revokedByUserId" IS NOT NULL AND "revokedAt">="reviewedAt"))
);
CREATE UNIQUE INDEX "ReturnPolicyVersion_scopeKey_version_key" ON "ReturnPolicyVersion"("scopeKey","version");
CREATE UNIQUE INDEX "ReturnPolicyVersion_scopeKey_effectiveFrom_key" ON "ReturnPolicyVersion"("scopeKey","effectiveFrom");
CREATE INDEX "ReturnPolicyVersion_scopeKey_reviewStatus_effectiveFrom_idx" ON "ReturnPolicyVersion"("scopeKey","reviewStatus","effectiveFrom");
ALTER TABLE "SupplierOrderItem" ADD COLUMN "returnPolicyVersionId" UUID, ADD COLUMN "returnPolicySnapshot" JSONB;
ALTER TABLE "SupplierOrderItem" ADD CONSTRAINT "SupplierOrderItem_returnPolicyVersionId_fkey" FOREIGN KEY ("returnPolicyVersionId") REFERENCES "ReturnPolicyVersion"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "SupplierOrderItem" ADD CONSTRAINT "order_return_policy_snapshot_pair" CHECK (("returnPolicyVersionId" IS NULL AND "returnPolicySnapshot" IS NULL) OR ("returnPolicyVersionId" IS NOT NULL AND "returnPolicySnapshot" IS NOT NULL AND jsonb_typeof("returnPolicySnapshot")='object'));
CREATE INDEX "SupplierOrderItem_returnPolicyVersionId_idx" ON "SupplierOrderItem"("returnPolicyVersionId");

CREATE FUNCTION buildto_v11_return_policy_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='DELETE' THEN
  IF OLD."reviewStatus"<>'DRAFT' THEN RAISE EXCEPTION 'Reviewed return policy history must be retained' USING ERRCODE='23514'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='INSERT' AND NEW."reviewStatus"<>'DRAFT' THEN RAISE EXCEPTION 'Policy must begin as draft' USING ERRCODE='23514'; END IF;
 IF TG_OP='UPDATE' THEN
  IF ROW(NEW.id,NEW."scopeKey",NEW.scope,NEW."categoryId",NEW."listingId",NEW.version) IS DISTINCT FROM ROW(OLD.id,OLD."scopeKey",OLD.scope,OLD."categoryId",OLD."listingId",OLD.version)
  THEN RAISE EXCEPTION 'Policy version identity is immutable' USING ERRCODE='23514'; END IF;
  IF OLD."reviewStatus"<>'DRAFT' THEN
   IF OLD."reviewStatus"<>'APPROVED' OR NEW."reviewStatus"<>'REVOKED' OR
    (to_jsonb(NEW)-ARRAY['reviewStatus','revokedByUserId','revokedAt','updatedAt']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['reviewStatus','revokedByUserId','revokedAt','updatedAt'])
   THEN RAISE EXCEPTION 'Reviewed return policy terms are immutable' USING ERRCODE='23514'; END IF;
   IF NOT EXISTS (SELECT 1 FROM "AdminMembership" WHERE "userId"=NEW."revokedByUserId" AND active AND "revokedAt" IS NULL AND role IN ('OWNER','OPERATIONS'))
   THEN RAISE EXCEPTION 'Policy revocation requires authorized admin' USING ERRCODE='23514'; END IF;
   RETURN NEW;
  END IF;
  IF NEW."reviewStatus" NOT IN ('DRAFT','APPROVED','REJECTED') THEN RAISE EXCEPTION 'Invalid policy status transition' USING ERRCODE='23514'; END IF;
 END IF;
 IF NEW."reviewStatus" IN ('APPROVED','REJECTED') AND NOT EXISTS (SELECT 1 FROM "AdminMembership" WHERE "userId"=NEW."reviewedByUserId" AND active AND "revokedAt" IS NULL AND role IN ('OWNER','OPERATIONS'))
 THEN RAISE EXCEPTION 'Policy review requires authorized admin' USING ERRCODE='23514'; END IF;
 IF NEW."reviewStatus"='APPROVED' AND NEW.scope<>'PLATFORM' THEN
  IF NOT EXISTS (SELECT 1 FROM "ReturnPolicyVersion" WHERE id=NEW."platformVersionId" AND scope='PLATFORM' AND "reviewStatus"='APPROVED' AND "effectiveFrom"<=NEW."effectiveFrom")
  THEN RAISE EXCEPTION 'Override requires approved effective platform policy' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_return_policy_guard BEFORE INSERT OR UPDATE OR DELETE ON "ReturnPolicyVersion" FOR EACH ROW EXECUTE FUNCTION buildto_v11_return_policy_guard();

-- Resolve at an explicit time for a specific listing. Newest effective platform
-- version is the root. Only overrides reviewed against that root apply.
-- A missing valid policy stays NULL; never infer a promise.
CREATE FUNCTION buildto_v11_resolve_return_policy(listing UUID,at_time TIMESTAMPTZ) RETURNS UUID
 LANGUAGE sql STABLE AS $$
 WITH RECURSIVE root AS (
  SELECT id FROM "ReturnPolicyVersion" WHERE scope='PLATFORM' AND "effectiveFrom"<=at_time
   AND ("reviewStatus"='APPROVED' OR ("reviewStatus"='REVOKED' AND "revokedAt">at_time))
  ORDER BY "effectiveFrom" DESC,id LIMIT 1
 ), ancestors AS (
  SELECT c.id,c."parentId",0 AS depth FROM "SupplierListing" l JOIN "Product" p ON p.id=l."productId" JOIN "Category" c ON c.id=p."categoryId" WHERE l.id=listing
  UNION ALL SELECT c.id,c."parentId",a.depth+1 FROM ancestors a JOIN "Category" c ON c.id=a."parentId"
 ), choices AS (
  SELECT p.id,0 AS precedence,p."effectiveFrom" FROM "ReturnPolicyVersion" p JOIN root r ON r.id=p."platformVersionId"
   WHERE p.scope='LISTING' AND p."listingId"=listing AND p."effectiveFrom"<=at_time AND (p."reviewStatus"='APPROVED' OR (p."reviewStatus"='REVOKED' AND p."revokedAt">at_time))
  UNION ALL
  SELECT p.id,a.depth+1,p."effectiveFrom" FROM "ReturnPolicyVersion" p JOIN ancestors a ON a.id=p."categoryId" JOIN root r ON r.id=p."platformVersionId"
   WHERE p.scope='CATEGORY' AND p."effectiveFrom"<=at_time AND (p."reviewStatus"='APPROVED' OR (p."reviewStatus"='REVOKED' AND p."revokedAt">at_time))
 )
 SELECT COALESCE((SELECT id FROM choices ORDER BY precedence,"effectiveFrom" DESC,id LIMIT 1),(SELECT id FROM root))
$$;
CREATE FUNCTION buildto_v11_order_return_policy_snapshot() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE p "ReturnPolicyVersion"%ROWTYPE; resolved UUID; placed TIMESTAMPTZ; snapshot JSONB;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW."returnPolicyVersionId" IS DISTINCT FROM OLD."returnPolicyVersionId" OR NEW."returnPolicySnapshot" IS DISTINCT FROM OLD."returnPolicySnapshot"
  THEN RAISE EXCEPTION 'Order return policy snapshot is immutable' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 -- Leave legacy and RFQ flows untouched until API integration. New v1.1
 -- checkout must explicitly resolve and provide the reviewed policy version.
 IF NEW."returnPolicyVersionId" IS NULL THEN RETURN NEW; END IF;
 SELECT o."placedAt" INTO placed FROM "SupplierOrder" s JOIN "PurchaseOrder" o ON o.id=s."purchaseOrderId" WHERE s.id=NEW."supplierOrderId";
 resolved:=buildto_v11_resolve_return_policy(NEW."listingId",placed);
 IF resolved IS DISTINCT FROM NEW."returnPolicyVersionId" THEN RAISE EXCEPTION 'Order policy does not match selected offer and effective policy' USING ERRCODE='23514'; END IF;
 SELECT * INTO p FROM "ReturnPolicyVersion" WHERE id=resolved;
 snapshot:=jsonb_build_object('id',p.id,'scope',p.scope,'version',p.version,'platformVersionId',p."platformVersionId",'title',p.title,'returnsAllowed',p."returnsAllowed",'exchangeAllowed',p."exchangeAllowed",'windowDays',p."windowDays",'conditions',p.conditions,'exclusions',p.exclusions,'supportInstructions',p."supportInstructions",'effectiveFrom',p."effectiveFrom");
 IF NEW."returnPolicySnapshot" IS NOT NULL AND NEW."returnPolicySnapshot" IS DISTINCT FROM snapshot THEN RAISE EXCEPTION 'Order policy snapshot must match reviewed terms' USING ERRCODE='23514'; END IF;
 NEW."returnPolicySnapshot":=snapshot;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_order_return_policy_snapshot BEFORE INSERT OR UPDATE OF "returnPolicyVersionId","returnPolicySnapshot" ON "SupplierOrderItem" FOR EACH ROW EXECUTE FUNCTION buildto_v11_order_return_policy_snapshot();
COMMIT;
