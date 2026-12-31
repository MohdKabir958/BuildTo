import {Prisma,type PrismaClient} from '../../generated/buildto-v21';
// Active ancestry is determined from actual active roots, not merely the
// immediate category. The database enforces an acyclic category graph.
export const MAX_CATEGORY_TREE=10000;
export async function activeCategoryIds(db:Pick<PrismaClient,'$queryRaw'>,root?:string):Promise<string[]>{
 // UNION (not UNION ALL) in both recursions: a legacy category cycle
 // terminates instead of recursing forever, and the cap fails closed
 // instead of building an unbounded IN list every read surface pays for.
 const rows=await db.$queryRaw<{id:string}[]>`
 WITH RECURSIVE visible(id,parent_id) AS (
  SELECT id,"parentId" FROM "Category" WHERE active AND "parentId" IS NULL
  UNION SELECT c.id,c."parentId" FROM "Category" c JOIN visible v ON c."parentId"=v.id WHERE c.active
 ), selected(id) AS (
  SELECT id FROM visible WHERE id=${root??null}::uuid
  UNION SELECT v.id FROM visible v JOIN selected s ON v.parent_id=s.id
 )
 SELECT id FROM visible WHERE ${root??null}::uuid IS NULL
 UNION ALL SELECT id FROM selected
 LIMIT ${MAX_CATEGORY_TREE+1}`;
 if(rows.length>MAX_CATEGORY_TREE)
  throw new Error('Category tree exceeds the supported bound.');
 return rows.map(r=>r.id);
}
/**
 * Whole category subtree regardless of active flags. The supplier
 * "My Products" (selectedOnly) list must keep showing ON products under a
 * deactivated category so they can be switched off, and filtering that
 * list by a parent category must include child categories exactly like
 * normal browsing does. Bounded: a subtree past the cap is a data error,
 * never an unbounded IN list.
 */
export const MAX_CATEGORY_SUBTREE=10000;
export async function categorySubtreeIds(
 db:Pick<PrismaClient,'$queryRaw'>,root:string):Promise<string[]>{
 const rows=await db.$queryRaw<{id:string}[]>`
 WITH RECURSIVE subtree(id) AS (
  SELECT id FROM "Category" WHERE id=${root}::uuid
  UNION SELECT c.id FROM "Category" c JOIN subtree s ON c."parentId"=s.id
 )
 SELECT id FROM subtree LIMIT ${MAX_CATEGORY_SUBTREE+1}`;
 if(rows.length>MAX_CATEGORY_SUBTREE)
  throw new Error('Category subtree exceeds the supported bound.');
 return rows.map(r=>r.id);
}
export function visibleProductWhere(ids:string[]):Prisma.ProductWhereInput{
 return {active:true,categoryId:{in:ids},OR:[{familyId:null},{family:{is:{active:true}}}]};
}
/**
 * Batch 9 master-photo gate for anything customer-sellable: the master
 * product must carry at least one admin-approved gallery photo. Legacy
 * approved listings on photo-less masters are forced off by migration, and
 * this read-side gate is the defence in depth so a directly-seeded or
 * photo-revoked legacy row can never surface as a buyable offer. The
 * supplier picker deliberately does NOT use this: suppliers must see the
 * photo-less master (hasPhoto=false) so they know to ask admin for a photo.
 */
export const approvedPhotoImageWhere={
 reviewStatus:'APPROVED',decodeVerifiedAt:{not:null}} as const;
export const approvedPhotoProductWhere:Prisma.ProductWhereInput={
 gallery:{some:{image:approvedPhotoImageWhere}}};
export function sellableProductWhere(ids:string[]):Prisma.ProductWhereInput{
 return {...visibleProductWhere(ids),...approvedPhotoProductWhere};
}
/** SQL twin of approvedPhotoProductWhere; alias `l` = SupplierListing. */
export function approvedPhotoListingSql(){
 return Prisma.sql`AND EXISTS(SELECT 1 FROM "ProductGalleryImage" g
   JOIN "CatalogImage" i ON i.id=g."imageId" AND i."reviewStatus"='APPROVED'
    AND i."decodeVerifiedAt" IS NOT NULL
   WHERE g."productId"=l."productId")`;
}
/**
 * Publish-terms validity for a listing row in SQL (alias given): positive
 * finite pack/min/step/price, max at or above min, tax rate in range.
 * This is the SQL twin of listingTermsBlockers in catalog-listings.ts;
 * readiness, customer eligibility, admin canApprove and the migration
 * must all agree on what a sellable offer's terms are.
 */
