'use strict';
// Neo PR145 r7 sibling sweep (DB behavioural): duplicate rows with
// invalid terms/tiers, exact-CAS duplicate claim, canonical dedupe
// through the shared sellable predicate (tiers/unit/GST/NaN older row
// must not suppress a newer sellable offer), APPROVED+DRAFT+PENDING
// toggle/edit/approval truth, readiness vs invalid delivery fee, and
// gallery count/undecodable/>12 cleanup. Needs the integration DB.
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {ApiError}=require('../dist/errors.js');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const id=()=>randomUUID(),subject=()=>'user_'+id().replaceAll('-','');
const tokens={},st={};
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_n145r7_123456'};
 }}}));
function send(method,url,token,body){
 let req=api[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 return body===undefined?req:req.send(body);
}
const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
const masterUrl=(supplier=st.supplier)=>'/api/v2/suppliers/'+supplier.id+'/master-products';
const toggleUrl=(p,supplier)=>masterUrl(supplier)+'/'+p+'/toggle';
async function product(name){
 const p=await db.product.create({data:{
  code:'N145R7-'+id().slice(0,8).toUpperCase(),name,
  categoryId:st.categoryId,hsnCode:'2523',active:true}});
 const img=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:jpeg,reviewStatus:'APPROVED',decodeVerifiedAt:new Date(),uploadedByUserId:st.admin.id}});
 await db.productGalleryImage.create({data:{productId:p.id,imageId:img.id,position:0}});
 return p;
}
async function seedListing(productId,over={},supplier=st.supplier){
 return db.supplierListing.create({data:{
  supplierId:supplier.id,productId,
  sku:'N145R7-'+id().slice(0,12).toUpperCase(),unitCode:'BAG',
  packSize:'1',minOrderQty:'1',stepQty:'1',unitPrice:'300',
  taxRateBps:0,taxInclusive:true,status:'APPROVED',active:true,
  publishedAt:new Date(),...over}});
}
async function stock(listingId,qty='100'){
 await db.inventoryBalance.create({data:{listingId,
  warehouseId:st.warehouse.id,onHandQty:qty,reservedQty:'0'}});
}

test('fixture',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}}});
 for(const role of ['admin','seller','seller2']){
  const user=await db.user.create({data:{clerkUserId:subject(),displayName:'N145R7 '+role}});
  st[role]=user;tokens[role]=user.clerkUserId;
 }
 await db.adminMembership.create({data:{userId:st.admin.id,role:'CATALOG',active:true}});
 st.supplier=await db.supplier.create({data:{slug:'n145r7-'+id(),
  legalName:'N145R7 Supplier Legal',displayName:'N145R7 Supplier',approval:'APPROVED',
  gstRegistration:'REGULAR',
  gstin:'09ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+
   String(Math.floor(Math.random()*10)),
  verifiedAt:new Date()}});
 await db.supplierMember.create({data:{userId:st.seller.id,
  supplierId:st.supplier.id,role:'OWNER',active:true}});
 st.unverified=await db.supplier.create({data:{slug:'n145r7u-'+id(),
  legalName:'N145R7 Unverified Legal',displayName:'N145R7 Unverified',
  approval:'APPROVED',gstRegistration:'UNVERIFIED'}});
 await db.supplierMember.create({data:{userId:st.seller2.id,
  supplierId:st.unverified.id,role:'OWNER',active:true}});
 for(const [code,name,dimension,active] of [['BAG','Bag','COUNT',true],
  ['KG','Kilogram','MASS',true],['TONNE','Tonne','MASS',true],
  ['LITRE','Litre','VOLUME',true]])
  await db.unitOfMeasure.upsert({where:{code},
   create:{code,name,dimension,scale:3,active},update:{active}});
 const category=await db.category.create({data:{slug:'n145r7-'+id(),
  name:'N145R7 Category',active:true}});
 st.categoryId=category.id;
 for(const unitCode of ['BAG','KG'])
  await db.categoryAllowedUnit.create({data:{categoryId:category.id,unitCode,active:true}});
 const city=await db.city.create({data:{code:'N145R7'+id().slice(0,5).toUpperCase(),
  name:'Prayagraj N145R7',stateCode:'UP',countryCode:'IN',active:true}});
 st.area=await db.serviceArea.create({data:{cityId:city.id,name:'N145R7 Area',
  postalCodes:['211012'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:st.supplier.id,
  areaId:st.area.id,active:true,minimumPaise:1000n}});
 await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,
  areaId:st.area.id,active:true,baseFeePaise:5000n,handlingFeePaise:0n,
  perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
  effectiveFrom:new Date(Date.now()-60000)}});
 const schedule=await db.supplierOperatingSchedule.create({data:{
  supplierId:st.supplier.id,revision:1,timezone:'Asia/Kolkata',
  weeklyHours:Array.from({length:7},()=>[[0,1440]]),exceptions:{}}});
 const at=new Date(Date.now()-1000);
 await db.supplierOperatingSchedule.update({where:{id:schedule.id},data:{
  reviewStatus:'APPROVED',reviewedByUserId:st.admin.id,reviewedAt:at,
  effectiveFrom:at}});
 st.warehouse=await db.warehouse.create({data:{supplierId:st.supplier.id,
  code:'N145R7-'+id().slice(0,12),name:'N145R7 Warehouse',active:true}});
});

