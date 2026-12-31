'use strict';
// Neo PR145 Batch 9 backend blockers B1-B7 + B9 (DB behavioural):
// flat picker contract, expectedVersion-null first ON, product-level OFF
// across units/duplicates, admin-decision locks, legacy no-photo/duplicate
// invisibility, forced-off on deactivation/photo-revoke/suspension with no
// silent reappear, cart/order snapshots, sourcing origin identity, terms
// truth (MRP/max/GST/readiness), legacy DRAFT photo queue policy.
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
const key=()=>'n145_'+id().replaceAll('-','');
const tokens={},st={};
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_n145_123456'};
 }}}));
function send(method,url,token,body,k){
 let req=api[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 if(k)req=req.set('Idempotency-Key',k);
 return body===undefined?req:req.send(body);
}
const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
const masterUrl=()=>'/api/v2/suppliers/'+st.supplier.id+'/master-products';
const toggleUrl=p=>masterUrl()+'/'+p+'/toggle';
const offersUrl=p=>'/api/v2/me/catalog/products/'+p+'/offers?addressId='+st.address.id;
async function schedule(closed){
 const latest=await db.supplierOperatingSchedule.findFirst({
  where:{supplierId:st.supplier.id},orderBy:{revision:'desc'}});
 const row=await db.supplierOperatingSchedule.create({data:{
  supplierId:st.supplier.id,revision:(latest?.revision??0)+1,
  timezone:'Asia/Kolkata',
  weeklyHours:Array.from({length:7},()=>closed?[]:[[0,1440]]),exceptions:{}}});
 const at=new Date(Math.max(Date.now()-1000,
  (latest?.effectiveFrom?.getTime()??0)+1));
 return db.supplierOperatingSchedule.update({where:{id:row.id},data:{
  reviewStatus:'APPROVED',reviewedByUserId:st.admin.id,reviewedAt:at,
  effectiveFrom:at}});
}
async function product(name,{photo=true,brand=false}={}){
 const p=await db.product.create({data:{
  code:'N145-'+id().slice(0,8).toUpperCase(),name,categoryId:st.categoryId,
  brandId:brand?st.brandId:null,hsnCode:'2523',active:true}});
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
async function seedListing(productId,over={}){
 return db.supplierListing.create({data:{
  supplierId:st.supplier.id,productId,
  sku:'N145-'+id().slice(0,12).toUpperCase(),unitCode:'BAG',
  packSize:'1',minOrderQty:'1',stepQty:'1',unitPrice:'300',
  taxRateBps:1800,taxInclusive:true,status:'APPROVED',active:true,
  publishedAt:new Date(),...over}});
}
const auditCount=(entityId,action)=>db.auditEvent.count(
 {where:{entityType:'SupplierListing',entityId,action}});

test('fixture: verified supplier, customer, category, products',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.commission.v1'},
  create:{key:'marketplace.commission.v1',value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}},
  update:{value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}}});
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}}});
 for(const role of ['admin','operator','seller','customer']){
  const user=await db.user.create({data:{clerkUserId:subject(),displayName:'N145 '+role}});
  st[role]=user;tokens[role]=user.clerkUserId;
 }
 await db.adminMembership.create({data:{userId:st.admin.id,role:'CATALOG',active:true}});
 await db.adminMembership.create({data:{userId:st.operator.id,role:'OPERATIONS',active:true}});
 st.supplier=await db.supplier.create({data:{slug:'n145-'+id(),
  legalName:'N145 Supplier Legal',displayName:'N145 Supplier',approval:'APPROVED',
  gstRegistration:'REGULAR',
  gstin:'09ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+
   String(Math.floor(Math.random()*10)),
  verifiedAt:new Date()}});
 await db.supplierMember.create({data:{userId:st.seller.id,
  supplierId:st.supplier.id,role:'OWNER',active:true}});
 for(const [code,name,dimension] of [['BAG','Bag','COUNT'],['KG','Kilogram','MASS']])
  await db.unitOfMeasure.upsert({where:{code},
   create:{code,name,dimension,scale:3,active:true},update:{active:true}});
 const category=await db.category.create({data:{slug:'n145-'+id(),
  name:'N145 Category',active:true}});
 st.categoryId=category.id;
 for(const unitCode of ['BAG','KG'])
  await db.categoryAllowedUnit.create({data:{categoryId:category.id,unitCode,active:true}});
 const brand=await db.brand.create({data:{slug:'n145-'+id(),name:'N145 Brand'}});
 st.brandId=brand.id;
 const city=await db.city.create({data:{code:'N145'+id().slice(0,5).toUpperCase(),
  name:'Prayagraj N145',stateCode:'UP',countryCode:'IN',active:true}});
 st.address=await db.address.create({data:{userId:st.customer.id,cityId:city.id,
  label:'Site',recipientName:'Customer',phoneE164:'+919876543210',
  line1:'Site 145',locality:'Bamrauli',postalCode:'211012'}});
 const area=await db.serviceArea.create({data:{cityId:city.id,name:'N145 Area',
  postalCodes:['211012'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:st.supplier.id,
  areaId:area.id,active:true,minimumPaise:1000n}});
 await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,
  areaId:area.id,active:true,baseFeePaise:5000n,handlingFeePaise:0n,
  perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
  effectiveFrom:new Date(Date.now()-60000)}});
 await schedule(false);
 st.warehouse=await db.warehouse.create({data:{supplierId:st.supplier.id,
  code:'N145-'+id().slice(0,12),name:'N145 Warehouse',active:true}});
 st.main=await product('N145 Cement Main');
 st.noPhoto=await product('N145 Cement NoPhoto',{photo:false});
 st.branded=await product('N145 Cement Branded',{brand:true});
});

