'use strict';
// Address-scoped product offers: GET /api/v2/me/catalog/products/:id/offers.
// Eligibility must match address catalog eligibleOffers exactly; the DTO is
// priced and orderable but never carries supplier contact/legal/stock data.
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {Prisma,PrismaClient}=require('../../generated/buildto-v21');
const {ApiError}=require('../dist/errors.js');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const id=()=>randomUUID(),sub=()=>'user_'+id().replaceAll('-','');
const qty=s=>new Prisma.Decimal(s);
const users={},tokens={},st={};
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_offers_112233'};
 }}}));
const offersUrl=(productId,addressId,cursor)=>'/api/v2/me/catalog/products/'+
 productId+'/offers?addressId='+addressId+(cursor?'&cursor='+cursor:'');
const asCustomer=path=>api.get(path).set('Authorization','Bearer customer');

test('fixture: eligible supplier, tiered listing, addresses',async()=>{
 for(const role of ['customer','other','reviewer']){
  const user=await db.user.create({data:{clerkUserId:sub(),
   displayName:'Offers '+role}});
  users[role]=user;tokens[role]=user.clerkUserId;
 }
 // Taxable (18%) listing: sellable predicate requires a verified
 // REGULAR GST registration, same as checkout, or the offer is
 // truthfully not customer-visible.
 st.supplier=await db.supplier.create({data:{slug:'offers-'+id(),
  legalName:'Offers Legal Secret Pvt Ltd',displayName:'Offers Supplier',
  contactPhone:'+919123456789',approval:'APPROVED',verifiedAt:new Date(),
  gstRegistration:'REGULAR',
  gstin:'09ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+
   String(Math.floor(Math.random()*10))}});
 const category=await db.category.create({data:{slug:'offers-'+id(),
  name:'Offers Concrete',active:true}});st.category=category;
 st.product=await db.product.create({data:{
  code:'OF'+id().replaceAll('-','').slice(0,12).toUpperCase(),
  categoryId:category.id,name:'Offers Cement',active:true}});
 st.emptyProduct=await db.product.create({data:{
  code:'OF'+id().replaceAll('-','').slice(0,12).toUpperCase(),
  categoryId:category.id,name:'Offers No Listing',active:true}});
 st.hiddenProduct=await db.product.create({data:{
  code:'OF'+id().replaceAll('-','').slice(0,12).toUpperCase(),
  categoryId:category.id,name:'Offers Hidden',active:false}});
 await approveProductPhoto(db,st.product.id);
 st.listing=await db.supplierListing.create({data:{
  supplierId:st.supplier.id,productId:st.product.id,
  sku:'OF-'+id().replaceAll('-','').slice(0,14),unitCode:'BAG',
  packSize:qty('1'),minOrderQty:qty('10'),stepQty:qty('5'),
  maxOrderQty:qty('500'),unitPrice:qty('100'),mrpPaise:12000n,
  taxRateBps:1800,taxInclusive:false,status:'APPROVED',active:true,
  publishedAt:new Date()}});
 // Tier at minOrderQty (10) prices the offer; the 100+ tier must not.
 await db.supplierPriceTier.createMany({data:[
  {listingId:st.listing.id,minQty:qty('10'),pricePerUnit:qty('90'),
   active:true,effectiveFrom:new Date(Date.now()-86400000)},
  {listingId:st.listing.id,minQty:qty('100'),pricePerUnit:qty('80'),
   active:true,effectiveFrom:new Date(Date.now()-86400000)}]});
 const warehouse=await db.warehouse.create({data:{
  supplierId:st.supplier.id,code:'OF-'+id().slice(0,16),
  name:'Warehouse',active:true}});st.warehouse=warehouse;
 await db.inventoryBalance.create({data:{listingId:st.listing.id,
  warehouseId:warehouse.id,onHandQty:qty('50'),reservedQty:qty('0')}});
 const city=await db.city.create({data:{code:'OF'+id().slice(0,6).toUpperCase(),
  name:'Prayagraj Offers',stateCode:'UP',countryCode:'IN',active:true}});
 const address=(userId,postalCode)=>db.address.create({data:{userId,
  cityId:city.id,label:'Site',recipientName:'Customer One',
  phoneE164:'+919876543210',line1:'Site 4',locality:'Bamrauli',postalCode}});
 st.address=await address(users.customer.id,'211012');
 st.wrongPin=await address(users.customer.id,'211001');
 st.otherAddress=await address(users.other.id,'211012');
 st.area=await db.serviceArea.create({data:{cityId:city.id,
  name:'Offers Area',postalCodes:['211012'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:st.supplier.id,
  areaId:st.area.id,active:true,minimumPaise:50000n}});
 // Cheapest flat rate wins: 5000+500, not the 9000 rate.
 for(const [base,handling] of [[9000n,0n],[5000n,500n]])
  await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,
   areaId:st.area.id,active:true,baseFeePaise:base,handlingFeePaise:handling,
   perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n}});
 const draft=await db.supplierOperatingSchedule.create({data:{
  supplierId:st.supplier.id,revision:1,timezone:'Asia/Kolkata',
  weeklyHours:Array.from({length:7},()=>[[0,1440]]),exceptions:{}}});
 await db.supplierOperatingSchedule.update({where:{id:draft.id},data:{
  reviewStatus:'APPROVED',reviewedByUserId:users.reviewer.id,
  reviewedAt:new Date(),effectiveFrom:new Date()}});
});

