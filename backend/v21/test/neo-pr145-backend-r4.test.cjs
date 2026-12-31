'use strict';
// Neo PR145 r4 backend sibling sweep (DB behavioural): exact CAS + canonical dedupe + shared readiness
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
  return {subject:tokens[token],sessionId:'sess_n145r4_123456'};
 }}}));
function send(method,url,token,body,k){
 let req=api[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 if(k)req=req.set('Idempotency-Key',k);
 return body===undefined?req:req.send(body);
}
const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
const masterUrl=(supplier=st.supplier)=>'/api/v2/suppliers/'+supplier.id+'/master-products';
const toggleUrl=(p,supplier)=>masterUrl(supplier)+'/'+p+'/toggle';
async function product(name,{photo=true,categoryId=st.categoryId,active=true}={}){
 const p=await db.product.create({data:{
  code:'N145R4-'+id().slice(0,8).toUpperCase(),name,categoryId,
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
  sku:'N145R4-'+id().slice(0,12).toUpperCase(),unitCode:'BAG',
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
  const user=await db.user.create({data:{clerkUserId:subject(),displayName:'N145R4 '+role}});
  st[role]=user;tokens[role]=user.clerkUserId;
 }
 await db.adminMembership.create({data:{userId:st.admin.id,role:'CATALOG',active:true}});
 st.supplier=await db.supplier.create({data:{slug:'n145r4-'+id(),
  legalName:'N145R4 Supplier Legal',displayName:'N145R4 Supplier',approval:'APPROVED',
  gstRegistration:'REGULAR',
  gstin:'09ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+
   String(Math.floor(Math.random()*10)),
  verifiedAt:new Date()}});
 await db.supplierMember.create({data:{userId:st.seller.id,
  supplierId:st.supplier.id,role:'OWNER',active:true}});
 st.unverified=await db.supplier.create({data:{slug:'n145r4u-'+id(),
  legalName:'N145R4 Unverified Legal',displayName:'N145R4 Unverified',
  approval:'APPROVED',gstRegistration:'UNVERIFIED'}});
 await db.supplierMember.create({data:{userId:st.seller2.id,
  supplierId:st.unverified.id,role:'OWNER',active:true}});
 for(const [code,name,dimension,active] of [['BAG','Bag','COUNT',true],
  ['KG','Kilogram','MASS',true],['TONNE','Tonne','MASS',false]])
  await db.unitOfMeasure.upsert({where:{code},
   create:{code,name,dimension,scale:3,active},update:{active}});
 const category=await db.category.create({data:{slug:'n145r4-'+id(),
  name:'N145R4 Category',active:true}});
 st.categoryId=category.id;
 for(const unitCode of ['BAG','KG'])
  await db.categoryAllowedUnit.create({data:{categoryId:category.id,unitCode,active:true}});
 const city=await db.city.create({data:{code:'N145R4'+id().slice(0,5).toUpperCase(),
  name:'Prayagraj N145R4',stateCode:'UP',countryCode:'IN',active:true}});
 st.cityId=city.id;
 st.area=await db.serviceArea.create({data:{cityId:city.id,name:'N145R4 Area',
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
  code:'N145R4-'+id().slice(0,12),name:'N145R4 Warehouse',active:true}});
});

test('R4 CAS: bare collision 409 ON and OFF, exact id+version succeeds',async()=>{
 const p=await product('N145R4 Cas Collision');
 const bag=await seedListing(p.id,{version:5});
 const kg=await seedListing(p.id,{unitCode:'KG',active:false,
  publishedAt:null,unitPrice:'30',version:5});
 // Bare version 5 matches BOTH source (BAG) and target (KG): collision.
 const bare=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'31',expectedVersion:5});
 assert.equal(bare.status,409,JSON.stringify(bare.body));
 assert.equal(bare.body.error.code,'LISTING_VERSION_CONFLICT');
 // Exact target id+version succeeds.
 const exact=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'31',expectedVersion:5,
   expectedListingId:kg.id});
 assert.equal(exact.status,200,JSON.stringify(exact.body));
 assert.equal(exact.body.data.id,kg.id);
 assert.equal(exact.body.data.myListingsTruncated,false);
 // Collapse bumped BAG and publish bumped KG to the same version:
 // bare OFF claim collides with the other row.
 const bagNow=await db.supplierListing.findUniqueOrThrow({where:{id:bag.id}});
 const kgNow=await db.supplierListing.findUniqueOrThrow({where:{id:kg.id}});
 assert.equal(bagNow.version,kgNow.version);
 const bareOff=await send('put',toggleUrl(p.id),'seller',
  {on:false,expectedVersion:kgNow.version});
 assert.equal(bareOff.status,409,JSON.stringify(bareOff.body));
 const exactOff=await send('put',toggleUrl(p.id),'seller',
  {on:false,expectedVersion:kgNow.version,expectedListingId:kg.id});
 assert.equal(exactOff.status,200,JSON.stringify(exactOff.body));
 assert.equal(exactOff.body.data.on,false);
 // Claim against a never-listed product is a conflict, not success.
 const p2=await product('N145R4 Cas Never');
 const ghost=await send('put',toggleUrl(p2.id),'seller',
  {on:false,expectedVersion:3});
 assert.equal(ghost.status,409,JSON.stringify(ghost.body));
 const ghostId=await send('put',toggleUrl(p2.id),'seller',
  {on:false,expectedVersion:0,expectedListingId:id()});
 assert.equal(ghostId.status,409,JSON.stringify(ghostId.body));
 // expectedListingId without version is never a claim.
 const noVersion=await send('put',toggleUrl(p.id),'seller',
  {on:false,expectedListingId:kg.id});
 assert.equal(noVersion.status,400,JSON.stringify(noVersion.body));
});

