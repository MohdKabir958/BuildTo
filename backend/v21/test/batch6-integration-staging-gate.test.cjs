'use strict';
// Batch 6 integration gate (not end-to-end: in-process HTTP + direct DB
// fixture/teardown; no deployed staging, browser, or external provider): one full Prayagraj Bamrauli (211012) journey through
// the real HTTP API — dynamic city/PIN, supplier onboarding with documents,
// delivery area + flat rate + schedule, admin catalog, approved listing,
// warehouse stock, nearby-customer discovery (wrong PIN excluded), ADD/cart,
// quote + supplier delivery confirmation, COD order, supplier alert inbox,
// accept, shipment + OTP handover, supplier COD record, and independent
// finance verification with a balanced ledger journal.
// Shared-DB safe: every name/code/slug is unique per run and list assertions
// use contains / does-not-contain, never global lengths. The two global
// marketplace settings rows are saved before use and restored afterwards.
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
const {ApiError}=require('../dist/errors.js');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {processOutboxBatch}=require('../dist/outbox.js');
const {customerNotificationHandlers}=require('../dist/customer-notification-handlers.js');
const {supplierNotificationHandlers}=require('../dist/supplier-notification-handlers.js');
// Fail before any write unless BOTH hold: loopback host AND an explicit
// allowlist entry (BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST=host/dbname).
// Either alone is not enough: a local production copy is loopback, and a
// remote *_test database can be shared staging.
require('../dist/integration-test-gate.js').assertIntegrationTestDatabase(
 process.env.DATABASE_URL,
 process.env.BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST);
const db=new PrismaClient();
const id=()=>randomUUID(),sub=()=>'user_'+id().replaceAll('-','');
const key=()=>'b6_'+id().replaceAll('-','');
const run=id().replaceAll('-','').slice(0,10);
const phone=()=>'+9198'+String(Math.floor(10000000+Math.random()*90000000));
const users={},tokens={},st={};
const NOT_READ=Symbol('not-read');
let savedSettings=NOT_READ,savedCommission=NOT_READ;
test.after(async()=>{
 // Restore globals only if they were actually read in before/fixture:
 // NOT_READ (fixture never ran) must not delete a row we never touched.
 // Absent (null) deletes the row we created; present restores the full
 // row with version+1 so concurrent readers see a new version, not a
 // silent rollback to the old version number.
 for(const [settingKey,saved] of [['marketplace.settings.v1',savedSettings],
   ['marketplace.commission.v1',savedCommission]]){
  if(saved===NOT_READ)continue;
  if(saved)await db.appSetting.upsert({where:{key:settingKey},
   create:{key:settingKey,value:saved.value,version:saved.version+1,updatedBy:saved.updatedBy},
   update:{value:saved.value,version:saved.version+1,updatedBy:saved.updatedBy}});
  else await db.appSetting.deleteMany({where:{key:settingKey}});
 }
 // Deactivate/delete everything this run created so a shared test DB is
 // left as found (orders/ledger/audit are immutable history and stay).
 const quiet=async fn=>{try{await fn();}catch{/* best-effort teardown */}};
 if(st.listingId)await quiet(()=>db.supplierListing.updateMany(
  {where:{id:st.listingId},data:{active:false,status:'ARCHIVED',deletedAt:new Date()}}));
 if(st.productId)await quiet(()=>db.product.updateMany(
  {where:{id:st.productId},data:{active:false}}));
 if(st.categoryId)await quiet(()=>db.category.updateMany(
  {where:{id:st.categoryId},data:{active:false}}));
 if(st.supplierId){
  await quiet(()=>db.supplierMember.updateMany({where:{supplierId:st.supplierId},
   data:{active:false,revokedAt:new Date()}}));
  await quiet(()=>db.supplier.updateMany({where:{id:st.supplierId},
   data:{suspendedAt:new Date()}}));
 }
 if(st.areaId)await quiet(()=>db.serviceArea.updateMany(
  {where:{id:st.areaId},data:{active:false}}));
 if(st.cityId)await quiet(()=>db.city.updateMany(
  {where:{id:st.cityId},data:{active:false}}));
 for(const user of Object.values(users)){
  await quiet(()=>db.adminMembership.updateMany({where:{userId:user.id},
   data:{active:false,revokedAt:new Date()}}));
  await quiet(()=>db.address.updateMany({where:{userId:user.id,deletedAt:null},
   data:{deletedAt:new Date(),isDefault:false}}));
 }
 await db.$disconnect();
});
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 deliveryOtpSecret:'batch6-staging-gate-otp-secret-0123456789',
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_b6_112233'};
 }}}));