test('R7 dedupe: older invalid tier/unit/GST/NaN row does not suppress newer sellable offer',async()=>{
 await db.$executeRawUnsafe(
  'DROP INDEX IF EXISTS "SupplierListing_one_visible_offer_per_product"');
 try{
  const cases=[
   ['tier',async older=>{
     await db.supplierPriceTier.create({data:{listingId:older.id,
      minQty:'10',pricePerUnit:'999',active:true,
      effectiveFrom:new Date(Date.now()-60000)}});
    },{}],
   ['unit',async()=>{}, {unitCode:'TONNE'}],
   ['nan',async older=>{await db.$executeRawUnsafe(`UPDATE "SupplierListing" SET "packSize"='NaN'::numeric WHERE id='${older.id}'`);}, {}],
  ];
  for(const [name,seed,over] of cases){
   const p=await product('N145R7 Dedupe '+name);
   const older=await seedListing(p.id,{createdAt:new Date(Date.now()-86400000),...over});
   await seed(older);
   const newer=await seedListing(p.id,{unitCode:'KG',unitPrice:'30'});
   const offers=await send('get','/api/v2/catalog/products/'+p.id+'/offers');
   assert.equal(offers.status,200,JSON.stringify(offers.body));
   assert.deepEqual(offers.body.data.items.map(x=>x.id),[newer.id],
    name+': only the sellable newer offer is canonical');
   const detail=await send('get','/api/v2/catalog/products/'+p.id);
   assert.equal(detail.body.data.offerCount,1,name+' offerCount');
  }
  // GST: unverified supplier, older taxable row, newer exempt row.
  const p=await product('N145R7 Dedupe gst');
  await seedListing(p.id,{createdAt:new Date(Date.now()-86400000),
   taxRateBps:1800},st.unverified);
  const newer=await seedListing(p.id,{unitCode:'KG',unitPrice:'30',
   taxRateBps:0},st.unverified);
  const offers=await send('get','/api/v2/catalog/products/'+p.id+'/offers');
  assert.deepEqual(offers.body.data.items.map(x=>x.id),[newer.id]);
 }finally{
  // Collapse any remaining duplicates the index would reject, then restore.
  await db.$executeRawUnsafe(`UPDATE "SupplierListing" l SET active=false,
   "publishedAt"=NULL WHERE l.active AND l.status='APPROVED'
   AND l."publishedAt" IS NOT NULL AND l."deletedAt" IS NULL
   AND EXISTS (SELECT 1 FROM "SupplierListing" d
    WHERE d."supplierId"=l."supplierId" AND d."productId"=l."productId"
     AND d.id<>l.id AND d.active AND d.status='APPROVED'
     AND d."publishedAt" IS NOT NULL AND d."deletedAt" IS NULL
     AND (d."createdAt">l."createdAt"
      OR (d."createdAt"=l."createdAt" AND d.id>l.id)))`);
  await db.$executeRawUnsafe(
   `CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"
    ON "SupplierListing" ("supplierId","productId")
    WHERE active AND status='APPROVED' AND "publishedAt" IS NOT NULL
     AND "deletedAt" IS NULL`);
 }
});