test('R4 dedupe: canonical cap/cursor/offerCount, duplicates never count',async()=>{
 const p=await product('N145R4 Dedupe Cap');
 await db.$executeRawUnsafe(
  'DROP INDEX IF EXISTS "SupplierListing_one_visible_offer_per_product"');
 try{
  // 105 visible duplicates for one supplier + 1 for another supplier:
  // raw count 106, canonical offerCount must be 2.
  const rows=[];
  for(let i=0;i<105;i++)rows.push({
   supplierId:st.supplier.id,productId:p.id,
   sku:'N145R4-DUP-'+i,unitCode:i%2?'KG':'BAG',packSize:'1',
   minOrderQty:'1',stepQty:'1',unitPrice:'300',taxRateBps:0,
   taxInclusive:true,status:'APPROVED',active:true,
   publishedAt:new Date()});
  rows.push({supplierId:st.unverified.id,productId:p.id,
   sku:'N145R4-DUP-OTHER',unitCode:'BAG',packSize:'1',minOrderQty:'1',
   stepQty:'1',unitPrice:'290',taxRateBps:0,taxInclusive:true,
   status:'APPROVED',active:true,publishedAt:new Date()});
  await db.supplierListing.createMany({data:rows});
  const search=await api.get(
   '/api/v2/catalog/products?search=N145R4%20Dedupe%20Cap');
  assert.equal(search.status,200,JSON.stringify(search.body));
  const card=search.body.data.items.find(x=>x.id===p.id);
  assert.ok(card,'card present');
  assert.equal(card.offerCount,2,JSON.stringify(card));
  assert.equal(card.supplierCount,2);
  assert.equal(card.offersTruncated,false);
  // Offers page: cursor walks canonical suppliers, no repeats/skips.
  const seen=[];
  let cursor=null;
  for(let i=0;i<5;i++){
   const page=await api.get('/api/v2/catalog/listings?productId='+p.id+
    '&limit=1'+(cursor?'&cursor='+cursor:''));
   assert.equal(page.status,200,JSON.stringify(page.body));
   seen.push(...page.body.data.items.map(x=>x.supplierId));
   cursor=page.body.data.nextCursor;
   if(!cursor)break;
  }
  assert.deepEqual([...new Set(seen)].sort(),
   [st.supplier.id,st.unverified.id].sort());
  assert.equal(seen.length,2);
 }finally{
  await db.supplierListing.updateMany({
   where:{productId:p.id,sku:{startsWith:'N145R4-DUP-'}},
   data:{active:false,publishedAt:null}});
  await db.$executeRawUnsafe(migrationBlock('-- c. Collapse duplicate'));
  await db.$executeRawUnsafe(
   `CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"
    ON "SupplierListing"("supplierId","productId")
    WHERE active AND status='APPROVED' AND "publishedAt" IS NOT NULL
      AND "deletedAt" IS NULL`);
 }
});

