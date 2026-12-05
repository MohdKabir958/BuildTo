-- Curated home sections and reviewed listing-specific daily deals.
BEGIN;
CREATE TABLE "HomeFeaturedPlacement" (
 "id" UUID NOT NULL,
 "productId" UUID NOT NULL,
 "areaId" UUID,
 "displayOrder" INTEGER NOT NULL,
 "startsAt" TIMESTAMPTZ(3),
 "endsAt" TIMESTAMPTZ(3),
 "active" BOOLEAN NOT NULL DEFAULT false,
 "reviewedByUserId" UUID,
 "reviewedAt" TIMESTAMPTZ(3),
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 "updatedAt" TIMESTAMPTZ(3) NOT NULL,
 CONSTRAINT "HomeFeaturedPlacement_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "HomeFeaturedPlacement_productId_fkey" FOREIGN KEY ("productId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "HomeFeaturedPlacement_areaId_fkey" FOREIGN KEY ("areaId") REFERENCES "ServiceArea"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "HomeFeaturedPlacement_reviewedByUserId_fkey" FOREIGN KEY ("reviewedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "featured_placement_valid" CHECK ("displayOrder">=0 AND ("startsAt" IS NULL OR "endsAt" IS NULL OR "startsAt"<"endsAt") AND (("reviewedByUserId" IS NULL)=("reviewedAt" IS NULL)) AND (NOT active OR "reviewedByUserId" IS NOT NULL))
);
CREATE INDEX "HomeFeaturedPlacement_active_areaId_displayOrder_idx" ON "HomeFeaturedPlacement"("active","areaId","displayOrder");
CREATE INDEX "HomeFeaturedPlacement_productId_active_idx" ON "HomeFeaturedPlacement"("productId","active");

CREATE TABLE "ListingDailyDeal" (
 "id" UUID NOT NULL,
 "listingId" UUID NOT NULL,
 "areaId" UUID,
 "saleUnitCode" VARCHAR(20) NOT NULL,
 "packSize" DECIMAL(18,3) NOT NULL,
 "taxRateBps" INTEGER NOT NULL,
 "taxInclusive" BOOLEAN NOT NULL,
 "referencePrice" DECIMAL(18,4) NOT NULL,
 "dealPrice" DECIMAL(18,4) NOT NULL,
 "maxOrderQty" DECIMAL(18,3) NOT NULL,
 "globalQtyLimit" DECIMAL(18,3),
 "perCustomerQtyLimit" DECIMAL(18,3),
 "startsAt" TIMESTAMPTZ(3) NOT NULL,
 "endsAt" TIMESTAMPTZ(3) NOT NULL,
 "reviewStatus" VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
 "reviewedByUserId" UUID,
 "reviewedAt" TIMESTAMPTZ(3),
 "revokedByUserId" UUID,
 "revokedAt" TIMESTAMPTZ(3),
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 "updatedAt" TIMESTAMPTZ(3) NOT NULL,
 CONSTRAINT "ListingDailyDeal_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "ListingDailyDeal_listingId_fkey" FOREIGN KEY ("listingId") REFERENCES "SupplierListing"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ListingDailyDeal_areaId_fkey" FOREIGN KEY ("areaId") REFERENCES "ServiceArea"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ListingDailyDeal_reviewedByUserId_fkey" FOREIGN KEY ("reviewedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ListingDailyDeal_revokedByUserId_fkey" FOREIGN KEY ("revokedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "listing_daily_deal_prices_valid" CHECK (
 "referencePrice">"dealPrice" AND "dealPrice">0 AND "referencePrice"<'Infinity'::numeric
 AND "packSize">0 AND "packSize"<'Infinity'::numeric AND "maxOrderQty">0 AND "maxOrderQty"<'Infinity'::numeric
 AND ("globalQtyLimit" IS NULL OR ("globalQtyLimit">="maxOrderQty" AND "globalQtyLimit"<'Infinity'::numeric))
 AND ("perCustomerQtyLimit" IS NULL OR ("perCustomerQtyLimit">="maxOrderQty" AND "perCustomerQtyLimit"<'Infinity'::numeric))
 AND "taxRateBps" BETWEEN 0 AND 10000 AND length(trim("saleUnitCode"))>0),
 CONSTRAINT "listing_daily_deal_ist_window" CHECK ("startsAt"<"endsAt" AND ("endsAt" AT TIME ZONE 'Asia/Kolkata') <= date_trunc('day',"startsAt" AT TIME ZONE 'Asia/Kolkata')+interval '1 day'),
 CONSTRAINT "listing_daily_deal_review_valid" CHECK (
 ("reviewStatus"='DRAFT' AND "reviewedByUserId" IS NULL AND "reviewedAt" IS NULL AND "revokedByUserId" IS NULL AND "revokedAt" IS NULL)
 OR ("reviewStatus" IN ('APPROVED','REJECTED') AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "revokedByUserId" IS NULL AND "revokedAt" IS NULL)
 OR ("reviewStatus"='REVOKED' AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "revokedByUserId" IS NOT NULL AND "revokedAt">="reviewedAt"))
);
CREATE UNIQUE INDEX "ListingDailyDeal_id_listingId_key" ON "ListingDailyDeal"("id","listingId");
CREATE INDEX "ListingDailyDeal_reviewStatus_startsAt_endsAt_idx" ON "ListingDailyDeal"("reviewStatus","startsAt","endsAt");
CREATE INDEX "ListingDailyDeal_listingId_reviewStatus_idx" ON "ListingDailyDeal"("listingId","reviewStatus");
ALTER TABLE "SupplierOrderItem" ADD COLUMN "dailyDealId" UUID;
ALTER TABLE "SupplierOrderItem" ADD CONSTRAINT "SupplierOrderItem_dailyDealId_listingId_fkey" FOREIGN KEY ("dailyDealId","listingId") REFERENCES "ListingDailyDeal"("id","listingId") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "SupplierOrderItem" ADD CONSTRAINT "order_line_daily_deal_listing_required" CHECK ("dailyDealId" IS NULL OR "listingId" IS NOT NULL);
CREATE INDEX "SupplierOrderItem_dailyDealId_idx" ON "SupplierOrderItem"("dailyDealId");

CREATE FUNCTION buildto_v11_featured_placement_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.active AND (
 NOT EXISTS (SELECT 1 FROM "AdminMembership" WHERE "userId"=NEW."reviewedByUserId" AND active AND "revokedAt" IS NULL AND role IN ('OWNER','OPERATIONS'))
 OR NOT EXISTS (SELECT 1 FROM "Product" p JOIN "Category" c ON c.id=p."categoryId" WHERE p.id=NEW."productId" AND p.active AND c.active)
 OR (NEW."areaId" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "ServiceArea" WHERE id=NEW."areaId" AND active))
 ) THEN RAISE EXCEPTION 'Active featured placement needs eligible catalog and admin review' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_featured_placement_guard BEFORE INSERT OR UPDATE ON "HomeFeaturedPlacement" FOR EACH ROW EXECUTE FUNCTION buildto_v11_featured_placement_guard();

