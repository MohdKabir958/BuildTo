-- A08: reconcile only an existing provider-processed replacement; never initiate one.
-- Preserve every previously associated reference for the lifetime of the refund.
BEGIN;
CREATE TABLE "RefundProviderReference" (
 "providerRef" VARCHAR(180) NOT NULL,
 "refundId" UUID NOT NULL,
 "supersedesRef" VARCHAR(180),
 "reviewerId" UUID,
 "reviewNote" VARCHAR(500),
 "createdAt" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
 CONSTRAINT "RefundProviderReference_pkey" PRIMARY KEY ("providerRef"),
 CONSTRAINT "RefundProviderReference_refundId_fkey" FOREIGN KEY ("refundId") REFERENCES "RefundRequest"("id") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "RefundProviderReference_supersedesRef_fkey" FOREIGN KEY ("supersedesRef") REFERENCES "RefundProviderReference"("providerRef") ON DELETE RESTRICT ON UPDATE CASCADE,
 CONSTRAINT "RefundProviderReference_evidence_check" CHECK (("supersedesRef" IS NULL AND "reviewerId" IS NULL AND "reviewNote" IS NULL) OR
 ("supersedesRef" IS NOT NULL AND "supersedesRef"<>"providerRef" AND "reviewerId" IS NOT NULL AND "reviewNote" IS NOT NULL AND length(trim("reviewNote"))>=12))
);
CREATE INDEX "RefundProviderReference_refundId_idx" ON "RefundProviderReference"("refundId");
CREATE UNIQUE INDEX "RefundProviderReference_supersedesRef_key" ON "RefundProviderReference"("supersedesRef");
INSERT INTO "RefundProviderReference"("providerRef","refundId")
 SELECT "providerRefundRef",id FROM "RefundRequest" WHERE "providerRefundRef" IS NOT NULL;
CREATE FUNCTION buildto_check_refund_reference_insert() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW."supersedesRef" IS NOT NULL THEN
  IF NOT EXISTS(
   SELECT 1 FROM "RefundRequest" r JOIN "RefundProviderReference" AS prior_ref ON prior_ref."providerRef"=NEW."supersedesRef" AND prior_ref."refundId"=r.id
   WHERE r.id=NEW."refundId" AND r.status='MANUAL_REVIEW' AND r."providerRefundRef"=prior_ref."providerRef" AND r."approvedById" IS NOT NULL
  ) THEN RAISE EXCEPTION 'Recovery evidence must refer to current failed refund association' USING ERRCODE='23514'; END IF;
 ELSE
  IF NOT EXISTS(SELECT 1 FROM "RefundRequest" r WHERE r.id=NEW."refundId" AND r."providerRefundRef"=NEW."providerRef")
  THEN RAISE EXCEPTION 'Initial provider evidence must match its refund' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END; $$;
CREATE TRIGGER buildto_refund_reference_insert BEFORE INSERT ON "RefundProviderReference"
 FOR EACH ROW EXECUTE FUNCTION buildto_check_refund_reference_insert();
CREATE FUNCTION buildto_immutable_refund_reference() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'Refund provider reference evidence is append-only' USING ERRCODE='23514'; END; $$;
CREATE TRIGGER buildto_refund_reference_immutable BEFORE UPDATE OR DELETE ON "RefundProviderReference"
 FOR EACH ROW EXECUTE FUNCTION buildto_immutable_refund_reference();
CREATE FUNCTION buildto_register_refund_reference() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW."providerRefundRef" IS NOT NULL THEN
  INSERT INTO "RefundProviderReference"("providerRef","refundId")
   VALUES(NEW."providerRefundRef",NEW.id) ON CONFLICT ("providerRef") DO NOTHING;
  IF NOT EXISTS(SELECT 1 FROM "RefundProviderReference" WHERE "providerRef"=NEW."providerRefundRef" AND "refundId"=NEW.id)
   THEN RAISE EXCEPTION 'Provider refund reference already belongs to another refund' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END; $$;
CREATE TRIGGER buildto_refund_reference_register AFTER UPDATE OF "providerRefundRef" ON "RefundRequest"
 FOR EACH ROW EXECUTE FUNCTION buildto_register_refund_reference();
