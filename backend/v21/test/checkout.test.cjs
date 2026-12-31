'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {PrismaClient,Prisma}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {ApiError}=require('../dist/errors.js');
const {recoverExpiredOrders}=require('../dist/order-service.js');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const id=()=>randomUUID(),subject=()=> 'user_'+id().replaceAll('-',''),key=()=> 'checkout_'+id().replaceAll('-','');
const tokens={},state={};
const app=createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),
 log:()=>{},identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Unauthorized.');
  return {subject:tokens[token],sessionId:'sess_test12345678'};
 }}});
const http=request(app);
function send(method,url,token,body,k){
 let req=http[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 if(k)req=req.set('Idempotency-Key',k);
 return body===undefined?req:req.send(body);
}
const qty=(quantity,expectedVersion,addressId)=>({quantity,expectedVersion,addressId:addressId??state.address.id});
const accepted=new Map();
const previewOnly=async(token,version,promo=null,addressId=state.address.id,dailyDealIds=[])=>{
 const data={addressId,expectedCartVersion:version,...(promo?{promotionCode:promo}:{}),...(dailyDealIds.length?{dailyDealIds}:{})};
 return send('post','/api/v2/checkouts',token,data,key());
};
const deliveryPath=(supplierId,quoteId)=>'/api/v2/suppliers/'+supplierId+'/checkout-delivery/'+quoteId;
const deliveryWindow=()=>({deliveryFrom:new Date(Date.now()+3600000).toISOString(),deliveryUntil:new Date(Date.now()+7200000).toISOString()});
const sellerFor=supplierId=>supplierId===state.supplierA.id?'deliveryA':'deliveryB';
const confirmQuote=async(q)=>{const ids=[];for(const s of q.body.data.breakdown.suppliers){const result=await send('post',deliveryPath(s.supplierId,q.body.data.id)+'/confirm',sellerFor(s.supplierId),deliveryWindow());assert.equal(result.status,201,JSON.stringify(result.body));ids.push(result.body.data.id);}accepted.set(q.body.data.id,ids);return ids;};
const createQuote=async(...args)=>{const q=await previewOnly(...args);if(q.status===201)await confirmQuote(q);return q;};
const place=async(token,quoteId,k=key())=>send('post','/api/v2/checkouts/'+quoteId+'/place',token,{clientRequestId:key(),deliveryConfirmationIds:accepted.get(quoteId)??[]},k);
async function schedule(supplier,closed=false){
 const latest=await db.supplierOperatingSchedule.findFirst({where:{supplierId:supplier.id},orderBy:{revision:'desc'}});
 const s=await db.supplierOperatingSchedule.create({data:{supplierId:supplier.id,revision:(latest?.revision??0)+1,timezone:'Asia/Kolkata',weeklyHours:Array.from({length:7},()=>closed?[]:[[0,1440]]),exceptions:{}}});
 const at=new Date();return db.supplierOperatingSchedule.update({where:{id:s.id},data:{reviewStatus:'APPROVED',reviewedByUserId:state.hoursAdmin.id,reviewedAt:at,effectiveFrom:at}});
}
const cart=async(token)=> (await send('get','/api/v2/cart',token)).body.data;
const add=async(token,listingId,value)=>
 send('put','/api/v2/cart/lines/'+listingId,token,qty(value,(await cart(token)).version,token==='otherCustomer'?state.otherAddress.id:state.address.id));

test('fixture: two suppliers, delivery zones, customer address, priced listings and warehouse stock',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.commission.v1'},
  create:{key:'marketplace.commission.v1',value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}},
  update:{value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:500}}});
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}}});
 for(const name of ['customer','otherCustomer']){
  const user=await db.user.create({data:{clerkUserId:subject(),displayName:'Checkout '+name}});
  state[name]=user;tokens[name]=user.clerkUserId;
 }
 const supplierA=await db.supplier.create({data:{
  slug:'cart-a-'+id(),legalName:'Build Materials A',displayName:'Supplier A',approval:'APPROVED',
  gstin:'36ABCDE'+String(Math.floor(1000+Math.random()*9000))+'F1Z'+String(Math.floor(Math.random()*10)),gstRegistration:'REGULAR',verifiedAt:new Date()
 }});
 const supplierB=await db.supplier.create({data:{
  slug:'cart-b-'+id(),legalName:'Build Materials B',displayName:'Supplier B',approval:'APPROVED'
 }});
 state.supplierA=supplierA;state.supplierB=supplierB;
 state.hoursAdmin=await db.user.create({data:{displayName:'Hours reviewer'}});
 await db.adminMembership.create({data:{userId:state.hoursAdmin.id,role:'OPERATIONS',active:true}});
 for(const [supplier,who] of [[supplierA,'deliveryA'],[supplierB,'deliveryB']]){
  const actor=await db.user.create({data:{clerkUserId:subject(),displayName:who}});tokens[who]=actor.clerkUserId;
  await db.supplierMember.create({data:{userId:actor.id,supplierId:supplier.id,role:'FULFILLMENT',active:true}});
  await schedule(supplier);
 }
 const category=await db.category.create({data:{slug:'cart-'+id(),name:'Cart Test Materials',active:true}});
 const city=await db.city.create({data:{code:'CT'+id().slice(0,14).toUpperCase(),name:'Hyderabad Checkout',stateCode:'TG',active:true}});
 const area=await db.serviceArea.create({data:{cityId:city.id,name:'Main delivery sector',
  postalCodes:['500001'],active:true}});
 for(const [supplier,base] of [[supplierA,1000n],[supplierB,2500n]]){
  await db.supplierServiceArea.create({data:{
   supplierId:supplier.id,areaId:area.id,active:true,minimumPaise:1000n
  }});
  await db.supplierDeliveryRate.create({data:{
   supplierId:supplier.id,areaId:area.id,active:true,
   baseFeePaise:base,handlingFeePaise:0n,effectiveFrom:new Date(Date.now()-60000)
  }});
 }
 state.address=await db.address.create({data:{
  userId:state.customer.id,cityId:city.id,label:'Construction site',
  recipientName:'Customer',phoneE164:'+919876543210',line1:'Plot 1',
  locality:'Hyderabad',postalCode:'500001'
 }});
 state.otherAddress=await db.address.create({data:{
  userId:state.otherCustomer.id,cityId:city.id,label:'Other site',
  recipientName:'Other Customer',phoneE164:'+919876543211',line1:'Plot 2',
  locality:'Hyderabad',postalCode:'500001'
 }});
 const productA=await db.product.create({data:{
  code:'CA'+id().slice(0,14).toUpperCase(),categoryId:category.id,name:'Cement Bag',active:true,hsnCode:'2523'
 }});
 const productB=await db.product.create({data:{
  code:'CB'+id().slice(0,14).toUpperCase(),categoryId:category.id,name:'Coarse Sand Bag',active:true,hsnCode:'2505'
 }});
 await approveProductPhoto(db,productA.id);await approveProductPhoto(db,productB.id);
 state.listingA=await db.supplierListing.create({data:{
  supplierId:supplierA.id,productId:productA.id,
  sku:'CA'+id().slice(0,14).toUpperCase(),unitCode:'BAG',
  status:'APPROVED',active:true,publishedAt:new Date(),
  unitPrice:new Prisma.Decimal('118.0000'),taxRateBps:1800,taxInclusive:true
 }});
 state.listingB=await db.supplierListing.create({data:{
  supplierId:supplierB.id,productId:productB.id,
  sku:'CB'+id().slice(0,14).toUpperCase(),unitCode:'BAG',
  status:'APPROVED',active:true,publishedAt:new Date(),
  unitPrice:new Prisma.Decimal('50.0000'),taxRateBps:0,taxInclusive:false
 }});
 for(const [supplier,listing] of [[supplierA,state.listingA],[supplierB,state.listingB]]){
  const warehouse=await db.warehouse.create({data:{
   supplierId:supplier.id,code:'MAIN',name:'Main warehouse',active:true
  }});
  await db.inventoryBalance.create({data:{
   listingId:listing.id,warehouseId:warehouse.id,onHandQty:new Prisma.Decimal('10.000')
  }});
 }
 assert.equal((await send('get','/api/v2/cart',null)).status,401);
});

