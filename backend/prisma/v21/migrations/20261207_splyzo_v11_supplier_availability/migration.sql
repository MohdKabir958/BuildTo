-- Add reviewed availability inputs without changing legacy checkout or inventory.
BEGIN;
CREATE FUNCTION buildto_v11_valid_schedule_windows(w JSONB) RETURNS boolean
 LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE slot JSONB; a INTEGER; b INTEGER; previous_end INTEGER := 0;
BEGIN
 IF jsonb_typeof(w) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
 IF jsonb_array_length(w)>24 THEN RETURN false; END IF;
 FOR slot IN SELECT value FROM jsonb_array_elements(w) LOOP
  IF jsonb_typeof(slot) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
  IF jsonb_array_length(slot)<>2 THEN RETURN false; END IF;
  IF jsonb_typeof(slot->0) IS DISTINCT FROM 'number' OR jsonb_typeof(slot->1) IS DISTINCT FROM 'number' THEN RETURN false; END IF;
  IF (slot->>0)!~'^[0-9]{1,4}$' OR (slot->>1)!~'^[0-9]{1,4}$' THEN RETURN false; END IF;
  a:=(slot->>0)::integer; b:=(slot->>1)::integer;
  IF a<previous_end OR a>=b OR b>1440 THEN RETURN false; END IF;
  previous_end:=b;
 END LOOP;
 RETURN true;
END $$;
CREATE FUNCTION buildto_v11_valid_operating_schedule(weekly JSONB, exceptions JSONB) RETURNS boolean
 LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE day JSONB; entry RECORD; parsed DATE;
BEGIN
 IF jsonb_typeof(weekly) IS DISTINCT FROM 'array' OR jsonb_typeof(exceptions) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF jsonb_array_length(weekly)<>7 THEN RETURN false; END IF;
 FOR day IN SELECT value FROM jsonb_array_elements(weekly) LOOP
  IF NOT buildto_v11_valid_schedule_windows(day) THEN RETURN false; END IF;
 END LOOP;
 IF (SELECT count(*) FROM jsonb_object_keys(exceptions))>366 THEN RETURN false; END IF;
 FOR entry IN SELECT key,value FROM jsonb_each(exceptions) LOOP
  IF entry.key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN false; END IF;
  BEGIN parsed:=entry.key::date; EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RETURN false; END;
  IF to_char(parsed,'YYYY-MM-DD')<>entry.key OR NOT buildto_v11_valid_schedule_windows(entry.value) THEN RETURN false; END IF;
 END LOOP;
 RETURN true;