test('B1 picker: flat category/brand/cover/hasPhoto, null brand, readiness',async()=>{
 const page=await send('get',masterUrl()+'?search=N145%20Cement&limit=50','seller');
 assert.equal(page.status,200,JSON.stringify(page.body));
 const main=page.body.data.items.find(x=>x.id===st.main.id);
 assert.equal(main.categoryId,st.categoryId);
 assert.equal(main.categoryName,'N145 Category');
 assert.equal(main.category.id,st.categoryId);
 assert.equal(main.brandId,null);
 assert.equal(main.brandName,null);
 assert.equal(main.brand,null);
 assert.equal(main.imageUrl,'/api/v2/catalog/images/'+st.main.coverId);
 assert.equal(main.coverImageUrl,main.imageUrl);
 assert.equal(main.hasPhoto,true);
 assert.equal(main.hasApprovedPhoto,true);
 assert.equal(main.productActive,true);
 assert.equal(main.defaultTaxRateBps,1800);
 assert.equal(main.gstVerified,true);
 assert.deepEqual(main.allowedUnitCodes,['BAG','KG']);
 assert.equal(main.myListing,null);
 const noPhoto=page.body.data.items.find(x=>x.id===st.noPhoto.id);
 assert.equal(noPhoto.hasPhoto,false);
 assert.equal(noPhoto.imageUrl,null);
 assert.equal(noPhoto.coverImageId,null);
 const branded=page.body.data.items.find(x=>x.id===st.branded.id);
 assert.equal(branded.brandId,st.brandId);
 assert.equal(branded.brandName,'N145 Brand');
 assert.equal(page.body.data.supplierReadiness.serviceAreaCount,1);
 assert.equal(page.body.data.supplierReadiness.deliveryRateCount,1);
 assert.equal(page.body.data.supplierReadiness.storeStatus,'OPEN');
});