test('cart versions prevent overwrites and reject foreign/unpublished listings and floats',async()=>{
 const first=await send('put','/api/v2/cart/lines/'+state.listingA.id,'customer',qty('2.000',0));
 assert.equal(first.status,200,JSON.stringify(first.body));
 assert.equal(first.body.data.version,1);
 const second=await send('put','/api/v2/cart/lines/'+state.listingB.id,'customer',qty('3.000',1));
 assert.equal(second.status,200,JSON.stringify(second.body));
 assert.equal(second.body.data.version,2);
 assert.equal(second.body.data.items.length,2);
 assert.equal((await send('put','/api/v2/cart/lines/'+state.listingA.id,'customer',qty('3.000',1))).status,409);
 assert.equal((await send('put','/api/v2/cart/lines/'+state.listingA.id,'customer',qty(2,2))).status,400);
 assert.equal((await cart('otherCustomer')).items.length,0);
 assert.equal((await send('post','/api/v2/cart/clear','otherCustomer',{expectedVersion:0})).status,200);
});

test('server quote calculates tax-inclusive price and two independent freight fees',async()=>{
 assert.equal((await send('post','/api/v2/checkouts','customer',{
  addressId:state.otherAddress.id,expectedCartVersion:2
 },key())).status,404);
 assert.equal((await send('post','/api/v2/checkouts','customer',{
  addressId:state.address.id,expectedCartVersion:1
 },key())).status,409);
 const q=await createQuote('customer',2);
 assert.equal(q.status,201,JSON.stringify(q.body));
 const p=q.body.data;
 state.firstQuoteId=p.id;
 assert.equal(p.subtotalPaise,'35000'); // (2 × 118 inclusive of 18%) = 200, plus 150
 assert.equal(p.taxPaise,'3600');
 assert.equal(p.deliveryPaise,'3500');
 assert.equal(p.discountPaise,'0');
 assert.equal(p.totalPaise,'42100');
 assert.equal(p.breakdown.suppliers.length,2);
 assert.equal(p.breakdown.items.length,2);
 assert.equal((await send('get','/api/v2/checkouts/'+p.id,'otherCustomer')).status,404);
 assert.equal((await send('get','/api/v2/checkouts/'+p.id,'customer')).status,200);
 assert.equal((await send('post','/api/v2/checkouts/'+p.id+'/place','customer',{
  clientRequestId:'with-no-key-0001'
 })).status,428);
});

test('a pricing or cart change invalidates old checkout quotes before any order is created',async()=>{
 await db.supplierListing.update({where:{id:state.listingA.id},data:{
  unitPrice:new Prisma.Decimal('119.0000'),version:{increment:1}
 }});
 const attempted=await place('customer',state.firstQuoteId);
 assert.equal(attempted.status,409,JSON.stringify(attempted.body));
 assert.equal(attempted.body.error.code,'CHECKOUT_CHANGED');
 assert.equal(await db.purchaseOrder.count({where:{customerId:state.customer.id}}),0);
 await db.supplierListing.update({where:{id:state.listingA.id},data:{
  unitPrice:new Prisma.Decimal('118.0000'),version:{increment:1}
 }});
 const stale=await createQuote('customer',2);
 assert.equal(stale.status,201);
 const extra=await send('put','/api/v2/cart/lines/'+state.listingA.id,'customer',qty('3.000',2));
 assert.equal(extra.status,200);
 assert.equal((await place('customer',stale.body.data.id)).status,409);
 const restored=await send('put','/api/v2/cart/lines/'+state.listingA.id,'customer',qty('2.000',3));
 assert.equal(restored.status,200);
});

