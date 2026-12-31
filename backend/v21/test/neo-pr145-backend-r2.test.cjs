'use strict';
// Neo PR145 Batch 9 re-review (backend): product-level admin locks across
// units (BAG rejected, KG bypass), readiness area/rate overlap + toggle
// stock truth, GST defaults (18% only when verified, legacy DRAFT
// re-default), sourcing photo/category/no-photo validation, legacy DRAFT
// photo self-approve + EXIF strip into gallery, customer gallery-only
// photo proof. DB behavioural; needs the integration test database.
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {Prisma,PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {ApiError}=require('../dist/errors.js');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const id=()=>randomUUID(),subject=()=>'user_'+id().replaceAll('-','');
const key=()=>'n145r2_'+id().replaceAll('-','');
const tokens={},st={};
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_n145r2_123456'};
 }}}));
function send(method,url,token,body,k){
 let req=api[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 if(k)req=req.set('Idempotency-Key',k);
 return body===undefined?req:req.send(body);
}
const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
function exifJpeg(){
 const payload=Buffer.from('Exif\0\0GPS-SECRET-LOCATION');
 const seg=Buffer.alloc(4+payload.length);
 seg[0]=0xff;seg[1]=0xe1;seg.writeUInt16BE(payload.length+2,2);
 payload.copy(seg,4);
 return Buffer.concat([jpeg.subarray(0,2),seg,jpeg.subarray(2)]);
}
const masterUrl=(supplier=st.supplier)=>'/api/v2/suppliers/'+supplier.id+'/master-products';
const toggleUrl=(p,supplier)=>masterUrl(supplier)+'/'+p+'/toggle';
async function schedule(supplierId){
 const row=await db.supplierOperatingSchedule.create({data:{
  supplierId,revision:1,timezone:'Asia/Kolkata',
  weeklyHours:Array.from({length:7},()=>[[0,1440]]),exceptions:{}}});
 const at=new Date(Date.now()-1000);
 return db.supplierOperatingSchedule.update({where:{id:row.id},data:{
  reviewStatus:'APPROVED',reviewedByUserId:st.admin.id,reviewedAt:at,
  effectiveFrom:at}});
}
async function product(name,{photo=true}={}){
 const p=await db.product.create({data:{
  code:'N145R2-'+id().slice(0,8).toUpperCase(),name,categoryId:st.categoryId,
  hsnCode:'2523',active:true}});
 let coverId=null;
 if(photo){
  const img=await db.catalogImage.create({data:{mimeType:'image/jpeg',
   bytes:jpeg,reviewStatus:'APPROVED',decodeVerifiedAt:new Date(),uploadedByUserId:st.admin.id}});
  await db.productGalleryImage.create({data:{productId:p.id,imageId:img.id,position:0}});
  await db.product.update({where:{id:p.id},
   data:{imageUrl:'/api/v2/catalog/images/'+img.id}});
  coverId=img.id;
 }
 return {...p,coverId};
}
async function seedListing(productId,over={},supplier=st.supplier){
 return db.supplierListing.create({data:{
  supplierId:supplier.id,productId,
  sku:'N145R2-'+id().slice(0,12).toUpperCase(),unitCode:'BAG',
  packSize:'1',minOrderQty:'1',stepQty:'1',unitPrice:'300',
  taxRateBps:1800,taxInclusive:true,status:'APPROVED',active:true,
  publishedAt:new Date(),...over}});
}

test('fixture: verified + unverified suppliers, category, area/rate',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}}});
 for(const role of ['admin','admin2','seller','seller2','customer']){
  const user=await db.user.create({data:{clerkUserId:subject(),displayName:'N145R2 '+role}});
  st[role]=user;tokens[role]=user.clerkUserId;
 }
 await db.adminMembership.create({data:{userId:st.admin.id,role:'CATALOG',active:true}});
 await db.adminMembership.create({data:{userId:st.admin2.id,role:'CATALOG',active:true}});
 st.supplier=await db.supplier.create({data:{slug:'n145r2-'+id(),
  legalName:'N145R2 Supplier Legal',displayName:'N145R2 Supplier',approval:'APPROVED',
  gstRegistration:'REGULAR',
  gstin:'09ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+
   String(Math.floor(Math.random()*10)),
  verifiedAt:new Date()}});
 await db.supplierMember.create({data:{userId:st.seller.id,
  supplierId:st.supplier.id,role:'OWNER',active:true}});
 st.unverified=await db.supplier.create({data:{slug:'n145r2u-'+id(),
  legalName:'N145R2 Unverified Legal',displayName:'N145R2 Unverified',
  approval:'APPROVED',gstRegistration:'UNVERIFIED'}});
 await db.supplierMember.create({data:{userId:st.seller2.id,
  supplierId:st.unverified.id,role:'OWNER',active:true}});
 // admin2 is a member of the unverified supplier: not an independent
 // reviewer for that supplier's legacy photos.
 await db.supplierMember.create({data:{userId:st.admin2.id,
  supplierId:st.unverified.id,role:'CATALOG',active:true}});
 for(const [code,name,dimension] of [['BAG','Bag','COUNT'],['KG','Kilogram','MASS']])
  await db.unitOfMeasure.upsert({where:{code},
   create:{code,name,dimension,scale:3,active:true},update:{active:true}});
 const category=await db.category.create({data:{slug:'n145r2-'+id(),
  name:'N145R2 Category',active:true}});
 st.categoryId=category.id;
 for(const unitCode of ['BAG','KG'])
  await db.categoryAllowedUnit.create({data:{categoryId:category.id,unitCode,active:true}});
 st.inactiveCategory=await db.category.create({data:{slug:'n145r2i-'+id(),
  name:'N145R2 Inactive Category',active:false}});
 const city=await db.city.create({data:{code:'N145R2'+id().slice(0,5).toUpperCase(),
  name:'Prayagraj N145R2',stateCode:'UP',countryCode:'IN',active:true}});
 st.cityId=city.id;
 st.area=await db.serviceArea.create({data:{cityId:city.id,name:'N145R2 Area',
  postalCodes:['211012'],active:true}});
 st.otherArea=await db.serviceArea.create({data:{cityId:city.id,
  name:'N145R2 Other Area',postalCodes:['211013'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:st.supplier.id,
  areaId:st.area.id,active:true,minimumPaise:1000n}});
 st.rate=await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,
  areaId:st.area.id,active:true,baseFeePaise:5000n,handlingFeePaise:0n,
  perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
  effectiveFrom:new Date(Date.now()-60000)}});
 await schedule(st.supplier.id);
 st.warehouse=await db.warehouse.create({data:{supplierId:st.supplier.id,
  code:'N145R2-'+id().slice(0,12),name:'N145R2 Warehouse',active:true}});
});

