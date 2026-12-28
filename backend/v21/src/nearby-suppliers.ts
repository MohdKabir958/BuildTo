import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {uuid,requiredString,record,integer} from './catalog-validation';
import {serializable} from './transaction';
import {activeCategoryIds} from './catalog-visibility';
import {supplierOperatingHours} from './offer-availability';
import {orderableAddressCtes,priceableListingSql} from './home-eligibility';

type Tx=Prisma.TransactionClient;
async function ownAddress(tx:Tx,userId:string,addressId:string){
 if(!await tx.address.findFirst({where:{id:addressId,userId,deletedAt:null},select:{id:true}}))
  throw new ApiError(404,'NOT_FOUND','Delivery address not found.');
}
function locations(userId:string,addressId:string){
 return Prisma.sql`SELECT sa.id,sa.name FROM "Address" addr
 JOIN "City" city ON city.id=addr."cityId" AND city.active
 JOIN "ServiceArea" sa ON sa."cityId"=city.id AND sa.active
 WHERE addr.id=${addressId}::uuid AND addr."userId"=${userId}::uuid AND addr."deletedAt" IS NULL
 AND addr."postalCode"=ANY(sa."postalCodes")
 AND CASE WHEN sa."geoBoundary" IS NOT NULL THEN ST_Covers(sa."geoBoundary"::geometry,addr."geoPoint"::geometry)
 WHEN sa."geoCenter" IS NOT NULL AND sa."radiusKm" IS NOT NULL THEN ST_DWithin(sa."geoCenter",addr."geoPoint",sa."radiusKm"::double precision*1000)
 WHEN sa."geoBoundary" IS NULL AND sa."geoCenter" IS NULL AND sa."radiusKm" IS NULL THEN true ELSE false END`;
}
export async function addressAreas(db:PrismaClient,userId:string,addressInput:unknown){
 const addressId=uuid(addressInput,'addressId').toLowerCase();
 return serializable(db,async tx=>{
  await ownAddress(tx,userId,addressId);
  return tx.$queryRaw<{id:string;name:string}[]>`
   WITH location AS (${locations(userId,addressId)})
   SELECT id,name FROM location ORDER BY name,id`;
 });
}
type Cursor={addressId:string;categoryId:string|null;search:string;rank:number;id:string};
function decode(value:unknown,addressId:string,categoryId:string|null,search:string):Cursor|null{
 if(value===undefined)return null;
 const invalid=()=>new ApiError(400,'INVALID_CURSOR','Choose the delivery location again.');
 if(typeof value!=='string'||value.length>600||!/^[A-Za-z0-9_-]+$/.test(value))throw invalid();
 try{
  const o=record(JSON.parse(Buffer.from(value,'base64url').toString('utf8')),['addressId','categoryId','search','rank','id']);
  if(o.addressId!==addressId||o.categoryId!==categoryId||o.search!==search)throw invalid();
  return {addressId,categoryId,search,rank:integer(o.rank,'rank',0,2),id:uuid(o.id,'cursor')};
 }catch{throw invalid();}
}
type NearbyRow={id:string;displayName:string;areaId:string;rank:number;
 deliveryFeePaise:string;minimumPaise:string;freeAbovePaise:string|null};
// Nearby = orderable now, exactly like the address catalog: same
// orderableAddressCtes (PIN/geo coverage, cheapest flat rate only, reviewed
// hours and currently OPEN) plus at least one approved in-stock listing in
// the chosen category. Closed, hours-unverified, freight-quote-only and
// out-of-stock suppliers are not listed as serviceable nearby suppliers.
export async function nearbySuppliers(db:PrismaClient,userId:string,addressInput:unknown,categoryInput:unknown,searchInput:unknown,cursorInput:unknown,now=new Date()){
 const addressId=uuid(addressInput,'addressId').toLowerCase();
 const categoryId=categoryInput===undefined?null:uuid(categoryInput,'categoryId').toLowerCase();
 const search=searchInput===undefined||searchInput===''?'':requiredString(searchInput,'search',80).toLowerCase();
 const cursor=decode(cursorInput,addressId,categoryId,search);
 return serializable(db,async tx=>{
  await ownAddress(tx,userId,addressId);
  const ids=await activeCategoryIds(tx,categoryId??undefined);
  if(!ids.length)return {items:[],nextCursor:null};
  const rows=await tx.$queryRaw<NearbyRow[]>`
  WITH ${orderableAddressCtes(userId,addressId,null,now)}
  SELECT s.id,s."displayName",r."areaId"::text AS "areaId",0 AS rank,
   r."deliveryFeePaise"::text AS "deliveryFeePaise",
   r."minimumPaise"::text AS "minimumPaise",
   r."freeAbovePaise"::text AS "freeAbovePaise"
  FROM open_rates r
  JOIN "Supplier" s ON s.id=r."supplierId"
  WHERE strpos(lower(s."displayName"),${search})>0
   AND (${cursor?.id??null}::uuid IS NULL OR s.id>${cursor?.id??null}::uuid)
   AND EXISTS(
    SELECT 1 FROM "SupplierListing" l
    JOIN "Product" p ON p.id=l."productId" AND p.active
    LEFT JOIN "ProductFamily" family ON family.id=p."familyId"
    JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
    WHERE l."supplierId"=s.id
     AND l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
     AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))})
     AND (p."familyId" IS NULL OR family.active)
     AND l."minOrderQty">0 AND l."minOrderQty"<'Infinity'::numeric
     AND l."packSize">0 AND l."packSize"<'Infinity'::numeric
     AND l."stepQty">0 AND l."stepQty"<'Infinity'::numeric
     AND (l."maxOrderQty" IS NULL OR l."maxOrderQty">=l."minOrderQty")
     AND l."unitPrice">0 AND l."unitPrice"<'Infinity'::numeric
     ${priceableListingSql(now)}
     AND (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b
      JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId"
      WHERE b."listingId"=l.id)>=l."minOrderQty")
  ORDER BY s.id LIMIT 21`;
  const page=rows.slice(0,20),last=page[page.length-1];
  const items=await Promise.all(page.map(async ({rank,...row})=>{
   const hours=await supplierOperatingHours(tx,row.id,now);
   return {...row,deliveryMode:'FLAT' as const,stockStatus:'SUFFICIENT' as const,
    serviceability:'SERVICEABLE',storeStatus:hours.status,nextOpening:hours.nextOpening,
    distanceKm:null,eta:null,requiresDeliveryConfirmation:true};
  }));
  return {items,nextCursor:rows.length>20&&last?Buffer.from(JSON.stringify({addressId,categoryId,search,rank:last.rank,id:last.id})).toString('base64url'):null};
 });
}
