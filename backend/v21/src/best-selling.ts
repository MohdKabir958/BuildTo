import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {uuid,record,integer} from './catalog-validation';
import {serializable} from './transaction';
import {activeCategoryIds} from './catalog-visibility';
import {areaProductCards,type AreaProductSelection} from './catalog-read';
import {orderableAddressCtes,priceableListingSql} from './home-eligibility';
const WINDOW_MS=30*86400000;
type Ranked=AreaProductSelection&{deliveredOrderCount:number;latestDeliveryAt:Date};
type Cursor={count:number;last:Date;id:string};
function badCursor():never{throw new ApiError(400,'INVALID_BEST_SELLING_CURSOR','Invalid cursor for this delivery location.');}
function decode(value:unknown,addressId:string,areaId:string|null):Cursor|null{
 if(value===undefined)return null;
 if(typeof value!=='string'||value.length>400||!/^[A-Za-z0-9_-]+$/.test(value))return badCursor();
 try{
  const c=record(JSON.parse(Buffer.from(value,'base64url').toString('utf8')),['addressId','areaId','count','last','id']);
  if(c.addressId!==addressId||c.areaId!==areaId||typeof c.last!=='string')return badCursor();
  const last=new Date(c.last);if(!Number.isFinite(last.getTime())||last.toISOString()!==c.last)return badCursor();
  return {count:integer(c.count,'count',1,2147483647),last,id:uuid(c.id,'productId')};
 }catch{return badCursor();}
}
export async function bestSellingFeed(db:PrismaClient,userId:string,addressInput:unknown,areaInput:unknown,cursorInput:unknown,limit:number,now=new Date()){
 const addressId=uuid(addressInput,'addressId').toLowerCase(),areaId=areaInput===undefined?null:uuid(areaInput,'areaId').toLowerCase();
 const after=decode(cursorInput,addressId,areaId),from=new Date(now.getTime()-WINDOW_MS);
 return serializable(db,async tx=>{
  if(!await tx.address.findFirst({where:{id:addressId,userId,deletedAt:null},select:{id:true}}))throw new ApiError(404,'NOT_FOUND','Delivery address not found.');
  const ids=await activeCategoryIds(tx);
  const empty={addressId,areaId,windowDays:30,items:[],nextCursor:null};
  if(!ids.length)return empty;
  const rows=await tx.$queryRaw<Ranked[]>`
  WITH ${orderableAddressCtes(userId,addressId,areaId,now)}, visible_products AS (
   SELECT p.id,p."familyId" FROM "Product" p LEFT JOIN "ProductFamily" f ON f.id=p."familyId"
   WHERE p.active AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))}) AND (p."familyId" IS NULL OR f.active)
  ), eligible_offers AS (
   SELECT l.id,l."productId",l."supplierId",sup."displayName" AS "supplierName",
    r."deliveryFeePaise"::text AS "deliveryFeePaise",r."minimumPaise"::text AS "minimumPaise",
    r."freeAbovePaise"::text AS "freeAbovePaise"
   FROM "SupplierListing" l JOIN visible_products p ON p.id=l."productId"
   JOIN open_rates r ON r."supplierId"=l."supplierId" JOIN "Supplier" sup ON sup.id=l."supplierId"
   JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
   WHERE l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
    AND l."minOrderQty">0 AND l."minOrderQty"<'Infinity'::numeric AND l."packSize">0 AND l."packSize"<'Infinity'::numeric
    AND l."stepQty">0 AND l."stepQty"<'Infinity'::numeric AND (l."maxOrderQty" IS NULL OR l."maxOrderQty">=l."minOrderQty")
    AND l."unitPrice">0 AND l."unitPrice"<'Infinity'::numeric
    ${priceableListingSql(now)}
    AND (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId" WHERE b."listingId"=l.id)>=l."minOrderQty"
  ), purchasable_products AS (SELECT DISTINCT "productId" FROM eligible_offers),
  -- The listing-to-product identity is immutable. Historical suppliers need
  -- not still be active; current address eligibility is checked separately.
  candidate_lines AS (
   SELECT i.id,po.id AS "orderId",l."productId",i."supplierOrderId",po."customerId",i.quantity,po."placedAt",so."supplierId"
   FROM "SupplierOrderItem" i JOIN "SupplierListing" l ON l.id=i."listingId" JOIN purchasable_products p ON p."productId"=l."productId"
   JOIN "SupplierOrder" so ON so.id=i."supplierOrderId" AND so."supplierId"=l."supplierId"
   JOIN "PurchaseOrder" po ON po.id=so."purchaseOrderId"
   WHERE po.status<>'CANCELLED' AND so.status NOT IN ('CANCELLED','REJECTED')
  ), verified_deliveries AS (
   SELECT c.id AS "lineId",sh."deliveredAt",si."deliveredQty"-si."returnedQty" AS net
   FROM candidate_lines c JOIN "ShipmentItem" si ON si."supplierOrderItemId"=c.id
   JOIN "Shipment" sh ON sh.id=si."shipmentId" AND sh."supplierOrderId"=c."supplierOrderId" AND sh."supplierId"=c."supplierId"
   WHERE sh.status IN ('DELIVERED','PARTIALLY_DELIVERED') AND si."deliveredQty">0
    AND sh."deliveredAt">=c."placedAt" AND sh."deliveredAt"<=${now}
    AND ((sh."handoverMethod"='OTP' AND sh."otpVerifiedAt"<=sh."deliveredAt")
     OR (sh."handoverMethod"='APPROVED_EXCEPTION' AND sh."exceptionApprovedAt"<=sh."deliveredAt" AND sh."exceptionApprovedById" IS NOT NULL))
  ), delivery_totals AS (
   SELECT "lineId",SUM(net) AS net,MAX("deliveredAt") FILTER (WHERE net>0 AND "deliveredAt">=${from}) AS latest
   FROM verified_deliveries GROUP BY "lineId"
   HAVING MAX("deliveredAt") FILTER (WHERE net>0 AND "deliveredAt">=${from}) IS NOT NULL
  ), qualifying_orders AS (
   SELECT c."productId",c."orderId",MAX(d.latest) AS latest
   FROM delivery_totals d JOIN candidate_lines c ON c.id=d."lineId"
   LEFT JOIN LATERAL (
    SELECT COALESCE(SUM(ri.quantity),0) AS qty FROM "ReturnItem" ri JOIN "ReturnRequest" rr ON rr.id=ri."returnId"
    WHERE ri."supplierOrderItemId"=c.id AND rr."supplierOrderId"=c."supplierOrderId" AND rr."customerId"=c."customerId"
     AND rr.status IN ('RECEIVED','RESOLVED')
   ) returned ON true
   -- Existing return contract treats shipment returnedQty and separately
   -- received return requests as distinct deductions. No pending claims.
   WHERE LEAST(d.net,c.quantity)>returned.qty
   GROUP BY c."productId",c."orderId"
  ), rankings AS (
   SELECT "productId",COUNT(*)::int AS "deliveredOrderCount",MAX(latest) AS "latestDeliveryAt"
   FROM qualifying_orders GROUP BY "productId"
  ), page AS (
   SELECT rank.*,p."familyId" FROM rankings rank JOIN visible_products p ON p.id=rank."productId"
   WHERE (${after?.count??null}::int IS NULL OR rank."deliveredOrderCount"<${after?.count??null}::int
    OR (rank."deliveredOrderCount"=${after?.count??null}::int AND (rank."latestDeliveryAt"<${after?.last??null}::timestamptz
     OR (rank."latestDeliveryAt"=${after?.last??null}::timestamptz AND rank."productId">${after?.id??null}::uuid))))
   ORDER BY rank."deliveredOrderCount" DESC,rank."latestDeliveryAt" DESC,rank."productId" LIMIT ${limit+1}
  )
  SELECT page."productId",page."deliveredOrderCount",page."latestDeliveryAt",
   ARRAY(SELECT e.id::text FROM eligible_offers e WHERE e."productId"=page."productId" ORDER BY e.id LIMIT 101) AS "offerIds",
   COALESCE((SELECT jsonb_agg(jsonb_build_object('listingId',e.id::text,
     'supplierName',e."supplierName",'deliveryFeePaise',e."deliveryFeePaise",
     'minimumPaise',e."minimumPaise",'freeAbovePaise',e."freeAbovePaise") ORDER BY e.id)
    FROM (SELECT * FROM eligible_offers WHERE "productId"=page."productId"
     ORDER BY id LIMIT 101) e),'[]'::jsonb) AS "offerMeta",
   (SELECT COUNT(*)::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "offerCount",
   (SELECT COUNT(DISTINCT e."supplierId")::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "supplierCount",
   CASE WHEN page."familyId" IS NULL THEN 1 ELSE (SELECT COUNT(DISTINCT p.id)::int FROM visible_products p JOIN purchasable_products e ON e."productId"=p.id WHERE p."familyId"=page."familyId") END AS "optionCount"
  FROM page ORDER BY page."deliveredOrderCount" DESC,page."latestDeliveryAt" DESC,page."productId"`;
  const page=rows.slice(0,limit),last=page[page.length-1],cards=await areaProductCards(tx,page,now);
  return {addressId,areaId,windowDays:30,items:cards.map((card,i)=>({...card,deliveredOrderCount:page[i].deliveredOrderCount,latestDeliveryAt:page[i].latestDeliveryAt.toISOString()})),
   nextCursor:rows.length>limit&&last?Buffer.from(JSON.stringify({addressId,areaId,count:last.deliveredOrderCount,last:last.latestDeliveryAt.toISOString(),id:last.productId})).toString('base64url'):null};
 });
}
