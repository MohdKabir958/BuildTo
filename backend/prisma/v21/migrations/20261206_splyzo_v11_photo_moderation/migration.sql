-- Fail closed: all previously unreviewed photos, including legacy uploads,
-- start private. Admin review is required; do not infer approval from a URL.
BEGIN;
ALTER TABLE "CatalogImage" ADD COLUMN "reviewStatus" VARCHAR(16) NOT NULL DEFAULT 'DRAFT',
 ADD COLUMN "proposedProductId" UUID;
ALTER TABLE "CatalogImage" ADD CONSTRAINT "CatalogImage_proposedProductId_fkey"
 FOREIGN KEY ("proposedProductId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "CatalogImage" ADD CONSTRAINT "catalog_image_review_status_valid"
 CHECK ("reviewStatus" IN ('DRAFT','APPROVED','REJECTED'));
ALTER TABLE "MediaAsset" ADD COLUMN "catalogReviewStatus" VARCHAR(16) NOT NULL DEFAULT 'DRAFT';
ALTER TABLE "MediaAsset" ADD CONSTRAINT "media_catalog_review_status_valid"
 CHECK ("catalogReviewStatus" IN ('DRAFT','APPROVED','REJECTED')
 AND ("catalogReviewStatus"<>'APPROVED' OR ("purpose"='CATALOG_IMAGE' AND "productId" IS NOT NULL)));
-- Provenance must not be transferable after upload.
CREATE FUNCTION buildto_v11_catalog_photo_provenance_immutable() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW."uploadedByUserId" IS DISTINCT FROM OLD."uploadedByUserId"
 OR NEW."uploadedBySupplierId" IS DISTINCT FROM OLD."uploadedBySupplierId" THEN
  RAISE EXCEPTION 'Photo upload provenance is immutable' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_catalog_photo_provenance_immutable BEFORE UPDATE OF
 "uploadedByUserId","uploadedBySupplierId" ON "CatalogImage"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_catalog_photo_provenance_immutable();
COMMIT;