test('multi-supplier order placement is atomic, repeat-safe and never assumes payment succeeded',async()=>{
 const quote=await createQuote('customer',4);
 assert.equal(quote.status,201,JSON.stringify(quote.body));
 const command={clientRequestId:'client_'+id().replaceAll('-',''),deliveryConfirmationIds:accepted.get(quote.body.data.id)};
 const idem=key();
 const placed=await send('post','/api/v2/checkouts/'+quote.body.data.id+'/place','customer',command,idem);
 assert.equal(placed.status,201,JSON.stringify(placed.body));
 const order=placed.body.data;
 assert.equal(order.suppliers.length,2);
 assert.equal(order.status,'PLACED');
 assert.equal(order.paymentStatus,'NOT_STARTED');
 assert.equal(order.totalPaise,'42100');
 assert(order.reservationExpiresAt);
 state.firstOrderId=order.id;
 const feeRows=await db.supplierOrder.findMany({where:{purchaseOrderId:order.id}});
 assert.equal(feeRows.length,2);
 assert(feeRows.every(row=>row.platformFeePaise>0n),'All supplier orders must snapshot a nonzero configured commission');
 const retry=await send('post','/api/v2/checkouts/'+quote.body.data.id+'/place','customer',command,idem);
 assert.equal(retry.status,200,JSON.stringify(retry.body));
 assert.equal(retry.body.replayed,true);
 assert.equal(retry.body.data.id,order.id);
 const duplicate=await send('post','/api/v2/checkouts/'+quote.body.data.id+'/place','customer',command,key());
 assert.equal(duplicate.status,409);
 assert.equal((await send('get','/api/v2/orders/'+order.id,'otherCustomer')).status,404);
 assert.equal((await send('get','/api/v2/orders','otherCustomer')).body.data.items.length,0);
 assert.equal((await send('get','/api/v2/orders','customer')).body.data.items.length,1);
 assert.equal((await cart('customer')).items.length,0);
 const holds=await db.inventoryReservation.findMany({where:{
  orderItem:{supplierOrder:{purchaseOrderId:order.id}}
 }});
 assert.equal(holds.length,2);
 assert(holds.every(x=>x.state==='HELD'));
 const firstBalance=await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingA.id}});
 assert.equal(firstBalance.onHandQty.toString(),'10');
 assert.equal(firstBalance.reservedQty.toString(),'2');
 assert.equal(await db.paymentAttempt.count({where:{purchaseOrderId:order.id}}),0);
 const line=await db.supplierOrderItem.findFirstOrThrow({where:{listingId:state.listingA.id,
  supplierOrder:{purchaseOrderId:order.id}}});
 assert.equal(line.cgstPaise.toString(),'1800');
 assert.equal(line.sgstPaise.toString(),'1800');
 assert.equal(line.igstPaise.toString(),'0');
});

test('customer cancellation releases all supplier holds and cannot be repeated incorrectly',async()=>{
 assert.equal((await send('post','/api/v2/orders/'+state.firstOrderId+'/cancel','otherCustomer',{})).status,404);
 const c=await send('post','/api/v2/orders/'+state.firstOrderId+'/cancel','customer',{});
 assert.equal(c.status,200,JSON.stringify(c.body));
 assert.equal(c.body.data.state,'CANCELLED');
 assert.equal((await send('post','/api/v2/orders/'+state.firstOrderId+'/cancel','customer',{})).body.data.replayed,true);
 const holds=await db.inventoryReservation.findMany({where:{
  orderItem:{supplierOrder:{purchaseOrderId:state.firstOrderId}}
 }});
 assert(holds.every(h=>h.state==='RELEASED'));
 const balance=await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingA.id}});
 assert.equal(balance.reservedQty.toString(),'0');
 assert.equal((await db.supplierOrder.count({where:{
  purchaseOrderId:state.firstOrderId,status:'CANCELLED'
 }})),2);
});

const promoWindow=()=>({
 startsAt:new Date(Date.now()-60000).toISOString().replace(/\.[0-9]{3}Z$/,'Z'),
 endsAt:new Date(Date.now()+4*86400000).toISOString().replace(/\.[0-9]{3}Z$/,'Z')
});
test('free-delivery coupon discounts freight, never alters taxable goods prices',async()=>{
 const current=await cart('customer');
 await send('put','/api/v2/cart/lines/'+state.listingA.id,'customer',qty('2.000',current.version));
 await add('customer',state.listingB.id,'3.000');
 // Promotion creation is admin-only; use a server fixture here.
 const coupon=await db.promotion.create({data:{
  code:'SHIP'+id().slice(0,12).toUpperCase(),title:'Free construction freight',
  type:'FREE_DELIVERY',active:true,...promoWindow()
 }});
 const q=await createQuote('customer',(await cart('customer')).version,coupon.code);
 assert.equal(q.status,201,JSON.stringify(q.body));
 assert.equal(q.body.data.deliveryPaise,'0');
 assert.equal(q.body.data.discountPaise,'0');
 assert.equal(q.body.data.taxPaise,'3600');
 assert.equal(q.body.data.totalPaise,'38600');
 assert.equal(q.body.data.breakdown.promotionAmountPaise,'3500');
 const order=await place('customer',q.body.data.id);
 assert.equal(order.status,201,JSON.stringify(order.body));
 assert.equal(order.body.data.deliveryPaise,'0');
 assert.equal(order.body.data.discountPaise,'0');
 state.couponOrderId=order.body.data.id;
 const redemption=await db.promotionRedemption.findUniqueOrThrow({where:{orderId:state.couponOrderId}});
 assert.equal(redemption.amountPaise.toString(),'3500');
 assert.equal((await send('post','/api/v2/orders/'+state.couponOrderId+'/cancel','customer',{})).status,200);
 assert.equal(await db.promotionRedemption.count({where:{orderId:state.couponOrderId}}),0);
});