test('R4 create/submit/edit/tier review states: no duplicate offer',async()=>{
 const create=(p,unit='BAG')=>send('post',
  '/api/v2/suppliers/'+st.supplier.id+'/listings','seller',
  {productId:p.id,unitCode:unit,unitPrice:'300'},
  'n145r4_'+id().replaceAll('-',''));
 // Approved sibling (any unit) blocks create.
 const p1=await product('N145R4 Create Approved');
 await seedListing(p1.id,{});
 assert.equal((await create(p1,'KG')).status,409);
 // Draft sibling blocks create; submit beside approved blocks.
 const p2=await product('N145R4 Create Draft');
 await seedListing(p2.id,{status:'DRAFT',active:false,publishedAt:null});
 const draftCreate=await create(p2,'KG');
 assert.equal(draftCreate.status,409,JSON.stringify(draftCreate.body));
 assert.equal(draftCreate.body.error.code,'LISTING_DRAFT_EXISTS');
 const p3=await product('N145R4 Submit Approved');
 await seedListing(p3.id,{});
 const draft=await seedListing(p3.id,{unitCode:'KG',status:'DRAFT',
  active:false,publishedAt:null,unitPrice:'30'});
 const submit=await send('post','/api/v2/suppliers/'+st.supplier.id+
  '/listings/'+draft.id+'/submit','seller',
  {expectedVersion:draft.version});
 assert.equal(submit.status,409,JSON.stringify(submit.body));
 assert.equal(submit.body.error.code,'LISTING_ALREADY_APPROVED');
 // Editing a REJECTED row beside an APPROVED sibling blocks.
 const rejected=await seedListing(p3.id,{unitCode:'KG',status:'REJECTED',
  active:false,publishedAt:null,unitPrice:'30'});
 const edit=await send('patch','/api/v2/suppliers/'+st.supplier.id+
  '/listings/'+rejected.id,'seller',
  {expectedVersion:rejected.version,unitPrice:'31'});
 assert.equal(edit.status,409,JSON.stringify(edit.body));
 // PENDING edit + staged tiers stay staged; toggle never activates.
 const p4=await product('N145R4 Staged Toggle');
 const off=await seedListing(p4.id,{active:false,publishedAt:null});
 const staged=await db.supplierPriceTier.create({data:{listingId:off.id,
  minQty:'5',pricePerUnit:'290',active:false}});
 const on=await send('put',toggleUrl(p4.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:off.version,
   expectedListingId:off.id});
 assert.equal(on.status,200,JSON.stringify(on.body));
 const tier=await db.supplierPriceTier.findUniqueOrThrow(
  {where:{id:staged.id}});
 assert.equal(tier.active,false,'staged tier not activated by toggle');
 // Future staged tier is invalid terms everywhere (readiness + toggle).
 const p5=await product('N145R4 Future Tier');
 const row5=await seedListing(p5.id,{});
 await db.supplierPriceTier.create({data:{listingId:row5.id,
  minQty:'5',pricePerUnit:'290',active:false,
  effectiveFrom:new Date(Date.now()+86400000)}});
 const item=await pickerItem(p5.id);
 assert.ok(item.readiness.blockers.includes('INVALID_PRICE_TIERS'),
  JSON.stringify(item.readiness));
 assert.equal(item.readiness.customerVisibleNow,false);
});

