'use strict';
// Neo PR145 r3 backend sibling sweep (DB behavioural): unit CAS
// (null version with existing rows 409s, source-version retry does not
// loop, per-unit myListings wire), server-truth readiness
// (photo/product/category/unit/MRP/tiers/lock + geo/postal coherence),
// update/replace-tiers admin lock + pending reprice, and the migration
// (collapse ordering, tiers, full legacy rows incl. inactive, forced-off
// audit/outbox, sliced re-run idempotent). Needs the integration DB.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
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
const tokens={},st={};
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_n145r3_123456'};
 }}}));
function send(method,url,token,body){
 let req=api[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 return body===undefined?req:req.send(body);
}
const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
const masterUrl=(supplier=st.supplier)=>'/api/v2/suppliers/'+supplier.id+'/master-products';
const toggleUrl=(p,supplier)=>masterUrl(supplier)+'/'+p+'/toggle';
async function product(name,{photo=true,categoryId=st.categoryId,active=true}={}){
 const p=await db.product.create({data:{
  code:'N145R3-'+id().slice(0,8).toUpperCase(),name,categoryId,
  hsnCode:'2523',active}});
 if(photo){
  const img=await db.catalogImage.create({data:{mimeType:'image/jpeg',
   bytes:jpeg,reviewStatus:'APPROVED',decodeVerifiedAt:new Date(),uploadedByUserId:st.admin.id}});
  await db.productGalleryImage.create({data:{productId:p.id,imageId:img.id,position:0}});
 }
 return p;
}
async function seedListing(productId,over={},supplier=st.supplier){
 return db.supplierListing.create({data:{
  supplierId:supplier.id,productId,
  sku:'N145R3-'+id().slice(0,12).toUpperCase(),unitCode:'BAG',
  packSize:'1',minOrderQty:'1',stepQty:'1',unitPrice:'300',
  taxRateBps:0,taxInclusive:true,status:'APPROVED',active:true,
  publishedAt:new Date(),...over}});
}
async function pickerItem(productId,supplier=st.supplier,token='seller'){
 const page=await send('get',masterUrl(supplier)+'?selectedOnly=true&limit=100',token);
 assert.equal(page.status,200,JSON.stringify(page.body));
 return page.body.data.items.find(x=>x.id===productId);
}
const migrationSql=()=>fs.readFileSync(path.join(__dirname,
 '../../prisma/v21/migrations/20261230_splyzo_batch9_master_catalog_invariants/migration.sql'),'utf8');
function migrationBlock(marker){
 const sql=migrationSql();
 const start=sql.indexOf(marker);
 assert.ok(start>=0,'migration block '+marker);
 const rest=sql.slice(start);
 const endMatch=rest.slice(10).search(/\n-- [a-z]\. /);const end=endMatch<0?-1:endMatch+10;
 const indexAt=rest.indexOf('CREATE UNIQUE INDEX');
 const stop=[end,indexAt].filter(x=>x>0).sort((a,b)=>a-b)[0];
 return rest.slice(0,stop);
}

test('fixture',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}}});
 for(const role of ['admin','seller','seller2']){
  const user=await db.user.create({data:{clerkUserId:subject(),displayName:'N145R3 '+role}});
  st[role]=user;tokens[role]=user.clerkUserId;
 }
 await db.adminMembership.create({data:{userId:st.admin.id,role:'CATALOG',active:true}});
 st.supplier=await db.supplier.create({data:{slug:'n145r3-'+id(),
  legalName:'N145R3 Supplier Legal',displayName:'N145R3 Supplier',approval:'APPROVED',
  gstRegistration:'REGULAR',
  gstin:'09ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+
   String(Math.floor(Math.random()*10)),
  verifiedAt:new Date()}});
 await db.supplierMember.create({data:{userId:st.seller.id,
  supplierId:st.supplier.id,role:'OWNER',active:true}});
 st.unverified=await db.supplier.create({data:{slug:'n145r3u-'+id(),
  legalName:'N145R3 Unverified Legal',displayName:'N145R3 Unverified',
  approval:'APPROVED',gstRegistration:'UNVERIFIED'}});
 await db.supplierMember.create({data:{userId:st.seller2.id,
  supplierId:st.unverified.id,role:'OWNER',active:true}});
 for(const [code,name,dimension,active] of [['BAG','Bag','COUNT',true],
  ['KG','Kilogram','MASS',true],['TONNE','Tonne','MASS',false]])
  await db.unitOfMeasure.upsert({where:{code},
   create:{code,name,dimension,scale:3,active},update:{active}});
 const category=await db.category.create({data:{slug:'n145r3-'+id(),
  name:'N145R3 Category',active:true}});
 st.categoryId=category.id;
 for(const unitCode of ['BAG','KG'])
  await db.categoryAllowedUnit.create({data:{categoryId:category.id,unitCode,active:true}});
 const city=await db.city.create({data:{code:'N145R3'+id().slice(0,5).toUpperCase(),
  name:'Prayagraj N145R3',stateCode:'UP',countryCode:'IN',active:true}});
 st.cityId=city.id;
 st.area=await db.serviceArea.create({data:{cityId:city.id,name:'N145R3 Area',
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
  code:'N145R3-'+id().slice(0,12),name:'N145R3 Warehouse',active:true}});
});

