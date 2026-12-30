'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app');
const {InMemoryTestLimiter}=require('../dist/rateLimit');
const {ApiError}=require('../dist/errors');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(()=>db.$disconnect());
const key=()=>randomUUID();
const tokens={};
const api=request(createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{
 if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid token.');
 return {subject:tokens[token],sessionId:'sess_test123456789'};
}}}));
const H=(req,token)=>token?req.set('Authorization','Bearer '+token):req;
const root='/api/v2/admin/catalog/photos';
const p=s=>'/api/v2/suppliers/'+s.id+'/product-photos';
const l=s=>'/api/v2/suppliers/'+s.id+'/listings';
const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
const upload=async(s,token)=>{
 const r=await H(api.post(p(s)),token).set('Content-Type','image/jpeg').send(jpeg);
 assert.equal(r.status,201,JSON.stringify(r.body));return r.body.data;
};
const create=async(s,token,imageUrl,extra={})=>H(api.post(l(s)),token).set('Idempotency-Key',key()).send({productName:'Photo security '+key().slice(0,8),unitCode:'BAG',unitPrice:'10.00',imageUrl,...extra});
const review=(photo,token,decision)=>H(api.post(root+'/'+photo.id+'/review'),token).send({decision});
const state={};
test('setup independent catalog reviewer and two suppliers with separate catalog users',async()=>{
 for(const role of ['admin','a','b','viewer','customer']){
  const user=await db.user.create({data:{clerkUserId:'user_'+key().replaceAll('-',''),displayName:role}});
  tokens[role]=user.clerkUserId;state[role]=user;
 }
 await db.adminMembership.create({data:{userId:state.admin.id,role:'CATALOG',active:true}});
 for(const role of ['a','b']){
  const s=await db.supplier.create({data:{slug:key(),legalName:'Security supplier '+role,displayName:'Security supplier '+role,approval:'APPROVED'}});
  await db.supplierMember.create({data:{supplierId:s.id,userId:state[role].id,role:'CATALOG',active:true}});state[role+'Supplier']=s;
 }
 await db.supplierMember.create({data:{supplierId:state.aSupplier.id,userId:state.viewer.id,role:'VIEWER',active:true}});
});
test('draft upload records tenant provenance; public and unauthenticated preview are denied',async()=>{
 const photo=await upload(state.aSupplier,'a');state.photo=photo;
 const row=await db.catalogImage.findUniqueOrThrow({where:{id:photo.id}});
 assert.equal(row.uploadedBySupplierId,state.aSupplier.id);assert.equal(row.uploadedByUserId,state.a.id);assert.equal(row.reviewStatus,'DRAFT');
 assert.equal((await api.get(photo.imageUrl)).status,404);
 assert.equal((await api.get(photo.previewUrl)).status,401);
 const owner=await H(api.get(photo.previewUrl),'a');assert.equal(owner.status,200);assert.match(owner.headers['cache-control'],/no-store/);
 assert.equal((await H(api.get(photo.previewUrl),'b')).status,404);
 assert.equal((await H(api.get(p(state.bSupplier)+'/'+photo.id),'b')).status,404);
 assert.equal((await H(api.get(photo.previewUrl),'viewer')).status,403);
 assert.equal((await H(api.get(root+'/'+photo.id),'admin')).status,200);
 assert.equal((await H(api.get(root+'/'+photo.id),'customer')).status,403);
});
test('other supplier cannot attach, withdraw, or enumerate private photo; supplier cannot approve',async()=>{
 const photo=state.photo;
 assert.equal((await create(state.bSupplier,'b',photo.imageUrl)).status,404);
 assert.equal((await H(api.delete(p(state.bSupplier)+'/'+photo.id),'b')).status,404);
 assert.equal((await H(api.delete(photo.previewUrl),'b')).status,404);
 assert.equal((await review(photo,'a','APPROVED')).status,403);
 const list=await H(api.get(p(state.bSupplier)),'b');assert.equal(list.status,200);assert(!list.body.data.items.some(x=>x.id===photo.id));
 const owner=await H(api.get(p(state.aSupplier)),'a');assert(owner.body.data.items.some(x=>x.id===photo.id));
});
test('own photo proposal remains private until independent admin review and master publication',async()=>{
 const photo=state.photo;
 const listing=await create(state.aSupplier,'a',photo.imageUrl);assert.equal(listing.status,201,JSON.stringify(listing.body));state.listing=listing.body.data;
 assert.equal(state.listing.imageUrl,null);
 const row=await db.catalogImage.findUniqueOrThrow({where:{id:photo.id}});assert.equal(row.proposedProductId,state.listing.productId);
 assert.equal(await db.productGalleryImage.count({where:{imageId:photo.id}}),0);
 assert.equal((await api.get(photo.imageUrl)).status,404);
 const before=await api.get('/api/v2/catalog/products?search=Photo%20security');assert(!before.body.data.items.some(x=>x.images.some(y=>y.id===photo.id)));
 const queue=await H(api.get(root),'admin');assert.equal(queue.status,200);assert(queue.body.data.items.some(x=>x.id===photo.id));
 await db.adminMembership.create({data:{userId:state.a.id,role:'CATALOG',active:true}});
 try{const self=await review(photo,'a','APPROVED');assert.equal(self.status,403);assert.equal(self.body.error.code,'INDEPENDENT_PHOTO_REVIEW_REQUIRED');}finally{await db.adminMembership.delete({where:{userId:state.a.id}});}
 const approved=await review(photo,'admin','APPROVED');assert.equal(approved.status,200,JSON.stringify(approved.body));
 assert.equal((await api.get(photo.imageUrl)).status,404);
 assert.equal((await H(api.patch('/api/v2/admin/catalog/products/'+state.listing.productId),'admin').send({active:true})).status,200);
 const publicFile=await api.get(photo.imageUrl);assert.equal(publicFile.status,200);assert.match(publicFile.headers['cache-control'],/no-store/);
 assert.equal(await db.productGalleryImage.count({where:{imageId:photo.id}}),1);
 const product=await db.product.findUniqueOrThrow({where:{id:state.listing.productId}});
 assert.equal(product.imageUrl,photo.imageUrl);
 const after=await api.get('/api/v2/catalog/products?search=Photo%20security');assert(after.body.data.items.some(x=>x.id===product.id&&x.images.some(y=>y.id===photo.id)));
});
test('supplier edit on shared product creates own proposal without replacing existing cover or gallery',async()=>{
 const own=await upload(state.bSupplier,'b');
 const newListing=await H(api.post(l(state.bSupplier)),'b').set('Idempotency-Key',key()).send({productId:state.listing.productId,sku:'PHOTO-'+key().slice(0,8).toUpperCase(),unitCode:'BAG',unitPrice:'12.00',imageUrl:own.imageUrl});
 assert.equal(newListing.status,201,JSON.stringify(newListing.body));state.bListing=newListing.body.data;state.bPhoto=own;
 const product=await db.product.findUniqueOrThrow({where:{id:state.listing.productId}});
 assert.equal(product.imageUrl,state.photo.imageUrl);
 assert.equal(await db.productGalleryImage.count({where:{imageId:own.id}}),0);
 const blocked=await H(api.patch(l(state.bSupplier)+'/'+state.bListing.id),'b').send({expectedVersion:state.bListing.version,imageUrl:state.photo.imageUrl});
 assert.equal(blocked.status,404);
 assert.equal((await api.get(own.imageUrl)).status,404);
});
test('rejection and withdrawal remain private, and approval revocation removes public cover',async()=>{
 const rejected=await review(state.bPhoto,'admin','REJECTED');assert.equal(rejected.status,200);
 assert.equal((await api.get(state.bPhoto.imageUrl)).status,404);
 assert.equal((await review(state.bPhoto,'admin','APPROVED')).status,409);
 assert.equal((await H(api.get(state.bPhoto.previewUrl),'b')).status,200);
 assert.equal((await H(api.delete(state.photo.previewUrl),'a')).status,409);
 const rev=await review(state.photo,'admin','REJECTED');assert.equal(rev.status,200);
 assert.equal(await db.productGalleryImage.count({where:{imageId:state.photo.id}}),0);
 assert.equal((await api.get(state.photo.imageUrl)).status,404);
 const product=await db.product.findUniqueOrThrow({where:{id:state.listing.productId}});assert.equal(product.imageUrl,null);
 const draft=await upload(state.aSupplier,'a');const withdrawn=await H(api.delete(draft.previewUrl),'a');assert.equal(withdrawn.status,200);assert.equal((await api.get(draft.imageUrl)).status,404);assert.equal((await review(draft,'admin','APPROVED')).status,409);
});
test('unattached, legacy draft and rejected photos are not public even with active product cover references',async()=>{
 const unattached=await upload(state.aSupplier,'a');assert.equal((await review(unattached,'admin','APPROVED')).status,409);
 const legacy=await db.catalogImage.create({data:{mimeType:'image/jpeg',bytes:jpeg}});
 await db.productGalleryImage.create({data:{productId:state.listing.productId,imageId:legacy.id,position:1}});
 await db.product.update({where:{id:state.listing.productId},data:{imageUrl:'/api/v2/catalog/images/'+legacy.id}});
 assert.equal((await api.get('/api/v2/catalog/images/'+legacy.id)).status,404);
 const list=await api.get('/api/v2/catalog/products?search=Photo%20security');assert(!list.body.data.items.some(x=>x.images.some(y=>y.id===legacy.id)));
 assert.equal((await H(api.get(p(state.aSupplier)+'/'+legacy.id),'a')).status,404);
 assert.equal((await H(api.get(root+'/'+legacy.id),'admin')).status,200);
});
test('legacy media path only serves explicitly admin-approved catalog assets; detached and evidence remain private',async()=>{
 const {registerPublicImages}=require('../dist/media');
 const express=require('express');const app=express();
 const id=key();const bytes=Buffer.from('private test');let status='DRAFT';let purpose='CATALOG_IMAGE';let attached=true;
 const sha256=require('node:crypto').createHash('sha256').update(bytes).digest('hex');
 registerPublicImages(app,{$transaction:async work=>work({$queryRaw:async()=>[],mediaAsset:{findFirst:async({where})=>where.catalogReviewStatus===status&&where.purpose===purpose&&attached?{objectKey:id,sha256}:null}})},{get:async()=>bytes});
 assert.equal((await request(app).get('/api/v2/catalog/images/'+id)).status,404);
 status='APPROVED';const ok=await request(app).get('/api/v2/catalog/images/'+id);assert.equal(ok.status,200);assert.match(ok.headers['cache-control'],/no-store/);
 status='REJECTED';assert.equal((await request(app).get('/api/v2/catalog/images/'+id)).status,404);
 status='APPROVED';purpose='EVIDENCE';assert.equal((await request(app).get('/api/v2/catalog/images/'+id)).status,404);
 purpose='CATALOG_IMAGE';attached=false;assert.equal((await request(app).get('/api/v2/catalog/images/'+id)).status,404);
});

