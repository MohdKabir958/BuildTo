import {Prisma} from '../../generated/buildto-v21';
import {approvedPhotoListingSql,canonicalVisibleListingSql,serviceAreaMatchesAddressSql,listingTermsSql} from './catalog-visibility';
// Checkout-equivalent chosen flat rate and current reviewed operating hours.
// Reused by daily deals and best selling; no extra delivery claim.
export function orderableAddressCtes(userId:string,addressId:string,areaId:string|null,now:Date){
 return Prisma.sql`location AS (
   SELECT sa.id FROM "Address" addr JOIN "City" city ON city.id=addr."cityId" AND city.active
   JOIN "ServiceArea" sa ON sa."cityId"=city.id AND sa.active
   WHERE addr.id=${addressId}::uuid AND addr."userId"=${userId}::uuid AND addr."deletedAt" IS NULL
    AND ${serviceAreaMatchesAddressSql('sa','addr')}
  ), rates AS (
   SELECT DISTINCT ON (s.id) s.id AS "supplierId",loc.id AS "areaId",r.id AS "rateId",ssa."minimumPaise",
    (r."baseFeePaise"+r."handlingFeePaise") AS "deliveryFeePaise",r."freeAbovePaise"
   FROM location loc JOIN "SupplierServiceArea" ssa ON ssa."areaId"=loc.id AND ssa.active
   JOIN "Supplier" s ON s.id=ssa."supplierId" AND s.approval='APPROVED' AND s."suspendedAt" IS NULL
   JOIN "SupplierDeliveryRate" r ON r."supplierId"=s.id AND r."areaId"=loc.id AND r.active AND r."effectiveFrom"<=${now} AND (r."effectiveTo" IS NULL OR r."effectiveTo">${now})
    AND r."vehicleClass" IS NULL AND r."weightCapacityKg" IS NULL AND r."volumeCapacityM3" IS NULL AND r."perKmPaise"=0 AND r."perTonneKmPaise"=0 AND r."perCubicMetreKmPaise"=0
    AND NOT EXISTS(SELECT 1 FROM "SupplierFreightBracket" b WHERE b."deliveryRateId"=r.id AND b.active)
   ORDER BY s.id,r."baseFeePaise"+r."handlingFeePaise",loc.id,r.id
  ), open_rates AS (
   SELECT r.* FROM rates r
   JOIN LATERAL (SELECT os."weeklyHours",os.exceptions FROM "SupplierOperatingSchedule" os WHERE os."supplierId"=r."supplierId" AND os."reviewStatus"='APPROVED' AND os."effectiveFrom"<=${now} ORDER BY os."effectiveFrom" DESC LIMIT 1) h ON true
   CROSS JOIN (SELECT ${now}::timestamptz AT TIME ZONE 'Asia/Kolkata' AS t) clock
   WHERE (${areaId}::uuid IS NULL OR r."areaId"=${areaId}::uuid)
    AND EXISTS(SELECT 1 FROM jsonb_array_elements(COALESCE(h.exceptions->to_char(clock.t,'YYYY-MM-DD'),h."weeklyHours"->(EXTRACT(ISODOW FROM clock.t)::int-1))) w
     WHERE (w->>0)::int<=EXTRACT(HOUR FROM clock.t)*60+EXTRACT(MINUTE FROM clock.t) AND (w->>1)::int>EXTRACT(HOUR FROM clock.t)*60+EXTRACT(MINUTE FROM clock.t))
  )`;
}
// One eligibility policy everywhere: unpriceable tiers (Batch 7), a master
// product without an admin-approved gallery photo, and non-canonical legacy
// duplicates (another visible row for the same supplier+product) are not
// eligible on any address surface. Alias `l` = SupplierListing.
export function priceableListingSql(now:Date){
 // Same tier validity as validTierSet/readiness/migration: at most 12
 // current tiers, quantities strictly increasing at/above the listing
 // minimum, prices positive, finite, at/below base and never rising with
 // quantity. Staged (inactive) or future tiers are part of the offer
 // terms too: an invalid staged set must not lurk behind a valid active
 // set and activate on the next publish path.
 return Prisma.sql`AND ${listingTermsSql('l')}
  AND NOT EXISTS(
   SELECT 1 FROM (
    SELECT t."minQty",t."pricePerUnit",
     LAG(t."minQty") OVER w AS prev_min,
     LAG(t."pricePerUnit") OVER w AS prev_price,
     COUNT(*) OVER () AS tier_count
    FROM "SupplierPriceTier" t
    WHERE t."listingId"=l.id AND t."effectiveUntil" IS NULL
    WINDOW w AS (ORDER BY t."minQty",t."effectiveFrom" DESC,t.id)
   ) x
   WHERE x.tier_count>12 OR x."minQty"<l."minOrderQty"
    OR x."minQty"='Infinity'::numeric OR x."minQty"<=0
    OR x."pricePerUnit"<=0 OR x."pricePerUnit">l."unitPrice"
    OR x."pricePerUnit"='Infinity'::numeric
    OR (x.prev_min IS NOT NULL
     AND (x."minQty"<=x.prev_min OR x."pricePerUnit">x.prev_price)))
  AND NOT EXISTS(SELECT 1 FROM "SupplierPriceTier" t
   WHERE t."listingId"=l.id AND t."effectiveUntil" IS NULL
    AND t."effectiveFrom">${now})
  ${approvedPhotoListingSql()}
  ${canonicalVisibleListingSql(now)}`;
}
