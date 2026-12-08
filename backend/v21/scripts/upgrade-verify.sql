-- The upgrade fixture is populated by the old application's real tests.
-- Refuse a false pass from an empty database or invented receipt evidence.
DO $$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM "PurchaseOrder") OR NOT EXISTS(SELECT 1 FROM "Product") OR NOT EXISTS(SELECT 1 FROM "CatalogImage") OR NOT EXISTS(SELECT 1 FROM "ReturnRequest") OR NOT EXISTS(SELECT 1 FROM "RefundRequest" WHERE "providerRefundRef" IS NOT NULL AND status='MANUAL_REVIEW') THEN
  RAISE EXCEPTION 'Populated upgrade fixture is incomplete';
 END IF;
 IF EXISTS(SELECT 1 FROM "ReturnItem" WHERE "receivedQuantity" IS NOT NULL OR "receiptCondition" IS NOT NULL) THEN
  RAISE EXCEPTION 'Historical return receipt evidence was invented';
 END IF;
 IF EXISTS(SELECT 1 FROM "RefundRequest" r LEFT JOIN "RefundProviderReference" h ON h."providerRef"=r."providerRefundRef" AND h."refundId"=r.id WHERE r."providerRefundRef" IS NOT NULL AND h."providerRef" IS NULL) THEN
  RAISE EXCEPTION 'Existing provider refund association was lost';
 END IF;
 IF EXISTS(SELECT 1 FROM "RefundProviderReference" h LEFT JOIN "RefundRequest" r ON r.id=h."refundId" AND r."providerRefundRef"=h."providerRef" WHERE r.id IS NULL OR h."supersedesRef" IS NOT NULL) THEN
  RAISE EXCEPTION 'Upgrade fabricated refund history';
 END IF;
END; $$;
SELECT 'PASS: populated legacy rows retained, no receipt or refund replacement fabricated' AS result;
