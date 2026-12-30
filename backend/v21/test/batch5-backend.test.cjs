'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {Prisma,PrismaClient}=require('../../generated/buildto-v21');
const {ApiError}=require('../dist/errors.js');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {processOutboxBatch}=require('../dist/outbox.js');
const {customerNotificationHandlers}=require('../dist/customer-notification-handlers.js');
const {supplierNotificationHandlers}=require('../dist/supplier-notification-handlers.js');
const {recoverExpiredAcceptance}=require('../dist/order-cancellation.js');
const {reserveStock}=require('../dist/order-service.js');
const {checkSupplierDelivery}=require('../dist/delivery-customers.js');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const id=()=>randomUUID(),sub=()=>'user_'+id().replaceAll('-','');
const key=()=>'b5_'+id().replaceAll('-','');
const qty=s=>new Prisma.Decimal(s);
const users={},tokens={},st={};
const api=request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_b5_112233'};
 }}}));
function send(method,path,actor,body,idem){
 let req=api[method](path);
 if(actor)req=req.set('Authorization','Bearer '+actor);
 if(idem)req=req.set('Idempotency-Key',idem);
 return body===undefined?req:req.send(body);
}
const sup=()=>'/api/v2/suppliers/'+st.supplier.id;
const handlers=()=>new Map([...customerNotificationHandlers(db),
 ...supplierNotificationHandlers(db)]);
async function drain(){for(let i=0;i<5;i++)await processOutboxBatch(db,handlers(),50);}
const noticesFor=(userId,deepLink)=>db.notification.findMany({
 where:{userId,deepLink},orderBy:{createdAt:'asc'}});
const snapshot=(minutes=120)=>({recipientName:'Customer One',
 phoneE164:'+919876543210',line1:'Site 4',line2:'',locality:'Bamrauli',
 city:'Prayagraj',stateCode:'UP',postalCode:'211012',instructions:'Call first',
 siteAccessNotes:'Gate 2',
 marketplaceSettings:{version:1,codEnabled:true,codLimitPaise:null,
  supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:minutes}});
// funding: null (HELD) | 'COD' | 'CAPTURED' (COMMITTED, onHand decremented)
async function makeOrder({funding=null,quantity='1',placedAt=new Date(),
 fundingAt=new Date(),minutes=120}={}){
 const money=BigInt(qty(quantity).mul(10000).toFixed(0));
 const parent=await db.purchaseOrder.create({data:{
  customerId:users.customer.id,publicNumber:'BT-'+id().replaceAll('-','').slice(0,24),
  clientRequestId:key(),status:funding?'CONFIRMED':'PLACED',currency:'INR',
  placedAt,addressSnapshot:snapshot(minutes),subtotalPaise:money,totalPaise:money}});
 const child=await db.supplierOrder.create({data:{
  purchaseOrderId:parent.id,supplierId:st.supplier.id,
  subtotalPaise:money,totalPaise:money}});
 const item=await db.supplierOrderItem.create({data:{
  supplierOrderId:child.id,listingId:st.listing.id,skuSnapshot:st.listing.sku,
  nameSnapshot:'Cement',unitCode:'BAG',packSizeSnapshot:qty('1'),
  quantity:qty(quantity),unitPrice:qty('100'),taxRateBps:0,
  taxablePaise:money,taxPaise:0n,lineTotalPaise:money}});
 if(funding){
  await db.inventoryBalance.update({where:{id:st.balance.id},
   data:{onHandQty:{decrement:qty(quantity)}}});
  await db.inventoryReservation.create({data:{orderItemId:item.id,
   balanceId:st.balance.id,quantity:qty(quantity),state:'COMMITTED',
   expiresAt:new Date(Date.now()+1200000)}});
  await db.paymentAttempt.create({data:{purchaseOrderId:parent.id,
   provider:funding==='COD'?'MANUAL':'RAZORPAY',
   paymentMethod:funding==='COD'?'COD':'UPI',idempotencyKey:key(),
   status:funding==='COD'?'PENDING':'CAPTURED',amountPaise:money,
   capturedPaise:funding==='COD'?0n:money,createdAt:fundingAt,
   verifiedAt:funding==='COD'?null:fundingAt,
   providerOrderRef:funding==='COD'?null:'order_'+id().replaceAll('-','').slice(0,20),
   providerPayRef:funding==='COD'?null:'pay_'+id().replaceAll('-','').slice(0,20)}});
 }else{
  await db.inventoryBalance.update({where:{id:st.balance.id},
   data:{reservedQty:{increment:qty(quantity)}}});
  await db.inventoryReservation.create({data:{orderItemId:item.id,
   balanceId:st.balance.id,quantity:qty(quantity),state:'HELD',
   expiresAt:new Date(Date.now()+1200000)}});
 }
 if(funding)await db.purchaseOrder.update({where:{id:parent.id},
  data:{status:'CONFIRMED'}});
 return {parent,child,item,money};
}
const onHand=async()=>(await db.inventoryBalance.findUniqueOrThrow({
 where:{id:st.balance.id}})).onHandQty;