test('B2/B7 first ON expectedVersion null, GST18 default, MRP/max truth',async()=>{
 const badMrp=await send('put',toggleUrl(st.main.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310',mrpPaise:'30000',expectedVersion:null});
 assert.equal(badMrp.status,422);
 assert.equal(badMrp.body.error.code,'MRP_BELOW_PRICE');
 const zeroMrp=await send('put',toggleUrl(st.main.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310',mrpPaise:'0',expectedVersion:null});
 assert.equal(zeroMrp.status,422);
 const badMax=await send('put',toggleUrl(st.main.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310',minOrderQty:'10',maxOrderQty:'5',
   expectedVersion:null});
 assert.equal(badMax.status,422);
 const on=await send('put',toggleUrl(st.main.id),'seller',{
  on:true,unitCode:'BAG',packSize:'1',minOrderQty:'10',stepQty:'1',
  maxOrderQty:'100',unitPrice:'310',mrpPaise:'39900',expectedVersion:null});
 assert.equal(on.status,200,JSON.stringify(on.body));
 assert.equal(on.body.data.on,true);
 assert.equal(on.body.data.taxRateBps,1800,'verified GST supplier defaults to 18%');
 assert.equal(on.body.data.myListing.id,on.body.data.id);
 assert.equal(on.body.data.readiness.customerVisibleNow,false);
 assert.ok(on.body.data.readiness.blockers.includes('STOCK_UNVERIFIED'));
 st.listingId=on.body.data.id;st.version=on.body.data.version;
 await db.inventoryBalance.create({data:{listingId:st.listingId,
  warehouseId:st.warehouse.id,onHandQty:new Prisma.Decimal('500'),
  reservedQty:new Prisma.Decimal('0')}});
 const again=await send('put',toggleUrl(st.main.id),'seller',{
  on:true,unitCode:'BAG',unitPrice:'310',expectedVersion:st.version});
 assert.equal(again.body.data.readiness.customerVisibleNow,true,
  JSON.stringify(again.body.data.readiness));
 assert.deepEqual(again.body.data.readiness.blockers,[]);
 st.version=again.body.data.version;
 // Carried MRP/max that a rise overtakes are cleared, never a hidden trap.
 const risen=await send('put',toggleUrl(st.main.id),'seller',{
  on:true,unitCode:'BAG',unitPrice:'450',minOrderQty:'200',
  expectedVersion:st.version});
 assert.equal(risen.status,200,JSON.stringify(risen.body));
 assert.equal(risen.body.data.mrpPaise,null);
 assert.equal(risen.body.data.maxOrderQty,null);
 st.version=risen.body.data.version;
 const restored=await send('put',toggleUrl(st.main.id),'seller',{
  on:true,unitCode:'BAG',unitPrice:'310',minOrderQty:'1',
  expectedVersion:st.version});
 assert.equal(restored.status,200);
 st.version=restored.body.data.version;
 const offers=await send('get',offersUrl(st.main.id),'customer');
 assert.equal(offers.body.data.items.length,1);
});

test('B3 OFF hides every unit/duplicate; DB forbids second visible offer',async()=>{
 const dupKg=await seedListing(st.main.id,
  {unitCode:'KG',active:true,publishedAt:null});
 const dupBag=await seedListing(st.main.id,
  {unitCode:'BAG',active:true,publishedAt:null});
 await assert.rejects(()=>seedListing(st.main.id,{unitCode:'KG'}),
  /Unique constraint|P2002/,'partial unique index: one visible offer per product');
 const off=await send('put',toggleUrl(st.main.id),'seller',
  {on:false,unitCode:'BAG',expectedVersion:st.version});
 assert.equal(off.status,200,JSON.stringify(off.body));
 assert.equal(off.body.data.on,false);
 for(const rowId of [st.listingId,dupKg.id,dupBag.id]){
  const row=await db.supplierListing.findUniqueOrThrow({where:{id:rowId}});
  assert.equal(row.active,false,rowId);
  assert.equal(row.publishedAt,null,rowId);
  assert.equal(await auditCount(rowId,'MASTER_TOGGLE_OFF'),1,rowId);
 }
 assert.equal((await send('get',offersUrl(st.main.id),'customer'))
  .body.data.items.length,0);
 assert.equal((await send('get',masterUrl()+'?selectedOnly=true','seller'))
  .body.data.items.filter(x=>x.id===st.main.id).length,0);
 const never=await send('put',toggleUrl(st.branded.id),'seller',
  {on:false,unitCode:null,expectedVersion:null});
 assert.equal(never.status,200);
 assert.equal(never.body.data.id,null);
 assert.equal(never.body.data.myListing,null);
 assert.equal(never.body.data.on,false);
 // Re-ON collapses a seeded other-unit row that is active but unpublished.
 // Null version with existing rows is a CAS 409 (Neo r3); claim the
 // version the OFF reply returned.
 const on=await send('put',toggleUrl(st.main.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'310',expectedVersion:off.body.data.version});
 assert.equal(on.status,200,JSON.stringify(on.body));
 st.version=on.body.data.version;
});

test('B3b approve cannot collapse a visible sibling; toggle collapse instead of P2002',async()=>{
 // Admin approval over an already-visible sibling must not collapse
 // the live approved offer as a side effect (r7): it 409s and the
 // approved row keeps selling. Toggle unit-switch collapse below
 // still precedes publish so the one-visible index never P2002s.
 const p1=await product('N145 Collapse Approve');
 const visible1=await seedListing(p1.id,{});
 const pending=await seedListing(p1.id,
  {status:'PENDING',active:false,publishedAt:null,unitPrice:'351.125'});
 const approve=await send('post',
  '/api/v2/admin/catalog/listings/'+pending.id+'/review','admin',
  {decision:'APPROVE',expectedVersion:pending.version});
 assert.equal(approve.status,409,JSON.stringify(approve.body));
 assert.equal(approve.body.error.code,'LISTING_ALREADY_APPROVED');
 const stillVisible=await db.supplierListing.findUniqueOrThrow(
  {where:{id:visible1.id}});
 assert.equal(stillVisible.active,true);assert.ok(stillVisible.publishedAt);
 const pendingRow=await db.supplierListing.findUniqueOrThrow(
  {where:{id:pending.id}});
 assert.equal(pendingRow.status,'PENDING');assert.equal(pendingRow.active,false);
 // Toggle ON another unit over a visible BAG sibling: same collapse order.
 const p2=await product('N145 Collapse Toggle');
 const visible2=await seedListing(p2.id,{});
 const draftKg=await seedListing(p2.id,
  {unitCode:'KG',status:'DRAFT',active:false,publishedAt:null});
 const on=await send('put',toggleUrl(p2.id),'seller',
  {on:true,unitCode:'KG',unitPrice:'300',expectedListingId:draftKg.id,
   expectedVersion:draftKg.version});
 assert.equal(on.status,200,JSON.stringify(on.body));
 assert.equal(on.body.data.id,draftKg.id);assert.equal(on.body.data.on,true);
 const collapsed2=await db.supplierListing.findUniqueOrThrow(
  {where:{id:visible2.id}});
 assert.equal(collapsed2.active,false);assert.equal(collapsed2.publishedAt,null);
});

test('B4 REJECTED/SUSPENDED/ARCHIVED/PENDING cannot be sidestepped',async()=>{
 for(const status of ['REJECTED','SUSPENDED','ARCHIVED','PENDING']){
  const p=await product('N145 Locked '+status);
  await seedListing(p.id,{status,active:false,publishedAt:null});
  const res=await send('put',toggleUrl(p.id),'seller',
   {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null});
  assert.equal(res.status,409,status+' '+JSON.stringify(res.body));
  assert.match(res.body.error.code,/LISTING_(REJECTED|SUSPENDED|ARCHIVED)_LOCKED|LISTING_PENDING_REVIEW/);
  const create=await send('post','/api/v2/suppliers/'+st.supplier.id+'/listings',
   'seller',{productId:p.id,unitCode:'BAG',unitPrice:'300'},key());
  assert.equal(create.status,409,'create sidestep '+status);
 }
 // Admin approval is a publish path: no-photo master cannot be approved.
 const pending=await seedListing(st.noPhoto.id,
  {status:'PENDING',active:false,publishedAt:null});
 const approve=await send('post',
  '/api/v2/admin/catalog/listings/'+pending.id+'/review','admin',
  {decision:'APPROVE',expectedVersion:pending.version});
 assert.equal(approve.status,422,JSON.stringify(approve.body));
 assert.equal(approve.body.error.code,'MASTER_PHOTO_REQUIRED');
 let row=null,cursor=null;
 for(let i=0;i<20&&!row;i++){
  const page=await send('get','/api/v2/admin/catalog/listings?status=PENDING'+
   (cursor?'&cursor='+cursor:''),'admin');
  row=page.body.data.items.find(x=>x.id===pending.id);
  cursor=page.body.data.nextCursor;
  if(!cursor)break;
 }
 assert.ok(row,'pending listing in admin page');
 assert.equal(row.hasApprovedPhoto,false);
 assert.equal(row.canApprove,false);
 assert.match(row.approvalBlockReason,/photo/i);
});

test('B5 legacy no-photo approved offer is invisible everywhere, OFF works',async()=>{
 const legacy=await seedListing(st.noPhoto.id,{});
 await db.inventoryBalance.create({data:{listingId:legacy.id,
  warehouseId:st.warehouse.id,onHandQty:new Prisma.Decimal('100'),
  reservedQty:new Prisma.Decimal('0')}});
 assert.equal((await send('get',offersUrl(st.noPhoto.id),'customer'))
  .body.data.items.length,0);
 const pub=await api.get('/api/v2/catalog/products/'+st.noPhoto.id+'/offers');
 assert.equal(pub.body.data.items.length,0);
 const cart=await send('get','/api/v2/cart','customer');
 const add=await send('put','/api/v2/cart/lines/'+legacy.id,'customer',
  {quantity:'1',expectedVersion:cart.body.data.version,addressId:st.address.id});
 assert.equal(add.status,422);
 const selected=await send('get',masterUrl()+'?selectedOnly=true','seller');
 const item=selected.body.data.items.find(x=>x.id===st.noPhoto.id);
 assert.ok(item,'selected deactivated/no-photo product must not disappear');
 assert.equal(item.hasPhoto,false);
 assert.equal(item.myListing.on,true);
 const off=await send('put',toggleUrl(st.noPhoto.id),'seller',{on:false});
 assert.equal(off.status,200,JSON.stringify(off.body));
 const row=await db.supplierListing.findUniqueOrThrow({where:{id:legacy.id}});
 assert.equal(row.active,false);
});

test('B5 deactivation/photo-revoke force off; reactivation never resurrects',async()=>{
 const p=await product('N145 Force Off');
 const on=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null});
 assert.equal(on.status,200,JSON.stringify(on.body));
 const listingId=on.body.data.id;
 const deactivated=await send('patch','/api/v2/admin/catalog/products/'+p.id,
  'admin',{active:false});
 assert.equal(deactivated.status,200,JSON.stringify(deactivated.body));
 let row=await db.supplierListing.findUniqueOrThrow({where:{id:listingId}});
 assert.equal(row.active,false);
 assert.equal(row.publishedAt,null);
 const forced=await db.auditEvent.findFirst({where:{
  entityType:'SupplierListing',entityId:listingId,action:'MASTER_FORCED_OFF'}});
 assert.equal(forced.afterState.reason,'PRODUCT_DEACTIVATED');
 const selected=await send('get',masterUrl()+'?selectedOnly=true','seller');
 assert.ok(!selected.body.data.items.some(x=>x.id===p.id));
 assert.equal((await send('patch','/api/v2/admin/catalog/products/'+p.id,
  'admin',{active:true})).status,200);
 row=await db.supplierListing.findUniqueOrThrow({where:{id:listingId}});
 assert.equal(row.active,false,'reactivation must not resurrect the offer');
 // Photo revoke forces off again after an explicit re-toggle.
 const reOn=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:row.version});
 assert.equal(reOn.status,200,JSON.stringify(reOn.body));
 const revoke=await send('post',
  '/api/v2/admin/catalog/photos/'+p.coverId+'/review','admin',
  {decision:'REJECTED',expectedReviewStatus:'APPROVED'});
 assert.equal(revoke.status,200,JSON.stringify(revoke.body));
 row=await db.supplierListing.findUniqueOrThrow({where:{id:listingId}});
 assert.equal(row.active,false);
 const reasons=(await db.auditEvent.findMany({where:{
  entityType:'SupplierListing',entityId:listingId,action:'MASTER_FORCED_OFF'},
  orderBy:{createdAt:'asc'}})).map(x=>x.afterState.reason);
 assert.deepEqual(reasons,['PRODUCT_DEACTIVATED','PHOTO_REMOVED']);
});

