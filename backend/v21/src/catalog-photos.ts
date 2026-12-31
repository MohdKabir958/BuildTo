import sharp from 'sharp';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {requireAdminPermission,isUuid} from './permissions';
import {serializable} from './transaction';
import {record,uuid} from './catalog-validation';
import {activeCategoryIds,visibleProductWhere} from './catalog-visibility';
import {pageResult} from './pagination';
import {forceOffIfNoApprovedPhoto} from './catalog-forced-off';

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

/**
 * Header sniff only (declared type + magic bytes + size cap). This is
 * NOT decodability proof and must never back a decodable/canApprove
 * claim; photoDecodable (full sanitize) is that proof.
 */
export function photoHeaderSniffable(header:Buffer,byteLength:number,
 declared:string):boolean{
 const mime=productPhotoContentType(declared);
 const detected=detectedPhotoType(header);
 return !!mime&&!!detected&&samePhotoFamily(detected,mime)&&
  byteLength>0&&byteLength<=MAX_PHOTO_BYTES;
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
/**
 * Sanitize-equivalent decodability: true only if the exact bytes pass
 * sanitizeCatalogPhoto (full sharp decode/re-encode, or the exact BMP
 * layout rebuild). Header sniffing alone never proves decodable.
 */
export async function photoDecodable(bytes:Buffer,declared:string):Promise<boolean>{
 try{await sanitizeCatalogPhoto(bytes,declared);return true;}
 catch{return false;}
}
const missing=()=>new ApiError(404,'NOT_FOUND','Photo not found.');
const pathFor=(id:string)=>'/api/v2/catalog/images/'+id;
async function reviewer(tx:Tx,actorId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${actorId}::uuid FOR SHARE`;
 return requireAdminPermission(tx,actorId,'CATALOG_APPROVE');
}
export async function readProductPhoto(db:PrismaClient,id:string) {
 if(!isUuid(id))throw missing();
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx);
  const row=await tx.catalogImage.findFirst({where:{id,reviewStatus:'APPROVED',decodeVerifiedAt:{not:null},OR:[
   {galleryEntries:{some:{product:visibleProductWhere(ids)}}},
   // Category covers are admin-created only: a legacy supplier/product
   // photo reused as a category cover is not customer proof.
   {uploadedBySupplierId:null,proposedProductId:null,
    categoryCovers:{some:{id:{in:ids}}}},
  ]},select:{mimeType:true,bytes:true}});
  if(!row)throw missing();return row;
 });
}
export async function adminPhoto(db:PrismaClient,actorId:string,id:string){
 await requireAdminPermission(db,actorId,'CATALOG_APPROVE');
 if(!isUuid(id))throw missing();
 const row=await db.catalogImage.findUnique({where:{id},select:{mimeType:true,bytes:true}});
 if(!row)throw missing();
 return row;
}
const meta={id:true,reviewStatus:true,proposedProductId:true,uploadedBySupplierId:true,createdAt:true,decodeVerifiedAt:true} as const;
// Legacy DRAFT queue (Batch 9 migration policy): supplier photo upload is
// removed, so every DRAFT row is legacy. Admin either adopts it (approve:
// attaches to its proposed/gallery product as a master photo, independent
// reviewer required for supplier uploads) or rejects it (detaches every
// gallery slot). Nothing is auto-deleted and no new DRAFT can be created;
// the queue drains to empty and stays empty. Provenance and the allowed
// decisions are explicit so the admin UI never guesses.
export async function adminPhotos(db:PrismaClient,actorId:string,cursor?:string){
 await requireAdminPermission(db,actorId,'CATALOG_APPROVE');
 if(cursor)uuid(cursor,'cursor');
 // Bounded gallery/category attachments per photo (cap + overflow
 // proof): a legacy image attached to arbitrarily many products must
 // not load or return unbounded rows.
 const rows=await db.catalogImage.findMany({where:{reviewStatus:'DRAFT',...(cursor?{id:{gt:cursor}}:{})},select:{...meta,uploadedByUserId:true,proposedProduct:{select:{name:true,code:true}},uploadedBySupplier:{select:{displayName:true}},galleryEntries:{select:{productId:true,position:true,product:{select:{name:true,code:true}}},orderBy:[{productId:'asc'},{position:'asc'}],take:13},categoryCovers:{select:{id:true,name:true},orderBy:{id:'asc'},take:13}},orderBy:{id:'asc'},take:51});
 const page=rows.slice(0,50);
 // canApprove is per-actor truth matching reviewCatalogPhoto exactly:
 // nobody approves their own legacy upload, a member of the uploading
 // supplier is not independent, the photo must be attached (gallery,
 // proposed product, or category cover), and approving a proposed
 // product whose gallery is already full (12) would 409, so it is not
 // canApprove. Membership/gallery-full checks are batched and bounded
 // to this page, never the actor's whole membership list.
 const supplierIds=[...new Set(page.map(r=>r.uploadedBySupplierId)
  .filter((x):x is string=>!!x))];
 const proposedIds=[...new Set(page.map(r=>r.proposedProductId)
  .filter((x):x is string=>!!x))];
 const [memberships,occupied,proposedAttached]=await Promise.all([
  supplierIds.length?db.supplierMember.findMany({
   where:{userId:actorId,supplierId:{in:supplierIds}},
   select:{supplierId:true},take:50}):Promise.resolve([]),
  // Exact full check matching reviewCatalogPhoto: approval needs a
  // free position in 0..11, not merely a gallery count below 12 (a
  // 12-row gallery with a gap position can still accept, and an
  // 11-row gallery occupying all of 0..10 plus 99 still has 11 free).
  proposedIds.length?db.$queryRaw<{productId:string;occupied:number}[]>(Prisma.sql`
   SELECT "productId",COUNT(DISTINCT position)::int AS occupied
   FROM "ProductGalleryImage"
   WHERE "productId" IN (${Prisma.join(proposedIds.map(id=>Prisma.sql`${id}::uuid`))})
    AND position BETWEEN 0 AND 11
   GROUP BY "productId"`):Promise.resolve([]),
  // Exact proposed-attach pairs: the capped galleryEntries page can
  // miss the proposed product past 13 attachments.
  page.length?db.$queryRaw<{imageId:string;productId:string}[]>(Prisma.sql`
   SELECT g."imageId",g."productId" FROM "ProductGalleryImage" g
   JOIN "CatalogImage" i ON i.id=g."imageId"
    AND i."proposedProductId"=g."productId"
   WHERE g."imageId" IN (${Prisma.join(page.map(r=>Prisma.sql`${r.id}::uuid`))})`)
   :Promise.resolve([]),
 ]);
 const ownSuppliers=new Set(memberships.map(m=>m.supplierId));
 const occupiedByProduct=new Map(occupied.map(g=>[g.productId,g.occupied]));
 const proposedAttachedIds=new Set(proposedAttached.map(r=>r.imageId));
 // Decodable is sanitize-equivalent full decode (incl. BMP layout),
 // computed bounded to this page, one photo at a time. Header
 // sniffing alone let corrupt bytes claim canApprove.
 const decodableById=new Map<string,boolean>();
 for(const row of page){
  const full=await db.catalogImage.findUnique({where:{id:row.id},
   select:{mimeType:true,bytes:true}});
  decodableById.set(row.id,!!full&&
   await photoDecodable(Buffer.from(full.bytes),full.mimeType));
 }
 return pageResult(rows,50,row=>{
  const galleryEntries=row.galleryEntries.slice(0,12);
  const categoryCovers=row.categoryCovers.slice(0,12);
  const attached=galleryEntries.length>0||categoryCovers.length>0;
  const proposedGalleryFull=!!row.proposedProductId&&
   !proposedAttachedIds.has(row.id)&&
   (occupiedByProduct.get(row.proposedProductId)??0)>=12;
  const decodable=decodableById.get(row.id)??false;
  const approvalBlockReason=
   row.uploadedByUserId===actorId?'Independent reviewer required.'
   :row.uploadedBySupplierId&&ownSuppliers.has(row.uploadedBySupplierId)
    ?'Independent reviewer required.'
   :!decodable?'Photo cannot be decoded safely.'
   :!attached&&!row.proposedProductId
    ?'Attach the photo to a product or category first.'
   :proposedGalleryFull?'Proposed product gallery is full (12 photos).'
   :null;
  const {decodeVerifiedAt,...safeRow}=row;
  return {...safeRow,galleryEntries,
   galleryEntriesTruncated:row.galleryEntries.length>12,
   categoryCovers,categoryCoversTruncated:row.categoryCovers.length>12,
   source:row.uploadedBySupplierId?'LEGACY_SUPPLIER'
    :row.uploadedByUserId?'LEGACY_ADMIN':'LEGACY_UNKNOWN',
   attached,decodable,decodeVerified:!!decodeVerifiedAt,
   approvalBlockReason,canApprove:!approvalBlockReason,
   canReject:true};
 });
}
// Called inside the same serializable transaction as the photo status/audit
// update. Retain the image row and proposal; only detach gallery slots.
// Lock affected products in deterministic order before changing their gallery.
async function refreshApprovedCover(tx:Tx,productId:string){
 const cover=await tx.productGalleryImage.findFirst({where:{productId,image:{reviewStatus:'APPROVED',decodeVerifiedAt:{not:null}}},orderBy:{position:'asc'},select:{imageId:true}});
 await tx.product.update({where:{id:productId},data:{imageUrl:cover?pathFor(cover.imageId):null}});
}
// All products this image is attached to, collected in bounded
// batches (a legacy image may sit in arbitrarily many galleries).
async function affectedProductIds(tx:Tx,imageId:string):Promise<string[]>{
 const affected:string[]=[];let after:string|undefined;
 for(;;){
  const rows=await tx.productGalleryImage.findMany({
   where:{imageId,...(after?{productId:{gt:after}}:{})},
   select:{productId:true},distinct:['productId'],
   orderBy:{productId:'asc'},take:500});
  if(!rows.length)break;
  affected.push(...rows.map(r=>r.productId));
  after=rows[rows.length-1].productId;
  if(rows.length<500)break;
 }
 return affected;
}
async function detachRejectedGallerySlots(tx:Tx,id:string,
 affected:string[]){
 for(const productId of affected){
  await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
 }
 await tx.productGalleryImage.deleteMany({where:{imageId:id}});
 for(const productId of affected)await refreshApprovedCover(tx,productId);
}
export async function reviewCatalogPhoto(db:PrismaClient,actorId:string,id:string,input:unknown){
 if(!isUuid(id))throw missing();
 const o=record(input,['decision','expectedReviewStatus']);
 if(o.expectedReviewStatus!==undefined&&o.expectedReviewStatus!=='DRAFT'&&!(o.expectedReviewStatus==='APPROVED'&&o.decision==='REJECTED'))throw new ApiError(400,'INVALID_PHOTO_STATUS','Invalid expected review status for this decision.');
 const decision=o.decision;
 if(decision!=='APPROVED'&&decision!=='REJECTED')throw new ApiError(400,'INVALID_PHOTO_DECISION','Approve or reject the photo.');
 // Legacy DRAFT bytes predate server-side sanitizing: approving one into
 // the gallery must strip EXIF/GPS first, exactly like a fresh admin
 // upload. Decode outside the transaction; inside, the row lock plus a
 // byte-for-byte check proves the sanitized copy is of the locked row.
 // Undecodable legacy bytes fail closed (415) and stay DRAFT for reject.
 let sanitized:{mimeType:string;bytes:Buffer}|null=null;
 let originalBytes:Buffer|null=null;
 if(decision==='APPROVED'){
  await requireAdminPermission(db,actorId,'CATALOG_APPROVE');
  const pre=await db.catalogImage.findUnique({
   where:{id},select:{mimeType:true,bytes:true}});
  if(pre){
   originalBytes=Buffer.from(pre.bytes);
   sanitized=await sanitizeCatalogPhoto(originalBytes,pre.mimeType);
  }
 }
 return serializable(db,async tx=>{
  const access=await reviewer(tx,actorId);
  await tx.$queryRaw`SELECT id FROM "CatalogImage" WHERE id=${id}::uuid FOR UPDATE`;
  const row=await tx.catalogImage.findUnique({where:{id},select:{reviewStatus:true,uploadedByUserId:true,uploadedBySupplierId:true,proposedProductId:true,bytes:true,galleryEntries:{select:{productId:true,position:true},orderBy:[{productId:'asc'},{position:'asc'}],take:101},categoryCovers:{select:{id:true},orderBy:{id:'asc'},take:101}}});
  if(!row)throw missing();
  if(o.expectedReviewStatus!==undefined&&row.reviewStatus!==o.expectedReviewStatus)throw new ApiError(409,'PHOTO_REVIEWED','Photo status changed. Reload the gallery or queue.');
  // Rejected/withdrawn uploads never become public through an old proposal.
  if(row.reviewStatus==='REJECTED'&&decision==='APPROVED')throw new ApiError(409,'PHOTO_REJECTED','Upload a new photo for review.');
  if(decision==='APPROVED'){
   // Nobody self-approves a legacy upload, supplier or admin: the
   // uploader and any member of the uploading supplier are not
   // independent reviewers of their own photo.
   if(row.uploadedByUserId===actorId)
    throw new ApiError(403,'INDEPENDENT_PHOTO_REVIEW_REQUIRED','Independent catalog reviewer required.');
   if(row.uploadedBySupplierId){
    const ownMember=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:row.uploadedBySupplierId,userId:actorId}},select:{userId:true}});
    if(ownMember)throw new ApiError(403,'INDEPENDENT_PHOTO_REVIEW_REQUIRED','Independent catalog reviewer required.');
   }
   if(!sanitized||!originalBytes||!Buffer.from(row.bytes).equals(originalBytes))
    throw new ApiError(409,'PHOTO_REVIEWED','Photo changed. Reload the gallery or queue.');
  }
  const affected=new Set(await affectedProductIds(tx,id));
  if(decision==='APPROVED'&&row.proposedProductId){
   const productId=row.proposedProductId;
   await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
   const entries=await tx.productGalleryImage.findMany({where:{productId},select:{imageId:true,position:true},orderBy:{position:'asc'},take:13});
   if(!entries.some(e=>e.imageId===id)){
    const position=Array.from({length:12},(_,i)=>i).find(i=>!entries.some(e=>e.position===i));
    if(position===undefined)throw new ApiError(409,'GALLERY_FULL','Gallery has 12 photos.');
    await tx.productGalleryImage.create({data:{productId,imageId:id,position}});
   }
   affected.add(productId);
  }
  if(decision==='APPROVED'&&!affected.size&&!row.categoryCovers.length)
   throw new ApiError(409,'PHOTO_NOT_ATTACHED','Attach a photo to a catalog product or category before approval.');
  await tx.catalogImage.update({where:{id},data:{reviewStatus:decision,
   ...(decision==='APPROVED'&&sanitized
    ?{mimeType:sanitized.mimeType,bytes:sanitized.bytes,
      decodeVerifiedAt:new Date()}
    :{decodeVerifiedAt:null})}});
  // Compatibility cover points only at an approved canonical image. Never
  // replace another supplier's shared image directly from a listing edit.
  if(decision==='REJECTED'){
   await detachRejectedGallerySlots(tx,id,[...affected].sort());
   if(row.categoryCovers.length)await tx.category.updateMany({where:{imageId:id},data:{imageId:null}});
   // Losing the last approved photo forces the product's offers off;
   // adding a photo later must not resurrect them without a re-toggle.
   for(const productId of [...affected].sort())
    await forceOffIfNoApprovedPhoto(tx,{actorId,actorRole:'ADMIN_'+access.role,productId});
  }else{
   for(const productId of [...affected].sort()){
    await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${productId}::uuid FOR UPDATE`;
    await refreshApprovedCover(tx,productId);
   }
  }
  const currentEntries=await tx.productGalleryImage.findMany({where:{imageId:id},select:{productId:true,position:true},orderBy:[{productId:'asc'},{position:'asc'}],take:101});
  const [beforeAttachCount,afterAttachCount,categoryCoverCount]=await Promise.all([
   tx.productGalleryImage.count({where:{imageId:id}}),
   Promise.resolve(currentEntries.length),
   tx.category.count({where:{imageId:id}}),
  ]);
  // Attach lists in audit are capped at 100 with exact counts and
  // truncated flags: a legacy image in 500 galleries must not write
  // an unbounded audit row or silently pretend 100 was all of it.
  const beforeCount=decision==='REJECTED'?affected.size:beforeAttachCount;
  await tx.auditEvent.create({data:{actorUserId:actorId,actorRole:'ADMIN_'+access.role,action:'CATALOG_PHOTO_'+decision,entityType:'CatalogImage',entityId:id,beforeState:{reviewStatus:row.reviewStatus,proposedProductId:row.proposedProductId,galleryEntries:row.galleryEntries.slice(0,100),galleryEntriesCount:beforeCount,galleryEntriesTruncated:beforeCount>100},afterState:{reviewStatus:decision,metadataStripped:decision==='APPROVED',decodeVerified:decision==='APPROVED',approvalRevoked:row.reviewStatus==='APPROVED'&&decision==='REJECTED',galleryEntries:currentEntries.slice(0,100),galleryEntriesCount:afterAttachCount>100?beforeAttachCount:afterAttachCount,galleryEntriesTruncated:currentEntries.length>100,releasedSlots:decision==='REJECTED'?row.galleryEntries.slice(0,100):[],releasedSlotsCount:decision==='REJECTED'?beforeCount:0,releasedSlotsTruncated:decision==='REJECTED'&&beforeCount>100,clearedCategoryIds:decision==='REJECTED'?row.categoryCovers.slice(0,100).map(c=>c.id):[],clearedCategoryCount:decision==='REJECTED'?categoryCoverCount:0,clearedCategoryTruncated:decision==='REJECTED'&&categoryCoverCount>100}}});
  return {id,reviewStatus:decision};
 });
}