test('R3 CAS: null with existing rows 409, source retry succeeds, per-unit wire',async()=>{
 const p=await product('N145R3 Cas Switch');
 const on=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null});
 assert.equal(on.status,200,JSON.stringify(on.body));
 // Existing target row in KG with its own version/terms/staged tier.
 const kg=await seedListing(p.id,{unitCode:'KG',active:false,publishedAt:null,
  unitPrice:'30',mrpPaise:99900n,maxOrderQty:'50',version:7});
 const staged=await db.supplierPriceTier.create({data:{listingId:kg.id,
  minQty:'5',pricePerUnit:'25',active:false}});
 // Vendor sheet unit switch sends version null: existing listing => 409.
 const blind=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'31',minOrderQty:'1',packSize:'1',
   stepQty:'1',taxRateBps:0,taxInclusive:true,expectedVersion:null});
 assert.equal(blind.status,409,JSON.stringify(blind.body));
 assert.equal(blind.body.error.code,'LISTING_VERSION_CONFLICT');
 // Picker exposes per-unit versions/terms/readiness for the target claim.
 const item=await pickerItem(p.id);
 assert.equal(item.myListings.length,2);
 const kgState=item.myListings.find(x=>x.unitCode==='KG');
 assert.equal(kgState.version,7);
 assert.equal(kgState.unitPrice,'30');
 assert.ok(kgState.readiness,'per-unit readiness present');
 assert.ok(item.myListing.readiness,'myListing readiness present');
 // Conflict retry resends the SOURCE (myListing) version: must not loop.
 const retry=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'31',minOrderQty:'1',packSize:'1',
   stepQty:'1',taxRateBps:0,taxInclusive:true,
   expectedVersion:on.body.data.version});
 assert.equal(retry.status,200,JSON.stringify(retry.body));
 assert.equal(retry.body.data.id,kg.id);
 assert.equal(retry.body.data.mrpPaise,null,'unseen target MRP not carried');
 assert.equal(retry.body.data.maxOrderQty,null,'unseen target max not carried');
 const tierAfter=await db.supplierPriceTier.findUniqueOrThrow({where:{id:staged.id}});
 assert.equal(tierAfter.active,false,'staged target tier not activated unseen');
 assert.equal(retry.body.data.myListings.length,2);
 // Same-unit reprice with null version is also a blind CAS: 409.
 const blindSame=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'32',expectedVersion:null});
 assert.equal(blindSame.status,409,JSON.stringify(blindSame.body));
 // Per-unit target claim from myListings succeeds.
 const item2=await pickerItem(p.id);
 const bagState=item2.myListings.find(x=>x.unitCode==='BAG');
 const back=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310',expectedVersion:bagState.version});
 assert.equal(back.status,200,JSON.stringify(back.body));
 // A version matching neither target nor source is a genuine conflict.
 const stale=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'320',expectedVersion:999});
 assert.equal(stale.status,409,JSON.stringify(stale.body));
});