test('B5 cart unavailable after OFF; order snapshot survives archive',async()=>{
 const cart=await send('get','/api/v2/cart','customer');
 const added=await send('put','/api/v2/cart/lines/'+st.listingId,'customer',
  {quantity:'2',expectedVersion:cart.body.data.version,addressId:st.address.id});
 assert.equal(added.status,200,JSON.stringify(added.body));
 const quote=await send('post','/api/v2/checkouts','customer',
  {addressId:st.address.id,expectedCartVersion:added.body.data.version},key());
 assert.equal(quote.status,201,JSON.stringify(quote.body));
 const confirmations=[];
 for(const s of quote.body.data.breakdown.suppliers){
  const now=Date.now();
  const conf=await send('post','/api/v2/suppliers/'+s.supplierId+
   '/checkout-delivery/'+quote.body.data.id+'/confirm','seller',{
   deliveryFrom:new Date(now+3600000).toISOString(),
   deliveryUntil:new Date(now+7200000).toISOString()});
  assert.equal(conf.status,201,JSON.stringify(conf.body));
  confirmations.push(conf.body.data.id);
 }
 const placed=await send('post','/api/v2/checkouts/'+quote.body.data.id+'/place',
  'customer',{clientRequestId:key(),deliveryConfirmationIds:confirmations},key());
 assert.equal(placed.status,201,JSON.stringify(placed.body));
 const orderId=placed.body.data.id;
 const off=await send('put',toggleUrl(st.main.id),'seller',{on:false});
 assert.equal(off.status,200);
 await db.supplierListing.update({where:{id:st.listingId},
  data:{status:'ARCHIVED',active:false,publishedAt:null}});
 const order=await send('get','/api/v2/orders/'+orderId,'customer');
 assert.equal(order.status,200,JSON.stringify(order.body));
 const item=order.body.data.suppliers[0].items[0];
 assert.equal(item.name,'N145 Cement Main');
 assert.ok(item.sku);
 assert.equal(String(item.unitPrice),'310');
 const cartAfter=await send('get','/api/v2/cart','customer');
 const line=cartAfter.body.data.items.find(x=>x.listingId===st.listingId);
 if(line)assert.equal(line.available,false);
});

