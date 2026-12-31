import {Prisma,type PrismaClient} from '../../generated/buildto-v21';
// Active ancestry is determined from actual active roots, not merely the
// immediate category. The database enforces an acyclic category graph.
export async function activeCategoryIds(db:Pick<PrismaClient,'$queryRaw'>,root?:string):Promise<string[]>{
 const rows=await db.$queryRaw<{id:string}[]>`
 WITH RECURSIVE visible(id,parent_id) AS (
  SELECT id,"parentId" FROM "Category" WHERE active AND "parentId" IS NULL
  UNION ALL SELECT c.id,c."parentId" FROM "Category" c JOIN visible v ON c."parentId"=v.id WHERE c.active
 ), selected(id) AS (
  SELECT id FROM visible WHERE id=${root??null}::uuid
  UNION ALL SELECT v.id FROM visible v JOIN selected s ON v.parent_id=s.id
 )
 SELECT id FROM visible WHERE ${root??null}::uuid IS NULL
 UNION ALL SELECT id FROM selected`;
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
  UNION ALL SELECT c.id FROM "Category" c JOIN subtree s ON c."parentId"=s.id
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
export const approvedPhotoProductWhere:Prisma.ProductWhereInput={
 gallery:{some:{image:{reviewStatus:'APPROVED'}}}};
export function sellableProductWhere(ids:string[]):Prisma.ProductWhereInput{
 return {...visibleProductWhere(ids),...approvedPhotoProductWhere};
}
/** SQL twin of approvedPhotoProductWhere; alias `l` = SupplierListing. */
export function approvedPhotoListingSql(){
 return Prisma.sql`AND EXISTS(SELECT 1 FROM "ProductGalleryImage" g
   JOIN "CatalogImage" i ON i.id=g."imageId" AND i."reviewStatus"='APPROVED'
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
 return Prisma.sql`(${a}."packSize">0 AND ${a}."packSize"<'Infinity'::numeric
  AND ${a}."minOrderQty">0 AND ${a}."minOrderQty"<'Infinity'::numeric
  AND ${a}."stepQty">0 AND ${a}."stepQty"<'Infinity'::numeric
  AND (${a}."maxOrderQty" IS NULL
   OR (${a}."maxOrderQty">=${a}."minOrderQty"
    AND ${a}."maxOrderQty"<'Infinity'::numeric))
  AND ${a}."unitPrice">0 AND ${a}."unitPrice"<'Infinity'::numeric
  AND ${a}."taxRateBps" BETWEEN 0 AND 10000
  AND (${a}."mrpPaise" IS NULL
   OR (${a}."mrpPaise">0 AND ${a}."mrpPaise">=${a}."unitPrice"*100)))`;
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
    AND ${listingTermsSql('d')}
    AND EXISTS(SELECT 1 FROM "ProductGalleryImage" g
     JOIN "CatalogImage" i ON i.id=g."imageId"
      AND i."reviewStatus"='APPROVED'
     WHERE g."productId"=d."productId")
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