test('fixture: supplier team roles, customer, admins, stock, settings',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,
   codLimitPaise:null,supportPhone:'+919876543210',
   supportWhatsapp:'+919876543210',acceptDeadlineMinutes:120}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,
   supportPhone:'+919876543210',supportWhatsapp:'+919876543210',
   acceptDeadlineMinutes:120}}});
 for(const role of ['customer','owner','manager','fulfillment','viewer',
   'supplierFinance','opsAdmin','supportAdmin','financeAdmin']){
  const user=await db.user.create({data:{clerkUserId:sub(),displayName:'B5 '+role}});
  users[role]=user;tokens[role]=user.clerkUserId;
 }
 st.supplier=await db.supplier.create({data:{slug:'b5-'+id(),
  legalName:'Batch5 Materials',displayName:'Batch5 Supplier',
  contactPhone:'+919123456780',approval:'APPROVED',verifiedAt:new Date()}});
 await db.supplierMember.createMany({data:[
  {supplierId:st.supplier.id,userId:users.owner.id,role:'OWNER',active:true},
  {supplierId:st.supplier.id,userId:users.manager.id,role:'MANAGER',active:true},
  {supplierId:st.supplier.id,userId:users.fulfillment.id,role:'FULFILLMENT',active:true},
  {supplierId:st.supplier.id,userId:users.viewer.id,role:'VIEWER',active:true},
  {supplierId:st.supplier.id,userId:users.supplierFinance.id,role:'FINANCE',active:true}]});
 await db.adminMembership.createMany({data:[
  {userId:users.opsAdmin.id,role:'OPERATIONS',active:true},
  {userId:users.supportAdmin.id,role:'SUPPORT',active:true},
  {userId:users.financeAdmin.id,role:'FINANCE',active:true}]});
 const category=await db.category.create({data:{slug:'b5-'+id(),
  name:'Batch5 Concrete',active:true}});
 const product=await db.product.create({data:{
  code:'B5'+id().replaceAll('-','').slice(0,12).toUpperCase(),
  categoryId:category.id,name:'Cement',active:true}});
 await approveProductPhoto(db,product.id);
 st.listing=await db.supplierListing.create({data:{supplierId:st.supplier.id,
  productId:product.id,sku:'B5-'+id().replaceAll('-','').slice(0,14),
  unitCode:'BAG',unitPrice:qty('100'),status:'APPROVED',active:true,
  publishedAt:new Date()}});
 st.warehouse=await db.warehouse.create({data:{supplierId:st.supplier.id,
  code:'B5-'+id().slice(0,16),name:'Warehouse',active:true}});
 st.balance=await db.inventoryBalance.create({data:{listingId:st.listing.id,
  warehouseId:st.warehouse.id,onHandQty:qty('50'),reservedQty:qty('0')}});
});