test('R2 lock: BAG rejected cannot be bypassed in KG (toggle/create/draft)',async()=>{
 const p=await product('N145R2 Locked Reject');
 await seedListing(p.id,{status:'REJECTED',active:false,publishedAt:null});
 const toggle=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'30',expectedVersion:null});
 assert.equal(toggle.status,409,JSON.stringify(toggle.body));
 assert.equal(toggle.body.error.code,'LISTING_REJECTED_LOCKED');
 const create=await send('post','/api/v2/suppliers/'+st.supplier.id+'/listings',
  'seller',{productId:p.id,unitCode:'KG',unitPrice:'30'},key());
 assert.equal(create.status,409,'create KG sidestep '+JSON.stringify(create.body));
 // A DRAFT KG sibling is not approval and does not lift the lock.
 const draft=await seedListing(p.id,
  {unitCode:'KG',status:'DRAFT',active:false,publishedAt:null,unitPrice:'30'});
 const draftToggle=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'30',expectedVersion:draft.version});
 assert.equal(draftToggle.status,409,JSON.stringify(draftToggle.body));
 assert.equal(draftToggle.body.error.code,'LISTING_REJECTED_LOCKED');
 const page=await send('get',masterUrl()+'?search=N145R2%20Locked%20Reject','seller');
 const item=page.body.data.items.find(x=>x.id===p.id);
 assert.equal(item.myListing.adminLockStatus,'REJECTED');
 assert.equal(item.myListing.gstVerified,true);
 assert.equal(item.myListing.defaultTaxRateBps,1800);
});

