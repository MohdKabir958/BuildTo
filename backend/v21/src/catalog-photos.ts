import sharp from 'sharp';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {requireSupplierPermission,requireAdminPermission,isUuid} from './permissions';
import {serializable} from './transaction';
import {record,uuid} from './catalog-validation';
import {activeCategoryIds,visibleProductWhere} from './catalog-visibility';
import {parsePageQuery,pageResult,keysetWhere,type PageQuery} from './pagination';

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
 return bytes.toString('ascii',8,12); // brands are case-sensitive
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
const SHARP_FORMAT:Record<string,string>={'image/jpeg':'jpeg','image/png':'png',
 'image/webp':'webp','image/gif':'gif','image/avif':'heif',
 'image/heic':'heif','image/heif':'heif'};
function stripBmp(bytes:Buffer):Buffer{
 // BMP has no EXIF container, but payloads (GPS text, ICC profiles, ...)
 // can hide in trailing bytes, in a gap between header/palette and the
 // pixel array, in unused palette/reserved bytes, in per-row stride
 // padding, in the 52/56-byte DIB mask fields, or behind V4/V5 profile
 // fields. Accept only a layout we can bound exactly and rebuild it as a
 // canonical 40-byte BITMAPINFOHEADER: pixel offset must equal
 // 14 + DIB size + palette bytes with no gap; DIB is 40, or the mask
 // variants 52/56 at 16/32bpp whose masks are dropped, never copied
 // (compression is BI_RGB here, so the masks carry no image meaning and
 // were a verbatim payload channel); V4/V5 (108/124, ICC profile fields)
 // and every other DIB size fail closed. The rebuilt copy is allocated
 // zeroed and only header fields, palette colours and pixel bytes are
 // written into it, so reserved/palette-reserved/ppm/colorsImportant/
 // stride-padding bytes are zero and nothing else survives. All four
 // photo sites (this sanitizer's three callers and media.ts uploadMedia,
 // which re-encodes JPEG/PNG to PNG and rejects BMP outright) therefore
 // rebuild or reject, never store raw bytes.
 const bad=()=>new ApiError(415,'UNSUPPORTED_IMAGE',
  'Photo could not be decoded safely. Use a JPEG or PNG photo.');
 if(bytes.length<54||bytes.readUInt32LE(6)!==0)throw bad();
 const dibSize=bytes.readUInt32LE(14);
 if(![40,52,56].includes(dibSize)||14+dibSize>bytes.length)throw bad();
 const offset=bytes.readUInt32LE(10),width=bytes.readInt32LE(18),
  height=bytes.readInt32LE(22),planes=bytes.readUInt16LE(26),
  bpp=bytes.readUInt16LE(28),compression=bytes.readUInt32LE(30),
  imageSize=bytes.readUInt32LE(34),colorsUsed=bytes.readUInt32LE(46);
 if(width<=0||height===0||planes!==1||
  ![1,4,8,16,24,32].includes(bpp)||compression!==0)throw bad();
 if(dibSize>40&&bpp!==16&&bpp!==32)throw bad();
 let paletteBytes=0;
 if(bpp<=8){
  const entries=colorsUsed===0?2**bpp:colorsUsed;
  if(entries>2**bpp)throw bad();
  paletteBytes=entries*4;
 }else if(colorsUsed!==0)throw bad();
 if(offset!==14+dibSize+paletteBytes)throw bad();
 const stride=Math.floor((bpp*width+31)/32)*4;
 const pixelBytes=stride*Math.abs(height),end=offset+pixelBytes;
 if(!Number.isSafeInteger(end)||end>bytes.length)throw bad();
 if(imageSize!==0&&imageSize!==pixelBytes)throw bad();
 const fileSize=bytes.readUInt32LE(2);
 if(fileSize!==0&&fileSize!==end)throw bad();
 // Rebuild canonical: 14-byte file header + 40-byte DIB + palette +
 // pixels. Mask bytes (DIB > 40), trailing bytes and stride padding are
 // not copied; the zeroed allocation leaves every non-image byte zero.
 const outOffset=14+40+paletteBytes,outEnd=outOffset+pixelBytes;
 const out=Buffer.alloc(outEnd);
 out.write('BM',0,'ascii');
 out.writeUInt32LE(outEnd,2); // exact file size, trailing payload dropped
 out.writeUInt32LE(outOffset,10);
 out.writeUInt32LE(40,14); // canonical DIB length, masks dropped
 out.writeInt32LE(width,18);out.writeInt32LE(height,22);
 out.writeUInt16LE(planes,26);out.writeUInt16LE(bpp,28);
 out.writeUInt32LE(0,30); // BI_RGB, as validated above
 out.writeUInt32LE(pixelBytes,34);
 // ppm (38/42) and colorsImportant (50) stay zero: not image data.
 out.writeUInt32LE(colorsUsed,46);
 for(let i=0;i<paletteBytes;i+=4){
  bytes.copy(out,54+i,14+dibSize+i,14+dibSize+i+3); // colour, reserved 0
 }
 const rowBytes=Math.ceil(bpp*width/8);
 for(let row=0;row<Math.abs(height);row++)
  bytes.copy(out,outOffset+row*stride,offset+row*stride,
   offset+row*stride+rowBytes); // stride padding stays zero
 return out;
}
/** Decode and re-encode every catalog photo server-side so EXIF/GPS and
 * other embedded metadata (JPEG APP1, PNG text/eXIf, WebP EXIF/XMP, ...)
 * are never stored or served. Orientation is baked in via rotate() before
 * the EXIF tag is dropped. Undecodable bytes fail closed instead of being
 * stored on magic-byte sniffing alone. HEIC/HEIF, when this sharp build
 * can decode them, are stored as JPEG; otherwise they are rejected rather
 * than stored raw. media.ts uploadMedia already re-encodes its path to
 * PNG; this covers the catalogImage paths it does not. */