test('COD funding alerts OWNER/MANAGER/FULFILLMENT only, replay-safe, unreadCount',async()=>{
 const order=await makeOrder({});
 st.codOrder=order;
 const cod=await send('post','/api/v2/orders/'+order.parent.id+'/cod',
  'customer',{},key());
 assert.equal(cod.status,201,JSON.stringify(cod.body));
 const event=await db.outboxEvent.findUniqueOrThrow({
  where:{eventKey:'supplier-order-ready:'+order.child.id}});
 assert.equal(event.eventType,'SUPPLIER_ORDER_READY_TO_ACCEPT');
 assert.ok(!JSON.stringify(event.payload).includes('9876543210'));
 await drain();
 const link='/supplier/orders/'+order.child.id;
 for(const role of ['owner','manager','fulfillment']){
  const notices=await noticesFor(users[role].id,link);
  assert.equal(notices.length,1,role);
  assert.ok(!JSON.stringify(notices[0].payload).includes('9876543210'));
 }
 for(const role of ['viewer','supplierFinance','customer'])
  assert.equal((await noticesFor(users[role].id,link)).length,0,role);
 // Explicit handler replay creates no duplicates.
 await supplierNotificationHandlers(db).get('SUPPLIER_ORDER_READY_TO_ACCEPT')(
  {...event,attempts:2});
 assert.equal((await noticesFor(users.owner.id,link)).length,1);
 const inbox=await send('get','/api/v2/me/notifications','owner');
 assert.equal(inbox.status,200);
 assert.ok(inbox.body.data.unreadCount>=1);
 assert.equal(inbox.body.data.unreadCount,
  await db.notification.count({where:{userId:users.owner.id,readAt:null}}));
});

test('supplier DTO timing/contact gating; customer supplierContact after CONFIRMED',async()=>{
 const order=st.codOrder;
 const payment=await db.paymentAttempt.findFirstOrThrow({
  where:{purchaseOrderId:order.parent.id}});
 const view=await send('get',sup()+'/orders','fulfillment');
 const row=view.body.data.items.find(x=>x.id===order.child.id);
 assert.ok(row);
 assert.equal(row.placedAt,order.parent.placedAt.toISOString());
 assert.equal(row.acceptBy,
  new Date(payment.createdAt.getTime()+120*60000).toISOString());
 assert.equal(row.canReject,true);
 assert.equal(row.customerContact.phone,'+919876543210');
 assert.equal(row.customerContact.name,'Customer One');
 assert.equal(row.siteAccessNotes,'Gate 2');
 const viewer=await send('get',sup()+'/orders','viewer');
 const viewerRow=viewer.body.data.items.find(x=>x.id===order.child.id);
 assert.equal(viewerRow.customerContact,null);
 assert.equal(viewerRow.siteAccessNotes,null,'site access notes leaked to VIEWER');
 assert.ok(!JSON.stringify(viewer.body).includes('Gate 2'));
 const finance=await send('get',sup()+'/orders','supplierFinance');
 const financeRow=finance.body.data.items.find(x=>x.id===order.child.id);
 assert.equal(financeRow.customerContact,null);
 assert.equal(financeRow.siteAccessNotes,null,'site access notes leaked to FINANCE');
 // Unpaid order: even FULFILLMENT gets no contact or site access notes.
 const unpaid=await makeOrder({});
 const unpaidRow=(await send('get',sup()+'/orders','fulfillment'))
  .body.data.items.find(x=>x.id===unpaid.child.id);
 assert.equal(unpaidRow.customerContact,null);
 assert.equal(unpaidRow.siteAccessNotes,null,'site access notes leaked before funding');
 const before=await send('get','/api/v2/orders/'+order.parent.id,'customer');
 assert.equal(before.body.data.suppliers[0].supplierContact,null);
 const accept=await send('post',sup()+'/orders/'+order.child.id+'/accept',
  'fulfillment',{});
 assert.equal(accept.status,200,JSON.stringify(accept.body));
 const after=await send('get','/api/v2/orders/'+order.parent.id,'customer');
 assert.equal(after.body.data.suppliers[0].supplierContact.phone,'+919123456780');
 await drain();
 const notices=await noticesFor(users.customer.id,'/orders/'+order.parent.id);
 assert.ok(notices.some(n=>n.title.includes('accepted')));
});