test('B6 sourcing origin identity, atomic membership, scoped replay',async()=>{
 const url='/api/v2/suppliers/'+st.supplier.id+'/sourcing';
 const k=key();
 const submitted=await send('post',url,'seller',
  {materialName:'N145 Missing White Cement',searchContext:'supplier-picker',
   brandText:'Any brand, 25 kg',note:'Customers ask daily'},k);
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 assert.equal(submitted.body.data.originType,'SUPPLIER');
 assert.equal(submitted.body.data.originSupplierId,st.supplier.id);
 assert.equal(submitted.body.data.originSupplierName,'N145 Supplier');
 assert.equal(submitted.body.data.brandText,null,'supplier detail is notes, never brandText');
 assert.equal(submitted.body.data.notes,'Customers ask daily');
 const replay=await send('post',url,'seller',
  {materialName:'N145 Missing White Cement',searchContext:'supplier-picker',
   brandText:'Any brand, 25 kg',note:'Customers ask daily'},k);
 assert.equal(replay.status,200);
 assert.equal(replay.body.data.id,submitted.body.data.id);
 const adminList=await send('get','/api/v2/admin/catalog/sourcing','admin');
 const row=adminList.body.data.items.find(x=>x.id===submitted.body.data.id);
 assert.equal(row.originType,'SUPPLIER');
 assert.equal(row.originSupplierId,st.supplier.id);
 assert.equal(row.originSupplierName,'N145 Supplier');
 assert.equal(row.assignedSupplierId,null,'origin is not assignment');
 assert.equal(row.customerId,st.seller.id);
 const audit=await db.auditEvent.findFirst({where:{
  entityType:'ProductSourcingRequest',entityId:submitted.body.data.id,
  action:'SOURCING_REQUEST_CREATED'}});
 assert.equal(audit.actorSupplierId,st.supplier.id);
 assert.match(audit.actorRole,/^SUPPLIER_/);
 // Same key through the customer path is a different request identity.
 const customerSameKey=await send('post','/api/v2/me/product-suggestions',
  'seller',{materialName:'N145 Missing White Cement',
   searchContext:'supplier-picker',brandText:'Any brand, 25 kg',
   note:'Customers ask daily'},k);
 assert.equal(customerSameKey.status,201,JSON.stringify(customerSameKey.body));
 assert.notEqual(customerSameKey.body.data.id,submitted.body.data.id);
 assert.equal(customerSameKey.body.data.originType,'CUSTOMER');
 assert.equal((await send('post',url,'customer',
  {materialName:'Nope Material'},key())).status,404);
});