test('R3 readiness: photo/product/category/unit/MRP/tiers/lock server truth',async()=>{
 const cases=[];
 const seedCase=async(name,over,opts)=>{
  const p=await product(name,opts);
  const listing=await seedListing(p.id,over);
  cases.push({name,p,listing});
  return {p,listing};
 };
 const mrpTier=await seedCase('N145R3 Ready MrpTier',{mrpPaise:10000n});
 await db.supplierPriceTier.create({data:{listingId:mrpTier.listing.id,
  minQty:'5',pricePerUnit:'400',active:true}});
 await seedCase('N145R3 Ready NoPhoto',{},{photo:false});
 const inactive=await seedCase('N145R3 Ready Product',{});
 await db.product.update({where:{id:inactive.p.id},data:{active:false}});
 const deadCategory=await db.category.create({data:{slug:'n145r3dc-'+id(),
  name:'N145R3 Dead Category',active:false}});
 await seedCase('N145R3 Ready Category',{},{categoryId:deadCategory.id});
 await seedCase('N145R3 Ready Unit',{unitCode:'TONNE'});
 const locked=await seedCase('N145R3 Ready Lock',{});
 await seedListing(locked.p.id,{unitCode:'KG',status:'SUSPENDED',
  active:false,publishedAt:null});
 const expected={
  'N145R3 Ready MrpTier':['MRP_BELOW_PRICE','INVALID_PRICE_TIERS'],
  'N145R3 Ready NoPhoto':['NO_APPROVED_PHOTO'],
  'N145R3 Ready Product':['PRODUCT_INACTIVE'],
  'N145R3 Ready Category':['CATEGORY_INACTIVE'],
  'N145R3 Ready Unit':['UNIT_INACTIVE'],
  'N145R3 Ready Lock':['ADMIN_LOCKED'],
 };
 for(const {name,p} of cases){
  const item=await pickerItem(p.id);
  assert.ok(item,name+' in selected picker');
  for(const blocker of expected[name])
   assert.ok(item.readiness.blockers.includes(blocker),
    name+' blocker '+blocker+' in '+JSON.stringify(item.readiness.blockers));
  assert.equal(item.readiness.customerVisibleNow,false,name+' not selling');
  assert.deepEqual(item.myListing.readiness.blockers,item.readiness.blockers);
 }
});

test('R3 readiness geo: invalid PIN / partial geo / desync never count',async()=>{
 const page=async()=>{
  const res=await send('get',masterUrl(st.unverified)+'?limit=1','seller2');
  assert.equal(res.status,200,JSON.stringify(res.body));
  return res.body.data.supplierReadiness;
 };
 const mkArea=async(name,over)=>{
  const area=await db.serviceArea.create({data:{cityId:st.cityId,name,
   postalCodes:['211012'],active:true,...over}});
  await db.supplierServiceArea.create({data:{supplierId:st.unverified.id,
   areaId:area.id,active:true,minimumPaise:0n}});
  await db.supplierDeliveryRate.create({data:{supplierId:st.unverified.id,
   areaId:area.id,active:true,baseFeePaise:100n,handlingFeePaise:0n,
   perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
   effectiveFrom:new Date(Date.now()-60000)}});
  return area;
 };
 // Only invalid PINs: checkout can never match a valid address PIN.
 await mkArea('N145R3 Bad Pin',{postalCodes:['012345','ABCDEF']});
 let readiness=await page();
 assert.equal(readiness.serviceAreaCount,0,JSON.stringify(readiness));
 assert.ok(readiness.blockers.includes('NO_SERVICE_AREA'));
 // Centre without radius is an incomplete geo tier.
 await mkArea('N145R3 Centre Only',{centerLat:'25.4358000',centerLng:'81.8463000'});
 readiness=await page();
 assert.equal(readiness.serviceAreaCount,0,JSON.stringify(readiness));
 // Centre+radius but PostGIS centre desynced from stored centre.
 const desync=await mkArea('N145R3 Desync',
  {centerLat:'25.4358000',centerLng:'81.8463000',radiusKm:'10'});
 await db.$executeRawUnsafe(
  `UPDATE "ServiceArea" SET "geoCenter"=ST_SetSRID(ST_MakePoint(77.2,28.6),4326)::geography WHERE id='${desync.id}'`);
 readiness=await page();
 assert.equal(readiness.serviceAreaCount,0,JSON.stringify(readiness));
 // Coherent centre+radius counts, with its overlapping rate.
 await mkArea('N145R3 Geo Ok',
  {centerLat:'25.4358000',centerLng:'81.8463000',radiusKm:'10'});
 readiness=await page();
 assert.equal(readiness.serviceAreaCount,1,JSON.stringify(readiness));
 assert.equal(readiness.deliveryRateCount,1,JSON.stringify(readiness));
 // Boundary tier counts even with no centre/radius.
 const boundary=await mkArea('N145R3 Boundary',{});
 await db.$executeRawUnsafe(
  `UPDATE "ServiceArea" SET "geoBoundary"=ST_GeomFromText('MULTIPOLYGON(((81.8 25.4,81.9 25.4,81.9 25.5,81.8 25.5,81.8 25.4)))',4326)::geography WHERE id='${boundary.id}'`);
 readiness=await page();
 assert.equal(readiness.serviceAreaCount,2,JSON.stringify(readiness));
});

