'use strict';
// Batch 9: suppliers can no longer upload/attach product photos (routes
// removed). Admin gallery upload and admin review of legacy supplier photos
// remain, so historical photos keep their moderation/audit behavior.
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
const imageUrl=id=>'/api/v2/catalog/images/'+id;
const review=(photo,token,decision)=>H(api.post(root+'/'+(photo.id??photo)+'/review'),token).send({decision});
// Legacy supplier-uploaded draft, as rows created before Batch 9 exist.
const legacyDraft=async(supplier,user,proposedProductId=null)=>{
 const row=await db.catalogImage.create({data:{mimeType:'image/jpeg',bytes:jpeg,
  uploadedBySupplierId:supplier.id,uploadedByUserId:user.id,reviewStatus:'DRAFT',
  proposedProductId}});
 return {id:row.id,imageUrl:imageUrl(row.id)};
};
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
 const category=await db.category.create({data:{slug:key(),name:'Photo security category',active:true}});
 state.product=await db.product.create({data:{code:'PHOTO-'+key().slice(0,8).toUpperCase(),
  name:'Photo security product',categoryId:category.id,active:true}});
});
test('supplier product-photo routes are removed for every method',async()=>{
 const photo=await legacyDraft(state.aSupplier,state.a,state.product.id);state.photo=photo;
 assert.equal((await H(api.post(p(state.aSupplier)),'a').set('Content-Type','image/jpeg').send(jpeg)).status,404);
 assert.equal((await H(api.get(p(state.aSupplier)),'a')).status,404);
 assert.equal((await H(api.get(p(state.aSupplier)+'/page?productId='+state.product.id),'a')).status,404);
 assert.equal((await H(api.get(p(state.aSupplier)+'/'+photo.id+'/preview'),'a')).status,404);
 assert.equal((await H(api.post(p(state.aSupplier)+'/'+photo.id+'/submit'),'a').send({listingId:key()})).status,404);
 assert.equal((await H(api.get(p(state.aSupplier)+'/'+photo.id),'a')).status,404);
 assert.equal((await H(api.delete(p(state.aSupplier)+'/'+photo.id),'a')).status,404);
 // Draft legacy photo is never public; admin can still inspect it.
 assert.equal((await api.get(photo.imageUrl)).status,404);
 assert.equal((await H(api.get(root+'/'+photo.id),'admin')).status,200);
 assert.equal((await H(api.get(root+'/'+photo.id),'customer')).status,403);
 assert.equal((await H(api.get(root+'/'+photo.id+'/preview'),'admin')).status,200);
});
test('supplier cannot attach a photo through listing create or edit',async()=>{
 const photo=state.photo;
 const created=await H(api.post(l(state.aSupplier)),'a').set('Idempotency-Key',key())
  .send({productId:state.product.id,unitCode:'BAG',unitPrice:'10.00',imageUrl:photo.imageUrl});
 assert.equal(created.status,422);assert.equal(created.body.error.code,'MASTER_CATALOG_ONLY');
 const listing=await H(api.post(l(state.aSupplier)),'a').set('Idempotency-Key',key())
  .send({productId:state.product.id,unitCode:'BAG',unitPrice:'10.00'});
 assert.equal(listing.status,201,JSON.stringify(listing.body));state.listing=listing.body.data;
 const edit=await H(api.patch(l(state.aSupplier)+'/'+state.listing.id),'a')
  .send({expectedVersion:state.listing.version,imageUrl:photo.imageUrl});
 assert.equal(edit.status,422);assert.equal(edit.body.error.code,'MASTER_CATALOG_ONLY');
 assert.equal((await review(photo,'a','APPROVED')).status,403);
});
test('legacy proposal stays private until independent admin review',async()=>{
 const photo=state.photo;
 const queue=await H(api.get(root),'admin');assert.equal(queue.status,200);
 assert(queue.body.data.items.some(x=>x.id===photo.id));
 await db.adminMembership.create({data:{userId:state.a.id,role:'CATALOG',active:true}});
 try{const self=await review(photo,'a','APPROVED');assert.equal(self.status,403);
  assert.equal(self.body.error.code,'INDEPENDENT_PHOTO_REVIEW_REQUIRED');}
 finally{await db.adminMembership.delete({where:{userId:state.a.id}});}
 const approved=await review(photo,'admin','APPROVED');
 assert.equal(approved.status,200,JSON.stringify(approved.body));
 const publicFile=await api.get(photo.imageUrl);
 assert.equal(publicFile.status,200);assert.match(publicFile.headers['cache-control'],/no-store/);
 assert.equal(await db.productGalleryImage.count({where:{imageId:photo.id}}),1);
 const product=await db.product.findUniqueOrThrow({where:{id:state.product.id}});
 assert.equal(product.imageUrl,photo.imageUrl);
});
test('rejection remains private and approval revocation removes public cover',async()=>{
 const draft=await legacyDraft(state.bSupplier,state.b,state.product.id);
 assert.equal((await review(draft,'admin','REJECTED')).status,200);
 assert.equal((await api.get(draft.imageUrl)).status,404);
 assert.equal((await review(draft,'admin','APPROVED')).status,409);
 const rev=await review(state.photo,'admin','REJECTED');assert.equal(rev.status,200);
 assert.equal(await db.productGalleryImage.count({where:{imageId:state.photo.id}}),0);
 assert.equal((await api.get(state.photo.imageUrl)).status,404);
 const product=await db.product.findUniqueOrThrow({where:{id:state.product.id}});
 assert.equal(product.imageUrl,null);
 const history=await db.auditEvent.findMany({where:{entityType:'CatalogImage',entityId:state.photo.id},orderBy:{createdAt:'asc'}});
 assert.deepEqual(history.map(e=>e.action),['CATALOG_PHOTO_APPROVED','CATALOG_PHOTO_REJECTED']);
});
test('unattached and legacy draft photos are not public even with cover references',async()=>{
 const unattached=await legacyDraft(state.aSupplier,state.a);
 assert.equal((await review(unattached,'admin','APPROVED')).status,409);
 const legacy=await db.catalogImage.create({data:{mimeType:'image/jpeg',bytes:jpeg}});
 await db.productGalleryImage.create({data:{productId:state.product.id,imageId:legacy.id,position:1}});
 await db.product.update({where:{id:state.product.id},data:{imageUrl:imageUrl(legacy.id)}});
 assert.equal((await api.get(imageUrl(legacy.id))).status,404);
 const list=await api.get('/api/v2/catalog/products?search=Photo%20security');
 assert(!list.body.data.items.some(x=>x.images.some(y=>y.id===legacy.id)));
 assert.equal((await H(api.get(root+'/'+legacy.id),'admin')).status,200);
 await db.productGalleryImage.deleteMany({where:{imageId:legacy.id}});
 await db.product.update({where:{id:state.product.id},data:{imageUrl:null}});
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
test('admin gallery: 12-slot cap, revoke frees slot, replacement uploads into it',async()=>{
 const category=await db.category.create({data:{slug:key(),name:'Gallery cap category',active:true}});
 const product=await db.product.create({data:{code:'GAL-'+key().slice(0,8).toUpperCase(),
  name:'Gallery cap product',categoryId:category.id,active:true}});
 const gallery='/api/v2/admin/catalog/products/'+product.id+'/gallery';
 let items=[];
 for(let i=0;i<12;i++){
  const up=await H(api.post(gallery),'admin').set('Content-Type','image/jpeg').send(jpeg);
  assert.equal(up.status,201,JSON.stringify(up.body));items=up.body.data.items;
 }
 assert.equal(items.length,12);
 assert.deepEqual(items.map(x=>x.position),Array.from({length:12},(_,i)=>i));
 const blocked=await H(api.post(gallery),'admin').set('Content-Type','image/jpeg').send(jpeg);
 assert.equal(blocked.status,409);assert.equal(blocked.body.error.code,'GALLERY_FULL');
 const cover=items[0].imageId;
 assert.equal((await api.get(imageUrl(cover))).status,200);
 const revoked=await review(cover,'admin','REJECTED');
 assert.equal(revoked.status,200,JSON.stringify(revoked.body));
 assert.equal((await api.get(imageUrl(cover))).status,404);
 const after=await H(api.get(gallery),'admin');
 assert.equal(after.body.data.items.length,11);
 const replacement=await H(api.post(gallery),'admin').set('Content-Type','image/jpeg').send(jpeg);
 assert.equal(replacement.status,201,JSON.stringify(replacement.body));
 assert.equal(replacement.body.data.items.length,12);
 const junk=await H(api.post(gallery),'admin').set('Content-Type','image/jpeg').send(Buffer.from('not-a-photo'));
 assert.equal(junk.status,415);
});
test('rejecting a legacy attached draft releases all its shared gallery positions and records them',async()=>{
 const category=await db.category.create({data:{slug:key(),name:'Legacy photo fixture',active:true}});
 const products=await Promise.all([1,2].map(i=>db.product.create({data:{code:key(),name:'Legacy gallery '+i,categoryId:category.id,active:true}})));
 const draft=await db.catalogImage.create({data:{mimeType:'image/jpeg',bytes:jpeg}});
 for(const product of products){
  await db.productGalleryImage.create({data:{productId:product.id,imageId:draft.id,position:3}});
  await db.product.update({where:{id:product.id},data:{imageUrl:imageUrl(draft.id)}});
 }
 assert.equal((await review(draft,'admin','REJECTED')).status,200);
 assert.equal(await db.productGalleryImage.count({where:{imageId:draft.id}}),0);
 assert.equal((await db.catalogImage.findUniqueOrThrow({where:{id:draft.id}})).reviewStatus,'REJECTED');
 for(const product of products)assert.equal((await db.product.findUniqueOrThrow({where:{id:product.id}})).imageUrl,null);
 const event=await db.auditEvent.findFirstOrThrow({where:{entityType:'CatalogImage',entityId:draft.id,action:'CATALOG_PHOTO_REJECTED'}});
 assert.deepEqual(event.afterState.releasedSlots.map(x=>x.productId).sort(),products.map(x=>x.id).sort());
 assert.equal((await api.get(imageUrl(draft.id))).status,404);
});