test('B9 legacy DRAFT queue: provenance, adopt, reject-detach',async()=>{
 const p=await product('N145 Legacy Photo',{photo:false});
 const draft=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:jpeg,reviewStatus:'DRAFT',uploadedBySupplierId:st.supplier.id,
  uploadedByUserId:st.seller.id,proposedProductId:p.id}});
 let row=null,cursor=null;
 for(let i=0;i<20&&!row;i++){
  const queue=await send('get','/api/v2/admin/catalog/photos'+
   (cursor?'?cursor='+cursor:''),'admin');
  assert.equal(queue.status,200);
  row=queue.body.data.items.find(x=>x.id===draft.id);
  cursor=queue.body.data.nextCursor;
  if(!cursor)break;
 }
 assert.ok(row,'legacy draft in admin queue');
 assert.equal(row.source,'LEGACY_SUPPLIER');
 assert.equal(row.attached,false);
 assert.equal(row.canApprove,true);
 assert.equal(row.canReject,true);
 assert.equal(row.uploadedBySupplier.displayName,'N145 Supplier');
 const approved=await send('post',
  '/api/v2/admin/catalog/photos/'+draft.id+'/review','admin',
  {decision:'APPROVED',expectedReviewStatus:'DRAFT'});
 assert.equal(approved.status,200,JSON.stringify(approved.body));
 assert.equal(await db.productGalleryImage.count(
  {where:{productId:p.id,imageId:draft.id}}),1);
 const draft2=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:jpeg,reviewStatus:'DRAFT',uploadedBySupplierId:st.supplier.id,
  uploadedByUserId:st.seller.id,proposedProductId:p.id}});
 await db.productGalleryImage.create(
  {data:{productId:p.id,imageId:draft2.id,position:1}});
 const rejected=await send('post',
  '/api/v2/admin/catalog/photos/'+draft2.id+'/review','admin',
  {decision:'REJECTED',expectedReviewStatus:'DRAFT'});
 assert.equal(rejected.status,200);
 assert.equal(await db.productGalleryImage.count(
  {where:{imageId:draft2.id}}),0);
});

