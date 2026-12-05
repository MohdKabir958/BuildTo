import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {requireSupplierPermission,requireAdminPermission,isUuid} from './permissions';
import {serializable} from './transaction';
import {record,uuid} from './catalog-validation';
import {activeCategoryIds,visibleProductWhere} from './catalog-visibility';

type Tx=Prisma.TransactionClient;
export const MAX_PHOTO_BYTES=8*1024*1024;
const PHOTO_TYPE_MESSAGE='Use a JPEG, PNG, WebP, GIF, BMP, HEIC, or AVIF photo.';
const PHOTO_SIZE_MESSAGE='Choose a photo of 8 MB or smaller.';
const DECLARED_PHOTO_TYPES:Record<string,string>={
 'image/jpeg':'image/jpeg','image/jpg':'image/jpeg','image/pjpeg':'image/jpeg',
 'image/png':'image/png','image/x-png':'image/png',
 'image/webp':'image/webp','image/gif':'image/gif',
 'image/bmp':'image/bmp','image/x-ms-bmp':'image/bmp',
 'image/heic':'image/heic','image/heic-sequence':'image/heic',
 'image/heif':'image/heif','image/heif-sequence':'image/heif',
 'image/avif':'image/avif',
};

export function productPhotoContentType(header:string):string|null {
 return DECLARED_PHOTO_TYPES[header.split(';')[0].trim().toLowerCase()]??null;
}
function isoBrand(bytes:Buffer):string|null {
 if(bytes.length<12||bytes.toString('ascii',4,8)!=='ftyp')return null;
 return bytes.toString('ascii',8,12).toLowerCase();
}
function detectedPhotoType(bytes:Buffer):string|null {
 if(bytes.length>=3&&bytes[0]===0xff&&bytes[1]===0xd8&&bytes[2]===0xff)return 'image/jpeg';
 if(bytes.length>=8&&bytes.subarray(0,8).equals(Buffer.from([0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a])))return 'image/png';
 if(bytes.length>=12&&bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP')return 'image/webp';
 const gif=bytes.length>=6?bytes.toString('ascii',0,6):'';
 if(gif==='GIF87a'||gif==='GIF89a')return 'image/gif';
 if(bytes.length>=2&&bytes[0]===0x42&&bytes[1]===0x4d)return 'image/bmp';
 const brand=isoBrand(bytes);
 if(brand==='avif'||brand==='avis')return 'image/avif';
 if(brand&&['heic','heix','hevc','hevx','heim','heis'].includes(brand))return 'image/heic';
 if(brand&&['heif','mif1','msf1'].includes(brand))return 'image/heif';
 return null;
}
function samePhotoFamily(detected:string,declared:string) {
 return detected===declared||(
  (detected==='image/heic'||detected==='image/heif')&&
  (declared==='image/heic'||declared==='image/heif')
 );
}

export function sniffProductPhoto(bytes:Buffer,declared:string):string {
 const mime=productPhotoContentType(declared);
 const detected=detectedPhotoType(bytes);
 if(!mime||!detected||!samePhotoFamily(detected,mime))
  throw new ApiError(415,'UNSUPPORTED_IMAGE',PHOTO_TYPE_MESSAGE);
 if(bytes.length>MAX_PHOTO_BYTES)throw new ApiError(413,'PAYLOAD_TOO_LARGE',PHOTO_SIZE_MESSAGE);
 return mime;
}
const missing=()=>new ApiError(404,'NOT_FOUND','Photo not found.');
const pathFor=(id:string)=>'/api/v2/catalog/images/'+id;
const ownPath=(supplierId:string,id:string)=>'/api/v2/suppliers/'+supplierId+'/product-photos/'+id;
async function seller(tx:Tx,actorId:string,supplierId:string){
 if(!isUuid(supplierId))throw missing();
 await tx.$queryRaw`SELECT "supplierId" FROM "SupplierMember" WHERE "supplierId"=${supplierId}::uuid AND "userId"=${actorId}::uuid FOR SHARE`;
 await tx.$queryRaw`SELECT id FROM "Supplier" WHERE id=${supplierId}::uuid FOR SHARE`;
 await requireSupplierPermission(tx,actorId,supplierId,'CATALOG_WRITE');
}
async function reviewer(tx:Tx,actorId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${actorId}::uuid FOR SHARE`;
 await requireAdminPermission(tx,actorId,'CATALOG_APPROVE');
}
export async function storeProductPhoto(db:PrismaClient,actorId:string,supplierId:string,bytes:Buffer,declared:string) {
 const mimeType=sniffProductPhoto(bytes,declared);
 return serializable(db,async tx=>{
  await seller(tx,actorId,supplierId);
  const row=await tx.catalogImage.create({data:{mimeType,bytes,uploadedByUserId:actorId,uploadedBySupplierId:supplierId,reviewStatus:'DRAFT'},select:{id:true,reviewStatus:true}});
  return {id:row.id,reviewStatus:row.reviewStatus,imageUrl:pathFor(row.id),previewUrl:ownPath(supplierId,row.id)};
 });
}
export async function readProductPhoto(db:PrismaClient,id:string) {
 if(!isUuid(id))throw missing();
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx);
  const row=await tx.catalogImage.findFirst({where:{id,reviewStatus:'APPROVED',OR:[
   {galleryEntries:{some:{product:visibleProductWhere(ids)}}},
   {categoryCovers:{some:{id:{in:ids}}}},
  ]},select:{mimeType:true,bytes:true}});
  if(!row)throw missing();return row;
 });
}
export async function supplierPhoto(db:PrismaClient,actorId:string,supplierId:string,id:string){
 if(!isUuid(id))throw missing();
 await requireSupplierPermission(db,actorId,supplierId,'CATALOG_WRITE');
 const row=await db.catalogImage.findFirst({where:{id,uploadedBySupplierId:supplierId},select:{mimeType:true,bytes:true}});
 if(!row)throw missing();
 return row;
}
export async function adminPhoto(db:PrismaClient,actorId:string,id:string){
 await requireAdminPermission(db,actorId,'CATALOG_APPROVE');
 if(!isUuid(id))throw missing();
 const row=await db.catalogImage.findUnique({where:{id},select:{mimeType:true,bytes:true}});
 if(!row)throw missing();
 return row;
}
const meta={id:true,reviewStatus:true,proposedProductId:true,uploadedBySupplierId:true,createdAt:true} as const;
export async function supplierPhotos(db:PrismaClient,actorId:string,supplierId:string){
 await requireSupplierPermission(db,actorId,supplierId,'CATALOG_WRITE');
 return (await db.catalogImage.findMany({where:{uploadedBySupplierId:supplierId},select:meta,orderBy:{createdAt:'desc'},take:100})).map(row=>({...row,previewUrl:ownPath(supplierId,row.id)}));
}
export async function adminPhotos(db:PrismaClient,actorId:string,cursor?:string){
 await requireAdminPermission(db,actorId,'CATALOG_APPROVE');
 if(cursor)uuid(cursor,'cursor');
 const rows=await db.catalogImage.findMany({where:{reviewStatus:'DRAFT',...(cursor?{id:{gt:cursor}}:{})},select:meta,orderBy:{id:'asc'},take:51});
 return {items:rows.slice(0,50),nextCursor:rows.length>50?rows[49].id:null};
}
// Existing listing create/edit paths may propose only a photo owned by their
// supplier. They never mutate the shared master gallery or its public cover.
export async function proposeCatalogImage(tx:Tx,imageUrl:string,supplierId:string,productId:string){
 const id=imageUrl.split('/').pop()??'';
 if(!isUuid(id))throw missing();
 const saved=await tx.catalogImage.updateMany({where:{id,uploadedBySupplierId:supplierId,reviewStatus:'DRAFT',OR:[{proposedProductId:null},{proposedProductId:productId}]},data:{proposedProductId:productId}});
 if(!saved.count)throw missing();
}
// Called inside the same serializable transaction as the photo status/audit
// update. Retain the image row and proposal; only detach gallery slots.
// Lock affected products in deterministic order before changing their gallery.
async function refreshApprovedCover(tx:Tx,productId:string){
 const cover=await tx.productGalleryImage.findFirst({where:{productId,image:{reviewStatus:'APPROVED'}},orderBy:{position:'asc'},select:{imageId:true}});
 await tx.product.update({where:{id:productId},data:{imageUrl:cover?pathFor(cover.imageId):null}});
}
async function detachRejectedGallerySlots(tx:Tx,id:string,entries:{productId:string;position:number}[]){
 const affected=[...new Set(entries.map(e=>e.productId))].sort();
 for(const productId of affected){
  await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
 }
 await tx.productGalleryImage.deleteMany({where:{imageId:id}});
 for(const productId of affected)await refreshApprovedCover(tx,productId);
}
export async function withdrawSupplierPhoto(db:PrismaClient,actorId:string,supplierId:string,id:string){
 if(!isUuid(id))throw missing();
 return serializable(db,async tx=>{
  await seller(tx,actorId,supplierId);
  await tx.$queryRaw`SELECT id FROM "CatalogImage" WHERE id=${id}::uuid AND "uploadedBySupplierId"=${supplierId}::uuid FOR UPDATE`;
  const row=await tx.catalogImage.findFirst({where:{id,uploadedBySupplierId:supplierId},select:{reviewStatus:true,proposedProductId:true,galleryEntries:{select:{productId:true,position:true}}}});
  if(!row)throw missing();
  if(row.reviewStatus!=='DRAFT')throw new ApiError(409,'PHOTO_REVIEWED','Only an unreviewed draft can be withdrawn.');
  const saved=await tx.catalogImage.updateMany({where:{id,uploadedBySupplierId:supplierId,reviewStatus:'DRAFT'},data:{reviewStatus:'REJECTED'}});
  if(!saved.count)throw new ApiError(409,'PHOTO_REVIEWED','Photo already reviewed.');
  await detachRejectedGallerySlots(tx,id,row.galleryEntries);
  await tx.auditEvent.create({data:{actorUserId:actorId,actorSupplierId:supplierId,actorRole:'SUPPLIER_CATALOG',action:'CATALOG_PHOTO_WITHDRAWN',entityType:'CatalogImage',entityId:id,beforeState:{reviewStatus:row.reviewStatus,proposedProductId:row.proposedProductId,galleryEntries:row.galleryEntries},afterState:{reviewStatus:'REJECTED',releasedSlots:row.galleryEntries}}});
  return {id,reviewStatus:'REJECTED'};
 });
}
export async function reviewCatalogPhoto(db:PrismaClient,actorId:string,id:string,input:unknown){
 if(!isUuid(id))throw missing();
 const o=record(input,['decision']);
 const decision=o.decision;
 if(decision!=='APPROVED'&&decision!=='REJECTED')throw new ApiError(400,'INVALID_PHOTO_DECISION','Approve or reject the photo.');
 return serializable(db,async tx=>{
  await reviewer(tx,actorId);
  await tx.$queryRaw`SELECT id FROM "CatalogImage" WHERE id=${id}::uuid FOR UPDATE`;
  const row=await tx.catalogImage.findUnique({where:{id},select:{reviewStatus:true,uploadedByUserId:true,uploadedBySupplierId:true,proposedProductId:true,galleryEntries:{select:{productId:true,position:true}},categoryCovers:{select:{id:true}}}});
  if(!row)throw missing();
  if(decision==='APPROVED'&&row.uploadedBySupplierId){
   const ownMember=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:row.uploadedBySupplierId,userId:actorId}},select:{userId:true}});
   if(row.uploadedByUserId===actorId||ownMember)throw new ApiError(403,'INDEPENDENT_PHOTO_REVIEW_REQUIRED','Independent catalog reviewer required.');
  }
  // Rejected/withdrawn uploads never become public through an old proposal.
  if(row.reviewStatus==='REJECTED'&&decision==='APPROVED')throw new ApiError(409,'PHOTO_REJECTED','Upload a new photo for review.');
  const affected=new Set(row.galleryEntries.map(e=>e.productId));
  if(decision==='APPROVED'&&row.proposedProductId){
   const productId=row.proposedProductId;
   await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
   const entries=await tx.productGalleryImage.findMany({where:{productId},select:{imageId:true,position:true}});
   if(!entries.some(e=>e.imageId===id)){
    const position=Array.from({length:12},(_,i)=>i).find(i=>!entries.some(e=>e.position===i));
    if(position===undefined)throw new ApiError(409,'GALLERY_FULL','Gallery has 12 photos.');
    await tx.productGalleryImage.create({data:{productId,imageId:id,position}});
   }
   affected.add(productId);
  }
  if(decision==='APPROVED'&&!affected.size&&!row.categoryCovers.length)
   throw new ApiError(409,'PHOTO_NOT_ATTACHED','Attach a photo to a catalog product or category before approval.');
  await tx.catalogImage.update({where:{id},data:{reviewStatus:decision}});
  // Compatibility cover points only at an approved canonical image. Never
  // replace another supplier's shared image directly from a listing edit.
  if(decision==='REJECTED'){
   await detachRejectedGallerySlots(tx,id,row.galleryEntries);
  }else{
   for(const productId of [...affected].sort()){
    await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
    await refreshApprovedCover(tx,productId);
   }
  }
  const currentEntries=await tx.productGalleryImage.findMany({where:{imageId:id},select:{productId:true,position:true}});
  await tx.auditEvent.create({data:{actorUserId:actorId,actorRole:'ADMIN_CATALOG',action:'CATALOG_PHOTO_'+decision,entityType:'CatalogImage',entityId:id,beforeState:{reviewStatus:row.reviewStatus,proposedProductId:row.proposedProductId,galleryEntries:row.galleryEntries},afterState:{reviewStatus:decision,galleryEntries:currentEntries,releasedSlots:decision==='REJECTED'?row.galleryEntries:[]}}});
  return {id,reviewStatus:decision};
 });
}