test('R7 toggle: exact duplicate claim, APPROVED target over older DRAFT, invalid tiers retired',async()=>{
 const p=await product('N145R7 Duplicate Claim');
 const draft=await seedListing(p.id,{status:'DRAFT',active:false,
  publishedAt:null,createdAt:new Date(Date.now()-86400000),version:2});
 const approved=await seedListing(p.id,{active:false,publishedAt:null,
  version:3});
 await db.supplierPriceTier.create({data:{listingId:approved.id,
  minQty:'10',pricePerUnit:'999',active:false,
  effectiveFrom:new Date(Date.now()-60000)}});
 await stock(approved.id);
 // Claim the DRAFT duplicate exactly (neither source nor target):
 // must not 409-loop; target is the APPROVED row, invalid staged
 // tier is retired and disclosed, stock row stays the offer.
 const res=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310',minOrderQty:'1',packSize:'1',
   stepQty:'1',taxRateBps:0,taxInclusive:true,
   expectedVersion:2,expectedListingId:draft.id});
 assert.equal(res.status,200,JSON.stringify(res.body));
 assert.equal(res.body.data.id,approved.id);
 assert.equal(res.body.data.priceTiersRetired,1);
 assert.equal(res.body.data.readiness.customerVisibleNow,true,
  JSON.stringify(res.body.data.readiness));
 const tier=await db.supplierPriceTier.findFirstOrThrow(
  {where:{listingId:approved.id}});
 assert.ok(tier.effectiveUntil,'invalid tier retired');
});

test('R7 APPROVED+DRAFT+PENDING: reprice/readiness truth, approval cannot collapse approved',async()=>{
 const p=await product('N145R7 Pending Sibling');
 const approved=await seedListing(p.id,{version:4});
 await stock(approved.id);
 const pending=await seedListing(p.id,{unitCode:'KG',status:'PENDING',
  active:false,publishedAt:null,unitPrice:'30',version:1});
 await seedListing(p.id,{unitCode:'KG',status:'DRAFT',active:false,
  publishedAt:null,unitPrice:'29',version:1});
 // Readiness: pending duplicate does not stop the approved row selling.
 const page=await send('get',masterUrl()+'?selectedOnly=true&limit=100','seller');
 const item=page.body.data.items.find(x=>x.id===p.id);
 assert.ok(item,'picker item');
 assert.equal(item.readiness.customerVisibleNow,true,
  JSON.stringify(item.readiness));
 // Writes beside PENDING stay locked until review finishes, even
 // though the approved row keeps selling (readiness above).
 const reprice=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'320',minOrderQty:'1',packSize:'1',
   stepQty:'1',taxRateBps:0,taxInclusive:true,
   expectedVersion:4,expectedListingId:approved.id});
 assert.equal(reprice.status,409,JSON.stringify(reprice.body));
 assert.equal(reprice.body.error.code,'LISTING_PENDING_REVIEW');
 // Switching unit beside PENDING still blocks instant approval.
 const approvedNow=await db.supplierListing.findUniqueOrThrow(
  {where:{id:approved.id}});
 const switchUnit=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'31',minOrderQty:'1',packSize:'1',
   stepQty:'1',taxRateBps:0,taxInclusive:true,
   expectedVersion:approvedNow.version,expectedListingId:approved.id});
 assert.equal(switchUnit.status,409,JSON.stringify(switchUnit.body));
 // Admin approving the PENDING duplicate cannot collapse the approved offer.
 const review=await send('post',
  '/api/v2/admin/catalog/listings/'+pending.id+'/review','admin',
  {decision:'APPROVE',expectedVersion:1});
 assert.equal(review.status,409,JSON.stringify(review.body));
 assert.equal(review.body.error.code,'LISTING_ALREADY_APPROVED');
 const stillOn=await db.supplierListing.findUniqueOrThrow(
  {where:{id:approved.id}});
 assert.equal(stillOn.active,true);
});

