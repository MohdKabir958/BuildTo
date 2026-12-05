-- Splyzo v1.1: additive category and physical-product-option foundation.
-- Existing category/product/listing identities and old migration checksums stay intact.
BEGIN;
ALTER TABLE "Category" ADD COLUMN "popularOrder" INTEGER,
 ADD COLUMN "imageId" UUID;
ALTER TABLE "Category" ADD CONSTRAINT "Category_imageId_fkey" FOREIGN KEY ("imageId")
 REFERENCES "CatalogImage"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "Category" ADD CONSTRAINT "category_popular_order_nonnegative"
 CHECK ("popularOrder" IS NULL OR "popularOrder">=0);
CREATE INDEX "Category_active_popularOrder_idx" ON "Category"("active","popularOrder");
CREATE INDEX "Category_imageId_idx" ON "Category"("imageId");

CREATE TABLE "CategoryAllowedUnit" (
 "categoryId" UUID NOT NULL,
 "unitCode" VARCHAR(20) NOT NULL,
 "active" BOOLEAN NOT NULL DEFAULT true,
 CONSTRAINT "CategoryAllowedUnit_pkey" PRIMARY KEY ("categoryId","unitCode"),
 CONSTRAINT "CategoryAllowedUnit_categoryId_fkey" FOREIGN KEY ("categoryId")
  REFERENCES "Category"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "CategoryAllowedUnit_unitCode_fkey" FOREIGN KEY ("unitCode")
  REFERENCES "UnitOfMeasure"("code") ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX "CategoryAllowedUnit_unitCode_active_idx" ON "CategoryAllowedUnit"("unitCode","active");

CREATE TABLE "CategoryAttributeDefinition" (
 "categoryId" UUID NOT NULL,
 "key" VARCHAR(80) NOT NULL,
 "label" VARCHAR(160) NOT NULL,
 "valueType" VARCHAR(16) NOT NULL,
 "unitLabel" VARCHAR(40),
 "choices" JSONB,
 "required" BOOLEAN NOT NULL DEFAULT false,
 "active" BOOLEAN NOT NULL DEFAULT true,
 "displayOrder" INTEGER NOT NULL DEFAULT 0,
 CONSTRAINT "CategoryAttributeDefinition_pkey" PRIMARY KEY ("categoryId","key"),
 CONSTRAINT "CategoryAttributeDefinition_categoryId_fkey" FOREIGN KEY ("categoryId")
  REFERENCES "Category"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "category_attribute_definition_valid" CHECK (
  "key" ~ '^[a-z][a-z0-9_]*$' AND length(trim("label"))>0
  AND "valueType" IN ('TEXT','DECIMAL','INTEGER','BOOLEAN','CHOICE')
  AND ("unitLabel" IS NULL OR (length(trim("unitLabel"))>0 AND "valueType" IN ('DECIMAL','INTEGER')))
  AND "displayOrder">=0
  AND CASE WHEN "valueType"='CHOICE' THEN
   CASE WHEN jsonb_typeof("choices")='array' THEN jsonb_array_length("choices")>0
     AND NOT jsonb_path_exists("choices",'$[*] ? (@.type() != "string")')
     AND NOT jsonb_path_exists("choices",'$[*] ? (@ == "")')
   ELSE false END
  ELSE "choices" IS NULL END
 )
);
CREATE INDEX "CategoryAttributeDefinition_categoryId_active_displayOrder_idx"
 ON "CategoryAttributeDefinition"("categoryId","active","displayOrder");

CREATE TABLE "ProductFamily" (
 "id" UUID NOT NULL,
 "code" VARCHAR(80) NOT NULL,
 "name" VARCHAR(240) NOT NULL,
 "categoryId" UUID NOT NULL,
 "brandId" UUID,
 "active" BOOLEAN NOT NULL DEFAULT false,
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 "updatedAt" TIMESTAMPTZ(3) NOT NULL,
 CONSTRAINT "ProductFamily_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "ProductFamily_categoryId_fkey" FOREIGN KEY ("categoryId")
  REFERENCES "Category"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductFamily_brandId_fkey" FOREIGN KEY ("brandId")
  REFERENCES "Brand"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "product_family_identity_valid" CHECK (length(trim("code"))>0 AND length(trim("name"))>0)
);
CREATE UNIQUE INDEX "ProductFamily_code_key" ON "ProductFamily"("code");
CREATE INDEX "ProductFamily_categoryId_active_idx" ON "ProductFamily"("categoryId","active");
CREATE INDEX "ProductFamily_brandId_active_idx" ON "ProductFamily"("brandId","active");

ALTER TABLE "Product" ADD COLUMN "familyId" UUID,
 ADD COLUMN "optionKey" VARCHAR(120), ADD COLUMN "optionLabel" VARCHAR(160),
 ADD COLUMN "netWeightKg" DECIMAL(18,3);
ALTER TABLE "Product" ADD CONSTRAINT "Product_familyId_fkey" FOREIGN KEY ("familyId")
 REFERENCES "ProductFamily"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "Product" ADD CONSTRAINT "product_physical_option_valid" CHECK (
 ("familyId" IS NULL AND "optionKey" IS NULL AND "optionLabel" IS NULL)
 OR ("familyId" IS NOT NULL AND "optionKey" IS NOT NULL AND "optionLabel" IS NOT NULL
  AND "optionKey" ~ '^[a-z0-9][a-z0-9._-]*$' AND length(trim("optionLabel"))>0)
);
ALTER TABLE "Product" ADD CONSTRAINT "product_net_weight_positive"
 CHECK ("netWeightKg" IS NULL OR ("netWeightKg">0 AND "netWeightKg"<'Infinity'::numeric AND "netWeightKg"<>'NaN'::numeric));
CREATE UNIQUE INDEX "Product_familyId_optionKey_key" ON "Product"("familyId","optionKey");

-- Existing category FK prevents orphans; validate pre-existing ancestry and
-- prevent cycles on subsequent inserts/moves. Serial category graph mutations
-- use the same transaction advisory lock; serializable callers retain SSI.
DO $$
BEGIN
 IF EXISTS (
  WITH RECURSIVE ancestry(id,parent_id,visited,cycle) AS (
   SELECT id,"parentId",ARRAY[id],false FROM "Category"
   UNION ALL
   SELECT c.id,c."parentId",a.visited||c.id,c.id=ANY(a.visited)
   FROM ancestry a JOIN "Category" c ON c.id=a.parent_id WHERE NOT a.cycle
  ) SELECT 1 FROM ancestry WHERE cycle
 ) THEN RAISE EXCEPTION 'Existing category graph contains a cycle' USING ERRCODE='23514'; END IF;
END $$;
CREATE FUNCTION buildto_v11_category_acyclic() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW."parentId" IS NOT DISTINCT FROM OLD."parentId" THEN RETURN NEW; END IF;
 -- Repeatable-read snapshots may hide a concurrent graph change; the app uses
 -- SERIALIZABLE with retry, and PostgreSQL default READ COMMITTED is supported.
 IF current_setting('transaction_isolation')='repeatable read' THEN
  RAISE EXCEPTION 'Category graph changes require read committed or serializable' USING ERRCODE='23514';
 END IF;
 PERFORM pg_advisory_xact_lock(541922,1101);
 IF NEW."parentId" IS NULL THEN RETURN NEW; END IF;
 IF NEW."parentId"=NEW.id OR EXISTS (
  WITH RECURSIVE ancestors(id,parent_id) AS (
   SELECT id,"parentId" FROM "Category" WHERE id=NEW."parentId"
   UNION
   SELECT c.id,c."parentId" FROM ancestors a JOIN "Category" c ON c.id=a.parent_id
  ) SELECT 1 FROM ancestors WHERE id=NEW.id
 ) THEN RAISE EXCEPTION 'Category ancestry cannot contain a cycle' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_category_acyclic BEFORE INSERT OR UPDATE OF "parentId" ON "Category"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_category_acyclic();

CREATE FUNCTION buildto_v11_family_identity() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW."categoryId" IS DISTINCT FROM OLD."categoryId" OR NEW."brandId" IS DISTINCT FROM OLD."brandId" THEN
  RAISE EXCEPTION 'Product family category and brand are immutable; create a corrected family' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_family_identity BEFORE UPDATE OF "categoryId","brandId" ON "ProductFamily"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_family_identity();

CREATE FUNCTION buildto_v11_product_option_identity() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE f "ProductFamily"%ROWTYPE;
BEGIN
 IF NEW."familyId" IS NOT NULL THEN
  SELECT * INTO f FROM "ProductFamily" WHERE id=NEW."familyId" FOR SHARE;
  IF f.id IS NULL OR f."categoryId" IS DISTINCT FROM NEW."categoryId" OR f."brandId" IS DISTINCT FROM NEW."brandId" THEN
   RAISE EXCEPTION 'Product option must match its family category and brand' USING ERRCODE='23514';
  END IF;
 END IF;
 IF TG_OP='UPDATE' AND OLD."familyId" IS NOT NULL AND (
  NEW."familyId" IS DISTINCT FROM OLD."familyId" OR NEW."optionKey" IS DISTINCT FROM OLD."optionKey"
 ) AND EXISTS (SELECT 1 FROM "SupplierListing" WHERE "productId"=OLD.id) THEN
  RAISE EXCEPTION 'A listed physical option cannot be reassigned' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_product_option_identity BEFORE INSERT OR UPDATE OF "familyId","optionKey","categoryId","brandId" ON "Product"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_product_option_identity();
COMMIT;
