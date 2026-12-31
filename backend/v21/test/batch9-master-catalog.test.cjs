'use strict';
// Batch 9 master catalog E2E (DB): admin creates category/product/gallery
// photo -> supplier toggles ON with own price and delivery location ->
// nearby customer opens the product detail, sees the offer and places a
// COD order -> toggle OFF removes it. Also: supplier product/photo/
// category creation rejected, stock-0, closed-store and out-of-area
// exclusion, legacy DRAFT photo queue, missing-product suggestion
// reaches the admin sourcing queue.
// FAKE IDENTITY: identityVerifier below maps bearer tokens to seeded
// test users; this proves API/workflow behaviour on the integration DB
// only. It is NOT staging or production proof and uses no real Clerk
// session, phone, payment or delivery.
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
const key=()=>'b9_'+id().replaceAll('-','');
const tokens={},st={};
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_b9_master_123'};
 }}}));
function send(method,url,token,body,k){
 let req=api[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 if(k)req=req.set('Idempotency-Key',k);
 return body===undefined?req:req.send(body);
}
const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
const masterUrl=()=>'/api/v2/suppliers/'+st.supplier.id+'/master-products';
const toggleUrl=productId=>masterUrl()+'/'+productId+'/toggle';
const offersUrl=productId=>'/api/v2/me/catalog/products/'+productId+'/offers?addressId='+st.address.id;
async function schedule(closed){
 const latest=await db.supplierOperatingSchedule.findFirst({
  where:{supplierId:st.supplier.id},orderBy:{revision:'desc'}});
 const row=await db.supplierOperatingSchedule.create({data:{
  supplierId:st.supplier.id,revision:(latest?.revision??0)+1,
  timezone:'Asia/Kolkata',
  weeklyHours:Array.from({length:7},()=>closed?[]:[[0,1440]]),exceptions:{}}});
 // DB check: APPROVED requires effectiveFrom >= reviewedAt. Use one
 // monotonic instant just in the past, like checkout/best-selling fixtures.
 const at=new Date(Math.max(Date.now()-1000,
  (latest?.effectiveFrom?.getTime()??0)+1));
 return db.supplierOperatingSchedule.update({where:{id:row.id},data:{
  reviewStatus:'APPROVED',reviewedByUserId:st.admin.id,reviewedAt:at,
  effectiveFrom:at}});
}

test('fixture: admin, approved supplier, nearby customer, COD settings',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.commission.v1'},
  create:{key:'marketplace.commission.v1',value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}},
  update:{value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}}});
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}}});
 for(const role of ['admin','seller','customer']){
  const user=await db.user.create({data:{clerkUserId:subject(),displayName:'B9 '+role}});
  st[role]=user;tokens[role]=user.clerkUserId;
 }
 await db.adminMembership.create({data:{userId:st.admin.id,role:'CATALOG',active:true}});
 st.supplier=await db.supplier.create({data:{slug:'b9-'+id(),
  legalName:'B9 Supplier Legal',displayName:'B9 Supplier',approval:'APPROVED',
  // Taxable toggled offer (18% GST) requires a verified REGULAR GST
  // registration at checkout; UP GSTIN for the Prayagraj supplier.
  gstRegistration:'REGULAR',
  gstin:'09ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+
   String(Math.floor(Math.random()*10)),
  verifiedAt:new Date()}});
 await db.supplierMember.create({data:{userId:st.seller.id,
  supplierId:st.supplier.id,role:'OWNER',active:true}});
 for(const [code,name,dimension] of [['BAG','Bag','COUNT'],['KG','Kilogram','MASS']])
  await db.unitOfMeasure.upsert({where:{code},
   create:{code,name,dimension,scale:3,active:true},update:{active:true}});
 const city=await db.city.create({data:{code:'B9'+id().slice(0,6).toUpperCase(),
  name:'Prayagraj B9',stateCode:'UP',countryCode:'IN',active:true}});
 st.address=await db.address.create({data:{userId:st.customer.id,cityId:city.id,
  label:'Site',recipientName:'Customer',phoneE164:'+919876543210',
  line1:'Site 9',locality:'Bamrauli',postalCode:'211012'}});
 const area=await db.serviceArea.create({data:{cityId:city.id,name:'B9 Area',
  postalCodes:['211012'],active:true}});
 st.areaId=area.id;
 await db.supplierServiceArea.create({data:{supplierId:st.supplier.id,
  areaId:area.id,active:true,minimumPaise:1000n}});
 await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,
  areaId:area.id,active:true,baseFeePaise:5000n,handlingFeePaise:0n,
  perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
  effectiveFrom:new Date(Date.now()-60000)}});
 await schedule(false);
 st.warehouse=await db.warehouse.create({data:{supplierId:st.supplier.id,
  code:'B9-'+id().slice(0,12),name:'B9 Warehouse',active:true}});
});

