import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {uuid} from './catalog-validation';
import {serializable} from './transaction';
import {activeCategoryIds} from './catalog-visibility';
import {areaProductCards,type AreaProductSelection} from './catalog-read';
import {orderableAddressCtes} from './home-eligibility';

// Address-scoped catalog: only suppliers who can deliver to this address now.
// Guest/global catalog stays public and labelled STOCK_ONLY; never mix.
export async function addressProducts(db:PrismaClient,userId:string,addressInput:unknown,searchInput?:string,categoryInput?:string,cursorInput?:string){
 const addressId=uuid(addressInput,'addressId').toLowerCase();
 const categoryId=categoryInput?uuid(categoryInput,'categoryId'):null;
 let after:string|null=null;
 if(cursorInput){
  try{const c=JSON.parse(Buffer.from(cursorInput,'base64url').toString('utf8'));
   if(c.addressId!==addressId)throw new Error('cursor');
   after=uuid(c.id,'cursor');
  }catch{throw new ApiError(400,'INVALID_CURSOR','Invalid cursor for this delivery location.');}
 }
 const search=searchInput?.trim()||null;
 if(search&&(search.length>80||/[\x00-\x1f\x7f]/.test(search)))throw new ApiError(400,'INVALID_SEARCH','Invalid search filter.');
 const now=new Date();
 return serializable(db,async tx=>{
  if(!await tx.address.findFirst({where:{id:addressId,userId,deletedAt:null},select:{id:true}}))
   throw new ApiError(404,'NOT_FOUND','Delivery address not found.');
  const ids=await activeCategoryIds(tx,categoryId??undefined);
  if(!ids.length)return {addressId,items:[],nextCursor:null};
  const rows=await tx.$queryRaw<AreaProductSelection[]>`
  WITH ${orderableAddressCtes(userId,addressId,null,now)}, visible_products AS (
   SELECT p.id,p."familyId" FROM "Product" p LEFT JOIN "ProductFamily" f ON f.id=p."familyId"
   LEFT JOIN "Brand" b ON b.id=p."brandId"
   WHERE p.active AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))})
    AND (p."familyId" IS NULL OR f.active)
    AND (${search}::text IS NULL OR p.name ILIKE '%'||${search}||'%' OR p.code ILIKE '%'||${search}||'%' OR b.name ILIKE '%'||${search}||'%')
  ), eligible_offers AS (
   SELECT l.id,l."productId",l."supplierId" FROM "SupplierListing" l JOIN visible_products p ON p.id=l."productId"
   JOIN open_rates r ON r."supplierId"=l."supplierId" JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
   WHERE l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
    AND l."minOrderQty">0 AND l."packSize">0 AND l."stepQty">0 AND l."unitPrice">0
    AND (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId" WHERE b."listingId"=l.id)>=l."minOrderQty"
  ), page AS (
   SELECT DISTINCT p.id AS "productId",p."familyId" FROM visible_products p JOIN eligible_offers e ON e."productId"=p.id
   WHERE (${after}::uuid IS NULL OR p.id>${after}::uuid) ORDER BY p.id LIMIT 26
  )
  SELECT page."productId",
   ARRAY(SELECT e.id::text FROM eligible_offers e WHERE e."productId"=page."productId" ORDER BY e.id LIMIT 101) AS "offerIds",
   (SELECT COUNT(*)::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "offerCount",
   (SELECT COUNT(DISTINCT e."supplierId")::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "supplierCount",
   CASE WHEN page."familyId" IS NULL THEN 1 ELSE 1 END AS "optionCount"
  FROM page ORDER BY page."productId"`;
  const page=rows.slice(0,25),cards=await areaProductCards(tx,page,now);
  const last=page[page.length-1];
  return {addressId,items:cards,nextCursor:rows.length>25&&last?Buffer.from(JSON.stringify({addressId,id:last.productId})).toString('base64url'):null};
 });
}