test('happy path matches address catalog eligibleOffers parity',async()=>{
 const scoped=await asCustomer('/api/v2/me/catalog/products?addressId='+
  st.address.id+'&supplierId='+st.supplier.id);
 assert.equal(scoped.status,200,JSON.stringify(scoped.body));
 const card=scoped.body.data.items.find(x=>x.id===st.product.id);
 assert.ok(card,'product card present');
 assert.equal(card.eligibleOffers.length,1);
 const eligible=card.eligibleOffers[0];

 const res=await asCustomer(offersUrl(st.product.id,st.address.id));
 assert.equal(res.status,200,JSON.stringify(res.body));
 assert.equal(res.body.data.addressId,st.address.id);
 assert.equal(res.body.data.productId,st.product.id);
 assert.equal(res.body.data.nextCursor,null);
 assert.equal(res.body.data.items.length,1);
 const offer=res.body.data.items[0];
 assert.equal(offer.id,st.listing.id);
 assert.equal(offer.listingId,eligible.listingId);
 assert.equal(offer.productId,st.product.id);
 assert.equal(offer.supplierId,st.supplier.id);
 assert.equal(offer.supplierName,'Offers Supplier');
 assert.equal(offer.supplierName,eligible.supplierName);
 // Tier price at minOrderQty, identical to the catalog card.
 assert.equal(offer.unitPrice,'90');
 assert.equal(offer.unitPrice,eligible.unitPrice);
 assert.equal(offer.mrpPaise,'12000');
 assert.equal(offer.priceTiers.length,2);
 assert.equal(offer.taxRateBps,1800);
 assert.equal(offer.taxInclusive,false);
 assert.equal(offer.unitCode,'BAG');
 assert.equal(offer.packSize,'1');
 assert.equal(offer.minOrderQty,'10');
 assert.equal(offer.stepQty,'5');
 assert.equal(offer.maxOrderQty,'500');
 assert.equal(offer.deliveryFeePaise,'5500');
 assert.equal(offer.deliveryFeePaise,eligible.deliveryFeePaise);
 assert.equal(offer.minimumPaise,'50000');
 assert.equal(offer.minimumPaise,eligible.minimumPaise);
 assert.equal(offer.deliveryMode,'FLAT');
 assert.equal(offer.areaId,st.area.id);
 assert.equal(offer.stockStatus,'SUFFICIENT');
 assert.equal(offer.storeStatus,'OPEN');
 assert.equal(offer.serviceability,'SERVICEABLE');
 assert.equal(offer.canAdd,true);
 assert.equal(offer.eta,null);
 assert.equal(offer.requiresDeliveryConfirmation,true);
 assert.equal(offer.version,st.listing.version);
 assert.equal(offer.listingVersion,st.listing.version);
 st.happyBody=res.body;
});

test('wrong PIN and visible product without offers return empty page',async()=>{
 const far=await asCustomer(offersUrl(st.product.id,st.wrongPin.id));
 assert.equal(far.status,200,JSON.stringify(far.body));
 assert.deepEqual(far.body.data.items,[]);
 assert.equal(far.body.data.nextCursor,null);
 const none=await asCustomer(offersUrl(st.emptyProduct.id,st.address.id));
 assert.equal(none.status,200,JSON.stringify(none.body));
 assert.deepEqual(none.body.data.items,[]);
});

