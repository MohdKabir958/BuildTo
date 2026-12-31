import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {uuid,cartChange,cartVersion,checkedQuantity} from './checkout-validation';
import {evaluateOfferAvailability} from './offer-availability';
import {activeCategoryIds,sellableProductWhere,sellableListingIds,approvedPhotoImageWhere} from './catalog-visibility';

type Tx=Prisma.TransactionClient;
const itemsSelect={id:true,version:true,updatedAt:true,lines:{
 select:{listingId:true,quantity:true,listing:{
 select:{sku:true,unitCode:true,unitPrice:true,minOrderQty:true,stepQty:true,maxOrderQty:true,active:true,status:true,deletedAt:true,publishedAt:true,
  unit:{select:{active:true}},
  supplier:{select:{id:true,displayName:true,approval:true,suspendedAt:true}},
  product:{select:{name:true,active:true,categoryId:true,familyId:true,
   category:{select:{active:true}},family:{select:{active:true}},
   gallery:{where:{image:approvedPhotoImageWhere},select:{imageId:true,position:true},orderBy:{position:'asc' as const},take:1}}},
 }}},orderBy:{listingId:'asc' as const}
}} as const;
function dto(cart:any,activeIds?:string[],sellable?:Set<string>){
 return {version:cart?.version??0,updatedAt:cart?.updatedAt?.toISOString()??null,
  items:(cart?.lines??[]).map((x:any)=>({
   listingId:x.listingId,quantity:x.quantity.toString(),sku:x.listing.sku,
   unitCode:x.listing.unitCode,displayName:x.listing.product.name,
   supplierId:x.listing.supplier.id,supplierName:x.listing.supplier.displayName,
   unitPrice:x.listing.unitPrice.toString(),
   hasApprovedPhoto:x.listing.product.gallery.length>0,
   imageUrl:x.listing.product.gallery.length
    ?'/api/v2/catalog/images/'+x.listing.product.gallery[0].imageId:null,
   minOrderQty:x.listing.minOrderQty.toString(),stepQty:x.listing.stepQty.toString(),maxOrderQty:x.listing.maxOrderQty?.toString()??null,
   // Full sellable gate decides availability; the field checks below
   // are only the DTO's own explanation fields, never the gate.
   available:(sellable?sellable.has(x.listingId):false)&&
    x.listing.active&&x.listing.status==='APPROVED'&&!x.listing.deletedAt&&
    x.listing.publishedAt!==null&&x.listing.publishedAt<=new Date()&&
    x.listing.unit.active&&x.listing.product.gallery.length>0&&
    x.listing.product.active&&x.listing.product.category.active&&
    (!activeIds||activeIds.includes(x.listing.product.categoryId))&&
    (!x.listing.product.familyId||x.listing.product.family?.active===true)&&
    x.listing.supplier.approval==='APPROVED'&&!x.listing.supplier.suspendedAt
  }))}
}
async function ownedCart(tx:Tx,userId:string) {
 const cart=await tx.cart.upsert({where:{customerId:userId},
  create:{customerId:userId},update:{},select:{id:true}});
 await tx.$queryRaw(Prisma.sql`SELECT id FROM "Cart" WHERE id=${cart.id}::uuid FOR UPDATE`);
 return tx.cart.findUniqueOrThrow({where:{id:cart.id},select:itemsSelect});
}
async function dtoGated(tx:Tx|PrismaClient,cart:any){
 const ids=await activeCategoryIds(tx as Tx);
 const sellable=await sellableListingIds(tx as Tx,
  (cart?.lines??[]).map((x:any)=>x.listingId),ids);
 return dto(cart,ids,sellable);
}
export async function readCart(db:PrismaClient,userId:string) {
 const cart=await db.cart.findUnique({where:{customerId:userId},select:itemsSelect});
 return dtoGated(db,cart);
}
export async function putCartLine(db:PrismaClient,userId:string,listingId:string,input:unknown) {
 uuid(listingId,'listingId');
 const command=cartChange(input);
 return serializable(db,async tx=>{
  const cart=await ownedCart(tx,userId);
  if(cart.version!==command.expectedVersion)
   throw new ApiError(409,'CART_VERSION_CONFLICT','Refresh cart before editing.');
  const ids=await activeCategoryIds(tx);
  const listing=await tx.supplierListing.findFirst({where:{
   id:listingId,status:'APPROVED',active:true,deletedAt:null,
   publishedAt:{not:null,lte:new Date()},unit:{active:true},
   supplier:{approval:'APPROVED',suspendedAt:null},
   product:sellableProductWhere(ids)
  },select:{id:true,minOrderQty:true,maxOrderQty:true,stepQty:true}});
  if(!listing||!(await sellableListingIds(tx,[listingId],ids)).has(listingId))
   throw new ApiError(422,'LISTING_UNAVAILABLE','Product is not currently available.');
  checkedQuantity(listing,command.quantity);
  const availability=await evaluateOfferAvailability(tx,userId,listingId,command.addressId,command.quantity,new Date());
  if(!availability.canAdd)throw new ApiError(422,'LISTING_UNAVAILABLE','Supplier cannot deliver this to your address now.');
  if(cart.lines.length>=30&&!cart.lines.some((x:any)=>x.listingId===listingId))
   throw new ApiError(422,'CART_LIMIT','Maximum 30 products per checkout.');
  await tx.cartLine.upsert({where:{cartId_listingId:{cartId:cart.id,listingId}},
   create:{cartId:cart.id,listingId,quantity:command.quantity},
   update:{quantity:command.quantity}
  });
  const updated=await tx.cart.update({where:{id:cart.id},
   data:{version:{increment:1}},select:itemsSelect});
  return dtoGated(tx,updated);
 });
}
export async function removeCartLine(db:PrismaClient,userId:string,listingId:string,input:unknown){
 uuid(listingId,'listingId');const expected=cartVersion(input);
 return serializable(db,async tx=>{
  const cart=await ownedCart(tx,userId);
  if(cart.version!==expected)throw new ApiError(409,'CART_VERSION_CONFLICT','Refresh cart before editing.');
  const deleted=await tx.cartLine.deleteMany({where:{cartId:cart.id,listingId}});
  if(!deleted.count)throw new ApiError(404,'NOT_FOUND','Cart line not found.');
  const row=await tx.cart.update({where:{id:cart.id},
   data:{version:{increment:1}},select:itemsSelect});
  return dtoGated(tx,row);
 });
}
export async function clearCart(db:PrismaClient,userId:string,input:unknown){
 const expected=cartVersion(input);
 return serializable(db,async tx=>{
  const cart=await ownedCart(tx,userId);
  if(cart.version!==expected)throw new ApiError(409,'CART_VERSION_CONFLICT','Refresh cart before editing.');
  await tx.cartLine.deleteMany({where:{cartId:cart.id}});
  const row=await tx.cart.update({where:{id:cart.id},data:{version:{increment:1}},select:itemsSelect});
  return dtoGated(tx,row);
 });
}

