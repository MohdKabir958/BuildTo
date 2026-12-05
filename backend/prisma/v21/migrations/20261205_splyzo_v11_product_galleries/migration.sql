-- Canonical product galleries use existing CatalogImage bytes, never evidence.
-- Legacy imageUrl and object-key MediaAsset rows remain intact for compatibility.
BEGIN;
ALTER TABLE "CatalogImage" ADD COLUMN "uploadedByUserId" UUID,
 ADD COLUMN "uploadedBySupplierId" UUID;
ALTER TABLE "CatalogImage" ADD CONSTRAINT "CatalogImage_uploadedByUserId_fkey"
 FOREIGN KEY ("uploadedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "CatalogImage" ADD CONSTRAINT "CatalogImage_uploadedBySupplierId_fkey"
 FOREIGN KEY ("uploadedBySupplierId") REFERENCES "Supplier"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "CatalogImage" ADD CONSTRAINT "catalog_image_supplier_uploader_required"
 CHECK ("uploadedBySupplierId" IS NULL OR "uploadedByUserId" IS NOT NULL);

CREATE TABLE "ProductGalleryImage" (
 "productId" UUID NOT NULL,
 "imageId" UUID NOT NULL,
 "position" INTEGER NOT NULL,
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 CONSTRAINT "ProductGalleryImage_pkey" PRIMARY KEY ("productId","imageId"),
 CONSTRAINT "ProductGalleryImage_productId_fkey"
  FOREIGN KEY ("productId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductGalleryImage_imageId_fkey"
  FOREIGN KEY ("imageId") REFERENCES "CatalogImage"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "product_gallery_position_range" CHECK ("position">=0 AND "position"<12)
);
CREATE UNIQUE INDEX "ProductGalleryImage_productId_position_key" ON "ProductGalleryImage"("productId","position");
CREATE INDEX "ProductGalleryImage_imageId_idx" ON "ProductGalleryImage"("imageId");

-- Backfill only a genuine existing byte-backed cover, without parsing arbitrary
-- URLs as UUIDs or promoting unverified legacy MediaAsset object keys.
INSERT INTO "ProductGalleryImage" ("productId","imageId","position")
 SELECT p.id,i.id,0 FROM "Product" p JOIN "CatalogImage" i
 ON p."imageUrl"='/api/v2/catalog/images/'||i.id::text;

-- A blob can be detached from one product without affecting other products or
-- category covers. Existing string-only cover references also block deletion.
CREATE FUNCTION buildto_v11_catalog_image_legacy_delete_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF EXISTS (SELECT 1 FROM "Product" WHERE "imageUrl"='/api/v2/catalog/images/'||OLD.id::text) THEN
  RAISE EXCEPTION 'Catalog image is still referenced by a legacy product cover' USING ERRCODE='23514';
 END IF;
 RETURN OLD;
END $$;
CREATE TRIGGER buildto_v11_catalog_image_legacy_delete_guard BEFORE DELETE ON "CatalogImage"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_catalog_image_legacy_delete_guard();
COMMIT;
