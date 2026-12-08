-- Do not backfill unverified historical receipt quantities.
ALTER TABLE "ReturnRequest" ADD COLUMN "claimKind" VARCHAR(24);
ALTER TABLE "ReturnItem" ADD COLUMN "receivedQuantity" DECIMAL(18,3), ADD COLUMN "receiptCondition" VARCHAR(500);
ALTER TABLE "ReturnItem" ADD CONSTRAINT "ReturnItem_receipt_quantity_check" CHECK ("receivedQuantity" IS NULL OR ("receivedQuantity" >= 0 AND "receivedQuantity" <= quantity AND "receiptCondition" IS NOT NULL AND length(trim("receiptCondition")) >= 3));