function send(method,path,actor,body,idem){
 let req=api[method](path);
 if(actor)req=req.set('Authorization','Bearer '+actor);
 if(idem)req=req.set('Idempotency-Key',idem);
 return body===undefined?req:req.send(body);
}
const sup=()=>'/api/v2/suppliers/'+st.supplierId;
const handlers=()=>new Map([...customerNotificationHandlers(db),
 ...supplierNotificationHandlers(db)]);
async function drain(){
 // Scoped to this run's aggregates only: never claim/deliver other
 // tenants' or runs' outbox events from a shared test database.
 const aggregates=[st.orderId,st.childId,st.quoteId].filter(Boolean);
 for(let i=0;i<5;i++)await processOutboxBatch(db,handlers(),50,aggregates);
}
const noticesFor=(userId,deepLink)=>db.notification.findMany({
 where:{userId,deepLink},orderBy:{createdAt:'asc'}});
async function makeUser(role,adminRole){
 const user=await db.user.create({data:{clerkUserId:sub(),
  email:'b6-'+role+'-'+run+'-'+id().slice(0,8)+'@example.test',
  displayName:'B6 '+role+' '+run,status:'ACTIVE'}});
 users[role]=user;tokens[role]=user.clerkUserId;
 if(adminRole)await db.adminMembership.create(
  {data:{userId:user.id,role:adminRole,active:true}});
 return user;
}

test.before(async()=>{
 savedSettings=await db.appSetting.findUnique(
  {where:{key:'marketplace.settings.v1'}});
 savedCommission=await db.appSetting.findUnique(
  {where:{key:'marketplace.commission.v1'}});
});
test('fixture: set COD settings + commission, create actors',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,
   codLimitPaise:null,supportPhone:'+919876543210',
   supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,
   supportPhone:'+919876543210',supportWhatsapp:'+919876543210',
   acceptDeadlineMinutes:1440}}});
 await db.appSetting.upsert({where:{key:'marketplace.commission.v1'},
  create:{key:'marketplace.commission.v1',
   value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}},
  update:{value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}}});
 await makeUser('opsAdmin','OPERATIONS');
 await makeUser('catalogAdmin','CATALOG');
 await makeUser('financeAdmin','FINANCE');
 await makeUser('applicant');
 await makeUser('customer');
});

test('admin creates dynamic Prayagraj city and Bamrauli 211012 PIN area',async()=>{
 const city=await send('post','/api/v2/admin/delivery/cities','opsAdmin',
  {code:'B6'+run.slice(0,8).toUpperCase(),
   name:'Prayagraj Bamrauli '+run,stateCode:'UP'});
 assert.equal(city.status,201,JSON.stringify(city.body));
 assert.equal(city.body.data.active,false);
 st.cityId=city.body.data.id;
 const activated=await send('patch',
  '/api/v2/admin/delivery/cities/'+st.cityId,'opsAdmin',{active:true});
 assert.equal(activated.status,200,JSON.stringify(activated.body));
 const area=await send('post','/api/v2/admin/delivery/areas','opsAdmin',
  {cityId:st.cityId,name:'Bamrauli 211012 '+run,postalCodes:['211012']});
 assert.equal(area.status,201,JSON.stringify(area.body));
 assert.equal(area.body.data.active,false);
 st.areaId=area.body.data.id;
 const enabled=await send('patch',
  '/api/v2/admin/delivery/areas/'+st.areaId,'opsAdmin',{active:true});
 assert.equal(enabled.status,200,JSON.stringify(enabled.body));
 const visible=await api.get('/api/v2/delivery/areas?cityId='+st.cityId);
 assert.equal(visible.status,200,JSON.stringify(visible.body));
 assert.ok(visible.body.data.items.some(a=>a.id===st.areaId&&
  a.postalCodes.includes('211012')),'dynamic 211012 area must be public');
});