test('full 12-slot gallery: revoke one photo, preserve private review history, approve replacement in freed slot',async()=>{
 const supplier=state.aSupplier;
 const first=await upload(supplier,'a');
 const created=await create(supplier,'a',first.imageUrl);
 assert.equal(created.status,201,JSON.stringify(created.body));
 let listing=created.body.data;
 const productId=listing.productId;
 assert.equal((await H(api.patch('/api/v2/admin/catalog/products/'+productId),'admin').send({active:true})).status,200);
 const photos=[first];
 for(let i=1;i<12;i++){
  const next=await upload(supplier,'a');photos.push(next);
  const proposed=await H(api.patch(l(supplier)+'/'+listing.id),'a').send({expectedVersion:listing.version,imageUrl:next.imageUrl});
  assert.equal(proposed.status,200,JSON.stringify(proposed.body));listing=proposed.body.data;
 }
 for(const photo of photos.slice(0,12)){
  const result=await review(photo,'admin','APPROVED');assert.equal(result.status,200,JSON.stringify(result.body));
 }
 const slots=()=>db.productGalleryImage.findMany({where:{productId},orderBy:{position:'asc'}});
 const full=await slots();
 assert.equal(full.length,12);assert.deepEqual(full.map(x=>x.position),Array.from({length:12},(_,i)=>i));
 const replacement=await upload(supplier,'a');
 const blocked=await H(api.patch(l(supplier)+'/'+listing.id),'a').send({expectedVersion:listing.version,imageUrl:replacement.imageUrl});
 assert.equal(blocked.status,409);assert.equal(blocked.body.error.code,'GALLERY_FULL');
 const blockedDedicated=await H(api.post(p(supplier)+'/'+replacement.id+'/submit'),'a').send({listingId:listing.id});
 assert.equal(blockedDedicated.status,409);assert.equal(blockedDedicated.body.error.code,'GALLERY_FULL');
 assert.equal((await db.catalogImage.findUniqueOrThrow({where:{id:replacement.id}})).reviewStatus,'DRAFT');
 assert.equal((await api.get(replacement.imageUrl)).status,404);
 // Revoke the original cover in a genuinely full gallery.
 const revoked=photos[0];
 const rejection=await review(revoked,'admin','REJECTED');assert.equal(rejection.status,200,JSON.stringify(rejection.body));
 assert.equal((await slots()).length,11);
 assert.equal(await db.productGalleryImage.count({where:{imageId:revoked.id}}),0);
 assert.equal((await db.product.findUniqueOrThrow({where:{id:productId}})).imageUrl,photos[1].imageUrl);
 const retained=await db.catalogImage.findUniqueOrThrow({where:{id:revoked.id}});
 assert.equal(retained.reviewStatus,'REJECTED');assert.equal(retained.proposedProductId,productId);
 assert.equal(retained.uploadedBySupplierId,supplier.id);assert.equal(retained.mimeType,'image/jpeg');assert.deepEqual([...Buffer.from(retained.bytes).subarray(0,3)],[255,216,255]); // retained history is the re-encoded EXIF-stripped JPEG, not raw upload bytes
 assert.equal((await api.get(revoked.imageUrl)).status,404);
 assert.equal((await H(api.get(revoked.previewUrl),'a')).status,200);
 assert.equal((await H(api.get(revoked.previewUrl),'b')).status,404);
 assert.equal((await H(api.get(root+'/'+revoked.id),'admin')).status,200);
 assert.equal((await review(revoked,'admin','APPROVED')).status,409);
 const history=await db.auditEvent.findMany({where:{entityType:'CatalogImage',entityId:revoked.id},orderBy:{createdAt:'asc'}});
 assert.deepEqual(history.map(e=>e.action),['CATALOG_PHOTO_APPROVED','CATALOG_PHOTO_REJECTED']);
 assert.equal(history[1].actorUserId,state.admin.id);
 assert.equal(history[1].beforeState.reviewStatus,'APPROVED');
 assert.deepEqual(history[1].afterState.releasedSlots,[{productId,position:0}]);
 const proposedReplacement=await H(api.patch(l(supplier)+'/'+listing.id),'a').send({expectedVersion:listing.version,imageUrl:replacement.imageUrl});
 assert.equal(proposedReplacement.status,200,JSON.stringify(proposedReplacement.body));
 const approved=await review(replacement,'admin','APPROVED');assert.equal(approved.status,200,JSON.stringify(approved.body));
 const final=await slots();assert.equal(final.length,12);assert.equal(final[0].imageId,replacement.id);
 assert.deepEqual(final.slice(1).map(x=>x.imageId),full.slice(1).map(x=>x.imageId));
 assert.equal((await db.product.findUniqueOrThrow({where:{id:productId}})).imageUrl,replacement.imageUrl);
 assert.equal((await api.get(replacement.imageUrl)).status,200);
 assert.equal((await api.get(revoked.imageUrl)).status,404);
});
test('rejecting a legacy attached draft releases all its shared gallery positions and records them',async()=>{
 const category=await db.category.create({data:{slug:key(),name:'Legacy photo fixture',active:true}});
 const products=await Promise.all([1,2].map(i=>db.product.create({data:{code:key(),name:'Legacy gallery '+i,categoryId:category.id,active:true}})));
 const draft=await db.catalogImage.create({data:{mimeType:'image/jpeg',bytes:jpeg}});
 for(const product of products){
  await db.productGalleryImage.create({data:{productId:product.id,imageId:draft.id,position:3}});
  await db.product.update({where:{id:product.id},data:{imageUrl:'/api/v2/catalog/images/'+draft.id}});
 }
 assert.equal((await review(draft,'admin','REJECTED')).status,200);
 assert.equal(await db.productGalleryImage.count({where:{imageId:draft.id}}),0);
 assert.equal((await db.catalogImage.findUniqueOrThrow({where:{id:draft.id}})).reviewStatus,'REJECTED');
 for(const product of products)assert.equal((await db.product.findUniqueOrThrow({where:{id:product.id}})).imageUrl,null);
 const event=await db.auditEvent.findFirstOrThrow({where:{entityType:'CatalogImage',entityId:draft.id,action:'CATALOG_PHOTO_REJECTED'}});
 assert.deepEqual(event.afterState.releasedSlots.map(x=>x.productId).sort(),products.map(x=>x.id).sort());
 assert.equal((await api.get('/api/v2/catalog/images/'+draft.id)).status,404);
});
test('withdrawing an owned attached draft releases its slot without losing the photo or audit',async()=>{
 const photo=await upload(state.aSupplier,'a');
 const productId=state.listing.productId;
 await db.productGalleryImage.create({data:{productId,imageId:photo.id,position:5}});
 const response=await H(api.delete(photo.previewUrl),'a');assert.equal(response.status,200,JSON.stringify(response.body));
 assert.equal(await db.productGalleryImage.count({where:{imageId:photo.id}}),0);
 assert.equal((await db.catalogImage.findUniqueOrThrow({where:{id:photo.id}})).reviewStatus,'REJECTED');
 const event=await db.auditEvent.findFirstOrThrow({where:{entityType:'CatalogImage',entityId:photo.id,action:'CATALOG_PHOTO_WITHDRAWN'}});
 assert.deepEqual(event.afterState.releasedSlots,[{productId,position:5}]);
 assert.equal((await api.get(photo.imageUrl)).status,404);
});