test('R2 lock: PENDING/SUSPENDED in one unit block the other unit',async()=>{
 const pending=await product('N145R2 Locked Pending');
 await seedListing(pending.id,{status:'PENDING',active:false,publishedAt:null});
 const res=await send('put',toggleUrl(pending.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'30',expectedVersion:null});
 assert.equal(res.status,409,JSON.stringify(res.body));
 assert.equal(res.body.error.code,'LISTING_PENDING_REVIEW');
 const suspended=await product('N145R2 Locked Suspended');
 const approvedKg=await seedListing(suspended.id,{unitCode:'KG'});
 await seedListing(suspended.id,
  {status:'SUSPENDED',active:false,publishedAt:null});
 const reToggle=await send('put',toggleUrl(suspended.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'300',expectedVersion:approvedKg.version});
 assert.equal(reToggle.status,409,JSON.stringify(reToggle.body));
 assert.equal(reToggle.body.error.code,'LISTING_SUSPENDED_LOCKED');
});

test('R2 readiness: area/rate must overlap; toggle stock is real, not null',async()=>{
 const p=await product('N145R2 Readiness');
 const on=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null});
 assert.equal(on.status,200,JSON.stringify(on.body));
 assert.equal(on.body.data.myListing.availableQty,null);
 assert.equal(on.body.data.myListing.stockStatus,'UNVERIFIED');
 assert.equal(on.body.data.readiness.availableQty,null);
 assert.ok(on.body.data.readiness.blockers.includes('STOCK_UNVERIFIED'));
 await db.inventoryBalance.create({data:{listingId:on.body.data.id,
  warehouseId:st.warehouse.id,onHandQty:new Prisma.Decimal('500'),
  reservedQty:new Prisma.Decimal('0')}});
 const stocked=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:on.body.data.version});
 assert.equal(stocked.body.data.myListing.availableQty,'500');
 assert.equal(stocked.body.data.myListing.stockStatus,'SUFFICIENT');
 assert.equal(stocked.body.data.readiness.customerVisibleNow,true,
  JSON.stringify(stocked.body.data.readiness));
 // Rate moves to an area the supplier does not serve: no overlap.
 await db.supplierDeliveryRate.update({where:{id:st.rate.id},data:{active:false}});
 const stray=await db.supplierDeliveryRate.create({data:{
  supplierId:st.supplier.id,areaId:st.otherArea.id,active:true,
  baseFeePaise:5000n,handlingFeePaise:0n,perKmPaise:0n,
  perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
  effectiveFrom:new Date(Date.now()-60000)}});
 const noOverlap=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',
   expectedVersion:stocked.body.data.version});
 assert.equal(noOverlap.body.data.readiness.serviceAreaCount,1);
 assert.equal(noOverlap.body.data.readiness.deliveryRateCount,0);
 assert.ok(noOverlap.body.data.readiness.blockers.includes('NO_DELIVERY_RATE'));
 assert.equal(noOverlap.body.data.readiness.customerVisibleNow,false);
 await db.supplierDeliveryRate.update({where:{id:stray.id},data:{active:false}});
 await db.supplierDeliveryRate.update({where:{id:st.rate.id},data:{active:true}});
});

