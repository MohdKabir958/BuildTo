import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {uuid,quantity} from './catalog-validation';
import {checkedQuantity} from './checkout-validation';
import {serializable} from './transaction';
import {evaluateOperatingHours} from './operating-hours';
import {activeCategoryIds,visibleProductWhere,sellableProductWhere} from './catalog-visibility';

type Tx=Prisma.TransactionClient;
const HORIZON=31*86400000;
type Coverage={areaId:string;rateId:string;matches:boolean|null;flatSupported:boolean;
 minimumPaise:bigint;deliveryFeePaise:bigint;freeAbovePaise:bigint|null};
async function coverage(tx:Tx,userId:string,addressId:string,supplierId:string,now:Date,areaId?:string){
 // Same PIN + PostGIS coverage and valid-rate criteria as checkout. Complex
 // freight is recognized but never represented as a confirmed flat quote.
 const rows=await tx.$queryRaw<Coverage[]>`
 SELECT sa.id AS "areaId",rate.id AS "rateId",ssa."minimumPaise",
 (rate."baseFeePaise"+rate."handlingFeePaise") AS "deliveryFeePaise",
 rate."freeAbovePaise",
 CASE WHEN sa."geoBoundary" IS NOT NULL THEN
  CASE WHEN addr."geoPoint" IS NULL THEN NULL ELSE ST_Covers(sa."geoBoundary"::geometry,addr."geoPoint"::geometry) END
 WHEN sa."geoCenter" IS NOT NULL AND sa."radiusKm" IS NOT NULL THEN
  CASE WHEN addr."geoPoint" IS NULL THEN NULL ELSE ST_DWithin(sa."geoCenter",addr."geoPoint",sa."radiusKm"::double precision*1000) END
 WHEN sa."geoBoundary" IS NULL AND sa."geoCenter" IS NULL AND sa."radiusKm" IS NULL THEN true
 ELSE NULL END AS matches,
 (rate."vehicleClass" IS NULL AND rate."weightCapacityKg" IS NULL AND rate."volumeCapacityM3" IS NULL AND rate."perKmPaise"=0 AND rate."perTonneKmPaise"=0 AND rate."perCubicMetreKmPaise"=0
 AND NOT EXISTS (SELECT 1 FROM "SupplierFreightBracket" b WHERE b."deliveryRateId"=rate.id AND b.active)) AS "flatSupported"
 FROM "Address" addr JOIN "City" city ON city.id=addr."cityId" AND city.active
 JOIN "ServiceArea" sa ON sa."cityId"=city.id AND sa.active
 JOIN "SupplierServiceArea" ssa ON ssa."areaId"=sa.id AND ssa."supplierId"=${supplierId}::uuid AND ssa.active
 JOIN "SupplierDeliveryRate" rate ON rate."supplierId"=ssa."supplierId" AND rate."areaId"=sa.id AND rate.active
 AND rate."effectiveFrom"<=${now} AND (rate."effectiveTo" IS NULL OR rate."effectiveTo">${now})
 WHERE addr.id=${addressId}::uuid AND addr."userId"=${userId}::uuid AND addr."deletedAt" IS NULL AND addr."postalCode"=ANY(sa."postalCodes")
 AND (${areaId??null}::uuid IS NULL OR sa.id=${areaId??null}::uuid)
 ORDER BY "flatSupported" DESC,rate."baseFeePaise"+rate."handlingFeePaise",sa.id,rate.id`;
 const matched=rows.find(r=>r.matches===true);
 // Minimum/fee/free-above come from the same chosen flat rate checkout
 // prices with; freight-quote and non-serviceable never quote them.
 if(matched)return {status:'SERVICEABLE' as const,rateMode:matched.flatSupported?'FLAT' as const:'FREIGHT_QUOTE' as const,rateId:matched.rateId,areaId:matched.areaId,
  minimumPaise:matched.flatSupported?matched.minimumPaise.toString():null,
  deliveryFeePaise:matched.flatSupported?matched.deliveryFeePaise.toString():null,
  freeAbovePaise:matched.flatSupported?matched.freeAbovePaise?.toString()??null:null};
 return {status:rows.some(r=>r.matches===null)?'UNVERIFIED' as const:'NOT_SERVICEABLE' as const,rateMode:'NONE' as const,rateId:null,areaId:null,
  minimumPaise:null,deliveryFeePaise:null,freeAbovePaise:null};
}
export async function supplierOperatingHours(tx:Tx,supplierId:string,now:Date){
 const where={supplierId,reviewStatus:'APPROVED'};
 const select={id:true,effectiveFrom:true,timezone:true,weeklyHours:true,exceptions:true} as const;
 const [current,future]=await Promise.all([
  tx.supplierOperatingSchedule.findFirst({where:{...where,effectiveFrom:{lte:now}},orderBy:{effectiveFrom:'desc'},select}),
  tx.supplierOperatingSchedule.findMany({where:{...where,effectiveFrom:{gt:now,lte:new Date(now.getTime()+HORIZON)}},orderBy:{effectiveFrom:'asc'},select,take:65})
 ]);
 return evaluateOperatingHours([...(current?[current]:[]),...future.slice(0,64)],now,future.length<=64);
}
export async function evaluateOfferAvailability(tx:Tx,userId:string,listingId:string,addressId:string,qty:Prisma.Decimal,now:Date,areaId?:string){
 const address=await tx.address.findFirst({where:{id:addressId,userId,deletedAt:null},select:{id:true,city:{select:{active:true}}}});
 if(!address)throw new ApiError(404,'NOT_FOUND','Delivery address not found.');
 const ids=await activeCategoryIds(tx);
 const listing=await tx.supplierListing.findFirst({where:{id:listingId,status:'APPROVED',active:true,publishedAt:{not:null,lte:now},deletedAt:null,
  supplier:{approval:'APPROVED',suspendedAt:null},product:sellableProductWhere(ids),unit:{active:true}},
  select:{id:true,supplierId:true,productId:true,unitCode:true,packSize:true,minOrderQty:true,maxOrderQty:true,stepQty:true,version:true,
   product:{select:{categoryId:true}},balances:{where:{warehouse:{active:true}},select:{onHandQty:true,reservedQty:true,warehouse:{select:{supplierId:true}}}}}});
 if(!listing)throw new ApiError(404,'NOT_FOUND','Offer not found.');
 checkedQuantity(listing,qty);
 const stockRows=listing.balances.filter(b=>b.warehouse.supplierId===listing.supplierId);
 const available=stockRows.reduce((sum,b)=>sum.plus(b.onHandQty.minus(b.reservedQty)),new Prisma.Decimal(0));
 const stockStatus=stockRows.length===0?'UNVERIFIED':available.gte(qty)?'SUFFICIENT':'OUT_OF_STOCK';
 const [serviceability,store]=await Promise.all([coverage(tx,userId,addressId,listing.supplierId,now,areaId),supplierOperatingHours(tx,listing.supplierId,now)]);
 const reasons:string[]=[];
 if(serviceability.status==='NOT_SERVICEABLE')reasons.push('NOT_SERVICEABLE');
 if(stockStatus==='OUT_OF_STOCK')reasons.push('OUT_OF_STOCK');
 if(store.status==='CLOSED')reasons.push('STORE_CLOSED');
 if(serviceability.status==='UNVERIFIED')reasons.push('SERVICEABILITY_UNVERIFIED');
 if(stockStatus==='UNVERIFIED')reasons.push('STOCK_UNVERIFIED');
 if(store.status==='UNVERIFIED')reasons.push('HOURS_UNVERIFIED');
 let etaReason:string|null=null;
 const checksPass=serviceability.status==='SERVICEABLE'&&stockStatus==='SUFFICIENT'&&store.status==='OPEN';
 if(checksPass){
  if(serviceability.rateMode==='FREIGHT_QUOTE')etaReason='FREIGHT_QUOTE_REQUIRED';
  else{
   const inputs=await tx.supplierOfferDeliverySla.findMany({where:{listingId,rateId:serviceability.rateId!,supplierId:listing.supplierId,
    reviewStatus:'APPROVED',validFrom:{lte:now},validUntil:{gt:now},reviewedAt:{lte:now}},
    select:{saleUnitCode:true,packSize:true,maxQuantity:true},take:2});
   if(inputs.length===0)etaReason='NO_REVIEWED_SLA';
   else if(inputs.length>1)etaReason='CONFLICTING_SLA';
   else if(inputs[0].saleUnitCode!==listing.unitCode||!inputs[0].packSize.eq(listing.packSize)||inputs[0].maxQuantity.lt(qty))etaReason='SLA_QUANTITY_OR_UNIT_MISMATCH';
   else etaReason='CAPACITY_UNVERIFIED';
  }
  reasons.push('ETA_UNKNOWN');
 }
 // Reviewed SLA input is not proof that a delivery resource is available.
 // This preview does not itself confirm capacity; checkout requires a
 // supplier-authored quote-specific delivery window, not an inferred ETA.
 const primaryStatus=serviceability.status==='NOT_SERVICEABLE'?'NOT_SERVICEABLE':
  stockStatus==='OUT_OF_STOCK'?'OUT_OF_STOCK':store.status==='CLOSED'?'STORE_CLOSED':
  checksPass?'ETA_UNKNOWN':'UNVERIFIED';
 return {listingId:listing.id,productId:listing.productId,supplierId:listing.supplierId,listingVersion:listing.version,
  saleUnitCode:listing.unitCode,packSize:listing.packSize.toString(),quantity:qty.toString(),
  status:primaryStatus,reasons,serviceability:serviceability.status,deliveryMode:serviceability.rateMode,areaId:serviceability.areaId,rateId:serviceability.rateId,
  minimumPaise:serviceability.minimumPaise,deliveryFeePaise:serviceability.deliveryFeePaise,freeAbovePaise:serviceability.freeAbovePaise,
  stockStatus,storeStatus:store.status,nextOpening:store.nextOpening,timezone:'Asia/Kolkata',eta:null,etaReason,
  canAdd:checksPass&&serviceability.rateMode==='FLAT',requiresDeliveryConfirmation:checksPass,
  checkedAt:now.toISOString()};
}
export async function offerAvailability(db:PrismaClient,userId:string,listingId:string,addressId:string,requested:unknown,areaId?:string){
 uuid(listingId,'listingId');uuid(addressId,'addressId');const qty=quantity(requested);if(areaId!==undefined)uuid(areaId,'areaId');
 return serializable(db,tx=>evaluateOfferAvailability(tx,userId,listingId,addressId,qty,new Date(),areaId));
}
