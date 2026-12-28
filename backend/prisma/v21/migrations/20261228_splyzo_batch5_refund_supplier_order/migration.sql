-- Splyzo Batch 5: a funded supplier order that is rejected by the supplier,
-- cancelled by admin, or auto-cancelled after the accept deadline needs a
-- refund request for exactly that child order, without a physical return.
-- RefundRequest gains supplierOrderId; exactly one of returnRequestId /
-- supplierOrderId must be set. The guard trigger is replaced so both paths
-- keep the same insert/immutability/transition rules. Reassignment is NOT
-- supported: SupplierOrder.supplierId stays immutable (existing trigger);
-- the supported path is cancel child + refund + customer reorders.
BEGIN;

ALTER TABLE "RefundRequest" ADD COLUMN "supplierOrderId" UUID;
CREATE UNIQUE INDEX "RefundRequest_supplierOrderId_key" ON "RefundRequest"("supplierOrderId");
ALTER TABLE "RefundRequest" ADD CONSTRAINT "RefundRequest_supplierOrderId_fkey"
 FOREIGN KEY ("supplierOrderId") REFERENCES "SupplierOrder"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
ALTER TABLE "RefundRequest" ADD CONSTRAINT "refund_exactly_one_source" CHECK (
  ("returnRequestId" IS NULL) <> ("supplierOrderId" IS NULL)
);

CREATE OR REPLACE FUNCTION buildto_guard_return_refund() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE parent_id uuid; return_status "ReturnStatus";
        child_status "SupplierOrderStatus"; child_total bigint;
BEGIN
 IF (NEW."returnRequestId" IS NULL) = (NEW."supplierOrderId" IS NULL) THEN
  RAISE EXCEPTION 'Refund requires exactly one of return or supplier-order link' USING ERRCODE='23514';
 END IF;
 IF NEW."returnRequestId" IS NOT NULL THEN
  SELECT s."purchaseOrderId",r."status" INTO parent_id,return_status
  FROM "ReturnRequest" r JOIN "SupplierOrder" s ON s.id=r."supplierOrderId"
  WHERE r.id=NEW."returnRequestId";
  IF parent_id IS DISTINCT FROM NEW."purchaseOrderId" OR return_status IS DISTINCT FROM 'RECEIVED' THEN
   RAISE EXCEPTION 'Refund belongs to received return and purchase order' USING ERRCODE='23514';
  END IF;
 ELSE
  SELECT s."purchaseOrderId",s."status",s."totalPaise"
    INTO parent_id,child_status,child_total
  FROM "SupplierOrder" s WHERE s.id=NEW."supplierOrderId";
  IF parent_id IS DISTINCT FROM NEW."purchaseOrderId"
     OR child_status NOT IN ('REJECTED','CANCELLED')
     OR NEW."amountPaise" IS DISTINCT FROM child_total THEN
   RAISE EXCEPTION 'Supplier-order refund must equal a rejected/cancelled child total on its purchase order' USING ERRCODE='23514';
  END IF;
 END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.status<>'REQUESTED' OR NEW."providerRefundRef" IS NOT NULL OR
    NEW."approvedById" IS NOT NULL OR NEW."completedAt" IS NOT NULL THEN
   RAISE EXCEPTION 'Refund must begin as unapproved request' USING ERRCODE='23514';
  END IF;
 ELSE
  IF NEW."returnRequestId" IS DISTINCT FROM OLD."returnRequestId"
    OR NEW."supplierOrderId" IS DISTINCT FROM OLD."supplierOrderId"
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
    OLD.status IN ('REJECTED','FAILED','MANUAL_REVIEW') AND NEW.status<>OLD.status THEN
   RAISE EXCEPTION 'Invalid refund status transition' USING ERRCODE='23514';
  END IF;
 END IF;
 RETURN NEW;
END; $$;

COMMIT;