test('R2 GST: 18% only when verified; legacy DRAFT re-defaults',async()=>{
 const p=await product('N145R2 Gst Unverified');
 const page=await send('get',
  masterUrl(st.unverified)+'?search=N145R2%20Gst%20Unverified','seller2');
 const item=page.body.data.items.find(x=>x.id===p.id);
 assert.equal(item.gstVerified,false);
 assert.equal(item.defaultTaxRateBps,0);
 assert.equal(page.body.data.supplierReadiness.defaultTaxRateBps,0);
 assert.ok(!page.body.data.supplierReadiness.blockers.includes('LISTING_OFF'));
 const explicit=await send('put',toggleUrl(p.id,st.unverified),'seller2',
  {on:true,unitCode:'BAG',unitPrice:'300',taxRateBps:1800,expectedVersion:null});
 assert.equal(explicit.status,422,JSON.stringify(explicit.body));
 assert.equal(explicit.body.error.code,'GST_SUPPLIER_UNVERIFIED');
 const omitted=await send('put',toggleUrl(p.id,st.unverified),'seller2',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null});
 assert.equal(omitted.status,200,JSON.stringify(omitted.body));
 assert.equal(omitted.body.data.taxRateBps,0);
 assert.equal(omitted.body.data.myListing.gstVerified,false);
 assert.equal(omitted.body.data.myListing.defaultTaxRateBps,0);
 // Legacy DRAFT carrying a stale 18% for the unverified supplier:
 // omitted rate re-defaults to 0 instead of trapping on hidden terms.
 const stale=await product('N145R2 Gst Stale Draft');
 const draft=await seedListing(stale.id,
  {status:'DRAFT',active:false,publishedAt:null,taxRateBps:1800},st.unverified);
 const reDefaulted=await send('put',toggleUrl(stale.id,st.unverified),'seller2',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:draft.version});
 assert.equal(reDefaulted.status,200,JSON.stringify(reDefaulted.body));
 assert.equal(reDefaulted.body.data.taxRateBps,0);
 // Legacy DRAFT at schema-default 0 for the verified supplier gets 18%.
 const legacy=await product('N145R2 Gst Legacy Draft');
 const legacyDraft=await seedListing(legacy.id,
  {status:'DRAFT',active:false,publishedAt:null,taxRateBps:0});
 const defaulted=await send('put',toggleUrl(legacy.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:legacyDraft.version});
 assert.equal(defaulted.status,200,JSON.stringify(defaulted.body));
 assert.equal(defaulted.body.data.taxRateBps,1800);
 // Create path: omitted rate defaults from GST truth, explicit taxable
 // without verification is rejected before it is stored.
 const created=await send('post','/api/v2/suppliers/'+st.supplier.id+'/listings',
  'seller',{productId:(await product('N145R2 Gst Create')).id,
   unitCode:'BAG',unitPrice:'300'},key());
 assert.equal(created.status,201,JSON.stringify(created.body));
 assert.equal(created.body.data.taxRateBps,1800);
 const badCreate=await send('post',
  '/api/v2/suppliers/'+st.unverified.id+'/listings','seller2',
  {productId:(await product('N145R2 Gst Bad Create')).id,
   unitCode:'BAG',unitPrice:'300',taxRateBps:1800},key());
 assert.equal(badCreate.status,422,JSON.stringify(badCreate.body));
 assert.equal(badCreate.body.error.code,'GST_SUPPLIER_UNVERIFIED');
});

test('R2 sourcing: supplier photo rejected, category + no-photo validated',async()=>{
 const url='/api/v2/suppliers/'+st.supplier.id+'/sourcing';
 const photo=await send('post',url,'seller',
  {materialName:'N145R2 Missing With Photo',imageUrl:'/api/v2/catalog/images/x'},key());
 assert.equal(photo.status,422,JSON.stringify(photo.body));
 assert.equal(photo.body.error.code,'MASTER_CATALOG_ONLY');
 const badCategory=await send('post',url,'seller',
  {materialName:'N145R2 Missing Bad Category',categoryId:st.inactiveCategory.id},key());
 assert.equal(badCategory.status,422,JSON.stringify(badCategory.body));
 assert.equal(badCategory.body.error.code,'MASTER_CATALOG_ONLY');
 const submitted=await send('post',url,'seller',
  {materialName:'N145R2 Missing Sourced'},key());
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 const reviewUrl='/api/v2/admin/catalog/sourcing/'+submitted.body.data.id;
 const underReview=await send('patch',reviewUrl,'admin',
  {expectedVersion:0,status:'UNDER_REVIEW'});
 assert.equal(underReview.status,200,JSON.stringify(underReview.body));
 const noPhoto=await product('N145R2 Sourced NoPhoto',{photo:false});
 const badSource=await send('patch',reviewUrl,'admin',
  {expectedVersion:underReview.body.data.version,status:'SOURCED',
   sourcedProductId:noPhoto.id});
 assert.equal(badSource.status,422,JSON.stringify(badSource.body));
 assert.equal(badSource.body.error.code,'PRODUCT_UNAVAILABLE');
 const withPhoto=await product('N145R2 Sourced WithPhoto');
 const sourced=await send('patch',reviewUrl,'admin',
  {expectedVersion:underReview.body.data.version,status:'SOURCED',
   sourcedProductId:withPhoto.id});
 assert.equal(sourced.status,200,JSON.stringify(sourced.body));
 assert.equal(sourced.body.data.sourcedProductId,withPhoto.id);
});