test('supplier onboards with documents and is approved by operations admin',async()=>{
 const submitted=await send('post','/api/v2/supplier-applications','applicant',{
  slug:'b6-bamrauli-'+run,
  legalName:'B6 Bamrauli Materials '+run+' Pvt Ltd',
  displayName:'B6 Bamrauli Supplier '+run,
  contactEmail:users.applicant.email,contactPhone:phone(),
  gstRegistration:'UNREGISTERED',
  billingAddress:{line1:'Bamrauli Road 12',city:'Prayagraj',
   state:'Uttar Pradesh',pinCode:'211012'}});
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 assert.equal(submitted.body.data.approval,'PENDING');
 st.supplierId=submitted.body.data.id;
 // Approval must fail before any document is verified.
 const early=await send('post',
  '/api/v2/admin/suppliers/'+st.supplierId+'/review','opsAdmin',
  {decision:'APPROVED',reason:'Gate check before documents are verified'});
 assert.equal(early.status,409,JSON.stringify(early.body));
 const media=await db.mediaAsset.create({data:{
  objectKey:'private/suppliers/b6-'+id(),ownerUserId:users.applicant.id,
  mimeType:'application/pdf',sizeBytes:BigInt(2048),sha256:'b'.repeat(64)}});
 const attached=await send('post',
  '/api/v2/supplier-applications/'+st.supplierId+'/documents','applicant',
  {mediaId:media.id,documentType:'BUSINESS_REGISTRATION'});
 assert.equal(attached.status,201,JSON.stringify(attached.body));
 const verified=await send('post','/api/v2/admin/suppliers/'+st.supplierId+
  '/documents/'+attached.body.data.id+'/review','opsAdmin',
  {decision:'VERIFIED',reason:'Registration checked for staging gate'});
 assert.equal(verified.status,200,JSON.stringify(verified.body));
 const approved=await send('post',
  '/api/v2/admin/suppliers/'+st.supplierId+'/review','opsAdmin',
  {decision:'APPROVED',reason:'All required verified records checked'});
 assert.equal(approved.status,200,JSON.stringify(approved.body));
 assert.equal(approved.body.data.approval,'APPROVED');
 const access=await send('get',sup()+'/access','applicant');
 assert.equal(access.status,200,JSON.stringify(access.body));
});

test('supplier sets delivery area, flat rate and approved open schedule',async()=>{
 const route=sup()+'/delivery/areas/'+st.areaId;
 const selected=await send('put',route,'applicant',
  {active:true,minimumPaise:'0'});
 assert.equal(selected.status,200,JSON.stringify(selected.body));
 const rate=await send('put',route+'/flat-rate','applicant',
  {baseFeePaise:'5000',handlingFeePaise:'0'});
 assert.equal(rate.status,200,JSON.stringify(rate.body));
 assert.equal(rate.body.data.baseFeePaise,'5000');
 const coverage=await send('get',sup()+'/delivery','applicant');
 assert.equal(coverage.status,200,JSON.stringify(coverage.body));
 const row=coverage.body.data.items.find(x=>x.areaId===st.areaId);
 assert.ok(row,'supplier coverage must contain the Bamrauli area');
 assert.ok(row.rates.some(r=>r.baseFeePaise==='5000'&&!r.quoteRequired),
  'flat rate must not be quote-required freight');
 const schedule=await send('post',sup()+'/availability/schedules','applicant',
  {weeklyHours:Array.from({length:7},()=>[[0,1440]]),exceptions:{}});
 assert.equal(schedule.status,201,JSON.stringify(schedule.body));
 assert.equal(schedule.body.data.reviewStatus,'DRAFT');
 const reviewed=await send('patch',
  '/api/v2/admin/availability/schedules/'+schedule.body.data.id,'opsAdmin',
  {decision:'APPROVED'});
 assert.equal(reviewed.status,200,JSON.stringify(reviewed.body));
 assert.equal(reviewed.body.data.reviewStatus,'APPROVED');
});