export function listingTermsSql(alias='l'){
 const a=Prisma.raw('"'+alias+'"');
 // NaN needs its own check: in PostgreSQL numeric ordering NaN sorts
 // above every number (including Infinity), so `>0` alone passes it
 // and only the `<Infinity` half rejects it -- every field keeps both
 // halves, and the explicit NaN test keeps that obvious.
 return Prisma.sql`(${a}."packSize">0 AND ${a}."packSize"<'Infinity'::numeric
  AND ${a}."packSize"<>'NaN'::numeric
  AND ${a}."minOrderQty">0 AND ${a}."minOrderQty"<'Infinity'::numeric
  AND ${a}."minOrderQty"<>'NaN'::numeric
  AND ${a}."stepQty">0 AND ${a}."stepQty"<'Infinity'::numeric
  AND ${a}."stepQty"<>'NaN'::numeric
  AND (${a}."maxOrderQty" IS NULL
   OR (${a}."maxOrderQty">=${a}."minOrderQty"
    AND ${a}."maxOrderQty"<'Infinity'::numeric
    AND ${a}."maxOrderQty"<>'NaN'::numeric))
  AND ${a}."unitPrice">0 AND ${a}."unitPrice"<'Infinity'::numeric
  AND ${a}."unitPrice"<>'NaN'::numeric
  AND ${a}."taxRateBps" BETWEEN 0 AND 10000
  AND (${a}."mrpPaise" IS NULL
   OR (${a}."mrpPaise">0 AND ${a}."mrpPaise">=${a}."unitPrice"*100)))`;
}
/**
 * Tier-set validity in SQL (alias = SupplierListing): the twin of
 * validTierSet. The current/active window is effectiveUntil IS NULL
 * OR effectiveUntil > now -- exactly the tiers pricing can select
 * (a future-until tier is priced today, so it is validity-checked
 * today; an already-ended tier is history). At most 12 window tiers, quantities strictly
 * increasing at/above the listing minimum, prices positive, finite
 * (NaN/Infinity rejected), at/below base and never rising with
 * quantity; staged/future current tiers count too, so an invalid
 * staged set cannot lurk behind a valid active set.
 */
export function tierValiditySql(alias='l',now:Date=new Date()){
 const a=Prisma.raw('"'+alias+'"');
 return Prisma.sql`(NOT EXISTS(
   SELECT 1 FROM (
    SELECT t."minQty",t."pricePerUnit",t."effectiveFrom",t."effectiveUntil",
     LAG(t."minQty") OVER w AS prev_min,
     LAG(t."pricePerUnit") OVER w AS prev_price,
     COUNT(*) OVER () AS tier_count
    FROM "SupplierPriceTier" t
    WHERE t."listingId"=${a}.id
     AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">${now})
    WINDOW w AS (ORDER BY t."minQty",t."effectiveFrom" DESC,t.id)
   ) x
   WHERE x.tier_count>12
    OR (x."effectiveUntil" IS NOT NULL
     AND x."effectiveUntil"<=x."effectiveFrom")
    OR x."minQty"<${a}."minOrderQty"
    OR x."minQty"='Infinity'::numeric OR x."minQty"='NaN'::numeric
    OR x."minQty"<=0
    OR x."pricePerUnit"<=0 OR x."pricePerUnit">${a}."unitPrice"
    OR x."pricePerUnit"='Infinity'::numeric
    OR x."pricePerUnit"='NaN'::numeric
    OR (x.prev_min IS NOT NULL
     AND (x."minQty"<=x.prev_min OR x."pricePerUnit">x.prev_price)))
  AND NOT EXISTS(SELECT 1 FROM "SupplierPriceTier" t
   WHERE t."listingId"=${a}.id
    AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">${now})
    AND t."effectiveFrom">${now}))`;
}
/**
 * The one sellable-offer predicate in SQL (alias = SupplierListing):
 * valid terms + valid tiers + active unit allowed in the product's
 * category + taxable rate only with a verified regular GST supplier +
 * approved gallery photo. Every dedupe/canonical/read surface uses
 * this exact predicate for BOTH the row it shows and the older
 * duplicate that would suppress it: an older row failing any half
 * (invalid tiers, disallowed unit, unverified GST, NaN terms) must
 * never hide a newer sellable offer, and a row failing any half must
 * never be the canonical offer itself. Supplier approval and
 * active/APPROVED/published state stay with the caller, which already
 * joins/filters them per surface.
 */