const gallerySelect={imageId:true,position:true,createdAt:true,image:{select:{reviewStatus:true,uploadedBySupplierId:true,uploadedByUserId:true,uploadedBySupplier:{select:{displayName:true}}}}} as const;
export const MAX_GALLERY_CLEANUP_IDS=10000;
async function galleryRows(tx:Tx,productId:string){
 const rows=await tx.productGalleryImage.findMany({where:{productId},select:{...gallerySelect,image:{select:{reviewStatus:true,uploadedBySupplierId:true,uploadedByUserId:true,decodeVerifiedAt:true,uploadedBySupplier:{select:{displayName:true}}}}},orderBy:{position:'asc'},take:51});
 // Decodable is sanitize-equivalent: persisted decode proof, or a
 // bounded full decode of the exact bytes (incl. BMP). An approved
 // corrupt legacy row reads decodable=false and, without proof, is
 // excluded by every customer/publish photo gate.
 const decodableById=new Map<string,boolean>();
 for(const row of rows){
  if(row.image.decodeVerifiedAt){decodableById.set(row.imageId,true);continue;}
  const full=await tx.catalogImage.findUnique({where:{id:row.imageId},
   select:{mimeType:true,bytes:true}});
  decodableById.set(row.imageId,!!full&&
   await photoDecodable(Buffer.from(full.bytes),full.mimeType));
 }
 return rows.map(row=>{
  const {decodeVerifiedAt,...image}=row.image;
  return {...row,image,
   decodable:decodableById.get(row.imageId)??false,
   decodeVerified:!!decodeVerifiedAt,
   source:row.image.uploadedBySupplierId?'LEGACY_SUPPLIER' as const
    :row.image.uploadedByUserId?'ADMIN' as const:'UNKNOWN' as const,
   legacySupplierPhoto:!!row.image.uploadedBySupplierId};
 });
}
/**
 * True gallery size plus every image id (bounded), so a legacy gallery
 * past the 50-row page or the 12-photo cap reports its real count and
 * can still be cleaned up through saveAdminGallery instead of showing
 * a false "50 / 12" and rejecting every save.
 */