test('all-or-nothing order fails if one supplier loses stock after quote',async()=>{
 const old=(await cart('customer')).version;
 await send('put','/api/v2/cart/lines/'+state.listingA.id,'customer',qty('2.000',old));
 await add('customer',state.listingB.id,'3.000');
 const q=await createQuote('customer',(await cart('customer')).version);
 assert.equal(q.status,201);
 const before=await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingB.id}});
 await db.inventoryBalance.update({where:{id:before.id},data:{
  onHandQty:new Prisma.Decimal('1.000'),version:{increment:1}
 }});
 const priorOrders=await db.purchaseOrder.count({where:{customerId:state.customer.id}});
 const denied=await place('customer',q.body.data.id);
 assert.equal(denied.status,409);
 assert.equal(denied.body.error.code,'INSUFFICIENT_AVAILABLE_STOCK');
 assert.equal(await db.purchaseOrder.count({where:{customerId:state.customer.id}}),priorOrders);
 assert.equal((await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingA.id}}))
  .reservedQty.toString(),'0');
 await db.inventoryBalance.update({where:{id:before.id},data:{
  onHandQty:new Prisma.Decimal('10.000'),version:{increment:1}
 }});
});

test('concurrent customers cannot oversell one listing even with independently valid quotes',async()=>{
 const existing=(await cart('customer'));
 await send('post','/api/v2/cart/clear','customer',{expectedVersion:existing.version});
 await add('customer',state.listingA.id,'8.000');
 await add('otherCustomer',state.listingA.id,'8.000');
 const a=await createQuote('customer',(await cart('customer')).version);
 const b=await createQuote('otherCustomer',(await cart('otherCustomer')).version,null,state.otherAddress.id);
 assert.equal(a.status,201,JSON.stringify(a.body));
 assert.equal(b.status,201,JSON.stringify(b.body));
 const [one,two]=await Promise.allSettled([
  place('customer',a.body.data.id),
  place('otherCustomer',b.body.data.id)
 ]);
 const results=[one,two].map(x=>x.status==='fulfilled'?x.value:null);
 assert.equal(results.filter(x=>x&&x.status===201).length,1,JSON.stringify(results.map(x=>x?.body?.error||x?.status)));
 assert.equal(results.filter(x=>x&&x.status!==201).length,1);
 const balance=await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingA.id}});
 assert(balance.reservedQty.lte(balance.onHandQty));
 assert.equal(balance.reservedQty.toString(),'8');
 state.winningOrderId=results.find(x=>x?.status===201).body.data.id;
});

test('expired unpaid holds are recovered without a separate background service',async()=>{
 const reservations=await db.inventoryReservation.findMany({where:{
  orderItem:{supplierOrder:{purchaseOrderId:state.winningOrderId}},state:'HELD'
 }});
 assert(reservations.length>0);
 await db.inventoryReservation.updateMany({where:{id:{in:reservations.map(x=>x.id)}},
  data:{expiresAt:new Date(Date.now()-60000)}
 });
 const before=await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingA.id}});
 assert.equal(before.reservedQty.toString(),'8');
 const recovered=await recoverExpiredOrders(db,10);
 assert(recovered.reclaimed>=1);
 const after=await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingA.id}});
 assert.equal(after.reservedQty.toString(),'0');
 const order=await db.purchaseOrder.findUniqueOrThrow({where:{id:state.winningOrderId}});
 assert.equal(order.status,'CANCELLED');
 assert.equal(await db.purchaseOrder.count({where:{status:'PLACED',
  supplierOrders:{some:{items:{some:{reservations:{some:{state:'EXPIRED'}}}}}}
 }}),0);
});

test('opposite cart line order uses deterministic stock locks, no PostgreSQL deadlock',async()=>{
 const reset=async who=>{
  const value=await cart(who);
  const response=await send('post','/api/v2/cart/clear',who,{expectedVersion:value.version});
  assert.equal(response.status,200,JSON.stringify(response.body));
 };
 await reset('customer');await reset('otherCustomer');
 // Two buyers select the same stock in opposite visual/cart order.
 assert.equal((await add('customer',state.listingA.id,'2.000')).status,200);
 assert.equal((await add('customer',state.listingB.id,'2.000')).status,200);
 assert.equal((await add('otherCustomer',state.listingB.id,'2.000')).status,200);
 assert.equal((await add('otherCustomer',state.listingA.id,'2.000')).status,200);
 const a=await createQuote('customer',(await cart('customer')).version);
 const b=await createQuote('otherCustomer',(await cart('otherCustomer')).version,
  null,state.otherAddress.id);
 assert.equal(a.status,201,JSON.stringify(a.body));
 assert.equal(b.status,201,JSON.stringify(b.body));
 const attempts=await Promise.allSettled([
  place('customer',a.body.data.id),
  place('otherCustomer',b.body.data.id)
 ]);
 assert(attempts.every(result=>result.status==='fulfilled'),JSON.stringify(attempts));
 for(const result of attempts){
  assert.equal(result.value.status,201,JSON.stringify(result.value.body));
  assert.equal(result.value.body.data.suppliers.length,2);
 }
 const balances=await db.inventoryBalance.findMany({where:{
  listingId:{in:[state.listingA.id,state.listingB.id]}
 }});
 assert.equal(balances.length,2);
 for(const balance of balances){
  assert.equal(balance.reservedQty.toString(),'4');
  assert(balance.reservedQty.lte(balance.onHandQty));
 }
});