test('other user address 404 first; invisible product 404',async()=>{
 const other=await asCustomer(offersUrl(st.product.id,st.otherAddress.id));
 assert.equal(other.status,404,JSON.stringify(other.body));
 // Address ownership is checked before product visibility.
 const both=await asCustomer(offersUrl(st.hiddenProduct.id,st.otherAddress.id));
 assert.equal(both.status,404);
 assert.match(both.body.error.message,/address/i);
 const hidden=await asCustomer(offersUrl(st.hiddenProduct.id,st.address.id));
 assert.equal(hidden.status,404,JSON.stringify(hidden.body));
});

test('no token is 401',async()=>{
 const res=await api.get(offersUrl(st.product.id,st.address.id));
 assert.equal(res.status,401,JSON.stringify(res.body));
});

test('cursor bound to address+product; mismatch is 400',async()=>{
 const bound=(addressId,productId)=>Buffer.from(JSON.stringify(
  {addressId,productId,id:st.listing.id})).toString('base64url');
 for(const cursor of [bound(st.wrongPin.id,st.product.id),
   bound(st.address.id,st.emptyProduct.id),'not-a-cursor']){
  const res=await asCustomer(offersUrl(st.product.id,st.address.id,cursor));
  assert.equal(res.status,400,JSON.stringify(res.body));
  assert.equal(res.body.error.code,'INVALID_CURSOR');
 }
 // A correctly bound cursor pages past the only offer.
 const ok=await asCustomer(offersUrl(st.product.id,st.address.id,
  bound(st.address.id,st.product.id)));
 assert.equal(ok.status,200,JSON.stringify(ok.body));
 assert.deepEqual(ok.body.data.items,[]);
});

test('privacy: no contact phone, legal name, or stock quantity',async()=>{
 assert.ok(st.happyBody,'happy path ran first');
 const text=JSON.stringify(st.happyBody);
 assert.ok(!text.includes('+919123456789'),'supplier phone leaked');
 assert.ok(!text.includes('9123456789'),'supplier phone leaked');
 assert.ok(!text.includes('Offers Legal Secret'),'legal name leaked');
 const offer=st.happyBody.data.items[0];
 for(const key of ['contactPhone','phone','legalName','onHandQty',
   'reservedQty','stockQty','availableQty','balances'])
  assert.ok(!(key in offer),key+' must not be exposed');
});