test('R3 update/replace tiers: sibling lock and pending reprice',async()=>{
 const p=await product('N145R3 Lock Reprice');
 const approved=await seedListing(p.id,{});
 await seedListing(p.id,{unitCode:'KG',status:'PENDING',active:false,
  publishedAt:null,unitPrice:'30'});
 const url='/api/v2/suppliers/'+st.supplier.id+'/listings/'+approved.id;
 const patch=await send('patch',url,'seller',
  {expectedVersion:approved.version,unitPrice:'310'});
 assert.equal(patch.status,409,JSON.stringify(patch.body));
 assert.equal(patch.body.error.code,'LISTING_PENDING_REVIEW');
 const tiers=await send('put',url+'/price-tiers','seller',
  {expectedVersion:approved.version,tiers:[{minQty:'5',pricePerUnit:'290'}]});
 assert.equal(tiers.status,409,JSON.stringify(tiers.body));
 assert.equal(tiers.body.error.code,'LISTING_PENDING_REVIEW');
 // Suspended sibling locks reprice the same way.
 const p2=await product('N145R3 Lock Suspended');
 const approved2=await seedListing(p2.id,{});
 await seedListing(p2.id,{unitCode:'KG',status:'SUSPENDED',active:false,
  publishedAt:null,unitPrice:'30'});
 const url2='/api/v2/suppliers/'+st.supplier.id+'/listings/'+approved2.id;
 const patch2=await send('patch',url2,'seller',
  {expectedVersion:approved2.version,unitPrice:'310'});
 assert.equal(patch2.status,409,JSON.stringify(patch2.body));
 assert.equal(patch2.body.error.code,'LISTING_SUSPENDED_LOCKED');
 // The PENDING row itself may still be repriced for review; it stays
 // PENDING and its tiers stay staged inactive.
 const p3=await product('N145R3 Pending Edit');
 const pending=await seedListing(p3.id,{status:'PENDING',active:false,
  publishedAt:null});
 const url3='/api/v2/suppliers/'+st.supplier.id+'/listings/'+pending.id;
 const pendingPatch=await send('patch',url3,'seller',
  {expectedVersion:pending.version,unitPrice:'295'});
 assert.equal(pendingPatch.status,200,JSON.stringify(pendingPatch.body));
 assert.equal(pendingPatch.body.data.status,'PENDING');
 const pendingTiers=await send('put',url3+'/price-tiers','seller',
  {expectedVersion:pendingPatch.body.data.version,
   tiers:[{minQty:'5',pricePerUnit:'285'}]});
 assert.equal(pendingTiers.status,200,JSON.stringify(pendingTiers.body));
 assert.equal(await db.supplierPriceTier.count(
  {where:{listingId:pending.id,active:true}}),0);
 // Raising the minimum above a tier quantity strands the tier: 422.
 const p4=await product('N145R3 Tier Minimum');
 const row4=await seedListing(p4.id,{});
 await db.supplierPriceTier.create({data:{listingId:row4.id,
  minQty:'5',pricePerUnit:'290',active:true}});
 const url4='/api/v2/suppliers/'+st.supplier.id+'/listings/'+row4.id;
 const stranded=await send('patch',url4,'seller',
  {expectedVersion:row4.version,minOrderQty:'10'});
 assert.equal(stranded.status,422,JSON.stringify(stranded.body));
 assert.equal(stranded.body.error.code,'INVALID_PRICE_TIERS');
});