export function sellableListingSql(alias='l',now:Date=new Date()){
 const a=Prisma.raw('"'+alias+'"');
 return Prisma.sql`(${listingTermsSql(alias)}
  AND ${tierValiditySql(alias,now)}
  AND EXISTS(SELECT 1 FROM "UnitOfMeasure" u
   WHERE u.code=${a}."unitCode" AND u.active)
  AND EXISTS(SELECT 1 FROM "Product" p WHERE p.id=${a}."productId"
   AND (NOT EXISTS(SELECT 1 FROM "CategoryAllowedUnit" au
     JOIN "UnitOfMeasure" auu ON auu.code=au."unitCode" AND auu.active
     WHERE au."categoryId"=p."categoryId" AND au.active)
    OR EXISTS(SELECT 1 FROM "CategoryAllowedUnit" au
     WHERE au."categoryId"=p."categoryId" AND au.active
      AND au."unitCode"=${a}."unitCode")))
  AND (${a}."taxRateBps"=0 OR EXISTS(SELECT 1 FROM "Supplier" gs
   WHERE gs.id=${a}."supplierId" AND gs."gstRegistration"='REGULAR'
    AND gs."verifiedAt" IS NOT NULL AND gs.gstin IS NOT NULL
    AND gs.gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9]Z[A-Z0-9]$'))
  AND EXISTS(SELECT 1 FROM "ProductGalleryImage" g
   JOIN "CatalogImage" i ON i.id=g."imageId"
    AND i."reviewStatus"='APPROVED'
    AND i."decodeVerifiedAt" IS NOT NULL
   WHERE g."productId"=${a}."productId"))`;
}
/**
 * The FULL sellable-offer predicate for one SupplierListing row
 * (alias `l`): active/APPROVED/published/not-deleted + supplier
 * approved and not suspended + product active in an active-ancestry
 * category (caller passes activeCategoryIds) with an active family
 * + sellableListingSql (terms, window tiers, allowed active unit,
 * GST, decode-verified approved photo). This is the gate every
 * customer surface must use; sellableProductWhere alone is only the
 * product half and must never decide that a listing can be bought,
 * wishlisted, dealt, featured or counted as a discovered offer.
 * An empty category list fails closed.
 */
export function fullSellableListingSql(categoryIds:string[],now:Date=new Date()){
 if(!categoryIds.length)return Prisma.sql`false`;
 return Prisma.sql`(l.active AND l.status='APPROVED'
  AND l."publishedAt" IS NOT NULL AND l."publishedAt"<=${now}
  AND l."deletedAt" IS NULL
  AND EXISTS(SELECT 1 FROM "Supplier" fs WHERE fs.id=l."supplierId"
   AND fs.approval='APPROVED' AND fs."suspendedAt" IS NULL)
  AND EXISTS(SELECT 1 FROM "Product" fp WHERE fp.id=l."productId"
   AND fp.active
   AND fp."categoryId" IN (${Prisma.join(categoryIds.map(id=>Prisma.sql`${id}::uuid`))})
   AND (fp."familyId" IS NULL OR EXISTS(SELECT 1 FROM "ProductFamily" ff
     WHERE ff.id=fp."familyId" AND ff.active)))
  AND ${sellableListingSql('l',now)})`;
}
/** Which of these listings pass the full sellable gate right now. */
export async function sellableListingIds(
 db:Pick<PrismaClient,'$queryRaw'>,listingIds:string[],
 categoryIds:string[],now:Date=new Date()):Promise<Set<string>>{
 const unique=[...new Set(listingIds)];
 if(!unique.length||!categoryIds.length)return new Set();
 const rows=await db.$queryRaw<{id:string}[]>(Prisma.sql`
  SELECT l.id FROM "SupplierListing" l
  WHERE l.id IN (${Prisma.join(unique.map(id=>Prisma.sql`${id}::uuid`))})
   AND ${fullSellableListingSql(categoryIds,now)}`);
 return new Set(rows.map(r=>r.id));
}
/** Single-listing form of sellableListingIds; throws a plain coded
 * error so callers map it to their own ApiError surface. */