test('admin catalog product, supplier listing approved, warehouse stock',async()=>{
 const category=await send('post','/api/v2/admin/catalog/categories',
  'catalogAdmin',{slug:'b6-cement-'+run,name:'B6 Cement '+run});
 assert.equal(category.status,201,JSON.stringify(category.body));
 st.categoryId=category.body.data.id;
 const catOn=await send('patch',
  '/api/v2/admin/catalog/categories/'+category.body.data.id,'catalogAdmin',
  {active:true});
 assert.equal(catOn.status,200,JSON.stringify(catOn.body));
 const product=await send('post','/api/v2/admin/catalog/products','catalogAdmin',{
  code:'B6-'+run.toUpperCase(),name:'B6 Cement Bag '+run,
  categoryId:category.body.data.id,hsnCode:'2523',
  specification:{grade:'53'}});
 assert.equal(product.status,201,JSON.stringify(product.body));
 st.productId=product.body.data.id;
 // Publish gate (Batch 9): admin product needs an approved gallery photo.
 const blocked=await send('patch',
  '/api/v2/admin/catalog/products/'+st.productId,'catalogAdmin',{active:true});
 assert.equal(blocked.status,422,JSON.stringify(blocked.body));
 assert.equal(blocked.body.error.code,'PRODUCT_PHOTO_REQUIRED');
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=','base64');
 const gallery=await api.post(
  '/api/v2/admin/catalog/products/'+st.productId+'/gallery')
  .set('Authorization','Bearer catalogAdmin')
  .set('Content-Type','image/png').send(png);
 assert.equal(gallery.status,201,JSON.stringify(gallery.body));
 const published=await send('patch',
  '/api/v2/admin/catalog/products/'+st.productId,'catalogAdmin',{active:true});
 assert.equal(published.status,200,JSON.stringify(published.body));
 const listing=await send('post',sup()+'/listings','applicant',{
  productId:st.productId,sku:'B6-'+run.toUpperCase(),unitCode:'BAG',
  packSize:'1.000',minOrderQty:'1.000',stepQty:'1.000',maxOrderQty:'500.000',
  unitPrice:'100.0000',mrpPaise:'12000',taxRateBps:0,taxInclusive:false},key());
 assert.equal(listing.status,201,JSON.stringify(listing.body));
 assert.equal(listing.body.data.status,'PENDING');
 st.listingId=listing.body.data.id;
 const pending=await send('get','/api/v2/admin/catalog/listings/pending',
  'catalogAdmin');
 assert.ok(pending.body.data.items.some(x=>x.id===st.listingId),
  'pending queue must contain the new listing');
 const approved=await send('post',
  '/api/v2/admin/catalog/listings/'+st.listingId+'/review','catalogAdmin',
  {decision:'APPROVE',expectedVersion:listing.body.data.version});
 assert.equal(approved.status,200,JSON.stringify(approved.body));
 const warehouse=await send('post',sup()+'/inventory/warehouses','applicant',{
  code:'B6WH'+run.slice(0,6).toUpperCase(),
  name:'Bamrauli Warehouse '+run,
  address:{line1:'Bamrauli Road 12',locality:'Bamrauli',city:'Prayagraj',
   stateCode:'UP',postalCode:'211012'}});
 assert.equal(warehouse.status,201,JSON.stringify(warehouse.body));
 st.warehouseId=warehouse.body.data.id;
 const whOn=await send('patch',
  sup()+'/inventory/warehouses/'+st.warehouseId,'applicant',{active:true});
 assert.equal(whOn.status,200,JSON.stringify(whOn.body));
 const stock=await send('post',sup()+'/inventory/adjustments','applicant',{
  listingId:st.listingId,warehouseId:st.warehouseId,kind:'RECEIPT',
  delta:'20.000',reason:'Staging gate opening stock',expectedVersion:0},key());
 assert.equal(stock.status,201,JSON.stringify(stock.body));
 assert.equal(stock.body.data.currentBalance.onHandQty,'20');
 assert.equal(stock.body.data.currentBalance.availableQty,'20');
});