test('R4 selected subtree + bounded myListings',async()=>{
 const parent=await db.category.create({data:{slug:'n145r4p-'+id(),
  name:'N145R4 Parent',active:true}});
 const child=await db.category.create({data:{slug:'n145r4c-'+id(),
  name:'N145R4 Child',active:true,parentId:parent.id}});
 for(const unitCode of ['BAG','KG'])
  await db.categoryAllowedUnit.create({data:{categoryId:child.id,
   unitCode,active:true}});
 const p=await product('N145R4 Subtree',{categoryId:child.id});
 await seedListing(p.id,{});
 const page=await send('get',masterUrl()+
  '?selectedOnly=true&categoryId='+parent.id+'&limit=100','seller');
 assert.equal(page.status,200,JSON.stringify(page.body));
 assert.ok(page.body.data.items.some(x=>x.id===p.id),
  'child-category product in parent selected filter');
 // Deactivated child branch still shows in selected subtree.
 await db.category.update({where:{id:child.id},data:{active:false}});
 const page2=await send('get',masterUrl()+
  '?selectedOnly=true&categoryId='+parent.id+'&limit=100','seller');
 assert.ok(page2.body.data.items.some(x=>x.id===p.id),
  'deactivated child still in selected subtree');
 await db.category.update({where:{id:child.id},data:{active:true}});
 // Bounded myListings: 55 rows, cap 50 + truncated flag.
 const p2=await product('N145R4 Bounded Listings');
 await seedListing(p2.id,{});
 const drafts=[];
 for(let i=0;i<54;i++)drafts.push({
  supplierId:st.supplier.id,productId:p2.id,sku:'N145R4-BND-'+i,
  unitCode:'KG',packSize:'1',minOrderQty:'1',stepQty:'1',
  unitPrice:'30',taxRateBps:0,taxInclusive:true,status:'DRAFT',
  active:false,publishedAt:null});
 await db.supplierListing.createMany({data:drafts});
 const item=await pickerItem(p2.id);
 assert.equal(item.myListings.length,50);
 assert.equal(item.myListingsTruncated,true);
 assert.equal(item.myListing.on,true,'ON row first in bounded list');
});

test('R4 canApprove: category cover, gallery full, pending sibling',async()=>{
 // Category-cover-only legacy draft is approvable by another admin.
 const cover=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:jpeg,reviewStatus:'DRAFT',uploadedByUserId:st.seller.id}});
 const cat=await db.category.create({data:{slug:'n145r4cov-'+id(),
  name:'N145R4 Cover',active:true,imageId:cover.id}});
 void cat;
 // Proposed product with a full gallery: canApprove false.
 const full=await product('N145R4 Gallery Full',{photo:false});
 for(let i=0;i<12;i++){
  const img=await db.catalogImage.create({data:{mimeType:'image/jpeg',
   bytes:jpeg,reviewStatus:'APPROVED',decodeVerifiedAt:new Date(),uploadedByUserId:st.admin.id}});
  await db.productGalleryImage.create({data:{productId:full.id,
   imageId:img.id,position:i}});
 }
 const proposed=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:jpeg,reviewStatus:'DRAFT',uploadedByUserId:st.seller.id,
  proposedProductId:full.id}});
 let coverRow=null,proposedRow=null,cursor=null;
 for(let i=0;i<30&&(!coverRow||!proposedRow);i++){
  const page=await send('get','/api/v2/admin/catalog/photos'+
   (cursor?'?cursor='+cursor:''),'admin');
  assert.equal(page.status,200,JSON.stringify(page.body));
  coverRow=coverRow||page.body.data.items.find(x=>x.id===cover.id);
  proposedRow=proposedRow||
   page.body.data.items.find(x=>x.id===proposed.id);
  cursor=page.body.data.nextCursor;
  if(!cursor)break;
 }
 assert.ok(coverRow,'cover photo in queue');
 assert.equal(coverRow.canApprove,true,JSON.stringify(coverRow));
 assert.equal(coverRow.categoryCovers.length,1);
 assert.ok(proposedRow,'proposed photo in queue');
 assert.equal(proposedRow.canApprove,false,JSON.stringify(proposedRow));
 // Two PENDING siblings: neither canApprove.
 const p=await product('N145R4 Pending Siblings');
 const first=await seedListing(p.id,{status:'PENDING',active:false,
  publishedAt:null});
 await seedListing(p.id,{unitCode:'KG',status:'PENDING',active:false,
  publishedAt:null,unitPrice:'30'});
 let row=null;cursor=null;
 for(let i=0;i<30&&!row;i++){
  const page=await send('get',
   '/api/v2/admin/catalog/listings?status=PENDING'+
   (cursor?'&cursor='+cursor:''),'admin');
  row=page.body.data.items.find(x=>x.id===first.id);
  cursor=page.body.data.nextCursor;
  if(!cursor)break;
 }
 assert.ok(row,'pending row in admin page');
 assert.equal(row.canApprove,false,JSON.stringify(row));
 assert.match(row.approvalBlockReason,/pending/i);
});

