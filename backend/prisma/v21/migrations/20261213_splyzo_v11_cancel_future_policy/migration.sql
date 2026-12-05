BEGIN;
CREATE OR REPLACE FUNCTION buildto_v11_resolve_return_policy(listing UUID,at_time TIMESTAMPTZ) RETURNS UUID
 LANGUAGE sql STABLE AS $$
 WITH RECURSIVE root AS (
  SELECT id,"reviewStatus","revokedAt" FROM "ReturnPolicyVersion" WHERE scope='PLATFORM' AND "effectiveFrom"<=at_time
   AND ("reviewStatus"='APPROVED' OR ("reviewStatus"='REVOKED' AND "revokedAt">="effectiveFrom"))
  ORDER BY "effectiveFrom" DESC,id LIMIT 1
 ), ancestors AS (
  SELECT c.id,c."parentId",0 AS depth FROM "SupplierListing" l JOIN "Product" p ON p.id=l."productId" JOIN "Category" c ON c.id=p."categoryId" WHERE l.id=listing
  UNION ALL SELECT c.id,c."parentId",a.depth+1 FROM ancestors a JOIN "Category" c ON c.id=a."parentId"
 ), choices AS (
  SELECT p.id,0 AS precedence,p."effectiveFrom",p."reviewStatus",p."revokedAt" FROM "ReturnPolicyVersion" p JOIN root r ON r.id=p."platformVersionId"
   WHERE p.scope='LISTING' AND p."listingId"=listing AND p."effectiveFrom"<=at_time AND (p."reviewStatus"='APPROVED' OR (p."reviewStatus"='REVOKED' AND p."revokedAt">=p."effectiveFrom"))
  UNION ALL
  SELECT p.id,a.depth+1,p."effectiveFrom",p."reviewStatus",p."revokedAt" FROM "ReturnPolicyVersion" p JOIN ancestors a ON a.id=p."categoryId" JOIN root r ON r.id=p."platformVersionId"
   WHERE p.scope='CATEGORY' AND p."effectiveFrom"<=at_time AND (p."reviewStatus"='APPROVED' OR (p."reviewStatus"='REVOKED' AND p."revokedAt">=p."effectiveFrom"))
 )
 , chosen AS (SELECT * FROM choices ORDER BY precedence,"effectiveFrom" DESC,id LIMIT 1)
 SELECT CASE WHEN r."reviewStatus"='REVOKED' AND r."revokedAt"<=at_time THEN NULL
 WHEN c.id IS NOT NULL THEN CASE WHEN c."reviewStatus"='REVOKED' AND c."revokedAt"<=at_time THEN NULL ELSE c.id END
 ELSE r.id END FROM root r LEFT JOIN chosen c ON true
$$;
COMMIT;