test('nearby 211012 customer sees eligible offer; wrong PIN 211001 sees neither product nor supplier',async()=>{
 const address=(postalCode,label)=>send('post','/api/v2/me/addresses',
  'customer',{cityId:st.cityId,label,recipientName:'B6 Customer '+run,
   phoneE164:phone(),line1:'Site 4',locality:'Bamrauli',postalCode});
 const near=await address('211012','Bamrauli site '+run);
 assert.equal(near.status,201,JSON.stringify(near.body));
 st.addressId=near.body.data.id;
 const far=await address('211001','Wrong PIN site '+run);
 assert.equal(far.status,201,JSON.stringify(far.body));
 st.farAddressId=far.body.data.id;
 const productsFor=addressId=>send('get',
  '/api/v2/me/catalog/products?addressId='+addressId+
  '&supplierId='+st.supplierId,'customer');
 const nearby=await productsFor(st.addressId);
 assert.equal(nearby.status,200,JSON.stringify(nearby.body));
 const card=nearby.body.data.items.find(x=>x.id===st.productId);
 assert.ok(card,'211012 customer must see the product');
 assert.equal(card.availabilityScope,'DELIVERY_AREA');
 const offer=card.eligibleOffers.find(o=>o.listingId===st.listingId);
 assert.ok(offer,'eligible offer must be the approved listing');
 assert.equal(offer.supplierId,st.supplierId);
 assert.equal(offer.supplierName,'B6 Bamrauli Supplier '+run);
 assert.equal(offer.deliveryFeePaise,'5000');
 assert.equal(offer.unitPrice,'100');
 const wrongPin=await productsFor(st.farAddressId);
 assert.equal(wrongPin.status,200,JSON.stringify(wrongPin.body));
 assert.ok(!wrongPin.body.data.items.some(x=>x.id===st.productId),
  '211001 customer must not see the product');
 const suppliersFor=addressId=>send('get',
  '/api/v2/me/catalog/suppliers?addressId='+addressId,'customer');
 const nearSuppliers=await suppliersFor(st.addressId);
 assert.ok(nearSuppliers.body.data.items.some(x=>x.id===st.supplierId),
  '211012 supplier list must contain the supplier');
 const farSuppliers=await suppliersFor(st.farAddressId);
 assert.ok(!farSuppliers.body.data.items.some(x=>x.id===st.supplierId),
  '211001 supplier list must not contain the supplier');
 const eligibility=addressId=>send('get','/api/v2/delivery/suppliers/'+
  st.supplierId+'/eligibility?addressId='+addressId,'customer');
 const serviceable=await eligibility(st.addressId);
 assert.equal(serviceable.body.data.serviceable,true,
  JSON.stringify(serviceable.body));
 assert.equal(serviceable.body.data.standardDeliveryFeePaise,'5000');
 const unserviceable=await eligibility(st.farAddressId);
 assert.equal(unserviceable.body.data.serviceable,false,
  JSON.stringify(unserviceable.body));
});