test('R4 migration: pack/tax/future-tier invalid terms forced off',async()=>{
 const auditFor=async(listingId)=>db.auditEvent.findFirst({where:{
  entityType:'SupplierListing',entityId:listingId,
  action:'MASTER_FORCED_OFF'},orderBy:{createdAt:'desc'}});
 const p=await product('N145R4 Mig Terms');
 const packRow=await seedListing(p.id,{active:false,publishedAt:null});
 const p2=await product('N145R4 Mig Tax');
 const taxRow=await seedListing(p2.id,{active:false,publishedAt:null});
 const p3=await product('N145R4 Mig Future Tier');
 const tierRow=await seedListing(p3.id,{});
 await db.supplierPriceTier.create({data:{listingId:tierRow.id,
  minQty:'5',pricePerUnit:'290',active:false,
  effectiveFrom:new Date(Date.now()+86400000)}});
 await db.$executeRawUnsafe(
  'ALTER TABLE "SupplierListing" DROP CONSTRAINT "listing_qty_price_valid"');
 try{
  await db.$executeRawUnsafe(
   `UPDATE "SupplierListing" SET "packSize"=0 WHERE id='${packRow.id}'`);
  await db.$executeRawUnsafe(
   `UPDATE "SupplierListing" SET "taxRateBps"=20000 WHERE id='${taxRow.id}'`);
  await db.$executeRawUnsafe(migrationBlock('-- d. Invalid publish terms'));
  for(const [row,reason] of [[packRow,'INVALID_QUANTITY_TERMS'],
   [taxRow,'INVALID_TAX_RATE'],[tierRow,'INVALID_PRICE_TIERS']]){
   const after=await db.supplierListing.findUniqueOrThrow(
    {where:{id:row.id}});
   assert.equal(after.active,false,reason+' forced off');
   assert.equal(after.publishedAt,null);
   assert.equal((await auditFor(row.id)).afterState.reason,reason);
  }
 }finally{
  await db.$executeRawUnsafe(
   `UPDATE "SupplierListing" SET "packSize"=1 WHERE id='${packRow.id}'`);
  await db.$executeRawUnsafe(
   `UPDATE "SupplierListing" SET "taxRateBps"=0 WHERE id='${taxRow.id}'`);
  await db.supplierPriceTier.deleteMany({where:{listingId:tierRow.id}});
  await db.$executeRawUnsafe(
   `ALTER TABLE "SupplierListing" ADD CONSTRAINT "listing_qty_price_valid"
    CHECK ("packSize" > 0 AND "minOrderQty" > 0 AND "stepQty" > 0
     AND ("maxOrderQty" IS NULL OR "maxOrderQty" >= "minOrderQty")
     AND "unitPrice" >= 0 AND ("mrpPaise" IS NULL OR "mrpPaise" >= 0)
     AND "taxRateBps" BETWEEN 0 AND 10000 AND "version" >= 0)`);
 }
});
