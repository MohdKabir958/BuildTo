import {Prisma,PrismaClient,type ListingDailyDeal} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,uuid,quantity,rupeePrice} from './catalog-validation';
import {checkedQuantity} from './checkout-validation';
import {requireAdminPermission} from './permissions';
import {serializable} from './transaction';
import {orderableAddressCtes,priceableListingSql} from './home-eligibility';
import {activeCategoryIds,sellableProductWhere,sellableListingIds,approvedPhotoImageWhere} from './catalog-visibility';
type Tx=Prisma.TransactionClient;
const invalid=(message:string)=>new ApiError(400,'INVALID_DAILY_DEAL',message);
const conflict=(message:string)=>new ApiError(409,'DAILY_DEAL_CONFLICT',message);
const unavailable=(message:string)=>new ApiError(422,'DAILY_DEAL_INELIGIBLE',message);
function timestamp(x:unknown):Date{
 if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(x))throw invalid('Use a UTC ISO timestamp.');
 const d=new Date(x);if(!Number.isFinite(d.valueOf())||d.toISOString()!==(x.includes('.')?x:x.replace(/Z$/,'.000Z')))throw invalid('Invalid timestamp.');
 return d;
}
const day=86400000,offset=330*60000;
function window(startsAt:Date,endsAt:Date){
 const midnight=(Math.floor((startsAt.getTime()+offset)/day)+1)*day-offset;
 if(endsAt<=startsAt||endsAt.getTime()>midnight)throw invalid('Deal must end after its start and no later than next IST midnight.');
}
const optionalQty=(x:unknown,name:string)=>x===undefined||x===null?null:quantity(x,name);
async function manager(tx:Tx,userId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${userId}::uuid FOR SHARE`;
 return requireAdminPermission(tx,userId,'PROMOTION_MANAGE');
}
function dto(d:ListingDailyDeal){
 return {id:d.id,listingId:d.listingId,areaId:d.areaId,saleUnitCode:d.saleUnitCode,packSize:d.packSize.toString(),
 taxRateBps:d.taxRateBps,taxInclusive:d.taxInclusive,referencePrice:d.referencePrice.toString(),dealPrice:d.dealPrice.toString(),
 maxOrderQty:d.maxOrderQty.toString(),globalQtyLimit:d.globalQtyLimit?.toString()??null,perCustomerQtyLimit:d.perCustomerQtyLimit?.toString()??null,
 startsAt:d.startsAt.toISOString(),endsAt:d.endsAt.toISOString(),reviewStatus:d.reviewStatus,reviewedByUserId:d.reviewedByUserId,
 reviewedAt:d.reviewedAt?.toISOString()??null,revokedByUserId:d.revokedByUserId,revokedAt:d.revokedAt?.toISOString()??null,updatedAt:d.updatedAt.toISOString()};
}
/** Audit before/after is a strict whitelist of deal terms only: reviewer/
 * revoker identities and any future row field stay out of the audit log. */
export function dailyDealAuditState(d:ListingDailyDeal){
 return {id:d.id,listingId:d.listingId,areaId:d.areaId,saleUnitCode:d.saleUnitCode,
  packSize:d.packSize.toString(),taxRateBps:d.taxRateBps,taxInclusive:d.taxInclusive,
  referencePrice:d.referencePrice.toString(),dealPrice:d.dealPrice.toString(),
  maxOrderQty:d.maxOrderQty.toString(),
  globalQtyLimit:d.globalQtyLimit?.toString()??null,
  perCustomerQtyLimit:d.perCustomerQtyLimit?.toString()??null,
  startsAt:d.startsAt.toISOString(),endsAt:d.endsAt.toISOString(),
  reviewStatus:d.reviewStatus};
}
async function audit(tx:Tx,userId:string,role:string,row:ListingDailyDeal,action:string,before?:ListingDailyDeal){
 await tx.auditEvent.create({data:{actorUserId:userId,actorRole:'ADMIN_'+role,entityType:'ListingDailyDeal',entityId:row.id,action,
 ...(before?{beforeState:dailyDealAuditState(before)}:{}),afterState:dailyDealAuditState(row)}});
}
async function exactListing(tx:Tx,listingId:string,now:Date){
 await tx.$queryRaw`SELECT id FROM "SupplierListing" WHERE id=${listingId}::uuid FOR UPDATE`;
 const ids=await activeCategoryIds(tx);
 const l=await tx.supplierListing.findFirst({where:{id:listingId,status:'APPROVED',active:true,deletedAt:null,publishedAt:{not:null,lte:now},
 supplier:{approval:'APPROVED',suspendedAt:null},product:sellableProductWhere(ids),unit:{active:true}}});
 if(!l||!(await sellableListingIds(tx,[listingId],ids,now)).has(listingId))
  throw unavailable('Choose a currently published, eligible listing.');
 return l;
}
type Listing=Awaited<ReturnType<typeof exactListing>>;
async function eligibleTerms(tx:Tx,l:Listing,d:{areaId:string|null;dealPrice:Prisma.Decimal;maxOrderQty:Prisma.Decimal;globalQtyLimit:Prisma.Decimal|null;perCustomerQtyLimit:Prisma.Decimal|null;startsAt:Date;endsAt:Date}){
 window(d.startsAt,d.endsAt);
 if(!d.dealPrice.isFinite()||!l.unitPrice.isFinite()||
  !d.maxOrderQty.isFinite()||!l.unitPrice.gt(d.dealPrice)||!d.dealPrice.gt(0))
  throw unavailable('Deal price must be finite and less than the current exact listing price.');
 checkedQuantity(l,d.maxOrderQty);
 if(d.globalQtyLimit?.lt(d.maxOrderQty)||d.perCustomerQtyLimit?.lt(d.maxOrderQty))throw invalid('Quantity limits must cover the maximum per order.');
 if(d.areaId&&!await tx.supplierServiceArea.findFirst({where:{supplierId:l.supplierId,areaId:d.areaId,active:true,area:{active:true,city:{active:true}}}}))throw unavailable('Listing supplier does not cover this active area.');
 if(await tx.supplierPriceTier.count({where:{listingId:l.id,active:true,effectiveFrom:{lt:d.endsAt},OR:[{effectiveUntil:null},{effectiveUntil:{gt:d.startsAt}}]}}))throw unavailable('Deal overlaps quantity-tier pricing.');
}
export async function createDailyDeal(db:PrismaClient,userId:string,input:unknown){
 const o=record(input,['listingId','areaId','dealPrice','maxOrderQty','globalQtyLimit','perCustomerQtyLimit','startsAt','endsAt']);
 const listingId=uuid(o.listingId,'listingId').toLowerCase();
 const terms={areaId:o.areaId===undefined||o.areaId===null?null:uuid(o.areaId,'areaId').toLowerCase(),
 dealPrice:rupeePrice(o.dealPrice,'dealPrice'),maxOrderQty:quantity(o.maxOrderQty,'maxOrderQty'),
 globalQtyLimit:optionalQty(o.globalQtyLimit,'globalQtyLimit'),perCustomerQtyLimit:optionalQty(o.perCustomerQtyLimit,'perCustomerQtyLimit'),
 startsAt:timestamp(o.startsAt),endsAt:timestamp(o.endsAt)};
 return serializable(db,async tx=>{
  const {role}=await manager(tx,userId);const now=new Date();
  if(terms.endsAt<=now)throw invalid('Deal must not already have ended.');
  const l=await exactListing(tx,listingId,now);await eligibleTerms(tx,l,terms);
  const row=await tx.listingDailyDeal.create({data:{listingId,...terms,saleUnitCode:l.unitCode,packSize:l.packSize,
   referencePrice:l.unitPrice,taxRateBps:l.taxRateBps,taxInclusive:l.taxInclusive}});
  await audit(tx,userId,role,row,'DAILY_DEAL_DRAFT_CREATED');return dto(row);
 });
}
export async function reviewDailyDeal(db:PrismaClient,userId:string,id:string,input:unknown){
 uuid(id,'dealId');const o=record(input,['decision','expectedUpdatedAt']),expected=timestamp(o.expectedUpdatedAt);
 const decision=o.decision;if(decision!=='APPROVED'&&decision!=='REJECTED'&&decision!=='REVOKED')throw invalid('Choose APPROVED, REJECTED or REVOKED.');
 return serializable(db,async tx=>{
  const {role}=await manager(tx,userId);
  await tx.$queryRaw`SELECT id FROM "ListingDailyDeal" WHERE id=${id}::uuid FOR UPDATE`;
  const old=await tx.listingDailyDeal.findUnique({where:{id}});
  if(!old)throw new ApiError(404,'NOT_FOUND','Deal not found.');
  if(old.updatedAt.getTime()!==expected.getTime())throw conflict('Deal changed. Refresh and retry.');
  if(decision==='REVOKED'?old.reviewStatus!=='APPROVED':old.reviewStatus!=='DRAFT')throw conflict('Invalid deal review transition.');
  const now=new Date();
  if(decision==='APPROVED'){
   if(old.endsAt<=now)throw unavailable('Deal has already ended.');
   const l=await exactListing(tx,old.listingId,now);
   if(l.unitCode!==old.saleUnitCode||!l.packSize.eq(old.packSize)||!l.unitPrice.eq(old.referencePrice)||l.taxInclusive!==old.taxInclusive||l.taxRateBps!==old.taxRateBps)throw conflict('Listing price basis changed; create a fresh draft.');
   await eligibleTerms(tx,l,old);
   if(await tx.listingDailyDeal.findFirst({where:{id:{not:id},listingId:old.listingId,reviewStatus:'APPROVED',startsAt:{lt:old.endsAt},endsAt:{gt:old.startsAt},
    ...(old.areaId?{OR:[{areaId:null},{areaId:old.areaId}]}:{})}}))throw conflict('Overlapping approved deal.');
  }
  const updatedAt=new Date(Math.max(now.getTime(),old.updatedAt.getTime()+1));
  const row=await tx.listingDailyDeal.update({where:{id},data:{reviewStatus:decision,updatedAt,
   ...(decision==='REVOKED'?{revokedAt:now,revokedByUserId:userId}:{reviewedAt:now,reviewedByUserId:userId})}});
  await audit(tx,userId,role,row,'DAILY_DEAL_'+decision,old);return dto(row);
 });
}
export async function listDailyDeals(db:PrismaClient,userId:string,cursor:unknown,limit:number,status:unknown){
 const after=cursor===undefined?null:uuid(cursor,'cursor');
 if(status!==undefined&&(typeof status!=='string'||!['DRAFT','APPROVED','REJECTED','REVOKED'].includes(status)))throw invalid('Invalid review status.');
 return serializable(db,async tx=>{
  await manager(tx,userId);
  const rows=await tx.listingDailyDeal.findMany({where:{...(after?{id:{gt:after}}:{}),...(typeof status==='string'?{reviewStatus:status}:{})},include:{listing:{select:{sku:true,product:{select:{name:true}},supplier:{select:{displayName:true}}}},area:{select:{name:true,city:{select:{name:true}}}}},orderBy:{id:'asc'},take:limit+1});
  const page=rows.slice(0,limit),hasMore=rows.length>limit;
  return {items:page.map(r=>({...dto(r),listingLabel:r.listing.product.name+' · '+r.listing.supplier.displayName+' · '+r.listing.sku,areaLabel:r.area?r.area.city.name+' / '+r.area.name:null})),
   nextCursor:hasMore&&page.length?page[page.length-1].id:null,hasMore,truncated:hasMore};
 });
}
type Cursor={end:Date;id:string};
function cursor(value:unknown,addressId:string,areaId:string|null):Cursor|null{
 if(value===undefined)return null;
 if(typeof value!=='string'||value.length>400||!/^[A-Za-z0-9_-]+$/.test(value))throw invalid('Invalid cursor.');
 try{
  const o=record(JSON.parse(Buffer.from(value,'base64url').toString('utf8')),['addressId','areaId','end','id']);
  if(o.addressId!==addressId||o.areaId!==areaId)throw invalid('Cursor belongs to another location.');
  return {end:timestamp(o.end),id:uuid(o.id,'cursor')};
 }catch{throw invalid('Invalid cursor.');}
}
type DealRow={id:string;listingId:string;productId:string;areaId:string;rateId:string;minimumPaise:bigint;deliveryFeePaise:bigint;freeAbovePaise:bigint|null;optionCount:number;offerCount:number;supplierCount:number;stock:Prisma.Decimal;globalRemaining:Prisma.Decimal|null;customerRemaining:Prisma.Decimal|null;availableQty:Prisma.Decimal;endsAt:Date};
export async function dailyDealFeed(db:PrismaClient,userId:string,addressInput:unknown,areaInput:unknown,cursorInput:unknown,limit:number,now=new Date()){
 const addressId=uuid(addressInput,'addressId').toLowerCase(),areaId=areaInput===undefined?null:uuid(areaInput,'areaId').toLowerCase(),after=cursor(cursorInput,addressId,areaId);
 return serializable(db,async tx=>{
  if(!await tx.address.findFirst({where:{id:addressId,userId,deletedAt:null},select:{id:true}}))throw new ApiError(404,'NOT_FOUND','Delivery address not found.');
  const ids=await activeCategoryIds(tx);
  if(!ids.length)return {addressId,areaId,items:[],nextCursor:null,hasMore:false,truncated:false};
  // Rank all matched flat rates exactly like checkout before applying a
  // scoped deal or optional chosen-area filter. Never advertise a deal that
  // checkout would select a different area for.
  const rows=await tx.$queryRaw<DealRow[]>`
  WITH ${orderableAddressCtes(userId,addressId,areaId,now)}, candidates AS (
   SELECT d.id,d."listingId",l."productId",l."supplierId",p."familyId",r."areaId",r."rateId",r."minimumPaise",r."deliveryFeePaise",r."freeAbovePaise",d."endsAt",l."minOrderQty",l."stepQty",l."maxOrderQty",d."maxOrderQty" AS "dealMax",d."dealPrice",d."taxInclusive",d."taxRateBps",
    stock.qty AS stock,
    CASE WHEN d."globalQtyLimit" IS NULL THEN NULL ELSE GREATEST(d."globalQtyLimit"-used.total,0) END AS "globalRemaining",
    CASE WHEN d."perCustomerQtyLimit" IS NULL THEN NULL ELSE GREATEST(d."perCustomerQtyLimit"-used.own,0) END AS "customerRemaining"
   FROM "ListingDailyDeal" d JOIN "SupplierListing" l ON l.id=d."listingId" JOIN open_rates r ON r."supplierId"=l."supplierId"
   JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
   JOIN "Product" p ON p.id=l."productId" AND p.active LEFT JOIN "ProductFamily" f ON f.id=p."familyId"
   CROSS JOIN LATERAL (SELECT SUM(b."onHandQty"-b."reservedQty") AS qty FROM "InventoryBalance" b JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId" WHERE b."listingId"=l.id) stock
   CROSS JOIN LATERAL (SELECT COALESCE(SUM(i.quantity),0) AS total,COALESCE(SUM(i.quantity) FILTER (WHERE po."customerId"=${userId}::uuid),0) AS own FROM "SupplierOrderItem" i JOIN "SupplierOrder" so ON so.id=i."supplierOrderId" JOIN "PurchaseOrder" po ON po.id=so."purchaseOrderId" WHERE i."dailyDealId"=d.id AND po.status<>'CANCELLED') used
   WHERE d."reviewStatus"='APPROVED' AND d."reviewedAt"<=${now} AND d."startsAt"<=${now} AND d."endsAt">${now}
    AND (d."areaId" IS NULL OR d."areaId"=r."areaId") AND l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
    AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))}) AND (p."familyId" IS NULL OR f.active)
    AND d."saleUnitCode"=l."unitCode" AND d."packSize"=l."packSize" AND d."referencePrice"=l."unitPrice" AND d."taxInclusive"=l."taxInclusive" AND d."taxRateBps"=l."taxRateBps"
    AND d."dealPrice">0 AND d."dealPrice"<d."referencePrice"
    AND d."dealPrice"<>'NaN'::numeric AND d."dealPrice"<'Infinity'::numeric
    AND d."referencePrice"<>'NaN'::numeric
    AND d."referencePrice"<'Infinity'::numeric
    AND d."maxOrderQty">0 AND d."maxOrderQty"<>'NaN'::numeric
    AND d."maxOrderQty"<'Infinity'::numeric
    AND stock.qty IS NOT NULL
    AND NOT EXISTS(SELECT 1 FROM "SupplierPriceTier" t WHERE t."listingId"=l.id AND t.active AND t."effectiveFrom"<d."endsAt" AND (t."effectiveUntil" IS NULL OR t."effectiveUntil">d."startsAt"))
    -- Full sellable gate + canonical dedupe, same as family_offers:
    -- a deal on an invalid-terms/tier/GST/unit listing never feeds.
    ${priceableListingSql(now)}
  ), capped AS (
   SELECT *,LEAST(stock,"dealMax","maxOrderQty","globalRemaining","customerRemaining") AS cap FROM candidates
  ), orderable AS (
   SELECT *, "minOrderQty"+floor((cap-"minOrderQty")/"stepQty")*"stepQty" AS "availableQty" FROM capped WHERE cap>="minOrderQty"
    AND round("minOrderQty"*"dealPrice"*100)>0
  ), family_products AS (
   SELECT p.id,p."familyId" FROM "Product" p LEFT JOIN "ProductFamily" f ON f.id=p."familyId"
   WHERE p.active AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))})
    AND (p."familyId" IS NULL OR f.active)
  ), family_offers AS (
   SELECT l.id,l."productId",l."supplierId" FROM "SupplierListing" l JOIN family_products p ON p.id=l."productId"
   JOIN open_rates r ON r."supplierId"=l."supplierId"
   JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
   WHERE l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
    -- terms/tiers/unit/GST/photo: priceableListingSql (shared sellable predicate)
    ${priceableListingSql(now)}
    AND (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId" WHERE b."listingId"=l.id)>=l."minOrderQty"
  )
  SELECT id,"listingId","productId","areaId","rateId","minimumPaise","deliveryFeePaise","freeAbovePaise",
   CASE WHEN "familyId" IS NULL THEN 1 ELSE
    (SELECT COUNT(*)::int FROM (
      SELECT p.id FROM family_products p
       JOIN family_offers e ON e."productId"=p.id
       WHERE p."familyId"=orderable."familyId"
      UNION SELECT orderable."productId") opts) END AS "optionCount",
   -- Truthful card meta (same semantics as address-catalog/featured):
   -- optionCount/offerCount/supplierCount count every address-eligible
   -- family option/offer/supplier from family_offers, with the deal
   -- product/listing/supplier itself always counted once (UNION/+1)
   -- even if a family_offers condition would exclude it. Without the
   -- forced deal product, optionCount could be 0 while offerCount is 1,
   -- giving requiresOfferSelection=false and canAdd=false: a dead card.
   -- eligibleOffers below carries only the deal offer, so
   -- offersTruncated is offerCount>1, never a hardcoded false.
   ((SELECT COUNT(DISTINCT e.id)::int FROM family_offers e
     WHERE e."productId"=orderable."productId"
      AND e.id<>orderable."listingId")+1) AS "offerCount",
   (SELECT COUNT(DISTINCT x."supplierId")::int FROM (
     SELECT e."supplierId" FROM family_offers e
      WHERE e."productId"=orderable."productId"
     UNION SELECT orderable."supplierId") x) AS "supplierCount",
   stock,"globalRemaining","customerRemaining","availableQty","endsAt"
   FROM orderable WHERE (${after?.end??null}::timestamptz IS NULL OR ("endsAt",id)>(${after?.end??null}::timestamptz,${after?.id??null}::uuid))
   ORDER BY "endsAt",id LIMIT ${limit+1}`;
  const page=rows.slice(0,limit);
  const records=await tx.listingDailyDeal.findMany({where:{id:{in:page.map(r=>r.id)}},include:{listing:{select:{id:true,productId:true,supplierId:true,version:true,minOrderQty:true,maxOrderQty:true,stepQty:true,supplier:{select:{displayName:true}},product:{select:{id:true,name:true,familyId:true,optionKey:true,optionLabel:true,netWeightKg:true,brand:{select:{id:true,name:true}},gallery:{where:{image:approvedPhotoImageWhere},orderBy:{position:'asc'},take:1,select:{imageId:true}}}}}}}});
  const byId=new Map(records.map(r=>[r.id,r]));
  const items=page.map(r=>{
   const d=byId.get(r.id);if(!d)throw new ApiError(503,'DEALS_UNAVAILABLE','Deal changed. Retry.');
   // Admin gallery cover only; legacy CATALOG_IMAGE media never fills in.
   const l=d.listing,p=l.product,imageId=p.gallery[0]?.imageId??null;
   // Card invariant: the deal itself is one option/offer/supplier, so
   // counts never drop below 1 and canAdd/requiresOfferSelection can
   // never both be false for a live deal card.
   const optionCount=Math.max(1,r.optionCount),
    offerCount=Math.max(1,r.offerCount),
    supplierCount=Math.max(1,r.supplierCount);
   return {id:d.id,dailyDealId:d.id,listingId:l.id,listingVersion:l.version,productId:p.id,supplierId:l.supplierId,supplierName:l.supplier.displayName,
    name:p.name,brand:p.brand,familyId:p.familyId,optionKey:p.optionKey,optionLabel:p.optionLabel,netWeightKg:p.netWeightKg?.toString()??null,
    imageUrl:imageId?'/api/v2/catalog/images/'+imageId:null,areaId:r.areaId,rateId:r.rateId,unitCode:d.saleUnitCode,packSize:d.packSize.toString(),
    referencePrice:d.referencePrice.toString(),dealPrice:d.dealPrice.toString(),discountPercent:d.referencePrice.minus(d.dealPrice).mul(100).div(d.referencePrice).floor().toNumber(),
    taxInclusive:d.taxInclusive,taxRateBps:d.taxRateBps,minOrderQty:l.minOrderQty.toString(),stepQty:l.stepQty.toString(),maxOrderQty:r.availableQty.toString(),
    dealMaxOrderQty:d.maxOrderQty.toString(),globalRemaining:r.globalRemaining?.toString()??null,customerRemaining:r.customerRemaining?.toString()??null,
    supplierMinimumPaise:r.minimumPaise.toString(),minimumPaise:r.minimumPaise.toString(),
    deliveryFeePaise:r.deliveryFeePaise.toString(),freeAbovePaise:r.freeAbovePaise?.toString()??null,
    optionCount,offerCount,
    supplierCount,offersTruncated:offerCount>1,
    requiresOfferSelection:optionCount>1||offerCount>1,
    offerMeta:[{listingId:l.id,supplierName:l.supplier.displayName,
     deliveryFeePaise:r.deliveryFeePaise.toString(),minimumPaise:r.minimumPaise.toString(),
     freeAbovePaise:r.freeAbovePaise?.toString()??null}],
    eligibleOffers:[{listingId:l.id,supplierId:l.supplierId,supplierName:l.supplier.displayName,
     deliveryFeePaise:r.deliveryFeePaise.toString(),minimumPaise:r.minimumPaise.toString(),
     freeAbovePaise:r.freeAbovePaise?.toString()??null,listingVersion:l.version,
     unitCode:d.saleUnitCode,packSize:d.packSize.toString(),
     minOrderQty:l.minOrderQty.toString(),maxOrderQty:r.availableQty.toString(),
     stepQty:l.stepQty.toString(),unitPrice:d.dealPrice.toString(),
     // Deal eligibility excludes tier-priced listings (NOT EXISTS tier
     // above), so the deal offer truthfully carries no price tiers.
     taxInclusive:d.taxInclusive,taxRateBps:d.taxRateBps,priceTiers:[],priceTiersTruncated:false,
     deliveryMode:'FLAT',stockStatus:'SUFFICIENT'}],
    startsAt:d.startsAt.toISOString(),endsAt:d.endsAt.toISOString(),timezone:'Asia/Kolkata',
    canAdd:optionCount===1&&offerCount===1,storeStatus:'OPEN',stockStatus:'SUFFICIENT',serviceability:'SERVICEABLE',deliveryMode:'FLAT',eta:null,requiresDeliveryConfirmation:true};
  });
  const last=page[page.length-1],hasMore=rows.length>limit;
  return {addressId,areaId,items,hasMore,truncated:hasMore,
   nextCursor:hasMore&&last?Buffer.from(JSON.stringify({addressId,areaId,end:last.endsAt.toISOString(),id:last.id})).toString('base64url'):null};
 });
}
