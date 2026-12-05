-- Preserve the physical product promised by a listing, even if it is retired.
-- Additive follow-up: do not edit the previously reviewed foundation migration.
BEGIN;
ALTER TABLE "Product" ADD COLUMN "physicalIdentityLocked" BOOLEAN NOT NULL DEFAULT false;
-- Backfill any products listed before this migration, including inactive,
-- draft and soft-deleted offers. No change to prices, orders or product identity.
UPDATE "Product" p SET "physicalIdentityLocked"=true
 WHERE EXISTS (SELECT 1 FROM "SupplierListing" l WHERE l."productId"=p.id);

CREATE FUNCTION buildto_v11_product_physical_lock() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF OLD."physicalIdentityLocked" AND (
   NEW."physicalIdentityLocked" IS DISTINCT FROM OLD."physicalIdentityLocked"
   OR NEW."netWeightKg" IS DISTINCT FROM OLD."netWeightKg"
   OR NEW."familyId" IS DISTINCT FROM OLD."familyId"
   OR NEW."optionKey" IS DISTINCT FROM OLD."optionKey"
   OR NEW."optionLabel" IS DISTINCT FROM OLD."optionLabel"
   OR NEW."categoryId" IS DISTINCT FROM OLD."categoryId"
   OR NEW."brandId" IS DISTINCT FROM OLD."brandId"
 ) THEN
   RAISE EXCEPTION 'Listed physical product identity is immutable; create a new product option and listing' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_product_physical_lock BEFORE UPDATE OF
 "physicalIdentityLocked","netWeightKg","familyId","optionKey","optionLabel","categoryId","brandId" ON "Product"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_product_physical_lock();

-- An actual update to the product row on the first listing serializes with
-- concurrent product edits; a check that only queried existing listings could
-- miss an uncommitted insert. The flag is intentionally never cleared.
CREATE FUNCTION buildto_v11_listing_physical_lock() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW."productId" IS DISTINCT FROM OLD."productId" THEN
   RAISE EXCEPTION 'Listing physical product cannot be reassigned; create a new listing' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
 END IF;
 UPDATE "Product" SET "physicalIdentityLocked"=true
  WHERE id=NEW."productId" AND NOT "physicalIdentityLocked";
 -- The existing foreign key still rejects a nonexistent product.
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_listing_physical_lock BEFORE INSERT OR UPDATE OF "productId" ON "SupplierListing"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_listing_physical_lock();
COMMIT;