test('admin creates category, brand, master products and gallery photo',async()=>{
 const category=await send('post','/api/v2/admin/catalog/categories','admin',
  {slug:'b9-'+id(),name:'B9 Cement Category'});
 assert.equal(category.status,201,JSON.stringify(category.body));
 st.categoryId=category.body.data.id;
 assert.equal((await send('patch','/api/v2/admin/catalog/categories/'+st.categoryId,
  'admin',{active:true})).status,200);
 const units=await send('put','/api/v2/admin/catalog/categories/'+st.categoryId+'/units',
  'admin',{unitCodes:['BAG']});
 assert.equal(units.status,200,JSON.stringify(units.body));
 const brand=await send('post','/api/v2/admin/catalog/brands','admin',
  {slug:'b9-'+id(),name:'B9 Brand'});
 assert.equal(brand.status,201);st.brandId=brand.body.data.id;
 const mkProduct=async(name)=>{
  const res=await send('post','/api/v2/admin/catalog/products','admin',{
   code:'B9-'+id().slice(0,8).toUpperCase(),name,categoryId:st.categoryId,
   brandId:st.brandId,hsnCode:'2523',specification:{grade:'53'}});
  assert.equal(res.status,201,JSON.stringify(res.body));
  const productId=res.body.data.id;
  // Publish gate (Batch 9): admin product needs an approved gallery photo
  // before it can be published; suppliers can never supply that photo.
  const blocked=await send('patch','/api/v2/admin/catalog/products/'+productId,
   'admin',{active:true});
  assert.equal(blocked.status,422,JSON.stringify(blocked.body));
  assert.equal(blocked.body.error.code,'PRODUCT_PHOTO_REQUIRED');
  const gallery=await api.post('/api/v2/admin/catalog/products/'+productId+'/gallery')
   .set('Authorization','Bearer admin').set('Content-Type','image/jpeg').send(jpeg);
  assert.equal(gallery.status,201,JSON.stringify(gallery.body));
  assert.equal((await send('patch','/api/v2/admin/catalog/products/'+productId,
   'admin',{active:true})).status,200);
  return {id:productId,coverId:gallery.body.data.items[0].imageId};
 };
 const main=await mkProduct('B9 Cement A');
 st.productId=main.id;st.coverId=main.coverId;
 const legacy=await mkProduct('B9 Cement B');
 st.noPhotoId=legacy.id;
 // Legacy state only: an already-active master whose approved photo was
 // revoked/detached before the publish gate existed. Seeded directly, not
 // through the admin API, so the supplier toggle photo gate stays tested
 // without weakening the publish gate above.
 await db.productGalleryImage.deleteMany({where:{productId:st.noPhotoId}});
 await db.product.update({where:{id:st.noPhotoId},data:{imageUrl:null}});
});

test('supplier master list: cover, allowed units, search, truthful cursor',async()=>{
 const page1=await send('get',masterUrl()+'?search=B9%20Cement&limit=1','seller');
 assert.equal(page1.status,200,JSON.stringify(page1.body));
 assert.equal(page1.body.data.items.length,1);
 assert.equal(page1.body.data.hasMore,true);
 assert.ok(page1.body.data.nextCursor);
 const first=page1.body.data.items[0];
 assert.equal(first.id,st.productId);
 assert.equal(first.coverImageId,st.coverId);
 assert.equal(first.coverImageUrl,'/api/v2/catalog/images/'+st.coverId);
 assert.equal(first.hasApprovedPhoto,true);
 assert.deepEqual(first.allowedUnitCodes,['BAG']);
 assert.equal(first.category.id,st.categoryId);
 assert.equal(first.brand.id,st.brandId);
 assert.equal(first.myListing,null);
 const page2=await send('get',masterUrl()+'?search=B9%20Cement&limit=1&cursor='+
  page1.body.data.nextCursor,'seller');
 assert.equal(page2.body.data.items.length,1);
 assert.equal(page2.body.data.items[0].id,st.noPhotoId);
 assert.equal(page2.body.data.items[0].hasApprovedPhoto,false);
 assert.equal(page2.body.data.nextCursor,null);
 assert.equal(page2.body.data.hasMore,false);
 const selected=await send('get',masterUrl()+'?selectedOnly=true','seller');
 assert.equal(selected.body.data.items.length,0);
 const outsider=await send('get',masterUrl(),'customer');
 assert.equal(outsider.status,404);
});