test('R2 legacy photo: no self-approve, EXIF stripped into gallery',async()=>{
 const p=await product('N145R2 Legacy Exif',{photo:false});
 const draft=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:exifJpeg(),reviewStatus:'DRAFT',uploadedByUserId:st.admin.id,
  proposedProductId:p.id}});
 let row=null,cursor=null;
 for(let i=0;i<20&&!row;i++){
  const queue=await send('get','/api/v2/admin/catalog/photos'+
   (cursor?'?cursor='+cursor:''),'admin');
  row=queue.body.data.items.find(x=>x.id===draft.id);
  cursor=queue.body.data.nextCursor;
  if(!cursor)break;
 }
 assert.ok(row,'legacy draft in queue');
 assert.equal(row.canApprove,false,'uploader cannot approve own photo');
 const selfApprove=await send('post',
  '/api/v2/admin/catalog/photos/'+draft.id+'/review','admin',
  {decision:'APPROVED',expectedReviewStatus:'DRAFT'});
 assert.equal(selfApprove.status,403,JSON.stringify(selfApprove.body));
 assert.equal(selfApprove.body.error.code,'INDEPENDENT_PHOTO_REVIEW_REQUIRED');
 const approved=await send('post',
  '/api/v2/admin/catalog/photos/'+draft.id+'/review','admin2',
  {decision:'APPROVED',expectedReviewStatus:'DRAFT'});
 assert.equal(approved.status,200,JSON.stringify(approved.body));
 assert.equal(await db.productGalleryImage.count(
  {where:{productId:p.id,imageId:draft.id}}),1);
 const stored=await db.catalogImage.findUniqueOrThrow({where:{id:draft.id}});
 assert.equal(stored.reviewStatus,'APPROVED');
 assert.ok(!Buffer.from(stored.bytes).includes(Buffer.from('GPS-SECRET')),
  'EXIF/GPS payload must not survive approval');
 assert.ok(!Buffer.from(stored.bytes).includes(Buffer.from('Exif')),
  'EXIF segment must not survive approval');
 // Supplier-member admin is not independent for that supplier's photo.
 const p2=await product('N145R2 Legacy Member',{photo:false});
 const memberDraft=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:jpeg,reviewStatus:'DRAFT',uploadedBySupplierId:st.unverified.id,
  uploadedByUserId:st.seller2.id,proposedProductId:p2.id}});
 const memberApprove=await send('post',
  '/api/v2/admin/catalog/photos/'+memberDraft.id+'/review','admin2',
  {decision:'APPROVED',expectedReviewStatus:'DRAFT'});
 assert.equal(memberApprove.status,403,JSON.stringify(memberApprove.body));
});

test('R2 migration: invalid visible rows forced off, never resurrect',async()=>{
 const fs=require('node:fs'),path=require('node:path');
 const suspended=await db.supplier.create({data:{slug:'n145r2s-'+id(),
  legalName:'N145R2 Suspended Legal',displayName:'N145R2 Suspended',
  approval:'APPROVED',suspendedAt:new Date(),gstRegistration:'UNVERIFIED'}});
 await db.unitOfMeasure.upsert({where:{code:'TONNE'},
  create:{code:'TONNE',name:'Tonne',dimension:'MASS',scale:3,active:false},
  update:{active:false}});
 const cases=[];
 const seedCase=async(name,over,supplier)=>{
  const p=await product(name);
  const listing=await seedListing(p.id,over,supplier);
  cases.push({name,listing});
  return listing;
 };
 await seedCase('N145R2 Mig Suspended',{taxRateBps:0},suspended);
 await seedCase('N145R2 Mig Unit',{unitCode:'TONNE'});
 await seedCase('N145R2 Mig Gst',{taxRateBps:1800},st.unverified);
 await seedCase('N145R2 Mig Price',{unitPrice:'0',taxRateBps:0});
 await seedCase('N145R2 Mig Mrp',{mrpPaise:10000n});
 const inactiveProduct=await product('N145R2 Mig Product');
 const inactiveListing=await seedListing(inactiveProduct.id,{});
 await db.product.update({where:{id:inactiveProduct.id},data:{active:false}});
 cases.push({name:'N145R2 Mig Product',listing:inactiveListing});
 const sql=fs.readFileSync(path.join(__dirname,
  '../../prisma/v21/migrations/20261230_splyzo_batch9_master_catalog_invariants/migration.sql'),'utf8');
 // Blocks d and c are separate statements; Prisma raw executes one
 // prepared statement at a time, so run them in file order.
 const dBlock=sql.slice(sql.indexOf('-- d. Invalid publish terms'),
  sql.indexOf('-- c. Collapse duplicate'));
 const cBlock=sql.slice(sql.indexOf('-- c. Collapse duplicate'),
  sql.indexOf('CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"'));
 await db.$executeRawUnsafe(dBlock);
 await db.$executeRawUnsafe(cBlock);
 const reasons={};
 for(const {name,listing} of cases){
  const row=await db.supplierListing.findUniqueOrThrow({where:{id:listing.id}});
  assert.equal(row.active,false,name+' forced off');
  assert.equal(row.publishedAt,null,name+' unpublished');
  const audit=await db.auditEvent.findFirst({where:{
   entityType:'SupplierListing',entityId:listing.id,action:'MASTER_FORCED_OFF'}});
  assert.ok(audit,name+' audit row');
  reasons[name]=audit.afterState.reason;
 }
 assert.deepEqual(reasons,{
  'N145R2 Mig Suspended':'SUPPLIER_SUSPENDED',
  'N145R2 Mig Unit':'CATEGORY_UNIT_REMOVED',
  'N145R2 Mig Gst':'GST_UNVERIFIED',
  'N145R2 Mig Price':'INVALID_PRICE',
  'N145R2 Mig Mrp':'INVALID_PRICE',
  'N145R2 Mig Product':'PRODUCT_DEACTIVATED'});
});

