-- A08: retain immutable provider identity and reserved budget; recover only the same approved refund.
BEGIN;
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
   RAISE EXCEPTION 'Refund provider identity is immutable' USING ERRCODE='23514';
  END IF;
  IF OLD.status='REQUESTED' AND NEW.status NOT IN ('REQUESTED','APPROVED','REJECTED') OR
    OLD.status='APPROVED' AND NEW.status NOT IN ('APPROVED','PROCESSING','SUCCEEDED','MANUAL_REVIEW') OR
    OLD.status='PROCESSING' AND NEW.status NOT IN ('PROCESSING','SUCCEEDED','MANUAL_REVIEW') OR
    OLD.status IN ('REJECTED','FAILED') AND NEW.status<>OLD.status OR
    OLD.status='MANUAL_REVIEW' AND NEW.status NOT IN ('MANUAL_REVIEW','PROCESSING','SUCCEEDED') THEN
   RAISE EXCEPTION 'Invalid refund status transition' USING ERRCODE='23514';
  END IF;
  IF OLD.status='MANUAL_REVIEW' AND NEW.status<>OLD.status THEN
   IF OLD."providerRefundRef" IS NULL OR NEW."providerRefundRef" IS DISTINCT FROM OLD."providerRefundRef"
      OR OLD."approvedById" IS NULL OR NEW."approvedById" IS DISTINCT FROM OLD."approvedById"
      OR NEW."approvedAt" IS DISTINCT FROM OLD."approvedAt" THEN
    RAISE EXCEPTION 'Manual refund recovery requires same approved provider reference' USING ERRCODE='23514';
   END IF;
   IF NEW.status='SUCCEEDED' AND NOT EXISTS (
      SELECT 1 FROM "LedgerJournal" j WHERE j."referenceKey"='refund:processed:'||NEW.id::text
      AND j."postedAt" IS NOT NULL AND j."eventType"='RAZORPAY_REFUND_PROCESSED_MEMORANDUM'
   ) THEN RAISE EXCEPTION 'Refund recovery requires posted journal' USING ERRCODE='23514'; END IF;
  END IF;
 END IF;
 RETURN NEW;
END; $$;

COMMIT;