test('B5/B7 supplier suspension forces off; OFF still works suspended',async()=>{
 const p=await product('N145 Suspend');
 const on=await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null});
 assert.equal(on.status,200,JSON.stringify(on.body));
 const suspended=await send('post',
  '/api/v2/admin/suppliers/'+st.supplier.id+'/review','operator',
  {decision:'SUSPENDED',reason:'Verified compliance investigation opened'});
 assert.equal(suspended.status,200,JSON.stringify(suspended.body));
 let row=await db.supplierListing.findUniqueOrThrow(
  {where:{id:on.body.data.id}});
 assert.equal(row.active,false,'suspension forces offers off');
 const forced=await db.auditEvent.findFirst({where:{
  entityType:'SupplierListing',entityId:on.body.data.id,
  action:'MASTER_FORCED_OFF'}});
 assert.equal(forced.afterState.reason,'SUPPLIER_SUSPENDED');
 assert.equal((await send('put',toggleUrl(p.id),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300',expectedVersion:null})).status,404);
 // Seed a legacy still-on row: member can always switch it off.
 await db.supplierListing.update({where:{id:on.body.data.id},
  data:{active:true,publishedAt:new Date()}});
 const off=await send('put',toggleUrl(p.id),'seller',{on:false});
 assert.equal(off.status,200,JSON.stringify(off.body));
 row=await db.supplierListing.findUniqueOrThrow({where:{id:on.body.data.id}});
 assert.equal(row.active,false);
 const selected=await send('get',masterUrl()+'?selectedOnly=true','seller');
 assert.equal(selected.status,200,'suspended supplier can see selected list');
 await db.supplier.update({where:{id:st.supplier.id},
  data:{approval:'APPROVED',suspendedAt:null}});
});