export async function assertSellableListing(
 db:Pick<PrismaClient,'$queryRaw'>,listingId:string,
 categoryIds:string[],now:Date=new Date()):Promise<void>{
 const ok=await sellableListingIds(db,[listingId],categoryIds,now);
 if(!ok.has(listingId)){
  const error=new Error('LISTING_NOT_SELLABLE') as Error&{code:string};
  error.code='LISTING_NOT_SELLABLE';throw error;
 }
}
export const isSellableListing=async(
 db:Pick<PrismaClient,'$queryRaw'>,listingId:string,
 categoryIds:string[],now:Date=new Date()):Promise<boolean>=>
 (await sellableListingIds(db,[listingId],categoryIds,now)).has(listingId);
/**
 * Tier window as a Prisma where: effectiveUntil IS NULL OR > now.
 * Pricing selects active tiers inside this window, so every
 * validity/readiness/retire/activation path must use the same set.
 */
export function tierWindowWhere(now:Date=new Date()){
 return {OR:[{effectiveUntil:null},{effectiveUntil:{gt:now}}]};
}
/**
 * The one direct-order flat-rate predicate: no vehicle/capacity/per-km
 * freight shape, no active freight brackets, and sane money (base,
 * handling, free-above and the service-area minimum never negative).
 * Readiness, address/home eligibility, featured, offer availability,
 * delivery preview and checkout all choose rates through this, so a
 * legacy negative-fee rate cannot be "cheapest" at checkout while
 * readiness truthfully reports no delivery rate (or the reverse).
 * Aliases are internal constants, never user input.
 */
export function flatRateSql(rateAlias='rate',areaAlias='ssa'){
 const r=Prisma.raw('"'+rateAlias+'"'),s=Prisma.raw('"'+areaAlias+'"');
 return Prisma.sql`(${r}."vehicleClass" IS NULL
  AND ${r}."weightCapacityKg" IS NULL AND ${r}."volumeCapacityM3" IS NULL
  AND ${r}."perKmPaise"=0 AND ${r}."perTonneKmPaise"=0
  AND ${r}."perCubicMetreKmPaise"=0
  AND ${r}."baseFeePaise">=0 AND ${r}."handlingFeePaise">=0
  AND (${r}."freeAbovePaise" IS NULL OR ${r}."freeAbovePaise">=0)
  AND ${s}."minimumPaise">=0
  AND NOT EXISTS(SELECT 1 FROM "SupplierFreightBracket" b
   WHERE b."deliveryRateId"=${r}.id AND b.active))`;
}
/**
 * One customer-visible offer per supplier+product (Batch 9 picker model:
 * myListing is singular). Legacy duplicates in another unit or a second row
 * for the same unit must not both surface; the canonical visible row is the
 * oldest (createdAt,id) *discovered-eligible* row, matching the toggle
 * collapse, the migration ranking (valid terms first) and the partial
 * unique index. An older duplicate that is itself ineligible (inactive
 * unit, suspended supplier, invalid terms, no approved photo) must not
 * suppress a newer eligible offer. Alias `l` = SupplierListing.
 */