END $$;
CREATE TABLE "SupplierOperatingSchedule" (
 "id" UUID NOT NULL,
 "supplierId" UUID NOT NULL,
 "revision" INTEGER NOT NULL,
 "timezone" VARCHAR(80) NOT NULL,
 "weeklyHours" JSONB NOT NULL,
 "exceptions" JSONB NOT NULL DEFAULT '{}',
 "reviewStatus" VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
 "reviewedByUserId" UUID,
 "reviewedAt" TIMESTAMPTZ(3),
 "effectiveFrom" TIMESTAMPTZ(3),
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 "updatedAt" TIMESTAMPTZ(3) NOT NULL,
 CONSTRAINT "SupplierOperatingSchedule_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "SupplierOperatingSchedule_supplierId_fkey" FOREIGN KEY ("supplierId") REFERENCES "Supplier"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "SupplierOperatingSchedule_reviewedByUserId_fkey" FOREIGN KEY ("reviewedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "supplier_operating_schedule_valid" CHECK (
  "revision">0 AND "timezone"='Asia/Kolkata' AND buildto_v11_valid_operating_schedule("weeklyHours","exceptions")),
 CONSTRAINT "supplier_operating_schedule_review" CHECK (
  ("reviewStatus"='DRAFT' AND "reviewedByUserId" IS NULL AND "reviewedAt" IS NULL AND "effectiveFrom" IS NULL)
  OR ("reviewStatus"='REJECTED' AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "effectiveFrom" IS NULL)
  OR ("reviewStatus"='APPROVED' AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL AND "effectiveFrom" IS NOT NULL AND "effectiveFrom">="reviewedAt")
 )
);
CREATE UNIQUE INDEX "SupplierOperatingSchedule_supplierId_revision_key" ON "SupplierOperatingSchedule"("supplierId","revision");
CREATE UNIQUE INDEX "SupplierOperatingSchedule_supplierId_effectiveFrom_key" ON "SupplierOperatingSchedule"("supplierId","effectiveFrom");
CREATE INDEX "supplier_schedule_review_effective_idx" ON "SupplierOperatingSchedule"("supplierId","reviewStatus","effectiveFrom");
-- Composite FKs ensure the offer and rate belong to the exact same supplier.
CREATE UNIQUE INDEX "SupplierListing_id_supplierId_key" ON "SupplierListing"("id","supplierId");
CREATE UNIQUE INDEX "SupplierDeliveryRate_id_supplierId_key" ON "SupplierDeliveryRate"("id","supplierId");
CREATE TABLE "SupplierOfferDeliverySla" (
 "id" UUID NOT NULL,
 "supplierId" UUID NOT NULL,
 "listingId" UUID NOT NULL,
 "rateId" UUID NOT NULL,
 "revision" INTEGER NOT NULL,
 "saleUnitCode" VARCHAR(20) NOT NULL,
 "packSize" DECIMAL(18,3) NOT NULL,
 "maxQuantity" DECIMAL(18,3) NOT NULL,
 "dispatchMinMinutes" INTEGER NOT NULL,
 "dispatchMaxMinutes" INTEGER NOT NULL,
 "transitMinMinutes" INTEGER NOT NULL,
 "transitMaxMinutes" INTEGER NOT NULL,
 "reviewStatus" VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
 "reviewedByUserId" UUID,
 "reviewedAt" TIMESTAMPTZ(3),
 "validFrom" TIMESTAMPTZ(3) NOT NULL,
 "validUntil" TIMESTAMPTZ(3) NOT NULL,
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 "updatedAt" TIMESTAMPTZ(3) NOT NULL,
 CONSTRAINT "SupplierOfferDeliverySla_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "SupplierOfferDeliverySla_listingId_supplierId_fkey" FOREIGN KEY ("listingId","supplierId") REFERENCES "SupplierListing"("id","supplierId") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "SupplierOfferDeliverySla_rateId_supplierId_fkey" FOREIGN KEY ("rateId","supplierId") REFERENCES "SupplierDeliveryRate"("id","supplierId") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "SupplierOfferDeliverySla_reviewedByUserId_fkey" FOREIGN KEY ("reviewedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "supplier_offer_sla_valid" CHECK (
  "revision">0 AND length(trim("saleUnitCode"))>0 AND "packSize">0 AND "packSize"<>'NaN'::numeric
  AND "maxQuantity">0 AND "maxQuantity"<>'NaN'::numeric
  AND "dispatchMinMinutes">=0 AND "dispatchMaxMinutes">="dispatchMinMinutes" AND "dispatchMaxMinutes"<=43200
  AND "transitMinMinutes">=0 AND "transitMaxMinutes">="transitMinMinutes" AND "transitMaxMinutes"<=43200
  AND "dispatchMaxMinutes"+"transitMaxMinutes">0 AND "validUntil">"validFrom"),
 CONSTRAINT "supplier_offer_sla_review" CHECK (
  ("reviewStatus"='DRAFT' AND "reviewedByUserId" IS NULL AND "reviewedAt" IS NULL)
  OR ("reviewStatus" IN ('APPROVED','REJECTED') AND "reviewedByUserId" IS NOT NULL AND "reviewedAt" IS NOT NULL)
 )
);
CREATE UNIQUE INDEX "SupplierOfferDeliverySla_listingId_rateId_revision_key" ON "SupplierOfferDeliverySla"("listingId","rateId","revision");
CREATE INDEX "supplier_offer_sla_review_valid_idx" ON "SupplierOfferDeliverySla"("listingId","rateId","reviewStatus","validFrom");

-- Reviewed records are retained as history. A new version is needed to change
-- them. Admin authorization and effective version selection are API duties.
CREATE FUNCTION buildto_v11_reviewed_availability_immutable() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF OLD."reviewStatus"<>'DRAFT' THEN
  RAISE EXCEPTION 'Reviewed availability version is immutable' USING ERRCODE='23514';
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW."supplierId" IS DISTINCT FROM OLD."supplierId" OR NEW.revision IS DISTINCT FROM OLD.revision THEN
  RAISE EXCEPTION 'Availability version identity is immutable' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_operating_schedule_review_lock BEFORE UPDATE OR DELETE ON "SupplierOperatingSchedule"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_reviewed_availability_immutable();
CREATE TRIGGER buildto_v11_offer_sla_review_lock BEFORE UPDATE OR DELETE ON "SupplierOfferDeliverySla"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_reviewed_availability_immutable();
CREATE FUNCTION buildto_v11_offer_sla_unit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW."listingId" IS DISTINCT FROM OLD."listingId" OR NEW."rateId" IS DISTINCT FROM OLD."rateId" THEN
   RAISE EXCEPTION 'Delivery SLA offer and rate identity is immutable' USING ERRCODE='23514';
  END IF;
 END IF;
 IF NOT EXISTS (SELECT 1 FROM "SupplierListing" WHERE id=NEW."listingId" AND "supplierId"=NEW."supplierId"
                AND "unitCode"=NEW."saleUnitCode" AND "packSize"=NEW."packSize") THEN
  RAISE EXCEPTION 'Delivery SLA must match the listing and selling unit' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_offer_sla_unit_guard BEFORE INSERT OR UPDATE ON "SupplierOfferDeliverySla"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_offer_sla_unit_guard();
COMMIT;