test('toggle on validates photo, unit and price; publishes instantly',async()=>{
 const noPhoto=await send('put',toggleUrl(st.noPhotoId),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300.0000'});
 assert.equal(noPhoto.status,422);assert.equal(noPhoto.body.error.code,'MASTER_PHOTO_REQUIRED');
 const wrongUnit=await send('put',toggleUrl(st.productId),'seller',
  {on:true,unitCode:'KG',unitPrice:'6.0000'});
 assert.equal(wrongUnit.status,422);
 assert.equal(wrongUnit.body.error.code,'CATEGORY_UNIT_NOT_ALLOWED');
 const noPrice=await send('put',toggleUrl(st.productId),'seller',
  {on:true,unitCode:'BAG'});
 assert.equal(noPrice.status,422);
 const on=await send('put',toggleUrl(st.productId),'seller',{
  on:true,unitCode:'BAG',packSize:'1',minOrderQty:'1',stepQty:'1',
  maxOrderQty:'500',unitPrice:'300.0000',mrpPaise:'39900',
  taxRateBps:1800,taxInclusive:true});
 assert.equal(on.status,200,JSON.stringify(on.body));
 assert.equal(on.body.data.on,true);
 assert.equal(on.body.data.status,'APPROVED');
 assert.equal(on.body.data.active,true);
 assert.ok(on.body.data.publishedAt);
 assert.match(on.body.data.sku,/^B9-CEMENT-A-BAG-[0-9A-F]{8}$/);
 st.listingId=on.body.data.id;st.listingVersion=on.body.data.version;
 assert.equal(await db.auditEvent.count({where:{entityType:'SupplierListing',
  entityId:st.listingId,action:'MASTER_TOGGLE_ON'}}),1);
 // Re-toggle updates the same listing, never a duplicate.
 const again=await send('put',toggleUrl(st.productId),'seller',{
  on:true,unitCode:'BAG',unitPrice:'310.0000',expectedVersion:st.listingVersion});
 assert.equal(again.status,200,JSON.stringify(again.body));
 assert.equal(again.body.data.id,st.listingId);
 assert.equal(again.body.data.unitPrice,'310');
 assert.equal(again.body.data.version,st.listingVersion+1);
 st.listingVersion=again.body.data.version;
 const stale=await send('put',toggleUrl(st.productId),'seller',{
  on:true,unitCode:'BAG',unitPrice:'320.0000',expectedVersion:0});
 assert.equal(stale.status,409);
 assert.equal(await db.supplierListing.count({where:{supplierId:st.supplier.id,
  productId:st.productId,unitCode:'BAG',deletedAt:null}}),1);
 const selected=await send('get',masterUrl()+'?selectedOnly=true','seller');
 assert.equal(selected.body.data.items.length,1);
 assert.equal(selected.body.data.items[0].myListing.on,true);
 assert.equal(selected.body.data.items[0].myListing.unitPrice,'310');
});

test('supplier cannot create product, choose category or upload photo',async()=>{
 const listings='/api/v2/suppliers/'+st.supplier.id+'/listings';
 for(const attempt of [
   {productName:'Supplier Cement',unitCode:'BAG',unitPrice:'10'},
   {productId:st.productId,categoryId:st.categoryId,unitCode:'BAG',unitPrice:'10'},
   {productId:st.productId,imageUrl:'/api/v2/catalog/images/'+st.coverId,unitCode:'BAG',unitPrice:'10'},
   {productId:st.productId,description:'Mine',unitCode:'BAG',unitPrice:'10'}]){
  const res=await send('post',listings,'seller',attempt,key());
  assert.equal(res.status,422,JSON.stringify(res.body));
  assert.equal(res.body.error.code,'MASTER_CATALOG_ONLY');
 }
 const photo=await api.post('/api/v2/suppliers/'+st.supplier.id+'/product-photos')
  .set('Authorization','Bearer seller').set('Content-Type','image/jpeg').send(jpeg);
 assert.equal(photo.status,404);
 const edit=await send('patch',listings+'/'+st.listingId,'seller',
  {expectedVersion:st.listingVersion,imageUrl:'/api/v2/catalog/images/'+st.coverId});
 assert.equal(edit.status,422);
});

test('nearby customer sees offer; stock-0 and closed store hide it',async()=>{
 await db.inventoryBalance.create({data:{listingId:st.listingId,
  warehouseId:st.warehouse.id,onHandQty:new Prisma.Decimal('100'),
  reservedQty:new Prisma.Decimal('0')}});
 let offers=await send('get',offersUrl(st.productId),'customer');
 assert.equal(offers.status,200,JSON.stringify(offers.body));
 assert.equal(offers.body.data.items.length,1);
 assert.equal(offers.body.data.items[0].listingId,st.listingId);
 assert.equal(offers.body.data.items[0].unitPrice,'310');
 const cards=await send('get','/api/v2/me/catalog/products?addressId='+
  st.address.id+'&search=B9%20Cement','customer');
 assert(cards.body.data.items.some(x=>x.id===st.productId));
 // Customer product detail carries the admin cover photo, and the
 // nearby-supplier list names the toggled supplier for this address.
 const detail=await send('get','/api/v2/catalog/products/'+st.productId);
 assert.equal(detail.status,200,JSON.stringify(detail.body));
 assert.equal(detail.body.data.id,st.productId);
 assert.equal(detail.body.data.imageUrl,'/api/v2/catalog/images/'+st.coverId);
 const nearby=await send('get','/api/v2/me/catalog/nearby-suppliers?addressId='+
  st.address.id,'customer');
 assert.equal(nearby.status,200,JSON.stringify(nearby.body));
 assert(nearby.body.data.items.some(x=>x.id===st.supplier.id),
  'toggled supplier must be nearby for the customer address');
 // Supplier location toggle through the real delivery API: leaving the
 // area hides the offer; rejoining restores it at the toggled price.
 const areaRoute='/api/v2/suppliers/'+st.supplier.id+'/delivery/areas/'+st.areaId;
 const left=await send('put',areaRoute,'seller',
  {active:false,minimumPaise:'1000'});
 assert.equal(left.status,200,JSON.stringify(left.body));
 offers=await send('get',offersUrl(st.productId),'customer');
 assert.equal(offers.body.data.items.length,0,'out-of-area must hide the offer');
 const rejoined=await send('put',areaRoute,'seller',
  {active:true,minimumPaise:'1000'});
 assert.equal(rejoined.status,200,JSON.stringify(rejoined.body));
 offers=await send('get',offersUrl(st.productId),'customer');
 assert.equal(offers.body.data.items.length,1);
 assert.equal(offers.body.data.items[0].unitPrice,'310');
 await db.inventoryBalance.updateMany({where:{listingId:st.listingId},
  data:{onHandQty:new Prisma.Decimal('0')}});
 offers=await send('get',offersUrl(st.productId),'customer');
 assert.equal(offers.body.data.items.length,0,'stock 0 must hide the offer');
 await db.inventoryBalance.updateMany({where:{listingId:st.listingId},
  data:{onHandQty:new Prisma.Decimal('100')}});
 await schedule(true);
 offers=await send('get',offersUrl(st.productId),'customer');
 assert.equal(offers.body.data.items.length,0,'closed store must hide the offer');
 await schedule(false);
 offers=await send('get',offersUrl(st.productId),'customer');
 assert.equal(offers.body.data.items.length,1);
});

test('customer carts, checks out and pays COD for the toggled offer',async()=>{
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
 const cod=await send('post','/api/v2/orders/'+placed.body.data.id+'/cod',
  'customer',{},key());
 assert.equal(cod.status,201,JSON.stringify(cod.body));
 assert.equal(cod.body.data.status,'COLLECTION_DUE');
 const order=await send('get','/api/v2/orders/'+placed.body.data.id,'customer');
 assert.equal(order.status,200,JSON.stringify(order.body));
 const items=order.body.data.suppliers.flatMap(x=>x.items);
 assert(items.some(x=>x.listingId===st.listingId),
  'order keeps the toggled listing snapshot');
 st.orderId=placed.body.data.id;
});

test('toggle off removes the offer everywhere and is idempotent',async()=>{
 const off=await send('put',toggleUrl(st.productId),'seller',
  {on:false,unitCode:'BAG'});
 assert.equal(off.status,200,JSON.stringify(off.body));
 assert.equal(off.body.data.on,false);
 assert.equal(off.body.data.active,false);
 assert.equal(off.body.data.publishedAt,null);
 assert.equal(await db.auditEvent.count({where:{entityType:'SupplierListing',
  entityId:st.listingId,action:'MASTER_TOGGLE_OFF'}}),1);
 const offers=await send('get',offersUrl(st.productId),'customer');
 assert.equal(offers.body.data.items.length,0);
 const cards=await send('get','/api/v2/me/catalog/products?addressId='+
  st.address.id+'&search=B9%20Cement','customer');
 assert(!cards.body.data.items.some(x=>x.id===st.productId));
 const selected=await send('get',masterUrl()+'?selectedOnly=true','seller');
 assert.equal(selected.body.data.items.length,0);
 const again=await send('put',toggleUrl(st.productId),'seller',
  {on:false,unitCode:'BAG'});
 assert.equal(again.status,200);assert.equal(again.body.data.on,false);
 assert.equal(again.body.data.version,off.body.data.version,'no-op off must not bump version');
 const never=await send('put',toggleUrl(st.noPhotoId),'seller',
  {on:false,unitCode:'BAG'});
 assert.equal(never.status,200);
 assert.equal(never.body.data.on,false);
 assert.equal(never.body.data.id,null);
});

test('suspended supplier and inactive master cannot toggle on',async()=>{
 await db.supplier.update({where:{id:st.supplier.id},
  data:{suspendedAt:new Date()}});
 const suspended=await send('put',toggleUrl(st.productId),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300.0000'});
 assert.equal(suspended.status,404,'suspended supplier is denied at the permission layer');
 await db.supplier.update({where:{id:st.supplier.id},data:{suspendedAt:null}});
 await db.product.update({where:{id:st.noPhotoId},data:{active:false}});
 const inactive=await send('put',toggleUrl(st.noPhotoId),'seller',
  {on:true,unitCode:'BAG',unitPrice:'300.0000'});
 assert.equal(inactive.status,422);
 const list=await send('get',masterUrl()+'?search=B9%20Cement','seller');
 assert(!list.body.data.items.some(x=>x.id===st.noPhotoId),
  'inactive master must not be listed');
});

test('legacy DRAFT photo queue: admin sees and approves it',async()=>{
 // Seeded legacy state: supplier-uploaded photo from before the master
 // lock. The admin queue (GET /admin/catalog/photos) must surface it;
 // approving attaches it to the proposed product gallery.
 const legacy=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:jpeg,reviewStatus:'DRAFT',proposedProductId:st.productId,
  uploadedBySupplierId:st.supplier.id,uploadedByUserId:st.seller.id}});
 const queue=await send('get','/api/v2/admin/catalog/photos','admin');
 assert.equal(queue.status,200,JSON.stringify(queue.body));
 const row=queue.body.data.items.find(x=>x.id===legacy.id);
 assert(row,'legacy DRAFT photo must be in the admin queue');
 assert.equal(row.proposedProduct.name,'B9 Cement A');
 assert.equal(row.uploadedBySupplier.displayName,'B9 Supplier');
 const approved=await send('post',
  '/api/v2/admin/catalog/photos/'+legacy.id+'/review','admin',
  {decision:'APPROVED',expectedReviewStatus:'DRAFT'});
 assert.equal(approved.status,200,JSON.stringify(approved.body));
 const gallery=await send('get',
  '/api/v2/admin/catalog/products/'+st.productId+'/gallery','admin');
 assert(gallery.body.data.items.some(x=>x.imageId===legacy.id));
 const after=await send('get','/api/v2/admin/catalog/photos','admin');
 assert(!after.body.data.items.some(x=>x.id===legacy.id),
  'approved legacy photo leaves the queue');
});

test('missing product: supplier submits name/note, admin sees it',async()=>{
 const url='/api/v2/suppliers/'+st.supplier.id+'/sourcing';
 const k=key();
 const submitted=await send('post',url,'seller',
  {materialName:'B9 Missing White Cement',brandText:'Birla A1',
   notes:'Customers ask daily'},k);
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 assert.equal(submitted.body.data.materialName,'B9 Missing White Cement');
 const replay=await send('post',url,'seller',
  {materialName:'B9 Missing White Cement',brandText:'Birla A1',
   notes:'Customers ask daily'},k);
 assert.equal(replay.status,200);assert.equal(replay.body.replayed,true);
 const adminList=await send('get','/api/v2/admin/catalog/sourcing','admin');
 assert.equal(adminList.status,200);
 // Supplier sheet detail is a note, never brandText (legacy brandText
 // alias is stored as notes only when no note is sent).
 assert.equal(submitted.body.data.brandText,null);
 assert(adminList.body.data.items.some(x=>x.id===submitted.body.data.id&&
  x.notes==='Customers ask daily'&&x.brandText===null),
  'admin queue carries the note the supplier sent');
 const outsider=await send('post',url,'customer',
  {materialName:'Nope Material'},key());
 assert.equal(outsider.status,404);
});