test('checkout delivery requested/confirmed/revoked notices, stale confirm skipped',async()=>{
 const city=await db.city.create({data:{code:'B5'+id().slice(0,6).toUpperCase(),
  name:'Prayagraj B5',stateCode:'UP',countryCode:'IN',active:true}});
 const address=await db.address.create({data:{userId:users.customer.id,
  cityId:city.id,label:'Site',recipientName:'Customer One',
  phoneE164:'+919876543210',line1:'Site 4',locality:'Bamrauli',
  postalCode:'211012'}});
 st.city=city;st.address=address;
 const makeQuote=async()=>{
  const quote=await db.checkoutQuote.create({data:{customerId:users.customer.id,
   addressId:address.id,cartVersion:1,cartFingerprint:id().replaceAll('-','')+id().replaceAll('-',''),
   addressSnapshot:snapshot(),
   quoteSnapshot:{deliveryConfirmationRequired:true,
    suppliers:[{supplierId:st.supplier.id}],items:[]},
   subtotalPaise:10000n,totalPaise:10000n,
   expiresAt:new Date(Date.now()+600000)}});
  await db.outboxEvent.create({data:{
   eventKey:'checkout-delivery-requested:'+quote.id+':'+st.supplier.id,
   eventType:'CHECKOUT_DELIVERY_REQUESTED',aggregateType:'CheckoutQuote',
   aggregateId:quote.id,payload:{quoteId:quote.id,supplierId:st.supplier.id}}});
  return quote;
 };
 const quote=await makeQuote();
 await drain();
 assert.equal((await noticesFor(users.fulfillment.id,
  '/supplier/checkout-requests/'+quote.id)).length,1);
 assert.equal((await noticesFor(users.viewer.id,
  '/supplier/checkout-requests/'+quote.id)).length,0);
 const confirmation=await db.checkoutDeliveryConfirmation.create({data:{
  quoteId:quote.id,supplierId:st.supplier.id,
  confirmedByUserId:users.fulfillment.id,confirmedAt:new Date(),
  deliveryFrom:new Date(Date.now()+86400000),
  deliveryUntil:new Date(Date.now()+90000000)}});
 await db.outboxEvent.create({data:{
  eventKey:'checkout-delivery-confirmed:'+confirmation.id,
  eventType:'CHECKOUT_DELIVERY_CONFIRMED',
  aggregateType:'CheckoutDeliveryConfirmation',aggregateId:confirmation.id,
  payload:{confirmationId:confirmation.id,quoteId:quote.id,
   supplierId:st.supplier.id}}});
 await drain();
 assert.ok((await noticesFor(users.customer.id,'/checkouts/'+quote.id))
  .some(n=>n.title.includes('confirmed')));
 await db.checkoutDeliveryConfirmation.update({where:{id:confirmation.id},
  data:{revokedAt:new Date(),revokedByUserId:users.fulfillment.id}});
 await db.outboxEvent.create({data:{
  eventKey:'checkout-delivery-revoked:'+confirmation.id,
  eventType:'CHECKOUT_DELIVERY_REVOKED',
  aggregateType:'CheckoutDeliveryConfirmation',aggregateId:confirmation.id,
  payload:{confirmationId:confirmation.id,quoteId:quote.id,
   supplierId:st.supplier.id}}});
 await drain();
 assert.ok((await noticesFor(users.customer.id,'/checkouts/'+quote.id))
  .some(n=>n.title.includes('cancelled')));
 // Stale: confirmed then revoked before the confirmed event is processed.
 const quote2=await makeQuote();
 const conf2=await db.checkoutDeliveryConfirmation.create({data:{
  quoteId:quote2.id,supplierId:st.supplier.id,
  confirmedByUserId:users.fulfillment.id,confirmedAt:new Date(),
  deliveryFrom:new Date(Date.now()+86400000),
  deliveryUntil:new Date(Date.now()+90000000)}});
 await db.checkoutDeliveryConfirmation.update({where:{id:conf2.id},
  data:{revokedAt:new Date(),revokedByUserId:users.fulfillment.id}});
 await db.outboxEvent.create({data:{
  eventKey:'checkout-delivery-confirmed:'+conf2.id,
  eventType:'CHECKOUT_DELIVERY_CONFIRMED',
  aggregateType:'CheckoutDeliveryConfirmation',aggregateId:conf2.id,
  payload:{confirmationId:conf2.id,quoteId:quote2.id,supplierId:st.supplier.id}}});
 await drain();
 assert.equal((await noticesFor(users.customer.id,'/checkouts/'+quote2.id))
  .filter(n=>n.title.includes('confirmed')).length,0);
});