test('R2 customer photo: gallery only, legacy image never mixed in',async()=>{
 const p=await product('N145R2 Customer Gallery');
 const legacy=await db.mediaAsset.create({data:{
  objectKey:id(),mimeType:'image/png',sizeBytes:10n,ownerUserId:st.admin.id,
  purpose:'CATALOG_IMAGE',catalogReviewStatus:'APPROVED',productId:p.id,
  position:0}});
 await db.product.update({where:{id:p.id},
  data:{imageUrl:'/api/v2/catalog/images/'+legacy.id}});
 const listing=await seedListing(p.id,{});
 await db.inventoryBalance.create({data:{listingId:listing.id,
  warehouseId:st.warehouse.id,onHandQty:new Prisma.Decimal('100'),
  reservedQty:new Prisma.Decimal('0')}});
 const page=await api.get('/api/v2/catalog/products?search=N145R2%20Customer%20Gallery');
 assert.equal(page.status,200,JSON.stringify(page.body));
 const card=page.body.data.items.find(x=>x.id===p.id);
 assert.ok(card,'product card present');
 assert.deepEqual(card.images.map(x=>x.id),[p.coverId]);
 assert.equal(card.imageUrl,'/api/v2/catalog/images/'+p.coverId);
 const detail=await api.get('/api/v2/catalog/products/'+p.id);
 assert.deepEqual(detail.body.data.images.map(x=>x.id),[p.coverId]);
});

test('R3 migration GST: REGULAR+verified but gstin NULL forced off',async()=>{
 const supplier=await db.supplier.create({data:{slug:'n145r3g-'+id(),
  legalName:'N145R3 GstNull Legal',displayName:'N145R3 GstNull',
  approval:'APPROVED',gstRegistration:'REGULAR',gstin:null,
  verifiedAt:new Date()}});
 const p=await product('N145R3 Mig GstNull');
 const listing=await seedListing(p.id,{taxRateBps:1800},supplier);
 const fs=require('node:fs'),path=require('node:path');
 const sql=fs.readFileSync(path.join(__dirname,
  '../../prisma/v21/migrations/20261230_splyzo_batch9_master_catalog_invariants/migration.sql'),'utf8');
 // Blocks d and c are separate statements; Prisma raw executes one
 // prepared statement at a time, so run them in file order.
 const dBlock=sql.slice(sql.indexOf('-- d. Invalid publish terms'),
  sql.indexOf('-- c. Collapse duplicate'));
 const cBlock=sql.slice(sql.indexOf('-- c. Collapse duplicate'),
  sql.indexOf('CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"'));
 await db.$executeRawUnsafe(dBlock);
 await db.$executeRawUnsafe(cBlock);
 const row=await db.supplierListing.findUniqueOrThrow({where:{id:listing.id}});
 assert.equal(row.active,false,'gstin NULL taxable listing forced off');
 assert.equal(row.publishedAt,null);
 const audit=await db.auditEvent.findFirst({where:{
  entityType:'SupplierListing',entityId:listing.id,action:'MASTER_FORCED_OFF'}});
 assert.equal(audit.afterState.reason,'GST_UNVERIFIED');
});

