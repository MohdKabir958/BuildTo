import {Prisma} from '../../generated/buildto-v21';
import {approvedPhotoListingSql,canonicalVisibleListingSql} from './catalog-visibility';
// Checkout-equivalent chosen flat rate and current reviewed operating hours.
// Reused by daily deals and best selling; no extra delivery claim.
export function orderableAddressCtes(userId:string,addressId:string,areaId:string|null,now:Date){
 return Prisma.sql`location AS (
   SELECT sa.id FROM "Address" addr JOIN "City" city ON city.id=addr."cityId" AND city.active
   JOIN "ServiceArea" sa ON sa."cityId"=city.id AND sa.active
   WHERE addr.id=${addressId}::uuid AND addr."userId"=${userId}::uuid AND addr."deletedAt" IS NULL AND addr."postalCode"=ANY(sa."postalCodes")
    AND CASE WHEN sa."geoBoundary" IS NOT NULL THEN ST_Covers(sa."geoBoundary"::geometry,addr."geoPoint"::geometry)
     WHEN sa."geoCenter" IS NOT NULL AND sa."radiusKm" IS NOT NULL THEN ST_DWithin(sa."geoCenter",addr."geoPoint",sa."radiusKm"::double precision*1000)
     WHEN sa."geoBoundary" IS NULL AND sa."geoCenter" IS NULL AND sa."radiusKm" IS NULL THEN true ELSE false END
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
 return Prisma.sql`AND (SELECT COUNT(*) FROM "SupplierPriceTier" t
   WHERE t."listingId"=l.id AND t.active AND t."effectiveFrom"<=${now}
    AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">${now}))<=30
  AND NOT EXISTS(SELECT 1 FROM "SupplierPriceTier" t WHERE t."listingId"=l.id
   AND t.active AND t."effectiveFrom"<=${now}
   AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">${now})
   AND (t."pricePerUnit"<=0 OR t."pricePerUnit"='Infinity'::numeric OR t."minQty"<=0))
  ${approvedPhotoListingSql()}
  ${canonicalVisibleListingSql(now)}`;
}