export async function sanitizeCatalogPhoto(bytes:Buffer,declared:string):
 Promise<{mimeType:string;bytes:Buffer}>{
 const mimeType=sniffProductPhoto(bytes,declared);
 if(mimeType==='image/bmp')return {mimeType,bytes:stripBmp(bytes)};
 try{
  // No keepExif/keepIccProfile/keepXmp: sharp's default re-encode drops
  // EXIF, ICC profile and XMP (asserted in tests). Animated GIF/WebP
  // frames are preserved (orientation cannot be baked into an animation;
  // its EXIF is still dropped); AVIF/HEIC sequences decode frame one only
  // and are stored single-frame, never as the raw sequence.
  const image=sharp(bytes,{limitInputPixels:20_000_000,
   animated:mimeType==='image/gif'||mimeType==='image/webp',failOn:'error'});
  const metadata=await image.metadata();
  if(metadata.format!==SHARP_FORMAT[mimeType]||!metadata.width||!metadata.height)
   throw new Error('format mismatch');
  const pipeline=(metadata.pages??1)>1?image:image.rotate();
  const out=mimeType==='image/jpeg'?await pipeline.jpeg({quality:90,mozjpeg:true}).toBuffer()
   :mimeType==='image/png'?await pipeline.png().toBuffer()
   :mimeType==='image/webp'?await pipeline.webp({quality:90}).toBuffer()
   :mimeType==='image/gif'?await pipeline.gif().toBuffer()
   :mimeType==='image/avif'?await pipeline.avif({quality:60}).toBuffer()
   :await pipeline.jpeg({quality:90,mozjpeg:true}).toBuffer();
  if(out.length>MAX_PHOTO_BYTES)
   throw new ApiError(413,'PAYLOAD_TOO_LARGE',PHOTO_SIZE_MESSAGE);
  return {mimeType:mimeType==='image/heic'||mimeType==='image/heif'
   ?'image/jpeg':mimeType,bytes:out};
 }catch(e){
  if(e instanceof ApiError)throw e;
  throw new ApiError(415,'UNSUPPORTED_IMAGE',
   'Photo could not be decoded safely. Use a JPEG or PNG photo.');
 }
}
const missing=()=>new ApiError(404,'NOT_FOUND','Photo not found.');
const pathFor=(id:string)=>'/api/v2/catalog/images/'+id;
const ownPath=(supplierId:string,id:string)=>'/api/v2/suppliers/'+supplierId+'/product-photos/'+id;
async function seller(tx:Tx,actorId:string,supplierId:string){
 if(!isUuid(supplierId))throw missing();
 await tx.$queryRaw`SELECT "supplierId" FROM "SupplierMember" WHERE "supplierId"=${supplierId}::uuid AND "userId"=${actorId}::uuid FOR SHARE`;
 await tx.$queryRaw`SELECT id FROM "Supplier" WHERE id=${supplierId}::uuid FOR SHARE`;
 return requireSupplierPermission(tx,actorId,supplierId,'CATALOG_WRITE');
}
async function reviewer(tx:Tx,actorId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${actorId}::uuid FOR SHARE`;
 return requireAdminPermission(tx,actorId,'CATALOG_APPROVE');
}
export async function storeProductPhoto(db:PrismaClient,actorId:string,supplierId:string,bytes:Buffer,declared:string) {
 // Authorize before the expensive decode; seller() re-checks inside the tx.
 await requireSupplierPermission(db,actorId,supplierId,'CATALOG_WRITE');
 const {mimeType,bytes:safeBytes}=await sanitizeCatalogPhoto(bytes,declared);
 return serializable(db,async tx=>{
  await seller(tx,actorId,supplierId);
  const row=await tx.catalogImage.create({data:{mimeType,bytes:safeBytes,uploadedByUserId:actorId,uploadedBySupplierId:supplierId,reviewStatus:'DRAFT'},select:{id:true,reviewStatus:true}});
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
export async function supplierPhotos(db:PrismaClient,actorId:string,supplierId:string,q?:PageQuery){
 await requireSupplierPermission(db,actorId,supplierId,'CATALOG_WRITE');
 const {limit,cursor}=parsePageQuery(q,'Photo',100);
 const anchor=cursor?await db.catalogImage.findFirst({
  where:{uploadedBySupplierId:supplierId,id:uuid(cursor,'cursor')},select:{id:true,createdAt:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Photo cursor not found.');
 const rows=await db.catalogImage.findMany({
  where:{uploadedBySupplierId:supplierId,...keysetWhere('createdAt','desc',anchor)},
  select:meta,orderBy:[{createdAt:'desc'},{id:'desc'}],take:limit+1});
 return pageResult(rows,limit,row=>({...row,previewUrl:ownPath(supplierId,row.id)}));
}
export async function adminPhotos(db:PrismaClient,actorId:string,cursor?:string){
 await requireAdminPermission(db,actorId,'CATALOG_APPROVE');
 if(cursor)uuid(cursor,'cursor');
 const rows=await db.catalogImage.findMany({where:{reviewStatus:'DRAFT',...(cursor?{id:{gt:cursor}}:{})},select:{...meta,proposedProduct:{select:{name:true,code:true}},uploadedBySupplier:{select:{displayName:true}},galleryEntries:{select:{productId:true,product:{select:{name:true,code:true}}}}},orderBy:{id:'asc'},take:51});
 return pageResult(rows,50,row=>row);
}
// Existing listing create/edit paths may propose only a photo owned by their
// supplier. They never mutate the shared master gallery or its public cover.
export async function proposeCatalogImage(tx:Tx,imageUrl:string,supplierId:string,productId:string){
 const id=imageUrl.split('/').pop()??'';
 if(!isUuid(id))throw missing();
 await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
 const row=await tx.catalogImage.findFirst({where:{id,uploadedBySupplierId:supplierId,reviewStatus:'DRAFT',OR:[{proposedProductId:null},{proposedProductId:productId}]},select:{proposedProductId:true}});
 if(!row)throw missing();
 if(row.proposedProductId===productId)return;
 const used=await tx.productGalleryImage.count({where:{productId}});
 const queued=await tx.catalogImage.count({where:{proposedProductId:productId,reviewStatus:'DRAFT',galleryEntries:{none:{productId}}}});
 if(used+queued>=12)throw new ApiError(409,'GALLERY_FULL','All 12 gallery slots are occupied or awaiting review.');
 const saved=await tx.catalogImage.updateMany({where:{id,uploadedBySupplierId:supplierId,reviewStatus:'DRAFT',proposedProductId:null},data:{proposedProductId:productId}});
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
  const access=await seller(tx,actorId,supplierId);
  await tx.$queryRaw`SELECT id FROM "CatalogImage" WHERE id=${id}::uuid AND "uploadedBySupplierId"=${supplierId}::uuid FOR UPDATE`;
  const row=await tx.catalogImage.findFirst({where:{id,uploadedBySupplierId:supplierId},select:{reviewStatus:true,proposedProductId:true,galleryEntries:{select:{productId:true,position:true}}}});
  if(!row)throw missing();
  if(row.reviewStatus!=='DRAFT')throw new ApiError(409,'PHOTO_REVIEWED','Only an unreviewed draft can be withdrawn.');
  const saved=await tx.catalogImage.updateMany({where:{id,uploadedBySupplierId:supplierId,reviewStatus:'DRAFT'},data:{reviewStatus:'REJECTED'}});
  if(!saved.count)throw new ApiError(409,'PHOTO_REVIEWED','Photo already reviewed.');
  await detachRejectedGallerySlots(tx,id,row.galleryEntries);
  await tx.auditEvent.create({data:{actorUserId:actorId,actorSupplierId:supplierId,actorRole:'SUPPLIER_'+access.role,action:'CATALOG_PHOTO_WITHDRAWN',entityType:'CatalogImage',entityId:id,beforeState:{reviewStatus:row.reviewStatus,proposedProductId:row.proposedProductId,galleryEntries:row.galleryEntries},afterState:{reviewStatus:'REJECTED',releasedSlots:row.galleryEntries}}});
  return {id,reviewStatus:'REJECTED'};
 });
}
export async function reviewCatalogPhoto(db:PrismaClient,actorId:string,id:string,input:unknown){
 if(!isUuid(id))throw missing();
 const o=record(input,['decision','expectedReviewStatus']);
 if(o.expectedReviewStatus!==undefined&&o.expectedReviewStatus!=='DRAFT'&&!(o.expectedReviewStatus==='APPROVED'&&o.decision==='REJECTED'))throw new ApiError(400,'INVALID_PHOTO_STATUS','Invalid expected review status for this decision.');
 const decision=o.decision;
 if(decision!=='APPROVED'&&decision!=='REJECTED')throw new ApiError(400,'INVALID_PHOTO_DECISION','Approve or reject the photo.');
 return serializable(db,async tx=>{
  const access=await reviewer(tx,actorId);
  await tx.$queryRaw`SELECT id FROM "CatalogImage" WHERE id=${id}::uuid FOR UPDATE`;
  const row=await tx.catalogImage.findUnique({where:{id},select:{reviewStatus:true,uploadedByUserId:true,uploadedBySupplierId:true,proposedProductId:true,galleryEntries:{select:{productId:true,position:true}},categoryCovers:{select:{id:true}}}});
  if(!row)throw missing();
  if(o.expectedReviewStatus!==undefined&&row.reviewStatus!==o.expectedReviewStatus)throw new ApiError(409,'PHOTO_REVIEWED','Photo status changed. Reload the gallery or queue.');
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
   if(row.categoryCovers.length)await tx.category.updateMany({where:{imageId:id},data:{imageId:null}});
  }else{
   for(const productId of [...affected].sort()){
    await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
    await refreshApprovedCover(tx,productId);
   }
  }
  const currentEntries=await tx.productGalleryImage.findMany({where:{imageId:id},select:{productId:true,position:true}});
  await tx.auditEvent.create({data:{actorUserId:actorId,actorRole:'ADMIN_'+access.role,action:'CATALOG_PHOTO_'+decision,entityType:'CatalogImage',entityId:id,beforeState:{reviewStatus:row.reviewStatus,proposedProductId:row.proposedProductId,galleryEntries:row.galleryEntries},afterState:{reviewStatus:decision,approvalRevoked:row.reviewStatus==='APPROVED'&&decision==='REJECTED',galleryEntries:currentEntries,releasedSlots:decision==='REJECTED'?row.galleryEntries:[],clearedCategoryIds:decision==='REJECTED'?row.categoryCovers.map(c=>c.id):[]}}});
  return {id,reviewStatus:decision};
 });
}

const gallerySelect={imageId:true,position:true,createdAt:true,image:{select:{reviewStatus:true,uploadedBySupplierId:true}}} as const;
async function galleryRows(tx:Tx,productId:string){
 return tx.productGalleryImage.findMany({where:{productId},select:gallerySelect,orderBy:{position:'asc'}});
}
async function lockGallery(tx:Tx,id:string){
 await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${id}::uuid FOR UPDATE`;
 if(!await tx.product.findUnique({where:{id},select:{id:true}}))throw new ApiError(404,'NOT_FOUND','Product not found.');
 return galleryRows(tx,id);
}
export async function adminProductGallery(db:PrismaClient,actor:string,id:string){
 uuid(id,'productId');
 return serializable(db,async tx=>{await reviewer(tx,actor);return {items:await lockGallery(tx,id)};});
}
export async function adminPhotoPreview(db:PrismaClient,actor:string,id:string){
 const row=await adminPhoto(db,actor,id);
 const mime=productPhotoContentType(row.mimeType);
 if(!mime)throw new ApiError(415,'UNSUPPORTED_IMAGE','This historical image cannot be previewed safely.');
 return {dataUrl:'data:'+mime+';base64,'+Buffer.from(row.bytes).toString('base64')};
}
function galleryIds(input:unknown,name:string){
 if(!Array.isArray(input)||input.length>12)throw new ApiError(400,'INVALID_GALLERY','Gallery requires at most 12 distinct image IDs.');
 const ids=input.map(x=>uuid(x,name));
 if(new Set(ids).size!==ids.length)throw new ApiError(400,'INVALID_GALLERY','Duplicate image IDs.');
 return ids;
}
export async function saveAdminGallery(db:PrismaClient,actor:string,id:string,input:unknown){
 uuid(id,'productId');const o=record(input,['expectedImageIds','imageIds']);
 const expected=galleryIds(o.expectedImageIds,'imageId'),ids=galleryIds(o.imageIds,'imageId');
 return serializable(db,async tx=>{
  const access=await reviewer(tx,actor);const old=await lockGallery(tx,id);
  if(JSON.stringify(old.map(x=>x.imageId))!==JSON.stringify(expected))throw new ApiError(409,'GALLERY_CHANGED','Gallery changed. Reload before editing.');
  const byId=new Map(old.map(x=>[x.imageId,x]));
  if(ids.some(x=>!byId.has(x)))throw new ApiError(422,'GALLERY_IMAGE_NOT_ATTACHED','Only images already attached to this product may be reordered.');
  if(old.some(x=>x.image.reviewStatus==='DRAFT'&&!ids.includes(x.imageId)))throw new ApiError(409,'PHOTO_REVIEW_REQUIRED','Reject pending photos through the review queue.');
  await tx.productGalleryImage.deleteMany({where:{productId:id}});
  if(ids.length)await tx.productGalleryImage.createMany({data:ids.map((imageId,position)=>({productId:id,imageId,position,createdAt:byId.get(imageId)!.createdAt}))});
  await refreshApprovedCover(tx,id);
  await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,action:'CATALOG_GALLERY_UPDATED',entityType:'Product',entityId:id,beforeState:{imageIds:expected},afterState:{imageIds:ids}}});
  return {items:await galleryRows(tx,id)};
 });
}
export async function uploadAdminGalleryPhoto(db:PrismaClient,actor:string,id:string,body:unknown,declared:string){
 uuid(id,'productId');
 if(!Buffer.isBuffer(body)||!body.length)throw new ApiError(415,'UNSUPPORTED_IMAGE','Choose a supported image file.');
 await requireAdminPermission(db,actor,'CATALOG_APPROVE'); // before decode; reviewer() re-checks in tx
 const {mimeType,bytes:safeBytes}=await sanitizeCatalogPhoto(body,declared);
 return serializable(db,async tx=>{
  const access=await reviewer(tx,actor);const old=await lockGallery(tx,id);
  if(old.length>=12)throw new ApiError(409,'GALLERY_FULL','Gallery has 12 photos.');
  // Append to the saved order, compacting gaps without changing image provenance.
  const photo=await tx.catalogImage.create({data:{mimeType,bytes:safeBytes,uploadedByUserId:actor,proposedProductId:id,reviewStatus:'APPROVED'},select:{id:true}});
  await tx.productGalleryImage.deleteMany({where:{productId:id}});
  await tx.productGalleryImage.createMany({data:[...old.map((x,i)=>({productId:id,imageId:x.imageId,position:i,createdAt:x.createdAt})),{productId:id,imageId:photo.id,position:old.length}]});
  await refreshApprovedCover(tx,id);
  await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,action:'CATALOG_GALLERY_PHOTO_UPLOADED',entityType:'Product',entityId:id,afterState:{imageId:photo.id,position:old.length}}});
  return {items:await galleryRows(tx,id)};
 });
}

