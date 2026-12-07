-- Only run in the isolated populated-upgrade job. Hash immutable fields and
-- identities, not business text or other potentially sensitive record content.
SELECT 'orders:'||count(*)||':'||md5(coalesce(string_agg(jsonb_build_array(id,"customerId","totalPaise",status)::text, E'\n' ORDER BY id),'')) FROM "PurchaseOrder";
SELECT 'products:'||count(*)||':'||md5(coalesce(string_agg(jsonb_build_array(id,code,"categoryId",name)::text,E'\n' ORDER BY id),'')) FROM "Product";
SELECT 'images:'||count(*)||':'||md5(coalesce(string_agg(jsonb_build_array(id,md5(bytes))::text,E'\n' ORDER BY id),'')) FROM "CatalogImage";
SELECT 'returns:'||count(*)||':'||md5(coalesce(string_agg(jsonb_build_array(id,"supplierOrderId","customerId",status)::text,E'\n' ORDER BY id),'')) FROM "ReturnRequest";
SELECT 'return-lines:'||count(*)||':'||md5(coalesce(string_agg(jsonb_build_array(id,"returnId","supplierOrderItemId",quantity)::text,E'\n' ORDER BY id),'')) FROM "ReturnItem";
SELECT 'refunds:'||count(*)||':'||md5(coalesce(string_agg(jsonb_build_array(id,"purchaseOrderId","returnRequestId","paymentAttemptId","providerRefundRef","amountPaise",status)::text,E'\n' ORDER BY id),'')) FROM "RefundRequest";
SELECT 'journals:'||count(*)||':'||md5(coalesce(string_agg(jsonb_build_array(id,"referenceKey","eventType","postedAt")::text,E'\n' ORDER BY id),'')) FROM "LedgerJournal";
