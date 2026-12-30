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
 * One customer-visible offer per supplier+product (Batch 9 picker model:
 * myListing is singular). Legacy duplicates in another unit or a second row
 * for the same unit must not both surface; the canonical visible row is the
 * oldest (createdAt,id), matching the toggle collapse and the partial
 * unique index added by migration. Alias `l` = SupplierListing.
 */
export function canonicalVisibleListingSql(now:Date){
 return Prisma.sql`AND NOT EXISTS(SELECT 1 FROM "SupplierListing" d
   WHERE d."supplierId"=l."supplierId" AND d."productId"=l."productId"
    AND d.id<>l.id AND d.active AND d.status='APPROVED'
    AND d."publishedAt" IS NOT NULL AND d."publishedAt"<=${now}
    AND d."deletedAt" IS NULL
    AND (d."createdAt"<l."createdAt"
     OR (d."createdAt"=l."createdAt" AND d.id<l.id)))`;
}