test('R3 sourcing: supplier category choice rejected, name-only accepted',async()=>{
 const bad=await send('post','/api/v2/suppliers/'+st.supplier.id+'/sourcing',
  'seller',{materialName:'N145R3 Missing Widget',categoryId:st.categoryId},key());
 assert.equal(bad.status,422,JSON.stringify(bad.body));
 assert.equal(bad.body.error.code,'MASTER_CATALOG_ONLY');
 const good=await send('post','/api/v2/suppliers/'+st.supplier.id+'/sourcing',
  'seller',{materialName:'N145R3 Missing Widget'},key());
 assert.ok([200,201].includes(good.status),JSON.stringify(good.body));
});

test('R3 lock: duplicate PENDING cannot be created or submitted',async()=>{
 const p=await product('N145R3 Dup Pending');
 // No APPROVED sibling: one-offer-per-product would (truthfully) report
 // LISTING_ALREADY_APPROVED first and mask the pending lock under test.
 await seedListing(p.id,{unitCode:'KG',status:'PENDING',active:false,
  publishedAt:null,unitPrice:'30'});
 const create=await send('post','/api/v2/suppliers/'+st.supplier.id+'/listings',
  'seller',{productId:p.id,unitCode:'BAG',unitPrice:'300'},key());
 assert.equal(create.status,409,JSON.stringify(create.body));
 assert.equal(create.body.error.code,'LISTING_PENDING_REVIEW');
 const draft=await seedListing(p.id,{unitCode:'KG',status:'DRAFT',
  active:false,publishedAt:null,unitPrice:'30'});
 const submit=await send('post','/api/v2/suppliers/'+st.supplier.id+
  '/listings/'+draft.id+'/submit','seller',{expectedVersion:draft.version});
 assert.equal(submit.status,409,JSON.stringify(submit.body));
 assert.equal(submit.body.error.code,'LISTING_PENDING_REVIEW');
});

test('R3 unit switch: stale source version and blind target overwrite 409',async()=>{
 const p=await product('N145R3 Unit Switch');
 const on=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null});
 assert.equal(on.status,200,JSON.stringify(on.body));
 const stale=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'30',
   expectedVersion:on.body.data.version+99});
 assert.equal(stale.status,409,JSON.stringify(stale.body));
 assert.equal(stale.body.error.code,'LISTING_VERSION_CONFLICT');
 const switched=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'30',
   expectedVersion:on.body.data.version});
 assert.equal(switched.status,200,JSON.stringify(switched.body));
 // Back to BAG (existing target row) with no version claim: blind CAS.
 const blind=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310'});
 assert.equal(blind.status,409,JSON.stringify(blind.body));
 assert.equal(blind.body.error.code,'LISTING_VERSION_CONFLICT');
 // Switch back claiming the held KG source version: must succeed,
 // not 409 forever (picker holds only the ON row's version).
 const back=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310',
   expectedVersion:switched.body.data.version});
 assert.equal(back.status,200,JSON.stringify(back.body));
 assert.equal(back.body.data.unitCode,'BAG');
 // Blind same-unit reprice of the visible row also conflicts.
 const blindSame=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'320'});
 assert.equal(blindSame.status,409,JSON.stringify(blindSame.body));
 assert.equal(blindSame.body.error.code,'LISTING_VERSION_CONFLICT');
});

test('R3 legacy media: direct legacy id 404 even with gallery photo',async()=>{
 const p=await product('N145R3 Legacy Direct');
 const legacy=await db.mediaAsset.create({data:{
  objectKey:id(),mimeType:'image/png',sizeBytes:10n,ownerUserId:st.admin.id,
  purpose:'CATALOG_IMAGE',catalogReviewStatus:'APPROVED',productId:p.id,
  position:0}});
 const direct=await api.get('/api/v2/catalog/images/'+legacy.id);
 assert.equal(direct.status,404);
 const gallery=await api.get('/api/v2/catalog/images/'+p.coverId);
 assert.equal(gallery.status,200);
});
