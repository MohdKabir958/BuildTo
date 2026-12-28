import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {uuid} from './catalog-validation';
import {serializable} from './transaction';
import {activeCategoryIds,visibleProductWhere} from './catalog-visibility';
import {areaProductCards,addressOfferDTOs,type AreaProductSelection,type AddressOfferSelection} from './catalog-read';
import {orderableAddressCtes} from './home-eligibility';

// Address-scoped catalog: only suppliers who can deliver to this address now.
// Guest/global catalog stays public and labelled STOCK_ONLY; never mix.
export async function addressProducts(db:PrismaClient,userId:string,addressInput:unknown,searchInput?:string,categoryInput?:string,cursorInput?:string,supplierInput?:string){
 const addressId=uuid(addressInput,'addressId').toLowerCase();
 const categoryId=categoryInput?uuid(categoryInput,'categoryId').toLowerCase():null;
 const supplierId=supplierInput?uuid(supplierInput,'supplierId').toLowerCase():null;
 let after:string|null=null;
 if(cursorInput){
  try{const c=JSON.parse(Buffer.from(cursorInput,'base64url').toString('utf8'));
   // Cursor is bound to the full filter set: changing address/supplier/
   // category/search must restart paging, never leak the old scope.
   if(c.addressId!==addressId||(c.supplierId??null)!==supplierId||
      (c.categoryId??null)!==categoryId||(c.search??null)!==(searchInput?.trim()||null))
    throw new Error('cursor');
   after=uuid(c.id,'cursor');
  }catch{throw new ApiError(400,'INVALID_CURSOR','Invalid cursor for this delivery location.');}
 }
 const search=searchInput?.trim()||null;
 if(search&&(search.length>80||/[\x00-\x1f\x7f]/.test(search)))throw new ApiError(400,'INVALID_SEARCH','Invalid search filter.');
 // Escape ILIKE wildcards: "%"/"_" in user search are literal characters,
 // never pattern operators that would match the whole catalog.
 const searchPattern=search?.replace(/[\\%_]/g,'\\$&')??null;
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
    AND (${searchPattern}::text IS NULL OR p.name ILIKE '%'||${searchPattern}||'%' ESCAPE '\\' OR p.code ILIKE '%'||${searchPattern}||'%' ESCAPE '\\' OR b.name ILIKE '%'||${searchPattern}||'%' ESCAPE '\\')
  ), eligible_offers AS (
   SELECT l.id,l."productId",l."supplierId",s."displayName" AS "supplierName",
    r."deliveryFeePaise"::text AS "deliveryFeePaise",
    r."minimumPaise"::text AS "minimumPaise",
    r."freeAbovePaise"::text AS "freeAbovePaise"
   FROM "SupplierListing" l JOIN visible_products p ON p.id=l."productId"
   JOIN open_rates r ON r."supplierId"=l."supplierId"
   JOIN "Supplier" s ON s.id=l."supplierId"
   JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
   AND (${supplierId}::uuid IS NULL OR l."supplierId"=${supplierId}::uuid)
   WHERE l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
    AND l."minOrderQty">0 AND l."minOrderQty"<'Infinity'::numeric
    AND l."packSize">0 AND l."packSize"<'Infinity'::numeric
    AND l."stepQty">0 AND l."stepQty"<'Infinity'::numeric
    AND (l."maxOrderQty" IS NULL OR l."maxOrderQty">=l."minOrderQty")
    AND l."unitPrice">0 AND l."unitPrice"<'Infinity'::numeric
    AND (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId" WHERE b."listingId"=l.id)>=l."minOrderQty"
  ), page AS (
   SELECT DISTINCT p.id AS "productId",p."familyId" FROM visible_products p JOIN eligible_offers e ON e."productId"=p.id
   WHERE (${after}::uuid IS NULL OR p.id>${after}::uuid) ORDER BY p.id LIMIT 26
  )
  SELECT page."productId",
   ARRAY(SELECT e.id::text FROM eligible_offers e WHERE e."productId"=page."productId" ORDER BY e.id LIMIT 101) AS "offerIds",
   COALESCE((SELECT jsonb_agg(jsonb_build_object('listingId',e.id::text,
     'supplierName',e."supplierName",'deliveryFeePaise',e."deliveryFeePaise",
     'minimumPaise',e."minimumPaise",'freeAbovePaise',e."freeAbovePaise") ORDER BY e.id)
    FROM (SELECT * FROM eligible_offers WHERE "productId"=page."productId"
     ORDER BY id LIMIT 101) e),'[]'::jsonb) AS "offerMeta",
   (SELECT COUNT(*)::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "offerCount",
   (SELECT COUNT(DISTINCT e."supplierId")::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "supplierCount",
   -- Family options count only address-eligible siblings (open, flat-rate,
   -- in-stock offers in this view). Counting 1 always let ADD bypass option
   -- choice; counting global siblings would block ADD when the other
   -- options cannot deliver to this address at all.
   CASE WHEN page."familyId" IS NULL THEN 1 ELSE
    (SELECT COUNT(DISTINCT p.id)::int FROM visible_products p
     JOIN eligible_offers e ON e."productId"=p.id
     WHERE p."familyId"=page."familyId") END AS "optionCount"
  FROM page ORDER BY page."productId"`;
  const page=rows.slice(0,25),cards=await areaProductCards(tx,page,now);
  const last=page[page.length-1];
  return {addressId,supplierId,items:cards,nextCursor:rows.length>25&&last?Buffer.from(JSON.stringify({addressId,supplierId,categoryId,search,id:last.productId})).toString('base64url'):null};
 });
}

// Address-scoped offers for one product: the priced, orderable counterpart of
// the public offers page (which hides price/ADD). Eligibility is identical to
// addressProducts eligible_offers — same orderableAddressCtes (service-area
// PIN/geo, cheapest flat rate, open hours) plus approved listing and stock
// >= minimum — so an offer here is exactly an offer the catalog card showed,
// freshly checked instead of trusted from a stale card. Owned-address 404 is
// checked first, then cursor scope, then product visibility; a visible
// product with no eligible offers is 200 with an empty page.
export async function addressProductOffers(db:PrismaClient,userId:string,productInput:unknown,addressInput:unknown,cursorInput?:string){
 const productId=uuid(productInput,'productId').toLowerCase();
 const addressId=uuid(addressInput,'addressId').toLowerCase();
 const now=new Date();
 return serializable(db,async tx=>{
  if(!await tx.address.findFirst({where:{id:addressId,userId,deletedAt:null},select:{id:true}}))
   throw new ApiError(404,'NOT_FOUND','Delivery address not found.');
  let after:string|null=null;
  if(cursorInput){
   try{const c=JSON.parse(Buffer.from(cursorInput,'base64url').toString('utf8'));
    // Cursor is bound to address+product: replaying it under another
    // address or product must restart paging, never leak the old scope.
    if(c.addressId!==addressId||c.productId!==productId)throw new Error('cursor');
    after=uuid(c.id,'cursor').toLowerCase();
   }catch{throw new ApiError(400,'INVALID_CURSOR','Invalid cursor for this delivery location.');}
  }
  const ids=await activeCategoryIds(tx);
  const product=ids.length?await tx.product.findFirst({
   where:{...visibleProductWhere(ids),id:productId},select:{id:true}}):null;
  if(!product)throw new ApiError(404,'NOT_FOUND','Catalog product not found.');
  const rows=await tx.$queryRaw<AddressOfferSelection[]>`
  WITH ${orderableAddressCtes(userId,addressId,null,now)}
  SELECT l.id::text AS "listingId",s."displayName" AS "supplierName",
   r."deliveryFeePaise"::text AS "deliveryFeePaise",
   r."minimumPaise"::text AS "minimumPaise",
   r."freeAbovePaise"::text AS "freeAbovePaise",r."areaId"::text AS "areaId"
  FROM "SupplierListing" l
  JOIN open_rates r ON r."supplierId"=l."supplierId"
  JOIN "Supplier" s ON s.id=l."supplierId"
  JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
  WHERE l."productId"=${productId}::uuid
   AND (${after}::uuid IS NULL OR l.id>${after}::uuid)
   AND l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
   AND l."minOrderQty">0 AND l."minOrderQty"<'Infinity'::numeric
   AND l."packSize">0 AND l."packSize"<'Infinity'::numeric
   AND l."stepQty">0 AND l."stepQty"<'Infinity'::numeric
   AND (l."maxOrderQty" IS NULL OR l."maxOrderQty">=l."minOrderQty")
   AND l."unitPrice">0 AND l."unitPrice"<'Infinity'::numeric
   AND (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId" WHERE b."listingId"=l.id)>=l."minOrderQty"
  ORDER BY l.id LIMIT 51`;
  const page=rows.slice(0,50),items=await addressOfferDTOs(tx,page,now);
  const last=page[page.length-1];
  return {addressId,productId,items,nextCursor:rows.length>50&&last?Buffer.from(JSON.stringify({addressId,productId,id:last.listingId})).toString('base64url'):null};
 });
}
