BEGIN;
CREATE TABLE "CheckoutDeliveryConfirmation" (
 "id" UUID NOT NULL,
 "quoteId" UUID NOT NULL,
 "supplierId" UUID NOT NULL,
 "confirmedByUserId" UUID NOT NULL,
 "confirmedAt" TIMESTAMPTZ(3) NOT NULL,
 "deliveryFrom" TIMESTAMPTZ(3) NOT NULL,
 "deliveryUntil" TIMESTAMPTZ(3) NOT NULL,
 "revokedByUserId" UUID,
 "revokedAt" TIMESTAMPTZ(3),
 CONSTRAINT "CheckoutDeliveryConfirmation_pkey" PRIMARY KEY ("id"),
 CONSTRAINT "CheckoutDeliveryConfirmation_quoteId_fkey" FOREIGN KEY ("quoteId") REFERENCES "CheckoutQuote"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "CheckoutDeliveryConfirmation_supplierId_fkey" FOREIGN KEY ("supplierId") REFERENCES "Supplier"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "CheckoutDeliveryConfirmation_confirmedByUserId_fkey" FOREIGN KEY ("confirmedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "CheckoutDeliveryConfirmation_revokedByUserId_fkey" FOREIGN KEY ("revokedByUserId") REFERENCES "User"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "checkout_delivery_confirmation_valid" CHECK ("confirmedAt"<="deliveryFrom" AND "deliveryFrom"<"deliveryUntil" AND (("revokedAt" IS NULL AND "revokedByUserId" IS NULL) OR ("revokedAt">="confirmedAt" AND "revokedByUserId" IS NOT NULL)))
);
CREATE UNIQUE INDEX "CheckoutDeliveryConfirmation_quoteId_supplierId_key" ON "CheckoutDeliveryConfirmation"("quoteId","supplierId");
CREATE INDEX "CheckoutDeliveryConfirmation_supplierId_confirmedAt_idx" ON "CheckoutDeliveryConfirmation"("supplierId","confirmedAt");
ALTER TABLE "SupplierOrder" ADD COLUMN "deliveryConfirmationId" UUID, ADD COLUMN "deliveryConfirmationSnapshot" JSONB;
CREATE UNIQUE INDEX "SupplierOrder_deliveryConfirmationId_key" ON "SupplierOrder"("deliveryConfirmationId");
ALTER TABLE "SupplierOrder" ADD CONSTRAINT "SupplierOrder_deliveryConfirmationId_fkey" FOREIGN KEY ("deliveryConfirmationId") REFERENCES "CheckoutDeliveryConfirmation"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "SupplierOrder" ADD CONSTRAINT "supplier_order_delivery_confirmation_pair" CHECK (("deliveryConfirmationId" IS NULL)=("deliveryConfirmationSnapshot" IS NULL));

CREATE FUNCTION buildto_v11_checkout_delivery_confirmation_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE q "CheckoutQuote"%ROWTYPE; actor UUID;
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION 'Delivery confirmation history must be retained' USING ERRCODE='23514'; END IF;
 SELECT * INTO q FROM "CheckoutQuote" WHERE id=NEW."quoteId" FOR UPDATE;
 IF NOT FOUND OR q.status<>'OPEN' OR q."expiresAt"<=clock_timestamp() OR q."quoteSnapshot"->>'deliveryConfirmationRequired' IS DISTINCT FROM 'true'
 OR NOT COALESCE(q."quoteSnapshot"->'suppliers' @> jsonb_build_array(jsonb_build_object('supplierId',NEW."supplierId"::text)),false)
 THEN RAISE EXCEPTION 'Confirmation requires an open exact supplier checkout' USING ERRCODE='23514'; END IF;
 IF TG_OP='UPDATE' THEN
  IF OLD."revokedAt" IS NOT NULL OR NEW."revokedAt" IS NULL OR
   (to_jsonb(NEW)-ARRAY['revokedAt','revokedByUserId']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['revokedAt','revokedByUserId'])
  THEN RAISE EXCEPTION 'Delivery commitment is immutable; revoke and request a new quote' USING ERRCODE='23514'; END IF;
  actor:=NEW."revokedByUserId";
 ELSE
  IF NEW."revokedAt" IS NOT NULL OR NEW."confirmedAt">=q."expiresAt" OR NEW."deliveryFrom"<NEW."confirmedAt"
  THEN RAISE EXCEPTION 'Invalid delivery confirmation time' USING ERRCODE='23514'; END IF;
  actor:=NEW."confirmedByUserId";
 END IF;
 IF NOT EXISTS (SELECT 1 FROM "SupplierMember" m JOIN "Supplier" s ON s.id=m."supplierId" JOIN "User" u ON u.id=m."userId" WHERE m."supplierId"=NEW."supplierId" AND m."userId"=actor AND m.active AND m."revokedAt" IS NULL AND m.role IN ('OWNER','MANAGER','FULFILLMENT') AND s.approval='APPROVED' AND s."suspendedAt" IS NULL AND u.status='ACTIVE' AND u."deletedAt" IS NULL)
 THEN RAISE EXCEPTION 'Delivery confirmation needs active supplier permission' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_checkout_delivery_confirmation_guard BEFORE INSERT OR UPDATE OR DELETE ON "CheckoutDeliveryConfirmation" FOR EACH ROW EXECUTE FUNCTION buildto_v11_checkout_delivery_confirmation_guard();

CREATE FUNCTION buildto_v11_supplier_order_delivery_confirmation_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE c "CheckoutDeliveryConfirmation"%ROWTYPE; q "CheckoutQuote"%ROWTYPE; p "PurchaseOrder"%ROWTYPE;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW."deliveryConfirmationId" IS DISTINCT FROM OLD."deliveryConfirmationId" OR NEW."deliveryConfirmationSnapshot" IS DISTINCT FROM OLD."deliveryConfirmationSnapshot"
  THEN RAISE EXCEPTION 'Order delivery commitment is immutable' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 SELECT * INTO p FROM "PurchaseOrder" WHERE id=NEW."purchaseOrderId";
 IF p."checkoutQuoteId" IS NOT NULL THEN SELECT * INTO q FROM "CheckoutQuote" WHERE id=p."checkoutQuoteId"; END IF;
 IF NEW."deliveryConfirmationId" IS NULL THEN
  IF NEW."deliveryConfirmationSnapshot" IS NOT NULL OR q."quoteSnapshot"->>'deliveryConfirmationRequired'='true'
  THEN RAISE EXCEPTION 'Confirmed delivery is required for this checkout' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 SELECT * INTO c FROM "CheckoutDeliveryConfirmation" WHERE id=NEW."deliveryConfirmationId" FOR SHARE;
 IF NOT FOUND OR p."checkoutQuoteId" IS DISTINCT FROM c."quoteId" OR NEW."supplierId"<>c."supplierId" OR c."revokedAt" IS NOT NULL OR c."confirmedAt">p."placedAt" OR c."deliveryFrom"<p."placedAt" OR q."expiresAt"<=p."placedAt" OR NEW."deliveryConfirmationSnapshot" IS NOT NULL
 THEN RAISE EXCEPTION 'Order needs matching current accepted delivery proof' USING ERRCODE='23514'; END IF;
 NEW."deliveryConfirmationSnapshot":=jsonb_build_object('id',c.id,'confirmedAt',c."confirmedAt",'deliveryFrom',c."deliveryFrom",'deliveryUntil',c."deliveryUntil");
 RETURN NEW;
END $$;
CREATE TRIGGER buildto_v11_supplier_order_delivery_confirmation_guard BEFORE INSERT OR UPDATE OF "deliveryConfirmationId","deliveryConfirmationSnapshot" ON "SupplierOrder" FOR EACH ROW EXECUTE FUNCTION buildto_v11_supplier_order_delivery_confirmation_guard();
COMMIT;