test('R7 readiness fee: negative-fee rate is no delivery rate anywhere',async()=>{
 // Replace the valid rate with a legacy negative-fee rate (pre-
 // constraint staging row; drop the check to simulate it).
 await db.$executeRawUnsafe(
  'ALTER TABLE "SupplierDeliveryRate" DROP CONSTRAINT IF EXISTS "delivery_price_valid"');
 await db.supplierDeliveryRate.updateMany({
  where:{supplierId:st.supplier.id,areaId:st.area.id},
  data:{baseFeePaise:-5000n}});
 try{
  const p=await product('N145R7 Negative Fee');
  const row=await seedListing(p.id,{});
  await stock(row.id);
  const page=await send('get',masterUrl()+'?selectedOnly=true&limit=100','seller');
  const item=page.body.data.items.find(x=>x.id===p.id);
  assert.ok(item.readiness.blockers.includes('NO_DELIVERY_RATE'),
   JSON.stringify(item.readiness));
  assert.equal(item.readiness.customerVisibleNow,false);
 }finally{
  await db.supplierDeliveryRate.updateMany({
   where:{supplierId:st.supplier.id,areaId:st.area.id},
   data:{baseFeePaise:5000n}});
  await db.$executeRawUnsafe(`ALTER TABLE "SupplierDeliveryRate"
   ADD CONSTRAINT "delivery_price_valid" CHECK ("baseFeePaise">=0
    AND "perKmPaise">=0 AND "handlingFeePaise">=0
    AND ("freeAbovePaise" IS NULL OR "freeAbovePaise">=0)
    AND ("effectiveTo" IS NULL OR "effectiveTo">"effectiveFrom"))`);
 }
});

test('R7 gallery: true count, undecodable canApprove false, >12 cleanup save',async()=>{
 const p=await product('N145R7 Gallery');
 // 13 more approved entries (14 total, pre-constraint legacy shape)
 // + one undecodable DRAFT.
 await db.$executeRawUnsafe(
  'ALTER TABLE "ProductGalleryImage" DROP CONSTRAINT IF EXISTS "product_gallery_position_range"');
 for(let i=1;i<14;i++){
  const img=await db.catalogImage.create({data:{mimeType:'image/jpeg',
   bytes:jpeg,reviewStatus:'APPROVED',decodeVerifiedAt:new Date(),uploadedByUserId:st.admin.id}});
  await db.productGalleryImage.create({data:{productId:p.id,
   imageId:img.id,position:i}});
 }
 const bad=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:Buffer.from('not a jpeg at all'),reviewStatus:'DRAFT',
  proposedProductId:p.id,uploadedByUserId:st.seller.id}});
 const gallery=await send('get',
  '/api/v2/admin/catalog/products/'+p.id+'/gallery','admin');
 assert.equal(gallery.status,200,JSON.stringify(gallery.body));
 assert.equal(gallery.body.data.totalCount,14);
 assert.equal(gallery.body.data.imageIds.length,14);
 const queue=await send('get','/api/v2/admin/catalog/photos?limit=100','admin');
 const badRow=queue.body.data.items.find(x=>x.id===bad.id);
 assert.ok(badRow,'queue row');
 assert.equal(badRow.decodable,false);
 assert.equal(badRow.canApprove,false);
 const preview=await send('get',
  '/api/v2/admin/catalog/photos/'+bad.id+'/preview','admin');
 assert.equal(preview.status,415,JSON.stringify(preview.body));
 // Cleanup save: expected names all 14, keep first 12.
 const save=await send('put',
  '/api/v2/admin/catalog/products/'+p.id+'/gallery','admin',
  {expectedImageIds:gallery.body.data.imageIds,
   imageIds:gallery.body.data.imageIds.slice(0,12)});
 assert.equal(save.status,200,JSON.stringify(save.body));
 assert.equal(save.body.data.totalCount,12);
 await db.$executeRawUnsafe(`ALTER TABLE "ProductGalleryImage"
  ADD CONSTRAINT "product_gallery_position_range"
  CHECK ("position">=0 AND "position"<12)`);
});