test('funded captured reject restores stock, child refund, finance approval',async()=>{
 const before=await onHand();
 const order=await makeOrder({funding:'CAPTURED',quantity:'2'});
 assert.equal((await onHand()).toString(),before.minus(2).toString());
 const reject=await send('post',sup()+'/orders/'+order.child.id+'/reject',
  'fulfillment',{reason:'Truck broke down, cannot supply'});
 assert.equal(reject.status,200,JSON.stringify(reject.body));
 assert.equal(reject.body.data.status,'REJECTED');
 assert.equal(reject.body.data.parentStatus,'CANCELLED');
 assert.equal(reject.body.data.refundAmountPaise,order.money.toString());
 assert.equal((await onHand()).toString(),before.toString());
 const refund=await db.refundRequest.findUniqueOrThrow({
  where:{id:reject.body.data.refundRequestId}});
 assert.equal(refund.supplierOrderId,order.child.id);
 assert.equal(refund.returnRequestId,null);
 assert.equal(refund.status,'REQUESTED');
 const replay=await send('post',sup()+'/orders/'+order.child.id+'/reject',
  'fulfillment',{reason:'Truck broke down, cannot supply'});
 assert.equal(replay.body.data.replayed,true);
 assert.equal(replay.body.data.refundRequestId,refund.id);
 assert.equal(await db.refundRequest.count(
  {where:{supplierOrderId:order.child.id}}),1);
 await drain();
 assert.ok((await noticesFor(users.customer.id,'/orders/'+order.parent.id))
  .some(n=>n.title.includes('cannot supply')));
 const queue=await send('get','/api/v2/admin/finance/refunds','financeAdmin');
 assert.ok(queue.body.data.items.some(r=>r.id===refund.id&&
  r.supplierOrderId===order.child.id));
 const approve=await send('post',
  '/api/v2/admin/finance/refunds/'+refund.id+'/approve','financeAdmin',{});
 assert.equal(approve.status,200,JSON.stringify(approve.body));
 assert.equal(approve.body.data.status,'APPROVED');
 const mine=await send('get','/api/v2/orders/'+order.parent.id+'/refunds','customer');
 assert.ok(mine.body.data.items.some(r=>r.id===refund.id));
});

test('admin cancel COD child: ops only, stock restored, no refund, reassign text',async()=>{
 const before=await onHand();
 const order=await makeOrder({funding:'COD',quantity:'1'});
 const url='/api/v2/admin/orders/'+order.parent.id+
  '/supplier-orders/'+order.child.id+'/cancel';
 assert.equal((await send('post',url,'supportAdmin',
  {reason:'Customer asked to change supplier'})).status,403);
 const cancelled=await send('post',url,'opsAdmin',
  {reason:'Customer asked to change supplier'});
 assert.equal(cancelled.status,200,JSON.stringify(cancelled.body));
 assert.equal(cancelled.body.data.status,'CANCELLED');
 assert.equal(cancelled.body.data.refundRequestId,null);
 assert.match(cancelled.body.data.reassign,/new order/);
 assert.equal((await onHand()).toString(),before.toString());
 assert.equal((await db.supplierOrder.findUniqueOrThrow(
  {where:{id:order.child.id}})).supplierId,st.supplier.id);
 const replay=await send('post',url,'opsAdmin',
  {reason:'Customer asked to change supplier'});
 assert.equal(replay.body.data.replayed,true);
 await drain();
 assert.ok((await noticesFor(users.customer.id,'/orders/'+order.parent.id))
  .some(n=>n.title.includes('cancelled')));
 assert.ok((await noticesFor(users.fulfillment.id,
  '/supplier/orders/'+order.child.id)).some(n=>n.title.includes('cancelled')));
});