CREATE OR REPLACE FUNCTION buildto_guard_return_refund() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE parent_id uuid; return_status "ReturnStatus";
BEGIN
 IF NEW."returnRequestId" IS NULL THEN
  RAISE EXCEPTION 'New V2.1 refunds require an immutable return link' USING ERRCODE='23514';
 END IF;
 SELECT s."purchaseOrderId",r."status" INTO parent_id,return_status
 FROM "ReturnRequest" r JOIN "SupplierOrder" s ON s.id=r."supplierOrderId"
 WHERE r.id=NEW."returnRequestId";
 IF parent_id IS DISTINCT FROM NEW."purchaseOrderId" OR return_status IS DISTINCT FROM 'RECEIVED' THEN
  RAISE EXCEPTION 'Refund belongs to received return and purchase order' USING ERRCODE='23514';
 END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.status<>'REQUESTED' OR NEW."providerRefundRef" IS NOT NULL OR
    NEW."approvedById" IS NOT NULL OR NEW."completedAt" IS NOT NULL THEN
   RAISE EXCEPTION 'Refund must begin as unapproved request' USING ERRCODE='23514';
  END IF;
 ELSE
  IF NEW."returnRequestId" IS DISTINCT FROM OLD."returnRequestId"
    OR NEW."paymentAttemptId" IS DISTINCT FROM OLD."paymentAttemptId"
    OR NEW."purchaseOrderId" IS DISTINCT FROM OLD."purchaseOrderId"
    OR NEW."amountPaise" IS DISTINCT FROM OLD."amountPaise"
    OR NEW."reason" IS DISTINCT FROM OLD."reason"
    OR NEW."requestKey" IS DISTINCT FROM OLD."requestKey" THEN
   RAISE EXCEPTION 'Refund contractual ownership, amount and key are immutable' USING ERRCODE='23514';
  END IF;
  IF OLD.status='SUCCEEDED' AND NEW IS DISTINCT FROM OLD THEN
   RAISE EXCEPTION 'Verified refund is immutable' USING ERRCODE='23514';
  END IF;
  IF OLD."providerRefundRef" IS NOT NULL AND NEW."providerRefundRef" IS DISTINCT FROM OLD."providerRefundRef" THEN
   IF OLD.status<>'MANUAL_REVIEW' OR NEW.status<>'SUCCEEDED' OR NEW."providerRefundRef" IS NULL OR NOT EXISTS(
    SELECT 1 FROM "RefundProviderReference" ref WHERE ref."providerRef"=NEW."providerRefundRef"
     AND ref."refundId"=NEW.id AND ref."supersedesRef"=OLD."providerRefundRef"
     AND ref."reviewNote" IS NOT NULL AND ref."reviewerId" IS NOT NULL
   ) THEN RAISE EXCEPTION 'Refund provider identity is immutable without verified recovery evidence' USING ERRCODE='23514'; END IF;
  END IF;
  IF OLD.status='REQUESTED' AND NEW.status NOT IN ('REQUESTED','APPROVED','REJECTED') OR
    OLD.status='APPROVED' AND NEW.status NOT IN ('APPROVED','PROCESSING','SUCCEEDED','MANUAL_REVIEW') OR
    OLD.status='PROCESSING' AND NEW.status NOT IN ('PROCESSING','SUCCEEDED','MANUAL_REVIEW') OR
    OLD.status IN ('REJECTED','FAILED') AND NEW.status<>OLD.status OR
    OLD.status='MANUAL_REVIEW' AND NEW.status NOT IN ('MANUAL_REVIEW','PROCESSING','SUCCEEDED') THEN
   RAISE EXCEPTION 'Invalid refund status transition' USING ERRCODE='23514';
  END IF;
  IF OLD.status='MANUAL_REVIEW' AND NEW.status<>OLD.status THEN
   IF OLD."providerRefundRef" IS NULL OR NEW."providerRefundRef" IS NULL
      OR OLD."approvedById" IS NULL OR NEW."approvedById" IS DISTINCT FROM OLD."approvedById"
      OR NEW."approvedAt" IS DISTINCT FROM OLD."approvedAt" THEN
    RAISE EXCEPTION 'Manual refund recovery requires same approved provider reference' USING ERRCODE='23514';
   END IF;
   IF NEW.status='SUCCEEDED' AND NOT EXISTS (
      SELECT 1 FROM "LedgerJournal" j WHERE j."referenceKey"='refund:processed:'||NEW.id::text
      AND j."postedAt" IS NOT NULL AND j."eventType"='RAZORPAY_REFUND_PROCESSED_MEMORANDUM'
      AND (SELECT coalesce(sum(l."debitPaise"),0) FROM "LedgerLine" l WHERE l."journalId"=j.id)=NEW."amountPaise"
      AND (SELECT coalesce(sum(l."creditPaise"),0) FROM "LedgerLine" l WHERE l."journalId"=j.id)=NEW."amountPaise"
   ) THEN RAISE EXCEPTION 'Refund recovery requires posted journal' USING ERRCODE='23514'; END IF;
  END IF;
 END IF;
 RETURN NEW;
END; $$;
COMMIT;