/** Atomic reorder: replace the whole cart with a past order's lines in one
 * transaction. Every line is rechecked for address eligibility first; if
 * any line cannot be added now, the cart is left completely unchanged. */
export async function reorderFromOrder(db:PrismaClient,userId:string,
 orderId:string,input:unknown){
 uuid(orderId,'orderId');
 if(!input||typeof input!=='object'||Array.isArray(input)||
    Object.keys(input).some(k=>!['expectedVersion','addressId'].includes(k)))
  throw new ApiError(400,'INVALID_REORDER','Only expectedVersion and addressId are accepted.');
 const o=input as Record<string,unknown>;
 const expectedVersion=o.expectedVersion;
 if(!Number.isInteger(expectedVersion)||(expectedVersion as number)<0)
  throw new ApiError(400,'INVALID_REORDER','expectedVersion is required.');
 const addressId=uuid(o.addressId,'addressId');
 return serializable(db,async tx=>{
  const cart=await ownedCart(tx,userId);
  if(cart.version!==expectedVersion)
   throw new ApiError(409,'CART_VERSION_CONFLICT','Refresh cart before editing.');
  const order=await tx.purchaseOrder.findFirst({where:{id:orderId,customerId:userId},
   select:{id:true,supplierOrders:{select:{items:{select:{
    listingId:true,quantity:true}}}}}});
  if(!order)throw new ApiError(404,'NOT_FOUND','Order not found.');
  const wanted=new Map<string,Prisma.Decimal>();
  for(const child of order.supplierOrders)
   for(const item of child.items){
    if(!item.listingId)
     throw new ApiError(422,'REORDER_UNAVAILABLE',
      'This order has custom items that cannot be reordered. Cart unchanged.');
    wanted.set(item.listingId,(wanted.get(item.listingId)??new Prisma.Decimal(0))
     .plus(item.quantity));
   }
  if(!wanted.size||wanted.size>30)
   throw new ApiError(422,'REORDER_UNAVAILABLE','This order cannot be reordered. Cart unchanged.');
  const now=new Date();
  const ids=await activeCategoryIds(tx);
  const sellable=await sellableListingIds(tx,[...wanted.keys()],ids,now);
  for(const [listingId,quantity] of [...wanted].sort((a,b)=>a[0].localeCompare(b[0]))){
   const listing=await tx.supplierListing.findFirst({where:{
    id:listingId,status:'APPROVED',active:true,deletedAt:null,
    publishedAt:{not:null,lte:new Date()},unit:{active:true},
    supplier:{approval:'APPROVED',suspendedAt:null},
    product:sellableProductWhere(ids)},
    select:{id:true,minOrderQty:true,maxOrderQty:true,stepQty:true}});
   if(!listing||!sellable.has(listingId))throw new ApiError(422,'REORDER_UNAVAILABLE',
    'A product from this order is no longer available. Cart unchanged.');
   checkedQuantity(listing,quantity);
   const availability=await evaluateOfferAvailability(
    tx,userId,listingId,addressId,quantity,now);
   if(!availability.canAdd)throw new ApiError(422,'REORDER_UNAVAILABLE',
    'A supplier cannot deliver to your address now. Cart unchanged.');
  }
  await tx.cartLine.deleteMany({where:{cartId:cart.id}});
  await tx.cartLine.createMany({data:[...wanted].map(([listingId,quantity])=>({
   cartId:cart.id,listingId,quantity}))});
  const updated=await tx.cart.update({where:{id:cart.id},
   data:{version:{increment:1}},select:itemsSelect});
  return dtoGated(tx,updated);
 });
}
