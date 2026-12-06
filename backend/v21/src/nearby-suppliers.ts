import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {uuid,requiredString,record,integer} from './catalog-validation';
import {serializable} from './transaction';
import {activeCategoryIds} from './catalog-visibility';
import {supplierOperatingHours} from './offer-availability';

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
type NearbyRow={id:string;displayName:string;areaId:string;deliveryMode:'FLAT'|'FREIGHT_QUOTE';rank:number;stockStatus:'SUFFICIENT'|'OUT_OF_STOCK'|'UNVERIFIED'};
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
  WITH location AS (${locations(userId,addressId)}), rate_candidates AS (
   SELECT s.id,s."displayName",loc.id AS "areaId",rate.id AS "rateId",
    rate."baseFeePaise"+rate."handlingFeePaise" AS fee,
    (rate."weightCapacityKg" IS NULL AND rate."volumeCapacityM3" IS NULL
     AND rate."perKmPaise"=0 AND rate."perTonneKmPaise"=0 AND rate."perCubicMetreKmPaise"=0
     AND NOT EXISTS(SELECT 1 FROM "SupplierFreightBracket" b WHERE b."deliveryRateId"=rate.id AND b.active)) AS flat
   FROM location loc JOIN "SupplierServiceArea" ssa ON ssa."areaId"=loc.id AND ssa.active
   JOIN "Supplier" s ON s.id=ssa."supplierId" AND s.approval='APPROVED' AND s."suspendedAt" IS NULL
   JOIN "SupplierDeliveryRate" rate ON rate."supplierId"=s.id AND rate."areaId"=loc.id AND rate.active
    AND rate."effectiveFrom"<=${now} AND (rate."effectiveTo" IS NULL OR rate."effectiveTo">${now})
   WHERE strpos(lower(s."displayName"),${search})>0
  ), selected_rates AS (
   SELECT DISTINCT ON(id) id,"displayName","areaId",flat FROM rate_candidates
   ORDER BY id,flat DESC,fee,"areaId","rateId"
  ), offers AS (
   SELECT l."supplierId",l."minOrderQty",
   (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b
    JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId"
    WHERE b."listingId"=l.id) AS available
   FROM "SupplierListing" l JOIN selected_rates r ON r.id=l."supplierId"
   JOIN "Product" p ON p.id=l."productId" AND p.active
   LEFT JOIN "ProductFamily" family ON family.id=p."familyId"
   JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
   WHERE l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
    AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))})
    AND (p."familyId" IS NULL OR family.active)
    AND l."minOrderQty">0 AND l."minOrderQty"<'Infinity'::numeric
    AND l."packSize">0 AND l."packSize"<'Infinity'::numeric
    AND l."stepQty">0 AND l."stepQty"<'Infinity'::numeric
    AND (l."maxOrderQty" IS NULL OR l."maxOrderQty">=l."minOrderQty")
    AND l."unitPrice">0 AND l."unitPrice"<'Infinity'::numeric
  ), stock AS (
   SELECT "supplierId",CASE WHEN bool_or(available>="minOrderQty") THEN 'SUFFICIENT'
    WHEN bool_or(available IS NULL) THEN 'UNVERIFIED' ELSE 'OUT_OF_STOCK' END AS "stockStatus"
   FROM offers GROUP BY "supplierId"
  ), ranked AS (
   SELECT r.id,r."displayName",r."areaId",CASE WHEN r.flat THEN 'FLAT' ELSE 'FREIGHT_QUOTE' END AS "deliveryMode",s."stockStatus",
    CASE WHEN h.id IS NULL THEN 2 WHEN EXISTS(
      SELECT 1 FROM jsonb_array_elements(COALESCE(h.exceptions->to_char(clock.t,'YYYY-MM-DD'),h."weeklyHours"->(EXTRACT(ISODOW FROM clock.t)::int-1))) w
      WHERE (w->>0)::int<=EXTRACT(HOUR FROM clock.t)*60+EXTRACT(MINUTE FROM clock.t)
       AND (w->>1)::int>EXTRACT(HOUR FROM clock.t)*60+EXTRACT(MINUTE FROM clock.t)
    ) THEN 0 ELSE 1 END AS rank
   FROM selected_rates r JOIN stock s ON s."supplierId"=r.id
   LEFT JOIN LATERAL (SELECT os.id,os."weeklyHours",os.exceptions FROM "SupplierOperatingSchedule" os
    WHERE os."supplierId"=r.id AND os."reviewStatus"='APPROVED' AND os."effectiveFrom"<=${now}
    ORDER BY os."effectiveFrom" DESC LIMIT 1) h ON true
   CROSS JOIN (SELECT ${now}::timestamptz AT TIME ZONE 'Asia/Kolkata' AS t) clock
  )
  SELECT * FROM ranked WHERE (${cursor?.rank??null}::int IS NULL OR (rank,id)>(${cursor?.rank??null}::int,${cursor?.id??null}::uuid))
  ORDER BY rank,id LIMIT 21`;
  const page=rows.slice(0,20),last=page[page.length-1];
  const items=await Promise.all(page.map(async ({rank,...row})=>{
   const hours=await supplierOperatingHours(tx,row.id,now);
   return {...row,serviceability:'SERVICEABLE',storeStatus:hours.status,nextOpening:hours.nextOpening,
    distanceKm:null,eta:null,requiresDeliveryConfirmation:true};
  }));
  return {items,nextCursor:rows.length>20&&last?Buffer.from(JSON.stringify({addressId,categoryId,search,rank:last.rank,id:last.id})).toString('base64url'):null};
 });
}