test('ADD selects the listing into cart; quote needs supplier delivery window',async()=>{
 const cart0=await send('get','/api/v2/cart','customer');
 assert.equal(cart0.status,200,JSON.stringify(cart0.body));
 const added=await send('put','/api/v2/cart/lines/'+st.listingId,'customer',
  {quantity:'2.000',expectedVersion:cart0.body.data.version,
   addressId:st.addressId});
 assert.equal(added.status,200,JSON.stringify(added.body));
 assert.ok(added.body.data.items.some(x=>x.listingId===st.listingId),
  'cart must contain the selected listing');
 st.cartVersion=added.body.data.version;
 const quote=await send('post','/api/v2/checkouts','customer',
  {addressId:st.addressId,expectedCartVersion:st.cartVersion},key());
 assert.equal(quote.status,201,JSON.stringify(quote.body));
 st.quoteId=quote.body.data.id;
 // 2 x Rs100 material + Rs50 flat delivery, no tax.
 assert.equal(quote.body.data.subtotalPaise,'20000');
 assert.equal(quote.body.data.deliveryPaise,'5000');
 assert.equal(quote.body.data.totalPaise,'25000');
 assert.ok(quote.body.data.breakdown.suppliers.some(
  s=>s.supplierId===st.supplierId),'quote must name the supplier');
 const queue=await send('get',sup()+'/checkout-delivery','applicant');
 assert.equal(queue.status,200,JSON.stringify(queue.body));
 assert.ok(queue.body.data.items.some(x=>x.quoteId===st.quoteId),
  'supplier checkout queue must contain the quote');
 const confirmed=await send('post',
  sup()+'/checkout-delivery/'+st.quoteId+'/confirm','applicant',{
   deliveryFrom:new Date(Date.now()+3600000).toISOString(),
   deliveryUntil:new Date(Date.now()+7200000).toISOString()});
 assert.equal(confirmed.status,201,JSON.stringify(confirmed.body));
 st.confirmationId=confirmed.body.data.id;
});

test('place COD order; supplier alert lands in notification inbox; accept',async()=>{
 const placed=await send('post','/api/v2/checkouts/'+st.quoteId+'/place',
  'customer',{clientRequestId:key(),
   deliveryConfirmationIds:[st.confirmationId]},key());
 assert.equal(placed.status,201,JSON.stringify(placed.body));
 assert.equal(placed.body.data.status,'PLACED');
 assert.equal(placed.body.data.totalPaise,'25000');
 st.orderId=placed.body.data.id;
 const child=placed.body.data.suppliers.find(s=>s.supplierId===st.supplierId);
 assert.ok(child,'placed order must contain the supplier child');
 st.childId=child.id;
 st.orderItemId=child.items.find(x=>x.listingId===st.listingId).id;
 const cod=await send('post','/api/v2/orders/'+st.orderId+'/cod','customer',
  {},key());
 assert.equal(cod.status,201,JSON.stringify(cod.body));
 assert.equal(cod.body.data.amountPaise,'25000');
 assert.equal(cod.body.data.status,'COLLECTION_DUE');
 // Boundary negative: COD cannot be selected twice with a fresh key.
 const codAgain=await send('post','/api/v2/orders/'+st.orderId+'/cod','customer',
  {},key());
 assert.equal(codAgain.status,409,JSON.stringify(codAgain.body));
 await drain();
 const link='/supplier/orders/'+st.childId;
 const notices=await noticesFor(users.applicant.id,link);
 assert.equal(notices.length,1,'exactly one supplier order alert for this child');
 const inbox=await send('get','/api/v2/me/notifications','applicant');
 assert.equal(inbox.status,200,JSON.stringify(inbox.body));
 assert.ok(inbox.body.data.items.some(n=>n.deepLink===link),
  'supplier inbox must show the order alert');
 assert.equal(inbox.body.data.items.filter(n=>n.deepLink===link).length,1);
 assert.ok(inbox.body.data.unreadCount>=1,'unread count includes the new alert');
 const accepted=await send('post',sup()+'/orders/'+st.childId+'/accept',
  'applicant',{});
 assert.equal(accepted.status,200,JSON.stringify(accepted.body));
 assert.equal(accepted.body.data.status,'CONFIRMED');
});