test('daily deals enforce exact quote and order price, stock, scoped coverage, limits, concurrent placement and cancellation',async()=>{
 for(const who of ['customer','otherCustomer']){
  const pending=await db.purchaseOrder.findMany({where:{customerId:state[who].id,status:'PLACED'}});
  for(const p of pending)assert.equal((await send('post','/api/v2/orders/'+p.id+'/cancel',who,{})).status,200);
  await send('post','/api/v2/cart/clear',who,{expectedVersion:(await cart(who)).version});
  assert.equal((await add(who,state.listingB.id,'2')).status,200);
 }
 const admin=await db.user.create({data:{displayName:'Deal reviewer'}});
 await db.adminMembership.create({data:{userId:admin.id,role:'OPERATIONS',active:true}});
 const now=Date.now(),day=86400000,offset=330*60000,start=Math.floor((now+offset)/day)*day-offset;

 const rate=await db.supplierDeliveryRate.findFirstOrThrow({where:{supplierId:state.supplierB.id}});
 const actor=await db.user.update({where:{id:admin.id},data:{clerkUserId:subject()}});tokens.dealAdmin=actor.clerkUserId;
 const route='/api/v2/admin/home/deals',home='/api/v2/me/home/deals?addressId=';
 const feed=async(who)=>{const r=await send('get',home+(who==='customer'?state.address.id:state.otherAddress.id),who);assert.equal(r.status,200,JSON.stringify(r.body));return r.body.data.items;};
 const body={listingId:state.listingB.id,areaId:rate.areaId,dealPrice:'40',maxOrderQty:'2',globalQtyLimit:'3',perCustomerQtyLimit:'2',startsAt:new Date(start).toISOString(),endsAt:new Date(start+day).toISOString()};
 assert.deepEqual(await feed('customer'),[]);
 assert.equal((await send('post',route,'customer',body)).status,403);
 assert.equal((await send('post',route,'deliveryB',body)).status,403);
 assert.equal((await send('post',route,'dealAdmin',{...body,referencePrice:'999'})).status,400);
 assert.equal((await send('post',route,'dealAdmin',{...body,dealPrice:'50'})).status,422);
 assert.equal((await send('post',route,'dealAdmin',{...body,endsAt:new Date(start+day+1).toISOString()})).status,400);
 const draft=await send('post',route,'dealAdmin',body);assert.equal(draft.status,201,JSON.stringify(draft.body));assert.equal(draft.body.data.referencePrice,'50');assert.deepEqual(await feed('customer'),[]);
 const approve={expectedUpdatedAt:draft.body.data.updatedAt,decision:'APPROVED'};
 assert.equal((await send('patch',route+'/'+draft.body.data.id,'customer',approve)).status,403);
 const approved=await send('patch',route+'/'+draft.body.data.id,'dealAdmin',approve);assert.equal(approved.status,200,JSON.stringify(approved.body));
 const deal=await db.listingDailyDeal.findUniqueOrThrow({where:{id:approved.body.data.id}});
 const items=await feed('customer');assert.equal(items.length,1);const card=items[0];assert.equal(card.dailyDealId,deal.id);assert.equal(card.listingId,state.listingB.id);assert.equal(card.dealPrice,'40');assert.equal(card.referencePrice,'50');assert.equal(card.globalRemaining,'3');assert.equal(card.customerRemaining,'2');assert.equal(card.maxOrderQty,'2');assert.equal(card.canAdd,true);assert.equal(card.discountPercent,20);
 assert.equal((await send('get',home+state.otherAddress.id,'customer')).status,404);
 assert.equal((await send('get',route,'customer')).status,403);
 assert.equal((await send('get',route+'?status=APPROVED','dealAdmin')).body.data.items.some(x=>x.id===deal.id),true);
 const {dailyDealFeed}=require('../dist/daily-deals');
 const at=async(ms)=>dailyDealFeed(db,state.customer.id,state.address.id,rate.areaId,undefined,10,new Date(ms));
 assert.deepEqual((await at(start-1)).items,[]);assert.deepEqual((await at(start+day)).items,[]);
 assert.equal((await at(deal.reviewedAt.getTime())).items[0].dailyDealId,deal.id);
 await db.supplierListing.update({where:{id:state.listingB.id},data:{unitPrice:'51'}});assert.deepEqual(await feed('customer'),[]);
 await db.supplierListing.update({where:{id:state.listingB.id},data:{unitPrice:'50'}});
 await db.supplierDeliveryRate.update({where:{id:rate.id},data:{perKmPaise:100n}});assert.deepEqual(await feed('customer'),[]);
 await db.supplierDeliveryRate.update({where:{id:rate.id},data:{perKmPaise:0n}});
 const bal=await db.inventoryBalance.findFirstOrThrow({where:{listingId:state.listingB.id}});
 await db.inventoryBalance.update({where:{id:bal.id},data:{onHandQty:bal.reservedQty}});assert.deepEqual(await feed('customer'),[]);
 await db.inventoryBalance.update({where:{id:bal.id},data:{onHandQty:bal.onHandQty}});
 await db.supplierServiceArea.update({where:{supplierId_areaId:{supplierId:state.supplierB.id,areaId:rate.areaId}},data:{active:false}});assert.deepEqual(await feed('customer'),[]);
 await db.supplierServiceArea.update({where:{supplierId_areaId:{supplierId:state.supplierB.id,areaId:rate.areaId}},data:{active:true}});
 assert.equal((await feed('customer'))[0].listingId,card.listingId);
 const quote=who=>cart(who).then(c=>createQuote(who,c.version,null,who==='customer'?state.address.id:state.otherAddress.id,[deal.id]));
 assert.equal((await add('customer',state.listingB.id,'3')).status,200);
 const over=await quote('customer');assert.equal(over.status,422);assert.equal(over.body.error.code,'DEAL_ORDER_LIMIT');
 assert.equal((await add('customer',state.listingB.id,'2')).status,200);
 const stacked=await createQuote('customer',(await cart('customer')).version,'ANYCOUPON',state.address.id,[deal.id]);assert.equal(stacked.status,422);
 const qa=await quote('customer'),qb=await quote('otherCustomer');
 for(const q of [qa,qb]){assert.equal(q.status,201,JSON.stringify(q.body));assert.equal(q.body.data.breakdown.items[0].dailyDealId,deal.id);assert.equal(q.body.data.breakdown.items[0].unitPrice,'40');assert.equal(q.body.data.totalPaise,'10500');}
 await schedule(state.supplierB,true);
 assert.deepEqual(await feed('customer'),[]);
 const closed=await place('customer',qa.body.data.id);assert.equal(closed.status,409);assert.equal(closed.body.error.code,'STORE_CLOSED');
 assert.equal((await cart('customer')).items.length,1);
 await schedule(state.supplierB);
 const noDelivery=await send('post','/api/v2/checkouts/'+qa.body.data.id+'/place','customer',{clientRequestId:key()},key());
 assert.equal(noDelivery.status,409);assert.equal(noDelivery.body.error.code,'DELIVERY_CONFIRMATION_REQUIRED');
 const attempts=await Promise.all([place('customer',qa.body.data.id),place('otherCustomer',qb.body.data.id)]);
 assert.equal(attempts.filter(x=>x.status===201).length,1,JSON.stringify(attempts.map(x=>x.body)));
 const winner=attempts[0].status===201?'customer':'otherCustomer',loser=winner==='customer'?'otherCustomer':'customer';
 const won=attempts.find(x=>x.status===201).body.data;assert.equal(won.suppliers[0].items[0].dailyDealId,deal.id);assert(won.suppliers[0].deliveryConfirmationSnapshot.deliveryUntil);
 assert.deepEqual(await feed(winner),[]);
 const remaining=(await feed(loser))[0];assert.equal(remaining.globalRemaining,'1');assert.equal(remaining.maxOrderQty,'1');
 const failed=attempts.find(x=>x.status!==201);assert.equal(failed.status,409);assert.equal(failed.body.error.code,'DEAL_GLOBAL_LIMIT');
 assert.equal((await add(winner,state.listingB.id,'1')).status,200);
 const per=await quote(winner);assert.equal(per.status,409);assert.equal(per.body.error.code,'DEAL_CUSTOMER_LIMIT');
 assert.equal((await add(loser,state.listingB.id,'1')).status,200);
 const lastQuote=await quote(loser);assert.equal(lastQuote.status,201,JSON.stringify(lastQuote.body));
 const lastOrder=await place(loser,lastQuote.body.data.id);assert.equal(lastOrder.status,201,JSON.stringify(lastOrder.body));
 assert.deepEqual(await feed(loser),[]);assert.deepEqual(await feed(winner),[]);
 assert.equal((await send('post','/api/v2/orders/'+lastOrder.body.data.id+'/cancel',loser,{})).status,200);
 assert.equal((await add(loser,state.listingB.id,'2')).status,200);
 assert.equal((await send('post','/api/v2/orders/'+won.id+'/cancel',winner,{})).status,200);
 const released=await quote(loser);assert.equal(released.status,201,JSON.stringify(released.body));assert.equal((await feed(loser))[0].globalRemaining,'3');
 const revoked=await send('patch',route+'/'+deal.id,'dealAdmin',{decision:'REVOKED',expectedUpdatedAt:approved.body.data.updatedAt});assert.equal(revoked.status,200,JSON.stringify(revoked.body));assert.deepEqual(await feed(loser),[]);
 const stale=await place(loser,released.body.data.id);assert.equal(stale.status,409);assert.equal(stale.body.error.code,'DEAL_UNAVAILABLE');
 const {checkDealWindow}=require('../dist/checkout-deals');
 assert.doesNotThrow(()=>checkDealWindow({...deal,reviewedAt:new Date(start-1)},new Date(start)));
 assert.throws(()=>checkDealWindow(deal,new Date(start+day)),e=>e.code==='DEAL_UNAVAILABLE');
});
test('checkout snapshots the reviewed return terms and invalidates a quote when the current policy is withdrawn',async()=>{
 const stop=new Error('rollback return policy fixture');
 await assert.rejects(db.$transaction(async tx=>{
  await tx.$queryRaw`SELECT pg_advisory_xact_lock(541922,1107)::text AS locked`;
  const admin=await tx.user.create({data:{displayName:'Return policy reviewer'}});
  await tx.adminMembership.create({data:{userId:admin.id,role:'OPERATIONS',active:true}});
  const current=await tx.returnPolicyVersion.findFirst({where:{scopeKey:'PLATFORM'},orderBy:{version:'desc'}});
  const draft=await tx.returnPolicyVersion.create({data:{scope:'PLATFORM',scopeKey:'PLATFORM',version:(current?.version??0)+1,title:'Checkout fixture',returnsAllowed:true,exchangeAllowed:false,windowDays:7,conditions:'Fixture terms',exclusions:'Fixture exclusions',supportInstructions:'Fixture support'}});
  const at=new Date(Date.now()-1000);
  const policy=await tx.returnPolicyVersion.update({where:{id:draft.id},data:{reviewStatus:'APPROVED',reviewedByUserId:admin.id,reviewedAt:at,effectiveFrom:at}});
  const scoped=new Proxy(tx,{get(target,prop){if(prop==='$transaction')return async work=>work(tx);const value=target[prop];return typeof value==='function'?value.bind(target):value;}});
  const api=request(createV21App({db:scoped,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>({subject:tokens[token],sessionId:'sess_checkoutpolicy'})}}));
  const who='customer',h=r=>r.set('Authorization','Bearer '+who);
  const currentCart=await h(api.get('/api/v2/cart'));
  assert.equal((await h(api.post('/api/v2/cart/clear')).send({expectedVersion:currentCart.body.data.version})).status,200);
  const freshCart=await h(api.get('/api/v2/cart'));
  const addLine=()=>h(api.get('/api/v2/cart')).then(c=>h(api.put('/api/v2/cart/lines/'+state.listingB.id)).send({quantity:'1',expectedVersion:c.body.data.version,addressId:state.address.id}));
  assert.equal((await addLine()).status,200);
  const preview=async()=>{const c=await h(api.get('/api/v2/cart'));return h(api.post('/api/v2/checkouts')).set('Idempotency-Key',key()).send({addressId:state.address.id,expectedCartVersion:c.body.data.version});};
  const order=async q=>{const response=await api.post(deliveryPath(state.supplierB.id,q.body.data.id)+'/confirm').set('Authorization','Bearer deliveryB').send(deliveryWindow());assert.equal(response.status,201,JSON.stringify(response.body));return h(api.post('/api/v2/checkouts/'+q.body.data.id+'/place')).set('Idempotency-Key',key()).send({clientRequestId:key(),deliveryConfirmationIds:[response.body.data.id]});};
  const q=await preview();assert.equal(q.status,201,JSON.stringify(q.body));assert.equal(q.body.data.breakdown.items[0].returnTerms.policy.id,policy.id);
  const placed=await order(q);assert.equal(placed.status,201,JSON.stringify(placed.body));
  const line=placed.body.data.suppliers[0].items[0];assert.equal(line.returnPolicyVersionId,policy.id);assert.equal(line.returnPolicySnapshot.windowDays,7);
  assert.equal((await addLine()).status,200);
  const before=await preview();assert.equal(before.status,201);
  await tx.returnPolicyVersion.update({where:{id:policy.id},data:{reviewStatus:'REVOKED',revokedByUserId:admin.id,revokedAt:new Date()}});
  const refused=await order(before);assert.equal(refused.status,409);assert.equal(refused.body.error.code,'CHECKOUT_CHANGED');
  const historical=await h(api.get('/api/v2/orders/'+placed.body.data.id));assert.deepEqual(historical.body.data.suppliers[0].items[0].returnPolicySnapshot,line.returnPolicySnapshot);
  const after=await preview();assert.equal(after.status,201);assert.equal(after.body.data.breakdown.items[0].returnTerms.status,'UNKNOWN');
  throw stop;
 },{timeout:20000}),e=>e===stop);
});