export function canonicalVisibleListingSql(now:Date){
 return Prisma.sql`AND NOT EXISTS(SELECT 1 FROM "SupplierListing" d
   JOIN "Supplier" ds ON ds.id=d."supplierId"
    AND ds.approval='APPROVED' AND ds."suspendedAt" IS NULL
   JOIN "UnitOfMeasure" du ON du.code=d."unitCode" AND du.active
   WHERE d."supplierId"=l."supplierId" AND d."productId"=l."productId"
    AND d.id<>l.id AND d.active AND d.status='APPROVED'
    AND d."publishedAt" IS NOT NULL AND d."publishedAt"<=${now}
    AND d."deletedAt" IS NULL
    AND ${sellableListingSql('d',now)}
    AND (d."createdAt"<l."createdAt"
     OR (d."createdAt"=l."createdAt" AND d.id<l.id)))`;
}
/**
 * The one geo/postal coherence predicate, shared by supplier readiness,
 * checkout pricing, address catalog, featured, nearby and offer
 * availability. A service area is coherent only with at least one valid
 * Indian PIN and exactly one geo tier:
 *  - boundary: a non-empty valid boundary (centre fields are ignored,
 *    exactly as address matching ignores them), or
 *  - centre+radius: no boundary, a PostGIS centre that still matches the
 *    stored centre coordinates, centre inside India bounds and a radius
 *    in (0,500] km, or
 *  - postal-only: no geo fields at all.
 * A partial tier (centre without radius, radius without centre, desynced
 * geoCentre, invalid PINs only) can never match a customer address the
 * same way in every surface, so it counts nowhere.
 * Aliases are internal constants, never user input.
 */
export function serviceAreaCoherentSql(alias='sa'){
 const a=Prisma.raw('"'+alias+'"');
 return Prisma.sql`(EXISTS (SELECT 1 FROM unnest(${a}."postalCodes") pin
     WHERE pin ~ '^[1-9][0-9]{5}$')
    AND (
     (${a}."geoBoundary" IS NOT NULL
      AND NOT ST_IsEmpty(${a}."geoBoundary"::geometry)
      AND ST_IsValid(${a}."geoBoundary"::geometry))
     OR (${a}."geoBoundary" IS NULL AND ${a}."geoCenter" IS NOT NULL
      AND ${a}."radiusKm" IS NOT NULL AND ${a}."radiusKm">0
      AND ${a}."radiusKm"<=500
      AND ${a}."centerLat" BETWEEN 6 AND 38
      AND ${a}."centerLng" BETWEEN 68 AND 98
      AND abs(ST_Y(${a}."geoCenter"::geometry)
       -${a}."centerLat"::double precision)<0.0000001
      AND abs(ST_X(${a}."geoCenter"::geometry)
       -${a}."centerLng"::double precision)<0.0000001)
     OR (${a}."geoBoundary" IS NULL AND ${a}."geoCenter" IS NULL
      AND ${a}."radiusKm" IS NULL AND ${a}."centerLat" IS NULL
      AND ${a}."centerLng" IS NULL)
    ))`;
}
/**
 * Address match for a coherent service area: the address PIN is listed
 * and the geo tier (if any) covers the address point. Postal-only areas
 * match on PIN alone. Incoherent areas match nothing, everywhere.
 */
export function serviceAreaMatchesAddressSql(areaAlias='sa',addrAlias='addr'){
 const a=Prisma.raw('"'+areaAlias+'"'),d=Prisma.raw('"'+addrAlias+'"');
 return Prisma.sql`(${d}."postalCode" ~ '^[1-9][0-9]{5}$'
  AND ${d}."postalCode"=ANY(${a}."postalCodes")
  AND ${serviceAreaCoherentSql(areaAlias)}
  AND CASE
   WHEN ${a}."geoBoundary" IS NOT NULL
    THEN ${d}."geoPoint" IS NOT NULL
     AND ST_Covers(${a}."geoBoundary"::geometry,${d}."geoPoint"::geometry)
   WHEN ${a}."geoCenter" IS NOT NULL
    THEN ${d}."geoPoint" IS NOT NULL
     AND ST_DWithin(${a}."geoCenter",${d}."geoPoint",
      ${a}."radiusKm"::double precision*1000)
   ELSE true END)`;
}