test('shipment delivered by customer OTP handover',async()=>{
 const shipment=await send('post',sup()+'/orders/'+st.childId+'/shipments',
  'applicant',{warehouseId:st.warehouseId,
   lines:[{orderItemId:st.orderItemId,quantity:'2.000'}],
   carrierName:'Supplier-owned lorry',vehicleLabel:'UP-70-B6-'+run.slice(0,6)},
  key());
 assert.equal(shipment.status,201,JSON.stringify(shipment.body));
 st.shipmentId=shipment.body.data.id;
 for(const stage of ['pack','dispatch','out-for-delivery']){
  const advanced=await send('post',
   sup()+'/shipments/'+st.shipmentId+'/'+stage,'applicant',{});
  assert.equal(advanced.status,200,stage+' '+JSON.stringify(advanced.body));
 }
 const issued=await send('post','/api/v2/orders/'+st.orderId+'/shipments/'+
  st.shipmentId+'/otp','customer',{});
 assert.equal(issued.status,200,JSON.stringify(issued.body));
 assert.match(issued.body.data.otp,/^[0-9]{6}$/);
 const delivered=await send('post',
  sup()+'/shipments/'+st.shipmentId+'/handover','applicant',
  {method:'OTP',otp:issued.body.data.otp,receivedBy:'B6 Customer '+run});
 assert.equal(delivered.status,200,JSON.stringify(delivered.body));
 assert.equal(delivered.body.data.status,'DELIVERED');
 assert.equal(delivered.body.data.supplierOrderStatus,'DELIVERED');
 // Boundary negative: the same OTP cannot be replayed for a second handover.
 const replay=await send('post',
  sup()+'/shipments/'+st.shipmentId+'/handover','applicant',
  {method:'OTP',otp:issued.body.data.otp,receivedBy:'B6 Customer '+run});
 assert.equal(replay.status,200,JSON.stringify(replay.body));
 assert.equal(replay.body.data.replayed,true,'OTP replay is idempotent, not a second handover');
 assert.equal(replay.body.data.status,'DELIVERED');
 const parent=await db.purchaseOrder.findUniqueOrThrow(
  {where:{id:st.orderId}});
 assert.equal(parent.status,'FULFILLED');
 const view=await send('get','/api/v2/orders/'+st.orderId,'customer');
 assert.equal(view.body.data.paymentStatus,'COD_DUE');
});

test('supplier records COD cash; finance admin verifies balanced ledger',async()=>{
 const recorded=await send('post',sup()+'/orders/'+st.childId+'/cod',
  'applicant',{shipmentId:st.shipmentId,
   receiptNumber:'B6-CASH-'+run.toUpperCase(),
   note:'Customer paid cash at OTP handover'},key());
 assert.equal(recorded.status,201,JSON.stringify(recorded.body));
 assert.equal(recorded.body.data.status,'RECORDED');
 assert.equal(recorded.body.data.collectedPaise,'25000');
 st.receiptId=recorded.body.data.id;
 const unverified=await send('get','/api/v2/orders/'+st.orderId,'customer');
 assert.equal(unverified.body.data.paymentStatus,'COD_RECORDED_UNVERIFIED');
 const queue=await send('get','/api/v2/admin/finance/cod?status=RECORDED',
  'financeAdmin');
 assert.equal(queue.status,200,JSON.stringify(queue.body));
 assert.ok(queue.body.data.items.some(x=>x.id===st.receiptId),
  'finance COD queue must contain the receipt');
 const verified=await send('post',
  '/api/v2/admin/finance/cod/'+st.receiptId+'/review','financeAdmin',
  {decision:'VERIFY',externalReference:'B6-BATCH-'+run.toUpperCase()});
 assert.equal(verified.status,200,JSON.stringify(verified.body));
 assert.equal(verified.body.data.status,'VERIFIED');
 const receipt=await db.codCollection.findUniqueOrThrow(
  {where:{id:st.receiptId}});
 assert.equal(receipt.verifiedByUserId,users.financeAdmin.id);
 const journal=await db.ledgerJournal.findUniqueOrThrow({
  where:{referenceKey:receipt.journalReference},include:{lines:true}});
 assert.ok(journal.postedAt,'ledger journal must be posted');
 assert.equal(journal.lines.reduce((v,l)=>v+l.debitPaise,0n),25000n);
 assert.equal(journal.lines.reduce((v,l)=>v+l.creditPaise,0n),25000n);
 const child=await db.supplierOrder.findUniqueOrThrow(
  {where:{id:st.childId}});
 assert.equal(child.codRecordedPaise,25000n);
 assert.equal(child.codVerifiedPaise,25000n);
 const view=await send('get','/api/v2/orders/'+st.orderId,'customer');
 assert.equal(view.body.data.paymentStatus,'COD_VERIFIED');
});