test('accept deadline anchors at funding; expiry recovery cancels + refunds',async()=>{
 // Placed 10h ago, funded now: accept must still succeed.
 const fresh=await makeOrder({funding:'COD',
  placedAt:new Date(Date.now()-10*3600000),fundingAt:new Date()});
 const accept=await send('post',sup()+'/orders/'+fresh.child.id+'/accept',
  'fulfillment',{});
 assert.equal(accept.status,200,JSON.stringify(accept.body));
 // Funded 3h ago with 120-minute deadline: accept is too late.
 const late=await makeOrder({funding:'CAPTURED',
  placedAt:new Date(Date.now()-4*3600000),
  fundingAt:new Date(Date.now()-3*3600000)});
 const tooLate=await send('post',sup()+'/orders/'+late.child.id+'/accept',
  'fulfillment',{});
 assert.equal(tooLate.status,409);
 assert.equal(tooLate.body.error.code,'ACCEPT_DEADLINE_PASSED');
 const before=await onHand();
 const recovered=await recoverExpiredAcceptance(db,10);
 assert.ok(recovered.cancelled>=1,JSON.stringify(recovered));
 const child=await db.supplierOrder.findUniqueOrThrow({where:{id:late.child.id}});
 assert.equal(child.status,'CANCELLED');
 assert.equal((await onHand()).toString(),before.plus(1).toString());
 const refund=await db.refundRequest.findUnique({
  where:{supplierOrderId:late.child.id}});
 assert.ok(refund);assert.equal(refund.amountPaise,late.money);
 // Second sweep is a no-op for this child.
 await recoverExpiredAcceptance(db,10);
 assert.equal(await db.refundRequest.count(
  {where:{supplierOrderId:late.child.id}}),1);
});

test('freight vehicleClass rate never passes as flat delivery',async()=>{
 const area=await db.serviceArea.create({data:{cityId:st.city.id,
  name:'B5 Area',postalCodes:['211012'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:st.supplier.id,
  areaId:area.id,active:true,minimumPaise:0n}});
 await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,
  areaId:area.id,active:true,baseFeePaise:50000n,handlingFeePaise:0n,
  perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
  vehicleClass:'TRUCK'}});
 const preview=await checkSupplierDelivery(db,users.customer.id,
  st.supplier.id,st.address.id);
 assert.equal(preview.serviceable,false,JSON.stringify(preview));
 const coverage=await send('get',sup()+'/delivery','fulfillment');
 const row=coverage.body.data.items.find(x=>x.areaId===area.id);
 assert.equal(row.rates[0].quoteRequired,true);
 assert.equal(row.rates[0].vehicleClass,'TRUCK');
});

test('reserveStock locks balances: concurrent checkouts cannot oversell',async()=>{
 const balance=await db.inventoryBalance.findUniqueOrThrow({where:{id:st.balance.id}});
 const available=balance.onHandQty.minus(balance.reservedQty);
 const each=available.minus(1).toFixed(3);
 const mkItem=async()=>{
  const order=await makeOrder({});
  // Undo makeOrder's own hold accounting for this concurrency probe.
  await db.inventoryReservation.deleteMany({where:{orderItemId:order.item.id}});
  await db.inventoryBalance.update({where:{id:st.balance.id},
   data:{reservedQty:{decrement:qty('1')}}});
  await db.supplierOrderItem.update({where:{id:order.item.id},
   data:{quantity:qty(each)}});
  return order;
 };
 const a=await mkItem(),b=await mkItem();
 const attempt=item=>db.$transaction(tx=>reserveStock(tx,item.id,
  st.listing.id,st.supplier.id,each,new Date(Date.now()+600000)))
  .then(()=>'ok').catch(e=>e.code||'error');
 const results=await Promise.all([attempt(a.item),attempt(b.item)]);
 assert.equal(results.filter(r=>r==='ok').length,1,JSON.stringify(results));
 const after=await db.inventoryBalance.findUniqueOrThrow({where:{id:st.balance.id}});
 assert.ok(after.reservedQty.lte(after.onHandQty));
});