async function galleryTruth(tx:Tx,productId:string){
 const [total,ids]=await Promise.all([
  tx.productGalleryImage.count({where:{productId}}),
  tx.productGalleryImage.findMany({where:{productId},
   select:{imageId:true},orderBy:{position:'asc'},
   take:MAX_GALLERY_CLEANUP_IDS+1}),
 ]);
 return {totalCount:total,
  imageIds:ids.slice(0,MAX_GALLERY_CLEANUP_IDS).map(r=>r.imageId),
  idsTruncated:total>MAX_GALLERY_CLEANUP_IDS};
}
async function galleryReply(tx:Tx,productId:string){
 const items=await galleryRows(tx,productId);
 const truth=await galleryTruth(tx,productId);
 // Existence truth for the publish gate: an approved decode-verified
 // photo anywhere in the gallery, never just the first capped page.
 const approved=await tx.productGalleryImage.count({where:{productId,
  image:{reviewStatus:'APPROVED',decodeVerifiedAt:{not:null}}}});
 return {items:items.slice(0,50),truncated:truth.totalCount>50,...truth,
  hasApprovedPhoto:approved>0};
}
async function lockGallery(tx:Tx,id:string){
 await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${id}::uuid FOR UPDATE`;
 if(!await tx.product.findUnique({where:{id},select:{id:true}}))throw new ApiError(404,'NOT_FOUND','Product not found.');
 return galleryRows(tx,id);
}
export async function adminProductGallery(db:PrismaClient,actor:string,id:string){
 uuid(id,'productId');
 return serializable(db,async tx=>{await reviewer(tx,actor);await lockGallery(tx,id);return galleryReply(tx,id);});
}
export async function adminPhotoPreview(db:PrismaClient,actor:string,id:string){
 const row=await adminPhoto(db,actor,id);
 const mime=productPhotoContentType(row.mimeType);
 // Preview proof is sanitize-equivalent full decode (BMP included),
 // never header/metadata sniffing.
 if(!mime||!await photoDecodable(Buffer.from(row.bytes),row.mimeType))
  throw new ApiError(415,'UNSUPPORTED_IMAGE','This historical image cannot be previewed safely.');
 return {dataUrl:'data:'+mime+';base64,'+Buffer.from(row.bytes).toString('base64')};
}
function galleryIds(input:unknown,name:string,max=12){
 if(!Array.isArray(input)||input.length>max)throw new ApiError(400,'INVALID_GALLERY','Gallery requires at most 12 distinct image IDs.');
 const ids=input.map(x=>uuid(x,name));
 if(new Set(ids).size!==ids.length)throw new ApiError(400,'INVALID_GALLERY','Duplicate image IDs.');
 return ids;
}
export async function saveAdminGallery(db:PrismaClient,actor:string,id:string,input:unknown){
 uuid(id,'productId');const o=record(input,['expectedImageIds','imageIds']);
 // Expected may name a whole legacy gallery past the 12-photo cap
 // (cleanup save keeps at most 12); imageIds stays capped at 12.
 const expected=galleryIds(o.expectedImageIds,'imageId',
  MAX_GALLERY_CLEANUP_IDS),ids=galleryIds(o.imageIds,'imageId');
 return serializable(db,async tx=>{
  const access=await reviewer(tx,actor);await lockGallery(tx,id);
  const truth=await galleryTruth(tx,id);
  if(truth.idsTruncated||
   JSON.stringify(truth.imageIds)!==JSON.stringify(expected))
   throw new ApiError(409,'GALLERY_CHANGED','Gallery changed. Reload before editing.');
  const old=await tx.productGalleryImage.findMany({where:{productId:id},
   select:{imageId:true,createdAt:true,
    image:{select:{reviewStatus:true}}},
   orderBy:{position:'asc'},take:MAX_GALLERY_CLEANUP_IDS});
  const byId=new Map(old.map(x=>[x.imageId,x]));
  if(ids.some(x=>!byId.has(x)))throw new ApiError(422,'GALLERY_IMAGE_NOT_ATTACHED','Only images already attached to this product may be reordered.');
  if(old.some(x=>x.image.reviewStatus==='DRAFT'&&!ids.includes(x.imageId)))throw new ApiError(409,'PHOTO_REVIEW_REQUIRED','Reject pending photos through the review queue.');
  await tx.productGalleryImage.deleteMany({where:{productId:id}});
  if(ids.length)await tx.productGalleryImage.createMany({data:ids.map((imageId,position)=>({productId:id,imageId,position,createdAt:byId.get(imageId)!.createdAt}))});
  await refreshApprovedCover(tx,id);
  await forceOffIfNoApprovedPhoto(tx,{actorId:actor,actorRole:'ADMIN_'+access.role,productId:id});
  await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,action:'CATALOG_GALLERY_UPDATED',entityType:'Product',entityId:id,beforeState:{imageIds:expected.slice(0,100),imageIdsCount:expected.length,imageIdsTruncated:expected.length>100},afterState:{imageIds:ids,imageIdsCount:ids.length,imageIdsTruncated:false}}});
  return galleryReply(tx,id);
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
  const photo=await tx.catalogImage.create({data:{mimeType,bytes:safeBytes,uploadedByUserId:actor,proposedProductId:id,reviewStatus:'APPROVED',decodeVerifiedAt:new Date()},select:{id:true}});
  await tx.productGalleryImage.deleteMany({where:{productId:id}});
  await tx.productGalleryImage.createMany({data:[...old.map((x,i)=>({productId:id,imageId:x.imageId,position:i,createdAt:x.createdAt})),{productId:id,imageId:photo.id,position:old.length}]});
  await refreshApprovedCover(tx,id);
  await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,action:'CATALOG_GALLERY_PHOTO_UPLOADED',entityType:'Product',entityId:id,afterState:{imageId:photo.id,position:old.length}}});
  return galleryReply(tx,id);
 });
}