CREATE FUNCTION buildto_v11_daily_deal_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='DELETE' THEN
  IF OLD."reviewStatus"<>'DRAFT' THEN RAISE EXCEPTION 'Reviewed deal history must be retained' USING ERRCODE='23514'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='INSERT' AND NEW."reviewStatus"<>'DRAFT' THEN RAISE EXCEPTION 'Deal must begin as a draft' USING ERRCODE='23514'; END IF;
 IF TG_OP='UPDATE' THEN
  IF NEW.id<>OLD.id OR NEW."listingId"<>OLD."listingId" THEN RAISE EXCEPTION 'Deal identity is immutable' USING ERRCODE='23514'; END IF;
  IF OLD."reviewStatus"<>'DRAFT' THEN
   IF OLD."reviewStatus"<>'APPROVED' OR NEW."reviewStatus"<>'REVOKED' OR
    (to_jsonb(NEW)-ARRAY['reviewStatus','revokedByUserId','revokedAt','updatedAt']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['reviewStatus','revokedByUserId','revokedAt','updatedAt'])
   THEN RAISE EXCEPTION 'Reviewed deal economics and history are immutable' USING ERRCODE='23514'; END IF;
   IF NOT EXISTS (SELECT 1 FROM "AdminMembership" WHERE "userId"=NEW."revokedByUserId" AND active AND "revokedAt" IS NULL AND role IN ('OWNER','OPERATIONS'))
   THEN RAISE EXCEPTION 'Deal revocation requires authorized review' USING ERRCODE='23514'; END IF;
   RETURN NEW;
  END IF;
  IF NEW."reviewStatus" NOT IN ('DRAFT','APPROVED','REJECTED') THEN RAISE EXCEPTION 'Invalid deal transition' USING ERRCODE='23514'; END IF;
 END IF;
 IF NEW."reviewStatus" IN ('APPROVED','REJECTED') AND NOT EXISTS (SELECT 1 FROM "AdminMembership" WHERE "userId"=NEW."reviewedByUserId" AND active AND "revokedAt" IS NULL AND role IN ('OWNER','OPERATIONS'))
 THEN RAISE EXCEPTION 'Deal needs authorized review' USING ERRCODE='23514'; END IF;
 IF NEW."reviewStatus"='APPROVED' THEN
  IF NOT EXISTS (SELECT 1 FROM "SupplierListing" l JOIN "Supplier" s ON s.id=l."supplierId" JOIN "Product" p ON p.id=l."productId" JOIN "Category" c ON c.id=p."categoryId"
   WHERE l.id=NEW."listingId" AND l.active AND l.status='APPROVED' AND l."deletedAt" IS NULL AND s.approval='APPROVED' AND s."suspendedAt" IS NULL AND p.active AND c.active
   AND l."unitCode"=NEW."saleUnitCode" AND l."packSize"=NEW."packSize" AND l."unitPrice"=NEW."referencePrice" AND l."taxRateBps"=NEW."taxRateBps" AND l."taxInclusive"=NEW."taxInclusive"
   AND NEW."maxOrderQty">=l."minOrderQty" AND (l."maxOrderQty" IS NULL OR NEW."maxOrderQty"<=l."maxOrderQty")
   AND mod(NEW."maxOrderQty"-l."minOrderQty",l."stepQty")=0
   AND NOT EXISTS (SELECT 1 FROM "SupplierPriceTier" t WHERE t."listingId"=l.id AND t.active AND t."effectiveFrom"<NEW."endsAt" AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">NEW."startsAt"))
   AND (NEW."areaId" IS NULL OR EXISTS (SELECT 1 FROM "SupplierServiceArea" a JOIN "ServiceArea" ar ON ar.id=a."areaId" WHERE a."supplierId"=s.id AND a."areaId"=NEW."areaId" AND a.active AND ar.active)))
  THEN RAISE EXCEPTION 'Deal reference must match an eligible exact listing and price basis' USING ERRCODE='23514'; END IF;
  -- Serialize overlapping approvals on the same listing, including global/scoped overlap.
  PERFORM id FROM "SupplierListing" WHERE id=NEW."listingId" FOR UPDATE;
  IF EXISTS (SELECT 1 FROM "ListingDailyDeal" d WHERE d.id<>NEW.id AND d."listingId"=NEW."listingId" AND d."reviewStatus"='APPROVED'
   AND d."startsAt"<NEW."endsAt" AND d."endsAt">NEW."startsAt" AND (d."areaId" IS NULL OR NEW."areaId" IS NULL OR d."areaId"=NEW."areaId"))
  THEN RAISE EXCEPTION 'Overlapping approved deals are not allowed' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_daily_deal_guard BEFORE INSERT OR UPDATE OR DELETE ON "ListingDailyDeal" FOR EACH ROW EXECUTE FUNCTION buildto_v11_daily_deal_guard();

-- Explicit deal snapshot linkage cannot be added, replaced or removed after ordering.
CREATE FUNCTION buildto_v11_order_deal_lock() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW."dailyDealId" IS DISTINCT FROM OLD."dailyDealId" THEN RAISE EXCEPTION 'Order deal identity is immutable' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_order_deal_lock BEFORE UPDATE OF "dailyDealId" ON "SupplierOrderItem" FOR EACH ROW EXECUTE FUNCTION buildto_v11_order_deal_lock();
COMMIT;
