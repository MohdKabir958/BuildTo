-- Dedicated sourcing lifecycle, no public product creation or private data sharing.
BEGIN;
CREATE TABLE "ProductSourcingRequest" (
 "id" UUID NOT NULL,
 "publicNumber" VARCHAR(60) NOT NULL,
 "customerId" UUID NOT NULL,
 "requestKey" VARCHAR(180) NOT NULL,
 "requestHash" VARCHAR(64) NOT NULL,
 "categoryId" UUID,
 "searchContext" VARCHAR(240),
 "materialName" VARCHAR(240) NOT NULL,
 "brandText" VARCHAR(160),
 "sizeText" VARCHAR(160),
 "quantityText" VARCHAR(100),
 "notes" VARCHAR(2000),
 "status" VARCHAR(20) NOT NULL DEFAULT 'NEW',
 "assignedAdminId" UUID,
 "assignedSupplierId" UUID,
 "sourcedProductId" UUID,
 "duplicateOfId" UUID,
 "resolutionNote" VARCHAR(1000),
 "lastActorId" UUID NOT NULL,
 "version" INTEGER NOT NULL DEFAULT 0,
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 "updatedAt" TIMESTAMPTZ(3) NOT NULL,
 CONSTRAINT "ProductSourcingRequest_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "ProductSourcingRequest_customerId_fkey" FOREIGN KEY ("customerId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductSourcingRequest_lastActorId_fkey" FOREIGN KEY ("lastActorId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductSourcingRequest_assignedAdminId_fkey" FOREIGN KEY ("assignedAdminId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductSourcingRequest_assignedSupplierId_fkey" FOREIGN KEY ("assignedSupplierId") REFERENCES "Supplier"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductSourcingRequest_categoryId_fkey" FOREIGN KEY ("categoryId") REFERENCES "Category"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductSourcingRequest_sourcedProductId_fkey" FOREIGN KEY ("sourcedProductId") REFERENCES "Product"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductSourcingRequest_duplicateOfId_fkey" FOREIGN KEY ("duplicateOfId") REFERENCES "ProductSourcingRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "sourcing_request_input_valid" CHECK (length(trim("materialName"))>=2 AND length(trim("requestKey"))>0 AND "requestHash"~'^[0-9a-f]{64}$' AND "publicNumber"~'^SRC-[A-Z0-9]+$' AND "version">=0),
 CONSTRAINT "sourcing_request_status_valid" CHECK (
  ("status"='NEW' AND "assignedAdminId" IS NULL AND "assignedSupplierId" IS NULL AND "sourcedProductId" IS NULL AND "duplicateOfId" IS NULL AND "resolutionNote" IS NULL)
  OR ("status"='UNDER_REVIEW' AND "assignedAdminId" IS NOT NULL AND "sourcedProductId" IS NULL AND "duplicateOfId" IS NULL AND "resolutionNote" IS NULL)
  OR ("status"='SOURCED' AND "assignedAdminId" IS NOT NULL AND "sourcedProductId" IS NOT NULL AND "duplicateOfId" IS NULL)
  OR ("status"='DECLINED' AND "assignedAdminId" IS NOT NULL AND "sourcedProductId" IS NULL AND "duplicateOfId" IS NULL AND coalesce(length(trim("resolutionNote")),0)>0)
  OR ("status"='DUPLICATE' AND "assignedAdminId" IS NOT NULL AND "sourcedProductId" IS NULL AND "duplicateOfId" IS NOT NULL AND "duplicateOfId"<>id)
 )
);
CREATE UNIQUE INDEX "ProductSourcingRequest_publicNumber_key" ON "ProductSourcingRequest"("publicNumber");
CREATE UNIQUE INDEX "ProductSourcingRequest_customerId_requestKey_key" ON "ProductSourcingRequest"("customerId","requestKey");
CREATE INDEX "ProductSourcingRequest_customerId_createdAt_idx" ON "ProductSourcingRequest"("customerId","createdAt");
CREATE INDEX "ProductSourcingRequest_status_createdAt_idx" ON "ProductSourcingRequest"("status","createdAt");
CREATE INDEX "ProductSourcingRequest_assignedSupplierId_status_idx" ON "ProductSourcingRequest"("assignedSupplierId","status");
CREATE INDEX "ProductSourcingRequest_assignedAdminId_status_idx" ON "ProductSourcingRequest"("assignedAdminId","status");
CREATE TABLE "ProductSourcingHistory" (
 "requestId" UUID NOT NULL,
 "version" INTEGER NOT NULL,
 "actorId" UUID NOT NULL,
 "status" VARCHAR(20) NOT NULL,
 "assignedAdminId" UUID,
 "assignedSupplierId" UUID,
 "sourcedProductId" UUID,
 "duplicateOfId" UUID,
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 CONSTRAINT "ProductSourcingHistory_pkey" PRIMARY KEY ("requestId","version"),
 CONSTRAINT "ProductSourcingHistory_requestId_fkey" FOREIGN KEY ("requestId") REFERENCES "ProductSourcingRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "ProductSourcingHistory_actorId_fkey" FOREIGN KEY ("actorId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE
);
-- Business state and immutable submitted context are enforced even outside the API.
-- The authenticated API must derive customer/actor IDs and enforce tenant scope.
CREATE FUNCTION buildto_v11_sourcing_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'Sourcing history must be retained' USING ERRCODE='23514'; END IF;
 IF TG_OP='INSERT' THEN
  IF NEW."status"<>'NEW' OR NEW.version<>0 OR NEW."lastActorId"<>NEW."customerId" THEN
   RAISE EXCEPTION 'Sourcing request must start with its customer' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
 END IF;
 IF ROW(NEW.id,NEW."publicNumber",NEW."customerId",NEW."requestKey",NEW."requestHash",NEW."categoryId",NEW."searchContext",NEW."materialName",NEW."brandText",NEW."sizeText",NEW."quantityText",NEW.notes,NEW."createdAt")
 IS DISTINCT FROM ROW(OLD.id,OLD."publicNumber",OLD."customerId",OLD."requestKey",OLD."requestHash",OLD."categoryId",OLD."searchContext",OLD."materialName",OLD."brandText",OLD."sizeText",OLD."quantityText",OLD.notes,OLD."createdAt") THEN
  RAISE EXCEPTION 'Submitted sourcing ownership and context are immutable' USING ERRCODE='23514';
 END IF;
 IF NEW.version<>OLD.version+1 OR NOT (
 (OLD.status='NEW' AND NEW.status='UNDER_REVIEW') OR
 (OLD.status='UNDER_REVIEW' AND NEW.status IN ('UNDER_REVIEW','SOURCED','DECLINED','DUPLICATE'))
 ) THEN RAISE EXCEPTION 'Invalid sourcing transition or version' USING ERRCODE='23514'; END IF;
 IF NOT EXISTS (SELECT 1 FROM "AdminMembership" WHERE "userId"=NEW."lastActorId" AND active AND "revokedAt" IS NULL AND role IN ('OWNER','CATALOG'))
 OR NOT EXISTS (SELECT 1 FROM "AdminMembership" WHERE "userId"=NEW."assignedAdminId" AND active AND "revokedAt" IS NULL AND role IN ('OWNER','CATALOG')) THEN
  RAISE EXCEPTION 'Sourcing workflow requires catalog administrators' USING ERRCODE='23514';
 END IF;
 IF NEW."assignedSupplierId" IS NOT NULL AND NEW."assignedSupplierId" IS DISTINCT FROM OLD."assignedSupplierId" AND NOT EXISTS (
  SELECT 1 FROM "Supplier" WHERE id=NEW."assignedSupplierId" AND approval='APPROVED' AND "suspendedAt" IS NULL
 ) THEN RAISE EXCEPTION 'Supplier assignment unavailable' USING ERRCODE='23514'; END IF;
 IF NEW.status='SOURCED' AND NOT EXISTS (SELECT 1 FROM "Product" p JOIN "Category" c ON c.id=p."categoryId" WHERE p.id=NEW."sourcedProductId" AND p.active AND c.active) THEN
  RAISE EXCEPTION 'Sourced product must be active in an active category' USING ERRCODE='23514';
 END IF;
 -- Link duplicates to an already resolved canonical request, not a duplicate chain.
 IF NEW.status='DUPLICATE' AND NOT EXISTS (SELECT 1 FROM "ProductSourcingRequest" WHERE id=NEW."duplicateOfId" AND status IN ('SOURCED','DECLINED')) THEN
  RAISE EXCEPTION 'Duplicate target must be a resolved canonical request' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_sourcing_guard BEFORE INSERT OR UPDATE OR DELETE ON "ProductSourcingRequest"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_sourcing_guard();
CREATE FUNCTION buildto_v11_sourcing_history_write() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO "ProductSourcingHistory" ("requestId","version","actorId","status","assignedAdminId","assignedSupplierId","sourcedProductId","duplicateOfId")
 VALUES (NEW.id,NEW.version,NEW."lastActorId",NEW.status,NEW."assignedAdminId",NEW."assignedSupplierId",NEW."sourcedProductId",NEW."duplicateOfId");
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_sourcing_history_write AFTER INSERT OR UPDATE ON "ProductSourcingRequest"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_sourcing_history_write();
CREATE FUNCTION buildto_v11_sourcing_history_guard() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP<>'INSERT' OR pg_trigger_depth()<>2 THEN
  RAISE EXCEPTION 'Sourcing history is generated by lifecycle changes and is append-only' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_sourcing_history_guard BEFORE INSERT OR UPDATE OR DELETE ON "ProductSourcingHistory"
 FOR EACH ROW EXECUTE FUNCTION buildto_v11_sourcing_history_guard();
COMMIT;
