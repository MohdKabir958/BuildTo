import {Prisma,type ListingDailyDeal} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {evaluateOfferAvailability} from './offer-availability';
type Tx=Prisma.TransactionClient;
function unavailable(message:string):never{throw new ApiError(409,'DEAL_UNAVAILABLE',message);}
export async function selectedDeals(tx:Tx,ids:string[],listingIds:string[],promotionCode:string|null){
 const result=new Map<string,ListingDailyDeal>();
 if(!ids.length)return result;
 if(promotionCode)throw new ApiError(422,'DEAL_STACKING_UNSUPPORTED','Daily deals cannot be combined with coupons.');
 // Lock in deterministic order. Quote and placement use SERIALIZABLE; the
 // order-line quantity predicate also detects concurrent capacity consumption.
 await tx.$queryRaw(Prisma.sql`SELECT id FROM "ListingDailyDeal" WHERE id IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))}) ORDER BY id FOR UPDATE`);
 const rows=await tx.listingDailyDeal.findMany({where:{id:{in:ids}},orderBy:{id:'asc'}});
 if(rows.length!==ids.length)unavailable('Selected deal is unavailable.');
 for(const row of rows){
  if(!listingIds.includes(row.listingId)||result.has(row.listingId))unavailable('Select one deal for an exact cart offer.');
  result.set(row.listingId,row);
 }
 return result;
}
type ListingBasis={id:string;unitCode:string;packSize:Prisma.Decimal;unitPrice:Prisma.Decimal;taxRateBps:number;taxInclusive:boolean};
export function checkDealWindow(deal:Pick<ListingDailyDeal,'reviewStatus'|'reviewedAt'|'startsAt'|'endsAt'>,at:Date){
 if(deal.reviewStatus!=='APPROVED'||!deal.reviewedAt||deal.reviewedAt>at||deal.startsAt>at||deal.endsAt<=at)unavailable('Daily deal has expired or is not approved.');
}
export async function validateCheckoutDeal(tx:Tx,deal:ListingDailyDeal,listing:ListingBasis,qty:Prisma.Decimal,customerId:string,addressId:string,areaId:string,now:Date){
 checkDealWindow(deal,now);
 // Legacy deal rows can carry NaN/Infinity decimals: finite and
 // 0 < dealPrice < referencePrice, or the deal is unavailable.
 if(!deal.dealPrice.isFinite()||!deal.referencePrice.isFinite()||
  !deal.maxOrderQty.isFinite()||!deal.packSize.isFinite()||
  deal.dealPrice.lte(0)||deal.dealPrice.gte(deal.referencePrice))
  unavailable('Deal price is invalid.');
 if(deal.listingId!==listing.id||deal.saleUnitCode!==listing.unitCode||!deal.packSize.eq(listing.packSize)||!deal.referencePrice.eq(listing.unitPrice)||deal.taxRateBps!==listing.taxRateBps||deal.taxInclusive!==listing.taxInclusive)unavailable('Deal price or offer terms changed.');
 if(deal.areaId&&deal.areaId!==areaId)unavailable('Deal does not apply to this delivery area.');
 if(qty.gt(deal.maxOrderQty))throw new ApiError(422,'DEAL_ORDER_LIMIT','Quantity exceeds this deal’s order limit.');
 if(await tx.supplierPriceTier.count({where:{listingId:listing.id,active:true,effectiveFrom:{lt:deal.endsAt},OR:[{effectiveUntil:null},{effectiveUntil:{gt:deal.startsAt}}]}}))unavailable('Deal cannot be combined with quantity-tier pricing.');
 const availability=await evaluateOfferAvailability(tx,customerId,listing.id,addressId,qty,now);
 if(availability.storeStatus!=='OPEN'||availability.stockStatus!=='SUFFICIENT'||availability.serviceability!=='SERVICEABLE'||availability.deliveryMode!=='FLAT'||availability.areaId!==areaId)unavailable('Deal requires verified open hours, stock and delivery coverage.');
 // Pending orders count against capacity. Only fully cancelled purchase orders
 // release capacity; returns and partial cancellations never silently refill it.
 const active={dailyDealId:deal.id,supplierOrder:{purchaseOrder:{status:{not:'CANCELLED' as const}}}};
 const [global,own]=await Promise.all([
  tx.supplierOrderItem.aggregate({where:active,_sum:{quantity:true}}),
  tx.supplierOrderItem.aggregate({where:{...active,supplierOrder:{purchaseOrder:{status:{not:'CANCELLED'},customerId}}},_sum:{quantity:true}})
 ]);
 if(deal.perCustomerQtyLimit&&(own._sum.quantity??new Prisma.Decimal(0)).plus(qty).gt(deal.perCustomerQtyLimit))throw new ApiError(409,'DEAL_CUSTOMER_LIMIT','Your daily deal quantity limit has been reached.');
 if(deal.globalQtyLimit&&(global._sum.quantity??new Prisma.Decimal(0)).plus(qty).gt(deal.globalQtyLimit))throw new ApiError(409,'DEAL_GLOBAL_LIMIT','Daily deal quantity has sold out.');
}