test('ordinary checkout: requires accepted delivery, rejects store closing after cart and quote, keeps cart',async()=>{
 for(const who of ['customer','otherCustomer']){
  const pending=await db.purchaseOrder.findMany({where:{customerId:state[who].id,status:'PLACED'}});
  for(const p of pending)assert.equal((await send('post','/api/v2/orders/'+p.id+'/cancel',who,{})).status,200);
 }
 await send('post','/api/v2/cart/clear','customer',{expectedVersion:(await cart('customer')).version});
 assert.equal((await add('customer',state.listingA.id,'1')).status,200);
 const q=await previewOnly('customer',(await cart('customer')).version);assert.equal(q.status,201,JSON.stringify(q.body));
 const id=q.body.data.id,path=deliveryPath(state.supplierA.id,id);
 const before=await db.purchaseOrder.count({where:{customerId:state.customer.id}});
 const noConfirmation=await place('customer',id);assert.equal(noConfirmation.status,409);assert.equal(noConfirmation.body.error.code,'DELIVERY_CONFIRMATION_REQUIRED');
 assert.equal((await send('post',path+'/confirm','deliveryB',deliveryWindow())).status,404);
 assert.equal((await send('post',path+'/confirm','customer',deliveryWindow())).status,404);
 const queue=await send('get','/api/v2/suppliers/'+state.supplierA.id+'/checkout-delivery','deliveryA');assert.equal(queue.status,200);assert(queue.body.data.items.some(x=>x.quoteId===id));
 await confirmQuote(q);
 const fetched=await send('get','/api/v2/checkouts/'+id,'customer');assert.equal(fetched.body.data.deliveryConfirmations.length,1);
 const withoutAcceptance=await send('post','/api/v2/checkouts/'+id+'/place','customer',{clientRequestId:key()},key());assert.equal(withoutAcceptance.status,409);
 await schedule(state.supplierA,true);
 const denied=await place('customer',id);assert.equal(denied.status,409);assert.equal(denied.body.error.code,'STORE_CLOSED');
 const closedPreview=await previewOnly('customer',(await cart('customer')).version);assert.equal(closedPreview.status,409);assert.equal(closedPreview.body.error.code,'STORE_CLOSED');
 assert.equal(await db.purchaseOrder.count({where:{customerId:state.customer.id}}),before);
 assert.equal((await cart('customer')).items.length,1);
 await schedule(state.supplierA);
 assert.equal((await send('post',path+'/revoke','deliveryA',{})).status,200);
 const revoked=await place('customer',id);assert.equal(revoked.status,409);assert.equal(revoked.body.error.code,'DELIVERY_CONFIRMATION_REQUIRED');
 const fresh=await createQuote('customer',(await cart('customer')).version);assert.equal(fresh.status,201);
 const placed=await place('customer',fresh.body.data.id);assert.equal(placed.status,201,JSON.stringify(placed.body));assert(placed.body.data.suppliers[0].deliveryConfirmationSnapshot.deliveryUntil);
 assert.equal((await cart('customer')).items.length,0);
});