test('R3 migration: collapse ordering, tiers, full legacy, audit/outbox',async()=>{
 const auditFor=async(listingId)=>db.auditEvent.findFirst({where:{
  entityType:'SupplierListing',entityId:listingId,action:'MASTER_FORCED_OFF'},
  orderBy:{createdAt:'desc'}});
 const outboxFor=async(listingId)=>db.outboxEvent.count({where:{
  aggregateType:'SupplierListing',aggregateId:listingId,
  eventType:'MASTER_FORCED_OFF'}});
 // Collapse ordering: oldest duplicate invalid (GST), newer valid, both
 // visible as in pre-migration legacy data (the one-visible index does
 // not exist yet there, so drop it to seed, then recreate it).
 const p=await product('N145R3 Mig Collapse');
 const p2=await product('N145R3 Mig Collapse Sliced');
 let oldest,newer,oldest2,newer2;
 await db.$executeRawUnsafe(
  'DROP INDEX IF EXISTS "SupplierListing_one_visible_offer_per_product"');
 try{
  oldest=await seedListing(p.id,{taxRateBps:1800},st.unverified);
  newer=await seedListing(p.id,{unitCode:'KG',unitPrice:'30',taxRateBps:0},
   st.unverified);
  oldest2=await seedListing(p2.id,{taxRateBps:1800},st.unverified);
  newer2=await seedListing(p2.id,{unitCode:'KG',unitPrice:'30',taxRateBps:0},
   st.unverified);
  // File order d then c must keep the valid duplicate visible.
  await db.$executeRawUnsafe(migrationBlock('-- d. Invalid publish terms'));
  await db.$executeRawUnsafe(migrationBlock('-- c. Collapse duplicate'));
  // Collapse block sliced alone also keeps the valid duplicate.
  await db.$executeRawUnsafe(migrationBlock('-- c. Collapse duplicate'));
 }finally{
  // Collapse any duplicate visible offers left by earlier suites before
  // recreating the invariant index, or recreation fails on their rows.
  await db.$executeRawUnsafe(migrationBlock('-- c. Collapse duplicate'));
  await db.$executeRawUnsafe(
   `CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"
    ON "SupplierListing"("supplierId","productId")
    WHERE active AND status='APPROVED' AND "publishedAt" IS NOT NULL
      AND "deletedAt" IS NULL`);
 }
 let row=await db.supplierListing.findUniqueOrThrow({where:{id:oldest.id}});
 assert.equal(row.active,false,'invalid oldest forced off');
 assert.equal((await auditFor(oldest.id)).afterState.reason,'GST_UNVERIFIED');
 row=await db.supplierListing.findUniqueOrThrow({where:{id:newer.id}});
 assert.equal(row.active,true,'valid duplicate survives collapse');
 assert.ok(row.publishedAt,'valid duplicate stays published');
 row=await db.supplierListing.findUniqueOrThrow({where:{id:oldest2.id}});
 assert.equal(row.active,false,'sliced collapse forces invalid canonical off');
 row=await db.supplierListing.findUniqueOrThrow({where:{id:newer2.id}});
 assert.equal(row.active,true,'sliced collapse keeps valid duplicate');
 assert.ok(row.publishedAt,'sliced valid duplicate stays published');
 // Full legacy rows: inactive/partial/future + GST/price/unit/tiers.
 const cases=[];
 const seedCase=async(name,over,supplier)=>{
  const prod=await product(name);
  const listing=await seedListing(prod.id,over,supplier);
  cases.push({name,listing});
  return listing;
 };
 await seedCase('N145R3 Mig Inactive Gst',
  {active:false,publishedAt:null,taxRateBps:1800},st.unverified);
 await seedCase('N145R3 Mig Inactive Price',
  {active:false,publishedAt:null,unitPrice:'0'});
 await seedCase('N145R3 Mig Inactive Unit',
  {active:false,publishedAt:null,unitCode:'TONNE'});
 const tierCase=await seedCase('N145R3 Mig Tiers',{});
 await db.supplierPriceTier.create({data:{listingId:tierCase.id,
  minQty:'5',pricePerUnit:'400',active:true}});
 await seedCase('N145R3 Mig Partial',{active:true,publishedAt:null});
 await seedCase('N145R3 Mig Future',
  {publishedAt:new Date(Date.now()+86400000)});
 await db.$executeRawUnsafe(migrationBlock('-- d. Invalid publish terms'));
 const reasons={};
 for(const {name,listing} of cases){
  const after=await db.supplierListing.findUniqueOrThrow({where:{id:listing.id}});
  assert.equal(after.active,false,name+' forced off');
  assert.equal(after.publishedAt,null,name+' unpublished');
  assert.equal(after.version,listing.version+1,name+' version bumped once');
  const audit=await auditFor(listing.id);
  assert.ok(audit,name+' audit row');
  reasons[name]=audit.afterState.reason;
  assert.ok(await outboxFor(listing.id)>=1,name+' outbox event');
 }
 assert.deepEqual(reasons,{
  'N145R3 Mig Inactive Gst':'GST_UNVERIFIED',
  'N145R3 Mig Inactive Price':'INVALID_PRICE',
  'N145R3 Mig Inactive Unit':'CATEGORY_UNIT_REMOVED',
  'N145R3 Mig Tiers':'INVALID_PRICE_TIERS',
  'N145R3 Mig Partial':'LEGACY_PARTIAL_PUBLISH',
  'N145R3 Mig Future':'LEGACY_PARTIAL_PUBLISH'});
 // Sliced re-run is idempotent: no second version bump/audit.
 await db.$executeRawUnsafe(migrationBlock('-- d. Invalid publish terms'));
 for(const {name,listing} of cases){
  const after=await db.supplierListing.findUniqueOrThrow({where:{id:listing.id}});
  assert.equal(after.version,listing.version+1,name+' not re-audited');
 }
 void Prisma;
});
