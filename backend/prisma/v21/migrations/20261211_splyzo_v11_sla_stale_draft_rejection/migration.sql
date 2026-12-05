-- Retain and reject obsolete draft terms without permitting approval or silent edits.
BEGIN;
CREATE OR REPLACE FUNCTION buildto_v11_offer_sla_unit_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW."listingId" IS DISTINCT FROM OLD."listingId" OR NEW."rateId" IS DISTINCT FROM OLD."rateId" THEN
   RAISE EXCEPTION 'Delivery SLA offer and rate identity is immutable' USING ERRCODE='23514';
  END IF;
  IF OLD."reviewStatus"='DRAFT' AND NEW."reviewStatus"='REJECTED' THEN
   IF (to_jsonb(NEW)-ARRAY['reviewStatus','reviewedByUserId','reviewedAt','updatedAt']) IS DISTINCT FROM
      (to_jsonb(OLD)-ARRAY['reviewStatus','reviewedByUserId','reviewedAt','updatedAt']) THEN
    RAISE EXCEPTION 'Rejecting a delivery SLA must preserve submitted terms' USING ERRCODE='23514';
   END IF;
   RETURN NEW;
  END IF;
 END IF;
 IF NOT EXISTS (SELECT 1 FROM "SupplierListing" WHERE id=NEW."listingId" AND "supplierId"=NEW."supplierId"
                AND "unitCode"=NEW."saleUnitCode" AND "packSize"=NEW."packSize") THEN
  RAISE EXCEPTION 'Delivery SLA must match the listing and selling unit' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
COMMIT;