test('no-address catalog hides price/ADD; address+supplier filter scopes offers',async()=>{
 const pub=await api.get('/api/v2/catalog/products?supplierId='+st.supplier.id);
 assert.equal(pub.status,200,JSON.stringify(pub.body));
 assert.ok(pub.body.data.items.length>=1);
 for(const item of pub.body.data.items){
  assert.equal(item.fromPrice,null);assert.equal(item.canAdd,false);
  assert.equal(item.priceStatus,'ADDRESS_REQUIRED');}
 const offers=await api.get('/api/v2/catalog/products/'+
  pub.body.data.items[0].id+'/offers');
 for(const offer of offers.body.data.items){
  assert.equal(offer.unitPrice,null);assert.equal(offer.canAdd,false);}
 // Make supplier eligible at customer PIN: flat rate + open schedule.
 const area=await db.serviceArea.findFirstOrThrow(
  {where:{cityId:st.city.id,active:true}});
 await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,
  areaId:area.id,active:true,baseFeePaise:5000n,handlingFeePaise:0n,
  perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n}});
 const draft=await db.supplierOperatingSchedule.create({data:{
  supplierId:st.supplier.id,revision:1,timezone:'Asia/Kolkata',
  weeklyHours:Array.from({length:7},()=>[[0,1440]]),exceptions:{}}});
 await db.supplierOperatingSchedule.update({where:{id:draft.id},data:{
  reviewStatus:'APPROVED',reviewedByUserId:users.opsAdmin.id,
  reviewedAt:new Date(),effectiveFrom:new Date()}});
 const scoped=await send('get','/api/v2/me/catalog/products?addressId='+
  st.address.id+'&supplierId='+st.supplier.id,'customer');
 assert.equal(scoped.status,200,JSON.stringify(scoped.body));
 assert.ok(scoped.body.data.items.length>=1);
 const card=scoped.body.data.items[0];
 assert.equal(card.availabilityScope,'DELIVERY_AREA');
 assert.ok(card.eligibleOffers.length>=1);
 assert.equal(card.eligibleOffers[0].supplierName,'Batch5 Supplier');
 assert.equal(card.eligibleOffers[0].deliveryFeePaise,'5000');
 // Wrong supplier filter returns nothing; other PIN address returns nothing.
 const wrong=await send('get','/api/v2/me/catalog/products?addressId='+
  st.address.id+'&supplierId='+id(),'customer');
 assert.equal(wrong.body.data.items.length,0);
 const otherPin=await db.address.create({data:{userId:users.customer.id,
  cityId:st.city.id,label:'Other',recipientName:'Customer One',
  phoneE164:'+919876543210',line1:'Far',locality:'Elsewhere',
  postalCode:'211001'}});
 const far=await send('get','/api/v2/me/catalog/products?addressId='+
  otherPin.id,'customer');
 assert.equal(far.body.data.items.length,0);
 // Supplier filter endpoint only lists eligible suppliers for this address.
 const suppliers=await send('get','/api/v2/me/catalog/suppliers?addressId='+
  st.address.id,'customer');
 assert.ok(suppliers.body.data.items.some(x=>x.id===st.supplier.id));
 const farSuppliers=await send('get','/api/v2/me/catalog/suppliers?addressId='+
  otherPin.id,'customer');
 assert.equal(farSuppliers.body.data.items.length,0);
 // Cursor from one scope cannot be replayed in another scope.
 const staleCursor=Buffer.from(JSON.stringify({addressId:st.address.id,
  supplierId:null,categoryId:null,search:null,id:card.id})).toString('base64url');
 const replay=await send('get','/api/v2/me/catalog/products?addressId='+
  st.address.id+'&supplierId='+st.supplier.id+'&cursor='+staleCursor,'customer');
 assert.equal(replay.status,400);
 assert.equal(replay.body.error.code,'INVALID_CURSOR');
});