test('daily deal feed uses exact future IST start/end, scoped rate, pagination and immutable reviewed economics',async()=>{
 const {dailyDealFeed}=require('../dist/daily-deals');
 const route='/api/v2/admin/home/deals',day=86400000,offset=330*60000;
 const start=(Math.floor((Date.now()+offset)/day)+1)*day-offset+3600000,endB=start+3600000,endA=start+7200000;
 const rate=await db.supplierDeliveryRate.findFirstOrThrow({where:{supplierId:state.supplierB.id}});
 const base={areaId:rate.areaId,dealPrice:'40',maxOrderQty:'2',startsAt:new Date(start).toISOString(),endsAt:new Date(endB).toISOString()};
 const create=async(body)=>{const d=await send('post',route,'dealAdmin',body);assert.equal(d.status,201,JSON.stringify(d.body));return d.body.data;};
 const review=(row,decision='APPROVED',who='dealAdmin')=>send('patch',route+'/'+row.id,who,{expectedUpdatedAt:row.updatedAt,decision});
 const stale=await create({...base,listingId:state.listingB.id});
 await db.supplierListing.update({where:{id:state.listingB.id},data:{packSize:'2'}});
 assert.equal((await review(stale)).status,409);
 assert.equal((await review(stale,'REJECTED')).status,200);
 await db.supplierListing.update({where:{id:state.listingB.id},data:{packSize:'1'}});
 const b=await create({...base,listingId:state.listingB.id});
 const a=await create({...base,listingId:state.listingA.id,dealPrice:'100',endsAt:new Date(endA).toISOString()});
 for(const row of [a,b]){const r=await review(row);assert.equal(r.status,200,JSON.stringify(r.body));assert.equal((await review(row)).status,409);}
 const duplicate=await create({...base,listingId:state.listingB.id});
 assert.equal((await review(duplicate)).status,409);
 const read=async(ms,limit=50,cursor,area=rate.areaId,address=state.address.id)=>dailyDealFeed(db,state.customer.id,address,area,cursor,limit,new Date(ms));
 assert.deepEqual((await read(start-1)).items,[]);
 assert.deepEqual((await read(start)).items.map(x=>x.dailyDealId),[b.id,a.id]);
 assert.deepEqual((await read(endB-1)).items.map(x=>x.dailyDealId),[b.id,a.id]);
 assert.deepEqual((await read(endB)).items.map(x=>x.dailyDealId),[a.id]);
 assert.deepEqual((await read(endA)).items,[]);
 const first=await read(start,1);assert.equal(first.items[0].dailyDealId,b.id);assert(first.nextCursor);
 const second=await read(start,1,first.nextCursor);assert.equal(second.items[0].dailyDealId,a.id);assert.equal(second.nextCursor,null);
 const addr=await db.address.findUniqueOrThrow({where:{id:state.address.id}});
 const outside=await db.address.create({data:{userId:state.customer.id,cityId:addr.cityId,label:'Outside',recipientName:'Customer',phoneE164:'+919876543210',line1:'Outside',locality:'Outside',postalCode:'500009'}});
 assert.deepEqual((await read(start,50,undefined,rate.areaId,outside.id)).items,[]);
 const elsewhere=await db.serviceArea.create({data:{cityId:addr.cityId,name:'Overlapping rate area',postalCodes:[addr.postalCode],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:state.supplierB.id,areaId:elsewhere.id,active:true}});
 const alternate=await db.supplierDeliveryRate.create({data:{supplierId:state.supplierB.id,areaId:elsewhere.id,active:true,baseFeePaise:0n,effectiveFrom:new Date(Date.now()-60000)}});
 // Checkout prefers the cheaper matched rate. Scoped deal must not be shown
 // even though its original area still covers the address.
 const changed=await read(start,1);assert.equal(changed.items[0].dailyDealId,a.id);assert.equal(changed.nextCursor,null);
 assert.deepEqual((await read(start,50,undefined,elsewhere.id)).items,[]);
 await db.supplierDeliveryRate.update({where:{id:alternate.id},data:{active:false}});
 await db.supplierListing.update({where:{id:state.listingB.id},data:{taxInclusive:true}});
 const wrongTax=await read(start,1);assert.equal(wrongTax.items[0].dailyDealId,a.id);assert.equal(wrongTax.nextCursor,null);
 await db.supplierListing.update({where:{id:state.listingB.id},data:{taxInclusive:false}});
 await db.supplierDeliveryRate.update({where:{id:rate.id},data:{perKmPaise:100n}});
 const flat=await read(start,1);assert.equal(flat.items[0].dailyDealId,a.id);assert.equal(flat.nextCursor,null);
 await db.supplierDeliveryRate.update({where:{id:rate.id},data:{perKmPaise:0n}});
 await db.supplier.update({where:{id:state.supplierB.id},data:{suspendedAt:new Date()}});
 assert.deepEqual((await read(start)).items.map(x=>x.dailyDealId),[a.id]);
 await db.supplier.update({where:{id:state.supplierB.id},data:{suspendedAt:null}});
 assert.deepEqual((await read(start)).items.map(x=>x.dailyDealId),[b.id,a.id]);
 assert.equal(await db.auditEvent.count({where:{entityType:'ListingDailyDeal',entityId:b.id}}),2);
 const rejected=await review(duplicate,'REJECTED');assert.equal(rejected.status,200,JSON.stringify(rejected.body));
});