export async function supplierPhotoPreview(db:PrismaClient,actorId:string,supplierId:string,id:string){
 const row=await supplierPhoto(db,actorId,supplierId,id);
 const mime=productPhotoContentType(row.mimeType);
 if(!mime||row.bytes.length>MAX_PHOTO_BYTES)throw new ApiError(415,'UNSUPPORTED_IMAGE','Photo cannot be previewed.');
 return {dataUrl:'data:'+mime+';base64,'+Buffer.from(row.bytes).toString('base64')};
}
export async function submitSupplierGalleryPhoto(db:PrismaClient,actorId:string,supplierId:string,id:string,input:unknown){
 uuid(id,'imageId');const body=record(input,['listingId']);const listingId=uuid(body.listingId,'listingId');
 return serializable(db,async tx=>{
  const access=await seller(tx,actorId,supplierId);
  const listing=await tx.supplierListing.findFirst({where:{id:listingId,supplierId,deletedAt:null,status:{not:'ARCHIVED'}},select:{productId:true}});
  if(!listing)throw missing();
  await proposeCatalogImage(tx,pathFor(id),supplierId,listing.productId);
  return {id,reviewStatus:'DRAFT',proposedProductId:listing.productId};
 });
}

export async function supplierPhotoPage(db:PrismaClient,actorId:string,supplierId:string,listingId:string|undefined,cursor?:string,productId?:string){
 if(Boolean(listingId)===Boolean(productId))throw new ApiError(400,'INVALID_QUERY','Choose a listing or product.');
 if(listingId)uuid(listingId,'listingId');if(productId)uuid(productId,'productId');if(cursor)uuid(cursor,'cursor');
 return serializable(db,async tx=>{
  await requireSupplierPermission(tx,actorId,supplierId,'CATALOG_WRITE');
  const listing=listingId?await tx.supplierListing.findFirst({where:{id:listingId,supplierId,deletedAt:null},select:{productId:true}}):null;
  const product=productId?await tx.product.findFirst({where:{id:productId,active:true,category:{active:true}},select:{id:true}}):null;
  const target=listing?.productId??product?.id;
  if(!target)throw missing();
  const used=await tx.productGalleryImage.count({where:{productId:target}});
  const queued=await tx.catalogImage.count({where:{proposedProductId:target,reviewStatus:'DRAFT',galleryEntries:{none:{productId:target}}}});
  const remainingSlots=Math.max(0,12-used-queued);
  const rows=await tx.catalogImage.findMany({where:{uploadedBySupplierId:supplierId,OR:[{proposedProductId:target},{proposedProductId:null,reviewStatus:'DRAFT'}],...(cursor?{id:{gt:cursor}}:{})},select:meta,orderBy:{id:'asc'},take:51});
  return {...pageResult(rows,50,row=>({...row,previewUrl:ownPath(supplierId,row.id)})),remainingSlots,maxSlots:12};
 });
}