test('family optionCount counts only address-eligible siblings; wildcard search is literal; free-above carried',async()=>{
 const family=await db.productFamily.create({data:{code:'OF-'+id(),
  name:'Offers Family',categoryId:st.category.id,active:true}});
 const mk=async label=>{
  const product=await db.product.create({data:{
   code:'OF'+id().replaceAll('-','').slice(0,12).toUpperCase(),
   categoryId:st.category.id,familyId:family.id,optionKey:label,
   optionLabel:label,name:'Offers Family Cement '+label,active:true}});
 await approveProductPhoto(db,product.id);
  const listing=await db.supplierListing.create({data:{
   supplierId:st.supplier.id,productId:product.id,
   sku:'OF-'+id().replaceAll('-','').slice(0,14),unitCode:'BAG',
   packSize:qty('1'),minOrderQty:qty('1'),stepQty:qty('1'),
   unitPrice:qty('100'),status:'APPROVED',active:true,publishedAt:new Date()}});
  const balance=await db.inventoryBalance.create({data:{listingId:listing.id,
   warehouseId:st.warehouse.id,onHandQty:qty('50'),reservedQty:qty('0')}});
  return {product,listing,balance};
 };
 const a=await mk('50kg'),b=await mk('25kg');
 const catalog=async search=>asCustomer('/api/v2/me/catalog/products?addressId='+
  st.address.id+'&search='+encodeURIComponent(search));
 const both=await catalog('Offers Family Cement');
 assert.equal(both.status,200,JSON.stringify(both.body));
 for(const x of [a,b]){
  const card=both.body.data.items.find(i=>i.id===x.product.id);
  assert.ok(card,'family card present');
  assert.equal(card.optionCount,2);
  assert.equal(card.canAdd,false,'ADD must not bypass family option choice');
  assert.equal(card.requiresOfferSelection,true);
 }
 // Sibling out of stock at this address: sole eligible option may ADD.
 await db.inventoryBalance.update({where:{id:b.balance.id},
  data:{onHandQty:qty('0')}});
 const sole=await catalog('Offers Family Cement');
 const cardA=sole.body.data.items.find(i=>i.id===a.product.id);
 assert.ok(cardA);
 assert.equal(cardA.optionCount,1);
 assert.equal(cardA.canAdd,true);
 assert.ok(!sole.body.data.items.some(i=>i.id===b.product.id));
 await db.inventoryBalance.update({where:{id:b.balance.id},
  data:{onHandQty:qty('50')}});
 // ILIKE wildcards are literal: no product name/code/brand contains them.
 for(const search of ['%','_','Offers%Family']){
  const res=await catalog(search);
  assert.equal(res.status,200,JSON.stringify(res.body));
  assert.deepEqual(res.body.data.items,[],'search '+search+' matched as pattern');
 }
 // Free-above from the same chosen (cheapest flat) rate as fee/minimum.
 await db.supplierDeliveryRate.updateMany({
  where:{supplierId:st.supplier.id,areaId:st.area.id,baseFeePaise:5000n},
  data:{freeAbovePaise:100000n}});
 const scoped=await asCustomer('/api/v2/me/catalog/products?addressId='+
  st.address.id+'&supplierId='+st.supplier.id);
 const card=scoped.body.data.items.find(x=>x.id===st.product.id);
 assert.equal(card.eligibleOffers[0].deliveryFeePaise,'5500');
 assert.equal(card.eligibleOffers[0].minimumPaise,'50000');
 assert.equal(card.eligibleOffers[0].freeAbovePaise,'100000');
 const offers=await asCustomer(offersUrl(st.product.id,st.address.id));
 assert.equal(offers.body.data.items[0].freeAbovePaise,'100000');
});

test('nearby excludes closed and freight-only suppliers, same as address catalog',async()=>{
 const nearby=async()=>asCustomer('/api/v2/me/catalog/nearby-suppliers?addressId='+
  st.address.id);
 const open=await nearby();
 assert.equal(open.status,200,JSON.stringify(open.body));
 const row=open.body.data.items.find(x=>x.id===st.supplier.id);
 assert.ok(row,'open flat supplier listed nearby');
 assert.equal(row.deliveryMode,'FLAT');
 assert.equal(row.storeStatus,'OPEN');
 assert.equal(row.stockStatus,'SUFFICIENT');
 assert.equal(row.minimumPaise,'50000');
 assert.equal(row.freeAbovePaise,'100000');
 let revision=1000;
 const schedule=async weeklyHours=>{
  const draft=await db.supplierOperatingSchedule.create({data:{
   supplierId:st.supplier.id,revision:++revision,
   timezone:'Asia/Kolkata',weeklyHours,exceptions:{}}});
  await db.supplierOperatingSchedule.update({where:{id:draft.id},data:{
   reviewStatus:'APPROVED',reviewedByUserId:users.reviewer.id,
   reviewedAt:new Date(),effectiveFrom:new Date()}});
 };
 await schedule(Array.from({length:7},()=>[]));
 assert.ok(!(await nearby()).body.data.items.some(x=>x.id===st.supplier.id),
  'closed supplier must not be nearby-serviceable');
 const closedCatalog=await asCustomer('/api/v2/me/catalog/products?addressId='+
  st.address.id+'&supplierId='+st.supplier.id);
 assert.deepEqual(closedCatalog.body.data.items,[]);
 await schedule(Array.from({length:7},()=>[[0,1440]]));
 assert.ok((await nearby()).body.data.items.some(x=>x.id===st.supplier.id));
 // Freight-only: every rate becomes per-km, no flat rate remains.
 await db.supplierDeliveryRate.updateMany({
  where:{supplierId:st.supplier.id,areaId:st.area.id},
  data:{perKmPaise:100n}});
 assert.ok(!(await nearby()).body.data.items.some(x=>x.id===st.supplier.id),
  'freight-quote supplier must not be nearby-serviceable');
 const freightCatalog=await asCustomer('/api/v2/me/catalog/products?addressId='+
  st.address.id+'&supplierId='+st.supplier.id);
 assert.deepEqual(freightCatalog.body.data.items,[]);
});