test('GPS requires consent/fresh/accuracy and clears on PIN change',async()=>{
 const base={cityId:st.city.id,label:'GPS Site',recipientName:'Customer One',
  phoneE164:'+919876543210',line1:'Plot 9',locality:'Bamrauli',
  postalCode:'211012',latitude:'25.4358000',longitude:'81.8463000'};
 const noConsent=await send('post','/api/v2/me/addresses','customer',
  {...base,gpsAccuracyM:'20',gpsCapturedAt:new Date().toISOString()});
 assert.equal(noConsent.status,400);
 assert.equal(noConsent.body.error.code,'GPS_CONSENT_REQUIRED');
 const stale=await send('post','/api/v2/me/addresses','customer',
  {...base,gpsConsent:true,gpsAccuracyM:'20',
   gpsCapturedAt:new Date(Date.now()-25*3600000).toISOString()});
 assert.equal(stale.body.error.code,'GPS_STALE');
 const vague=await send('post','/api/v2/me/addresses','customer',
  {...base,gpsConsent:true,gpsAccuracyM:'900',
   gpsCapturedAt:new Date().toISOString()});
 assert.equal(vague.body.error.code,'GPS_ACCURACY_TOO_LOW');
 const ok=await send('post','/api/v2/me/addresses','customer',
  {...base,gpsConsent:true,gpsAccuracyM:'20',
   gpsCapturedAt:new Date().toISOString()});
 assert.equal(ok.status,201,JSON.stringify(ok.body));
 assert.equal(ok.body.data.gpsConsent,true);
 assert.equal(ok.body.data.gpsAccuracyM,'20');
 const moved=await send('patch','/api/v2/me/addresses/'+ok.body.data.id,
  'customer',{postalCode:'211001'});
 assert.equal(moved.status,200,JSON.stringify(moved.body));
 assert.equal(moved.body.data.latitude,null);
 assert.equal(moved.body.data.gpsConsent,false);
});

test('invalid settings snapshot fails closed for accept and expiry',async()=>{
 const order=await makeOrder({funding:'CAPTURED',
  placedAt:new Date(Date.now()-4*3600000),
  fundingAt:new Date(Date.now()-3*3600000)});
 await db.purchaseOrder.update({where:{id:order.parent.id},
  data:{addressSnapshot:{...snapshot(),marketplaceSettings:{bogus:true}}}});
 const accept=await send('post',sup()+'/orders/'+order.child.id+'/accept',
  'fulfillment',{});
 assert.equal(accept.status,409);
 assert.equal(accept.body.error.code,'MARKETPLACE_SETTINGS_SNAPSHOT_INVALID');
 await recoverExpiredAcceptance(db,10);
 const child=await db.supplierOrder.findUniqueOrThrow(
  {where:{id:order.child.id}});
 assert.equal(child.status,'PENDING_ACCEPTANCE');
});

test('atomic reorder replaces cart or leaves it unchanged',async()=>{
 // Restock: earlier concurrency/expiry probes consumed the fixture balance.
 await db.inventoryBalance.update({where:{id:st.balance.id},
  data:{onHandQty:{increment:qty('10')}}});
 const order=st.codOrder;
 const cart0=await send('get','/api/v2/cart','customer');
 const version=cart0.body.data.version;
 const ok=await send('post','/api/v2/orders/'+order.parent.id+'/reorder',
  'customer',{expectedVersion:version,addressId:st.address.id});
 assert.equal(ok.status,200,JSON.stringify(ok.body));
 assert.equal(ok.body.data.version,version+1);
 assert.equal(ok.body.data.items.length,1);
 assert.equal(ok.body.data.items[0].listingId,st.listing.id);
 const conflict=await send('post','/api/v2/orders/'+order.parent.id+'/reorder',
  'customer',{expectedVersion:version,addressId:st.address.id});
 assert.equal(conflict.status,409);
 // Supplier cannot deliver to other PIN: cart must stay exactly as-is.
 const farAddress=await db.address.findFirstOrThrow(
  {where:{userId:users.customer.id,postalCode:'211001',deletedAt:null},
   orderBy:{createdAt:'asc'}});
 const fail=await send('post','/api/v2/orders/'+order.parent.id+'/reorder',
  'customer',{expectedVersion:version+1,addressId:farAddress.id});
 assert.equal(fail.status,422,JSON.stringify(fail.body));
 const cartAfter=await send('get','/api/v2/cart','customer');
 assert.equal(cartAfter.body.data.version,version+1);
 assert.equal(cartAfter.body.data.items.length,1);
});
