import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {isUuid} from './permissions';
import {parsePageQuery,pageResult,keysetWhere,type PageQuery} from './pagination';
import {activeCategoryIds,sellableProductWhere,sellableListingIds,approvedPhotoImageWhere} from './catalog-visibility';

export async function customerWishlist(db:PrismaClient,userId:string,q?:PageQuery){
 const {limit,cursor}=parsePageQuery(q,'Wishlist',100);
 const anchor=cursor?await db.wishlistItem.findFirst({
  where:{customerId:userId,listingId:isUuid(cursor)?cursor:''},
  select:{listingId:true,createdAt:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Wishlist cursor not found.');
 const rows=await db.wishlistItem.findMany({where:{customerId:userId,
  ...(anchor?{OR:[{createdAt:{lt:anchor.createdAt}},
   {createdAt:anchor.createdAt,listingId:{lt:anchor.listingId}}]}:{})},
  orderBy:[{createdAt:'desc'},{listingId:'desc'}],take:limit+1,
  select:{listingId:true,createdAt:true,listing:{
   select:{sku:true,unitPrice:true,unitCode:true,status:true,active:true,deletedAt:true,publishedAt:true,
    unit:{select:{active:true}},
    product:{select:{id:true,name:true,active:true,categoryId:true,familyId:true,
     category:{select:{active:true}},family:{select:{active:true}},
     gallery:{where:{image:approvedPhotoImageWhere},select:{imageId:true},take:1}}},
    supplier:{select:{id:true,displayName:true,approval:true,suspendedAt:true}}}
  }}});
 const ids=await activeCategoryIds(db);
 const sellable=await sellableListingIds(db,
  rows.slice(0,limit).map(x=>x.listingId),ids);
 return pageResult(rows,limit,x=>({listingId:x.listingId,addedAt:x.createdAt.toISOString(),
  productId:x.listing.product.id,productName:x.listing.product.name,
  supplierId:x.listing.supplier.id,supplierName:x.listing.supplier.displayName,
  sku:x.listing.sku,unitPrice:null,priceStatus:'ADDRESS_REQUIRED',canAdd:false,unitCode:x.listing.unitCode,
  available:sellable.has(x.listingId)&&
    x.listing.status==='APPROVED'&&x.listing.active&&!x.listing.deletedAt&&
    x.listing.publishedAt!==null&&x.listing.publishedAt<=new Date()&&
    x.listing.unit.active&&x.listing.product.gallery.length>0&&
    x.listing.product.active&&x.listing.product.category.active&&
    (!x.listing.product.familyId||x.listing.product.family?.active===true)&&
    x.listing.supplier.approval==='APPROVED'&&!x.listing.supplier.suspendedAt}),x=>x.listingId);
}
export async function saveWishlist(db:PrismaClient,userId:string,listingId:string){
 if(!isUuid(listingId))throw new ApiError(404,'NOT_FOUND','Listing not found.');
 return serializable(db,async tx=>{
  await tx.$queryRaw(Prisma.sql`SELECT id FROM "User" WHERE id=${userId}::uuid FOR UPDATE`);
  const ids=await activeCategoryIds(tx);
  const listing=await tx.supplierListing.findFirst({where:{
   id:listingId,active:true,status:'APPROVED',deletedAt:null,
   publishedAt:{not:null,lte:new Date()},unit:{active:true},
   supplier:{approval:'APPROVED',suspendedAt:null},product:sellableProductWhere(ids)
  },select:{id:true}});
  if(!listing||!(await sellableListingIds(tx,[listingId],ids)).has(listingId))
   throw new ApiError(404,'NOT_FOUND','Listing is not available.');
  const existing=await tx.wishlistItem.findUnique({where:{customerId_listingId:{customerId:userId,listingId}},select:{createdAt:true}});
  if(existing)return {listingId,addedAt:existing.createdAt.toISOString(),created:false};
  const count=await tx.wishlistItem.count({where:{customerId:userId}});
  if(count>=100)throw new ApiError(422,'WISHLIST_LIMIT','Wishlist cannot exceed 100 listings.');
  const created=await tx.wishlistItem.create({data:{customerId:userId,listingId},select:{createdAt:true}});
  return {listingId,addedAt:created.createdAt.toISOString(),created:true};
 });
}
export async function removeWishlist(db:PrismaClient,userId:string,listingId:string){
 if(!isUuid(listingId))throw new ApiError(404,'NOT_FOUND','Listing not found.');
 const result=await db.wishlistItem.deleteMany({where:{customerId:userId,listingId}});
 return {removed:result.count>0};
}
export async function customerNotifications(db:PrismaClient,userId:string,cursor?:string,limit=50){
 if(!Number.isSafeInteger(limit)||limit<1||limit>50)
  throw new ApiError(400,'INVALID_LIMIT','Limit must be 1-50.');
 // Owned timestamp cursor (createdAt|id): an id-only Prisma cursor can page
 // from another user's row and skips/duplicates same-timestamp items.
 let after:{createdAt:Date;id:string}|null=null;
 if(cursor){
  const parts=cursor.split('|');
  if(parts.length!==2||!isUuid(parts[1])||Number.isNaN(Date.parse(parts[0])))
   throw new ApiError(400,'INVALID_CURSOR','Invalid notification cursor.');
  const anchor=await db.notification.findFirst({where:{id:parts[1],userId},
   select:{id:true,createdAt:true}});
  if(!anchor||anchor.createdAt.toISOString()!==new Date(parts[0]).toISOString())
   throw new ApiError(400,'INVALID_CURSOR','Invalid notification cursor.');
  after=anchor;
 }
 const items=await db.notification.findMany({where:{userId,
   ...(after?{OR:[{createdAt:{lt:after.createdAt}},
    {createdAt:after.createdAt,id:{lt:after.id}}]}:{})},
  select:{id:true,kind:true,title:true,body:true,deepLink:true,payload:true,readAt:true,createdAt:true},
  orderBy:[{createdAt:'desc'},{id:'desc'}],take:limit+1});
 const page=items.slice(0,limit);
 const unreadCount=await db.notification.count({where:{userId,readAt:null}});
 const hasMore=items.length>limit;
 return {unreadCount,items:page.map((x:any)=>({...x,createdAt:x.createdAt.toISOString(),
  readAt:x.readAt?.toISOString()??null})),
  nextCursor:hasMore
   ?page[page.length-1].createdAt.toISOString()+'|'+page[page.length-1].id:null,
  hasMore,truncated:hasMore};
}
export async function markCustomerNotificationRead(db:PrismaClient,userId:string,notificationId:string){
 if(!isUuid(notificationId))throw new ApiError(404,'NOT_FOUND','Notification not found.');
 const existing=await db.notification.findFirst({where:{id:notificationId,userId},
  select:{id:true,readAt:true}});
 if(!existing)throw new ApiError(404,'NOT_FOUND','Notification not found.');
 if(!existing.readAt)await db.notification.updateMany({
  where:{id:notificationId,userId,readAt:null},data:{readAt:new Date()}
 });
 return {id:notificationId,read:true};
}
