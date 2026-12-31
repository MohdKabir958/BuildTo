import {randomUUID} from 'node:crypto';
import {Prisma} from '../../generated/buildto-v21';
import {publishOutbox} from './outbox';

type Tx=Prisma.TransactionClient;
export type ForcedOffReason=
 'PRODUCT_DEACTIVATED'|'CATEGORY_DEACTIVATED'|'FAMILY_DEACTIVATED'|
 'PHOTO_REMOVED'|'SUPPLIER_SUSPENDED'|'CATEGORY_UNIT_REMOVED'|
 'DUPLICATE_COLLAPSED'|'ADMIN_DECISION'|'LEGACY_NO_PHOTO'|
 'GST_UNVERIFIED'|'INVALID_PRICE'|'SUPPLIER_TOGGLE_OFF';

/**
 * Batch 9 invariant: an offer that stops being sellable is switched OFF in
 * the database (active=false, publishedAt=null, version bumped), never merely
 * hidden by a read filter. A read filter alone lets the offer silently
 * reappear when the product/category/photo/supplier is reactivated, without
 * the supplier ever re-toggling it on under current terms. Every forced-off
 * writes its own audit row (actor + reason + before/after) and outbox event
 * in the caller's transaction, so the mapping from cause to listing is
 * reconstructable. Cart lines and order snapshots are deliberately untouched:
 * history keeps its name/SKU/price snapshot, and a cart line pointing at a
 * forced-off listing simply reads unavailable and fails checkout eligibility.
 */
export async function forceOffListings(tx:Tx,opts:{
 actorId:string|null;actorRole:string;reason:ForcedOffReason;
 where:Prisma.SupplierListingWhereInput;
 action?:string;
}):Promise<string[]>{
 const action=opts.action??'MASTER_FORCED_OFF';
 const off:string[]=[];
 // Batched: a category/supplier-wide forced-off may touch arbitrarily
 // many legacy rows; never load them all (or audit them) in one list.
 for(;;){
  const rows=await tx.supplierListing.findMany({
   where:{...opts.where,deletedAt:null,
    OR:[{active:true},{publishedAt:{not:null}}]},
   select:{id:true,supplierId:true,productId:true,unitCode:true,status:true,
    active:true,publishedAt:true,version:true},
   orderBy:[{createdAt:'asc'},{id:'asc'}],take:500});
  if(!rows.length)break;
  let progressed=false;
  for(const row of rows){
   const updated=await tx.supplierListing.updateMany({
    where:{id:row.id,version:row.version,deletedAt:null},
    data:{active:false,publishedAt:null,version:{increment:1}}});
   if(updated.count!==1)continue; // concurrent toggle already handled it
   progressed=true;
   off.push(row.id);
   await tx.auditEvent.create({data:{
    actorUserId:opts.actorId,actorSupplierId:row.supplierId,
    actorRole:opts.actorRole,action,entityType:'SupplierListing',
    entityId:row.id,
    beforeState:{status:row.status,active:row.active,
     publishedAt:row.publishedAt?.toISOString()??null,version:row.version,
     productId:row.productId,unitCode:row.unitCode},
    afterState:{active:false,publishedAt:null,version:row.version+1,
     reason:opts.reason}}});
   await publishOutbox(tx,{eventKey:'catalog:'+randomUUID(),
    aggregateType:'SupplierListing',aggregateId:row.id,
    eventType:action,
    payload:{listingId:row.id,reason:opts.reason}});
  }
  // Rows that lost the CAS race stay visible for their owner; do not
  // spin on them inside this transaction.
  if(!progressed||rows.length<500)break;
 }
 return off;
}

/** Force off every listing of a product that no longer has an approved photo. */
export async function forceOffIfNoApprovedPhoto(tx:Tx,opts:{
 actorId:string;actorRole:string;productId:string;
}):Promise<string[]>{
 const photo=await tx.productGalleryImage.findFirst({
  where:{productId:opts.productId,image:{reviewStatus:'APPROVED',decodeVerifiedAt:{not:null}}},
  select:{imageId:true}});
 if(photo)return [];
 return forceOffListings(tx,{actorId:opts.actorId,actorRole:opts.actorRole,
  reason:'PHOTO_REMOVED',where:{productId:opts.productId}});
}
