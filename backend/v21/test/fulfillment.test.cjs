'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {Prisma,PrismaClient}=require('../../generated/buildto-v21');
const {ApiError}=require('../dist/errors.js');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {holdOrderItemStock,commitOrderItemStock}=require('../dist/inventory-reservations.js');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const id=()=>randomUUID(),sub=()=> 'user_'+id().replaceAll('-','');
const key=()=> 'ship_'+id().replaceAll('-');
const SECRET='test-secret-for-delivery-otp-0123456789-abcdef';
const users={},tokens={},st={};
const freshApi=()=>request(createV21App({db,limiter:new InMemoryTestLimiter(),log:()=>{},
 allowedOrigins:[],proxyHops:0,deliveryOtpSecret:SECRET,
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid identity.');
  return {subject:tokens[token],sessionId:'sess_ship_112233'};
 }}}));
let api=freshApi();
function send(method,path,actor,body,idem){
 let req=api[method](path);
 if(actor)req=req.set('Authorization','Bearer '+actor);
 if(idem)req=req.set('Idempotency-Key',idem);
 return body===undefined?req:req.send(body);
}
const sup=()=>'/api/v2/suppliers/'+st.supplier.id;
const order=()=>sup()+'/orders/'+st.child.id;
const ship=id=>sup()+'/shipments/'+id;
const cust=()=>'/api/v2/orders/'+st.parent.id;
const qty=s=>new Prisma.Decimal(s);
async function newParent(quantity='1'){
 const money=BigInt(qty(quantity).mul(10000).toFixed(0));
 const parent=await db.purchaseOrder.create({data:{
  customerId:users.customer.id,publicNumber:'BT-'+id().replaceAll('-').slice(0,24),
  clientRequestId:key(),status:'PLACED',currency:'INR',
  addressSnapshot:{recipientName:'Customer',line1:'Site 4',city:'Hyderabad',
   stateCode:'TG',postalCode:'500001',phoneE164:'+919876543210'},
  subtotalPaise:money,totalPaise:money
 }});
 const child=await db.supplierOrder.create({data:{
  purchaseOrderId:parent.id,supplierId:st.supplier.id,
  subtotalPaise:money,totalPaise:money
 }});
 const item=await db.supplierOrderItem.create({data:{
  supplierOrderId:child.id,listingId:st.listing.id,skuSnapshot:st.listing.sku,
  nameSnapshot:'Cement',unitCode:'BAG',packSizeSnapshot:qty('1'),quantity:qty(quantity),
  unitPrice:qty('100'),taxRateBps:0,taxablePaise:money,taxPaise:0n,lineTotalPaise:money
 }});
 return {parent,child,item,money};
}
async function completeOnline(quantity='1',realStock=false){
 const result=await newParent(quantity);
 if(realStock){
  await db.$transaction(async tx=>{
   const held=await holdOrderItemStock(tx,{supplierId:st.supplier.id,
    orderItemId:result.item.id,warehouseId:st.warehouse.id,quantity,
    expiresAt:new Date(Date.now()+300000)});
   await commitOrderItemStock(tx,held.reservationId);
   result.reservationId=held.reservationId;
  });
 }else{
  await db.inventoryReservation.create({data:{
   orderItemId:result.item.id,balanceId:st.balance.id,quantity:qty(quantity),
   state:'COMMITTED',expiresAt:new Date(Date.now()+300000)
  }});
 }
 await db.paymentAttempt.create({data:{
  purchaseOrderId:result.parent.id,provider:'RAZORPAY',paymentMethod:'UPI',
  idempotencyKey:key(),status:'CAPTURED',amountPaise:result.money,
  capturedPaise:result.money,providerOrderRef:'order_'+id().replaceAll('-').slice(0,20),
  providerPayRef:'pay_'+id().replaceAll('-').slice(0,20),verifiedAt:new Date()
 }});
 await db.purchaseOrder.update({where:{id:result.parent.id},data:{status:'CONFIRMED'}});
 return result;
}
async function advance(route,actor='fulfillment'){
 for(const stage of ['pack','dispatch','out-for-delivery']){
  const response=await send('post',route+'/'+stage,actor,{});
  assert.equal(response.status,200,JSON.stringify(response.body));
 }
}
test('fixture: approved supplier, warehouse stock, separate personnel and unpaid parent',async()=>{
 await db.appSetting.upsert({where:{key:'marketplace.settings.v1'},
  create:{key:'marketplace.settings.v1',value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}},
  update:{value:{schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:'+919876543210',supportWhatsapp:'+919876543210',acceptDeadlineMinutes:1440}}});
 for(const role of ['customer','outsider','fulfillment','viewer','finance','admin','conflicted']){
  const user=await db.user.create({data:{clerkUserId:sub(),displayName:'Ship '+role}});
  users[role]=user;tokens[role]=user.clerkUserId;
 }
 st.supplier=await db.supplier.create({data:{
  slug:'ship-'+id(),legalName:'Shipment Materials',displayName:'Ship Supplier',
  approval:'APPROVED',verifiedAt:new Date()
 }});
 await db.supplierMember.createMany({data:[
  {supplierId:st.supplier.id,userId:users.fulfillment.id,role:'FULFILLMENT',active:true},
  {supplierId:st.supplier.id,userId:users.viewer.id,role:'VIEWER',active:true},
  {supplierId:st.supplier.id,userId:users.finance.id,role:'FINANCE',active:true},
  {supplierId:st.supplier.id,userId:users.conflicted.id,role:'MANAGER',active:true}
 ]});
 await db.adminMembership.createMany({data:[
  {userId:users.admin.id,role:'SUPPORT',active:true},
  {userId:users.conflicted.id,role:'OWNER',active:true}
 ]});
 const category=await db.category.create({data:{
  slug:'ship-'+id(),name:'Shipment Concrete',active:true
 }});
 const product=await db.product.create({data:{
  code:'SHIP'+id().replaceAll('-').slice(0,12).toUpperCase(),
  categoryId:category.id,name:'Cement',active:true
 }});
 await approveProductPhoto(db,product.id);
 st.listing=await db.supplierListing.create({data:{
  supplierId:st.supplier.id,productId:product.id,
  sku:'SHIP-'+id().replaceAll('-').slice(0,14),
  unitCode:'BAG',unitPrice:qty('100'),status:'APPROVED',
  active:true,publishedAt:new Date()
 }});
 st.warehouse=await db.warehouse.create({data:{
  supplierId:st.supplier.id,code:'SHIP-'+id().slice(0,16),name:'Warehouse',active:true
 }});
 st.balance=await db.inventoryBalance.create({data:{
  listingId:st.listing.id,warehouseId:st.warehouse.id,
  onHandQty:qty('10'),reservedQty:qty('4')
 }});
 const first=await newParent('4');
 Object.assign(st,first);
 st.hold=await db.inventoryReservation.create({data:{
  orderItemId:st.item.id,balanceId:st.balance.id,quantity:qty('4'),
  state:'HELD',expiresAt:new Date(Date.now()+1200000)
 }});
 const view=await send('get',sup()+'/orders','fulfillment');
 assert.equal(view.status,200,JSON.stringify(view.body));
 assert.equal(view.body.data.items[0].id,st.child.id);
 assert.equal((await send('get',sup()+'/orders','outsider')).status,404);
});
test('unpaid order cannot be accepted or shipped; only authenticated COD selection confirms',async()=>{
 const accept=order()+'/accept';
 const before=await send('post',accept,'fulfillment',{});
 assert.equal(before.status,409);
 assert.equal(before.body.error.code,'FULFILLMENT_PAYMENT_REQUIRED');
 assert.equal((await send('post',accept,'customer',{})).status,404);
 assert.equal((await send('post',accept,'viewer',{})).status,403);
 const invalid=await send('post',order()+'/shipments','fulfillment',{
  warehouseId:st.warehouse.id,lines:[{orderItemId:st.item.id,quantity:'1'}]
 },key());
 assert.equal(invalid.status,409);
 const cod=await send('post',cust()+'/cod','customer',{},key());
 assert.equal(cod.status,201,JSON.stringify(cod.body));
 assert.equal((await db.inventoryReservation.findUniqueOrThrow({where:{id:st.hold.id}})).state,'COMMITTED');
 const first=await send('post',accept,'fulfillment',{});
 assert.equal(first.status,200,JSON.stringify(first.body));
 assert.equal(first.body.data.status,'CONFIRMED');
 const again=await send('post',accept,'fulfillment',{});
 assert.equal(again.status,200);assert.equal(again.body.data.replayed,true);
 assert.equal((await db.supplierOrderEvent.count({where:{supplierOrderId:st.child.id,toStatus:'CONFIRMED'}})),1);
});
test('two trucks split exactly four units; provider, warehouse and idempotency are protected',async()=>{
 const path=order()+'/shipments';
 assert.equal((await send('post',path,'viewer',{warehouseId:st.warehouse.id,
  lines:[{orderItemId:st.item.id,quantity:'2'}]},key())).status,403);
 assert.equal((await send('post',path,'fulfillment',{warehouseId:st.warehouse.id,
  lines:[{orderItemId:st.item.id,quantity:2}]},key())).status,400);
 const body={warehouseId:st.warehouse.id,
  lines:[{orderItemId:st.item.id,quantity:'2.000'}],
  carrierName:'Supplier-owned lorry',vehicleLabel:'TG-07-MATERIALS'};
 const k=key();
 const a=await send('post',path,'fulfillment',body,k);
 assert.equal(a.status,201,JSON.stringify(a.body));
 st.firstShipId=a.body.data.id;
 assert.equal(a.body.data.items[0].quantity,'2');
 const repeated=await send('post',path,'fulfillment',body,k);
 assert.equal(repeated.status,200,JSON.stringify(repeated.body));
 assert.equal(repeated.body.data.id,st.firstShipId);
 const b=await send('post',path,'fulfillment',body,key());
 assert.equal(b.status,201,JSON.stringify(b.body));
 st.secondShipId=b.body.data.id;
 const excess=await send('post',path,'fulfillment',body,key());
 assert.equal(excess.status,409,JSON.stringify(excess.body));
 assert.equal(excess.body.error.code,'SHIPMENT_ALLOCATION_EXCEEDED');
 const line=await db.supplierOrderItem.findUniqueOrThrow({where:{id:st.item.id}});
 assert.equal(line.allocatedShipmentQty.toString(),'4');
 assert.equal(await db.shipment.count({where:{supplierOrderId:st.child.id}}),2);
 assert.equal((await send('get',order()+'/shipments','customer')).status,404);
 assert.equal((await send('get',cust()+'/shipments','outsider')).status,404);
 assert.equal((await send('get',cust()+'/shipments','customer')).body.data.length,2);
});
test('customer-only OTP handover is verified once; first truck means PARTIALLY_DELIVERED',async()=>{
 const url=ship(st.firstShipId);
 assert.equal((await send('post',url+'/dispatch','fulfillment',{})).status,409);
 assert.equal((await send('post',cust()+'/shipments/'+st.firstShipId+'/otp','customer',{})).status,409);
 await advance(url);
 assert.equal((await send('get',order()+'/shipments','fulfillment')).body.data[0].deliveryOtpHash,undefined);
 assert.equal((await send('post',cust()+'/shipments/'+st.firstShipId+'/otp','outsider',{})).status,404);
 assert.equal((await send('post',cust()+'/shipments/'+st.firstShipId+'/otp','fulfillment',{})).status,404);
 const issue=await send('post',cust()+'/shipments/'+st.firstShipId+'/otp','customer',{});
 assert.equal(issue.status,200,JSON.stringify(issue.body));
 assert.match(issue.body.data.otp,/^[0-9]{6}$/);
 st.firstOtp=issue.body.data.otp;
 assert.equal((await send('post',cust()+'/shipments/'+st.firstShipId+'/otp','customer',{})).status,409);
 const wrong=await send('post',url+'/handover','fulfillment',
  {method:'OTP',otp:'x'.repeat(6)});
 assert.equal(wrong.status,400);
 const wrongOtp=st.firstOtp==='123456'?'123457':'123456';
 const invalid=await send('post',url+'/handover','fulfillment',{method:'OTP',otp:wrongOtp});
 assert.equal(invalid.status,422,JSON.stringify(invalid.body));
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:st.firstShipId}})).otpAttempts,1);
 const otpUrl=cust()+'/shipments/'+st.firstShipId+'/otp';
 assert.equal((await send('post',otpUrl,'outsider',{replace:true})).status,404);
 assert.equal((await send('post',otpUrl,'customer',{replace:true})).status,429);
 const old=await db.shipment.findUniqueOrThrow({where:{id:st.firstShipId}});
 const earlier=new Date(Date.now()-61000);
 const {createHmac}=require('node:crypto');
 const hash=createHmac('sha256',SECRET).update('buildto:v21:delivery:'+st.firstShipId+':'+earlier.getTime()+':'+st.firstOtp).digest('hex');
 await db.shipment.update({where:{id:st.firstShipId},data:{otpIssuedAt:earlier,deliveryOtpHash:hash}});
 const replacement=await send('post',otpUrl,'customer',{replace:true});
 assert.equal(replacement.status,200,JSON.stringify(replacement.body));
 assert.notEqual(replacement.body.data.otp,st.firstOtp);
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:st.firstShipId}})).otpAttempts,old.otpAttempts);
 assert.equal((await send('post',url+'/handover','fulfillment',{method:'OTP',otp:st.firstOtp})).status,422);
 st.firstOtp=replacement.body.data.otp;
 assert.equal((await send('post',url+'/handover','outsider',{method:'OTP',otp:st.firstOtp})).status,404);
 const success=await send('post',url+'/handover','fulfillment',{method:'OTP',otp:st.firstOtp});
 assert.equal(success.status,200,JSON.stringify(success.body));
 assert.equal(success.body.data.status,'DELIVERED');
 assert.equal(success.body.data.supplierOrderStatus,'PARTIALLY_DELIVERED');
 const replay=await send('post',url+'/handover','fulfillment',{method:'OTP',otp:st.firstOtp});
 assert.equal(replay.status,200);assert.equal(replay.body.data.replayed,true);
 const shipped=await db.shipmentItem.findFirstOrThrow({where:{shipmentId:st.firstShipId}});
 assert.equal(shipped.deliveredQty.toString(),'2');
 assert.equal(shipped.rejectedQty.toString(),'0');
 assert.equal((await db.supplierOrder.findUniqueOrThrow({where:{id:st.child.id}})).status,'PARTIALLY_DELIVERED');
 assert.equal((await send('post',order()+'/cod','fulfillment',{
  shipmentId:st.firstShipId,receiptNumber:'CASH-'+id().slice(0,12),
  note:'Not all goods have been delivered'
 },key())).status,409);
});
test('second fully delivered truck completes child and parent; COD claim is still unverified',async()=>{
 const route=ship(st.secondShipId);
 await advance(route);
 const issued=await send('post',cust()+'/shipments/'+st.secondShipId+'/otp','customer',{});
 assert.equal(issued.status,200,JSON.stringify(issued.body));
 const complete=await send('post',route+'/handover','fulfillment',
  {method:'OTP',otp:issued.body.data.otp,receivedBy:'Customer'});
 assert.equal(complete.status,200,JSON.stringify(complete.body));
 assert.equal(complete.body.data.supplierOrderStatus,'DELIVERED');
 assert.equal((await db.supplierOrder.findUniqueOrThrow({where:{id:st.child.id}})).status,'DELIVERED');
 assert.equal((await db.purchaseOrder.findUniqueOrThrow({where:{id:st.parent.id}})).status,'FULFILLED');
 assert.equal((await send('get',cust(),'customer')).body.data.paymentStatus,'COD_DUE');
 const cash=await send('post',order()+'/cod','fulfillment',{
  shipmentId:st.secondShipId,receiptNumber:'CASH-'+id().replaceAll('-').slice(0,20),
  note:'Customer physically paid cash at full handover'
 },key());
 assert.equal(cash.status,201,JSON.stringify(cash.body));
 assert.equal(cash.body.data.status,'RECORDED');
 assert.equal((await send('get',cust(),'customer')).body.data.paymentStatus,'COD_RECORDED_UNVERIFIED');
});
test('no supplier self-approval of delivery exception and no unproven online fulfillment',async()=>{
 const extra=await completeOnline('1');
 st.online=extra;
 // Batch 5: funded reject succeeds on its own order and reserves a child
 // refund; the accept/ship flow below keeps using its own funded order.
 const refused=await completeOnline('1');
 const reject=await send('post',sup()+'/orders/'+refused.child.id+'/reject',
  'fulfillment',{reason:'Cannot supply the material'});
 assert.equal(reject.status,200,JSON.stringify(reject.body));
 assert.equal(reject.body.data.status,'REJECTED');
 assert.ok(reject.body.data.refundRequestId);
 assert.equal(reject.body.data.refundAmountPaise,refused.money.toString());
 const accept=await send('post',sup()+'/orders/'+extra.child.id+'/accept','fulfillment',{});
 assert.equal(accept.status,200,JSON.stringify(accept.body));
 const made=await send('post',sup()+'/orders/'+extra.child.id+'/shipments','fulfillment',{
  warehouseId:st.warehouse.id,lines:[{orderItemId:extra.item.id,quantity:'1'}]
 },key());
 assert.equal(made.status,201,JSON.stringify(made.body));
 st.onlineShipId=made.body.data.id;
 await advance(ship(st.onlineShipId));
 const endpoint='/api/v2/admin/shipments/'+st.onlineShipId+'/exception-approve';
 assert.equal((await send('post',endpoint,'fulfillment',{
  reason:'Supervisor unreachable during delivery handover'
 })).status,403);
 assert.equal((await send('post',endpoint,'conflicted',{
  reason:'Supplier manager must not self-approve delivery'
 })).status,403);
 assert.equal((await send('post',ship(st.onlineShipId)+'/handover','fulfillment',{
  method:'EXCEPTION'
 })).status,409);
 const granted=await send('post',endpoint,'admin',{
  reason:'Independent support review of verified recipient handover'
 });
 assert.equal(granted.status,200,JSON.stringify(granted.body));
 assert.equal(granted.body.data.approved,true);
 const done=await send('post',ship(st.onlineShipId)+'/handover','fulfillment',{
  method:'EXCEPTION',receivedBy:'Recipient'
 });
 assert.equal(done.status,200,JSON.stringify(done.body));
 assert.equal(done.body.data.handoverMethod,'APPROVED_EXCEPTION');
 assert.equal((await db.purchaseOrder.findUniqueOrThrow({where:{id:extra.parent.id}})).status,'FULFILLED');
 const orderView=await send('get','/api/v2/orders/'+extra.parent.id,'customer');
 assert.equal(orderView.body.data.paymentStatus,'CAPTURED',
  'A captured Razorpay order must stay paid even after fulfillment.');
});
test('five incorrect OTPs persist lockout, including concurrent retries',async()=>{
 const extra=await completeOnline('1');
 await send('post',sup()+'/orders/'+extra.child.id+'/accept','fulfillment',{});
 const planned=await send('post',sup()+'/orders/'+extra.child.id+'/shipments','fulfillment',{
  warehouseId:st.warehouse.id,lines:[{orderItemId:extra.item.id,quantity:'1'}]
 },key());
 assert.equal(planned.status,201,JSON.stringify(planned.body));
 const shipmentId=planned.body.data.id;
 await advance(ship(shipmentId));
 const issue=await send('post','/api/v2/orders/'+extra.parent.id+'/shipments/'+shipmentId+'/otp',
  'customer',{});
 assert.equal(issue.status,200);
 const wrong=issue.body.data.otp==='444444'?'444445':'444444';
 for(let i=1;i<=5;i++){
  const result=await send('post',ship(shipmentId)+'/handover','fulfillment',
   {method:'OTP',otp:wrong});
  assert.equal(result.status,i===5?429:422,JSON.stringify(result.body));
 }
 const sh=await db.shipment.findUniqueOrThrow({where:{id:shipmentId}});
 assert.equal(sh.otpAttempts,5);
 assert(sh.otpLockedUntil>new Date());
 assert.equal((await send('post',ship(shipmentId)+'/handover','fulfillment',
  {method:'OTP',otp:issue.body.data.otp})).status,429);
 assert.equal((await send('post','/api/v2/orders/'+extra.parent.id+'/shipments/'+shipmentId+'/otp',
  'customer',{})).status,429);
 assert.equal((await db.purchaseOrder.findUniqueOrThrow({where:{id:extra.parent.id}})).status,'CONFIRMED');
});
test('supplier can refuse an unpaid child without cancelling other supplier children',async()=>{
 const another=await db.supplier.create({data:{
  slug:'ship-other-'+id(),legalName:'Second Supplier',displayName:'Second',
  approval:'APPROVED'
 }});
 const part=await newParent('1');
 await db.supplierOrder.create({data:{
  purchaseOrderId:part.parent.id,supplierId:another.id,
  subtotalPaise:10000n,totalPaise:10000n
 }});
 await db.inventoryBalance.update({where:{id:st.balance.id},data:{
  reservedQty:{increment:qty('1')}
 }});
 const hold=await db.inventoryReservation.create({data:{
  orderItemId:part.item.id,balanceId:st.balance.id,quantity:qty('1'),
  state:'HELD',expiresAt:new Date(Date.now()+1200000)
 }});
 const r=await send('post',sup()+'/orders/'+part.child.id+'/reject',
  'fulfillment',{reason:'Unpaid order cannot be supplied from this warehouse'});
 assert.equal(r.status,200,JSON.stringify(r.body));
 assert.equal(r.body.data.status,'REJECTED');
 assert.equal((await db.inventoryReservation.findUniqueOrThrow({where:{id:hold.id}})).state,'RELEASED');
 assert.equal((await db.purchaseOrder.findUniqueOrThrow({where:{id:part.parent.id}})).status,
  'PARTIALLY_CANCELLED');
 assert.equal((await db.supplierOrder.findFirstOrThrow({where:{
  purchaseOrderId:part.parent.id,supplierId:another.id}})).status,'PENDING_ACCEPTANCE');
 assert.equal((await send('post',sup()+'/orders/'+part.child.id+'/reject',
  'fulfillment',{reason:'Unpaid order cannot be supplied from this warehouse'})).body.data.replayed,true);
});

test('captured fulfillment survives a previous failed UPI payment attempt',async()=>{
 const extra=await completeOnline('1');
 await db.paymentAttempt.create({data:{
  purchaseOrderId:extra.parent.id,provider:'RAZORPAY',
  paymentMethod:'UPI',status:'FAILED',amountPaise:extra.money,
  idempotencyKey:key()
 }});
 const route=sup()+'/orders/'+extra.child.id;
 const a=await send('post',route+'/accept','fulfillment',{});
 assert.equal(a.status,200,JSON.stringify(a.body));
 const b=await send('post',route+'/shipments','fulfillment',{
  warehouseId:st.warehouse.id,lines:[{orderItemId:extra.item.id,quantity:'1'}]
 },key());
 assert.equal(b.status,201,JSON.stringify(b.body));
});
test('cancelled planned and packed lorries release allocated quantity exactly once',async()=>{
 const extra=await completeOnline('1');
 const route=sup()+'/orders/'+extra.child.id;
 assert.equal((await send('post',route+'/accept','fulfillment',{})).status,200);
 const plan=()=>send('post',route+'/shipments','fulfillment',{
  warehouseId:st.warehouse.id,lines:[{orderItemId:extra.item.id,quantity:'1'}]
 },key());
 const planned=await plan();
 assert.equal(planned.status,201,JSON.stringify(planned.body));
 const a=ship(planned.body.data.id)+'/cancel';
 assert.equal((await send('post',a,'outsider',{reason:'Truck unavailable'})).status,404);
 const done=await send('post',a,'fulfillment',{reason:'Truck unavailable before loading'});
 assert.equal(done.status,200,JSON.stringify(done.body));
 assert.equal((await db.supplierOrderItem.findUniqueOrThrow({where:{id:extra.item.id}}))
  .allocatedShipmentQty.toString(),'0');
 assert.equal((await send('post',a,'fulfillment',{reason:'Truck unavailable before loading'})).body.data.replayed,true);
 const next=await plan();assert.equal(next.status,201,JSON.stringify(next.body));
 const second=ship(next.body.data.id);
 assert.equal((await send('post',second+'/pack','fulfillment',{})).status,200);
 assert.equal((await send('post',second+'/cancel','fulfillment',{reason:'Crane breakdown before dispatch'})).status,200);
 assert.equal((await db.supplierOrderItem.findUniqueOrThrow({where:{id:extra.item.id}}))
  .allocatedShipmentQty.toString(),'0');
 const final=await plan();assert.equal(final.status,201,JSON.stringify(final.body));
 await advance(ship(final.body.data.id));
 assert.equal((await send('post',ship(final.body.data.id)+'/cancel','fulfillment',{
  reason:'Already dispatched; this cannot be silently cancelled'
 })).status,409);
});
test('verified partially rejected material frees only rejected allocation for replacement shipment',async()=>{
 const extra=await completeOnline('3');
 const route=sup()+'/orders/'+extra.child.id;
 assert.equal((await send('post',route+'/accept','fulfillment',{})).status,200);
 const plan=quantity=>send('post',route+'/shipments','fulfillment',{
  warehouseId:st.warehouse.id,lines:[{orderItemId:extra.item.id,quantity}]
 },key());
 const original=await plan('3');
 assert.equal(original.status,201,JSON.stringify(original.body));
 const first=ship(original.body.data.id);
 await advance(first);
 const otp=await send('post','/api/v2/orders/'+extra.parent.id+'/shipments/'+original.body.data.id+'/otp',
  'customer',{});
 assert.equal(otp.status,200,JSON.stringify(otp.body));
 const partial=await send('post',first+'/handover','fulfillment',{
  method:'OTP',otp:otp.body.data.otp,
  lines:[{orderItemId:extra.item.id,deliveredQty:'2',rejectedQty:'1',rejectionReason:'DAMAGED'}]
 });
 assert.equal(partial.status,200,JSON.stringify(partial.body));
 assert.equal(partial.body.data.status,'PARTIALLY_DELIVERED');
 assert.equal(partial.body.data.rejectedQty,'1');
 assert.equal((await db.supplierOrderItem.findUniqueOrThrow({where:{id:extra.item.id}}))
  .allocatedShipmentQty.toString(),'2');
 const wrong=await send('post',first+'/handover','fulfillment',{
  method:'OTP',otp:otp.body.data.otp,
  lines:[{orderItemId:extra.item.id,deliveredQty:'1',rejectedQty:'2',rejectionReason:'DAMAGED'}]
 });
 assert.equal(wrong.status,409);
 const replacement=await plan('1');
 assert.equal(replacement.status,201,JSON.stringify(replacement.body));
 assert.equal((await db.supplierOrderItem.findUniqueOrThrow({where:{id:extra.item.id}}))
  .allocatedShipmentQty.toString(),'3');
 assert.equal((await plan('1')).status,409,'replacements cannot overship purchased qty');
 const second=ship(replacement.body.data.id);
 await advance(second);
 const otp2=await send('post','/api/v2/orders/'+extra.parent.id+
   '/shipments/'+replacement.body.data.id+'/otp','customer',{});
 assert.equal(otp2.status,200,JSON.stringify(otp2.body));
 const receipt=await send('post',second+'/handover','fulfillment',{
  method:'OTP',otp:otp2.body.data.otp
 });
 assert.equal(receipt.status,200,JSON.stringify(receipt.body));
 assert.equal(receipt.body.data.supplierOrderStatus,'DELIVERED');
 assert.equal((await db.supplierOrder.findUniqueOrThrow({where:{id:extra.child.id}})).status,'DELIVERED');
 const counts=await db.shipmentItem.findMany({where:{shipment:{supplierOrderId:extra.child.id}}});
 assert.equal(counts.reduce((acc,l)=>acc.plus(l.deliveredQty),qty('0')).toString(),'3');
});

test('best selling reflects actual OTP and approved exception handovers, not unpaid or merely dispatched orders',async()=>{
 const city=await db.city.create({data:{code:'BS'+id().slice(0,8),name:'Shipment ranking city',stateCode:'TG',countryCode:'IN',active:true}});
 const area=await db.serviceArea.create({data:{cityId:city.id,name:'Delivery area',postalCodes:['500001'],active:true}});
 const address=await db.address.create({data:{userId:users.customer.id,cityId:city.id,label:'Site',recipientName:'Customer',phoneE164:'+919876543210',line1:'Site',locality:'Site',postalCode:'500001'}});
 await db.supplierServiceArea.create({data:{supplierId:st.supplier.id,areaId:area.id,active:true}});
 await db.supplierDeliveryRate.create({data:{supplierId:st.supplier.id,areaId:area.id,active:true,effectiveFrom:new Date(Date.now()-60000)}});
 const ops=await db.user.create({data:{displayName:'Schedule reviewer'}});
 await db.adminMembership.create({data:{userId:ops.id,role:'OPERATIONS',active:true}});
 const draft=await db.supplierOperatingSchedule.create({data:{supplierId:st.supplier.id,revision:1,timezone:'Asia/Kolkata',weeklyHours:Array.from({length:7},()=>[[0,1440]]),exceptions:{}}});
 const at=new Date();await db.supplierOperatingSchedule.update({where:{id:draft.id},data:{reviewStatus:'APPROVED',reviewedByUserId:ops.id,reviewedAt:at,effectiveFrom:at}});
 await db.inventoryBalance.update({where:{id:st.balance.id},data:{onHandQty:'100'}});
 const result=await send('get','/api/v2/me/home/best-selling?addressId='+address.id+'&areaId='+area.id,'customer');
 assert.equal(result.status,200,JSON.stringify(result.body));assert.equal(result.body.data.items.length,1);
 const product=result.body.data.items[0];assert.equal(product.id,st.listing.productId);
 // First two-truck COD order, approved-exception online order, and partial
 // OTP/replacement order each count once. All other orders lack handover.
 assert.equal(product.deliveredOrderCount,3);
});

async function rejectionFixture(quantity){
 const before=await db.inventoryBalance.findUniqueOrThrow({where:{id:st.balance.id}});
 const extra=await completeOnline(quantity,true);
 const route=sup()+'/orders/'+extra.child.id;
 assert.equal((await send('post',route+'/accept','fulfillment',{})).status,200);
 const committed=await db.inventoryBalance.findUniqueOrThrow({where:{id:st.balance.id}});
 assert(committed.onHandQty.eq(before.onHandQty.minus(qty(quantity))));
 assert(committed.reservedQty.eq(before.reservedQty));
 const plan=amount=>send('post',route+'/shipments','fulfillment',{
  warehouseId:st.warehouse.id,lines:[{orderItemId:extra.item.id,quantity:amount}]
 },key());
 const made=async amount=>{
  const r=await plan(amount);assert.equal(r.status,201,JSON.stringify(r.body));
  return r.body.data.id;
 };
 const otp=async shipmentId=>{
  const r=await send('post','/api/v2/orders/'+extra.parent.id+'/shipments/'+shipmentId+'/otp','customer',{});
  assert.equal(r.status,200,JSON.stringify(r.body));return r.body.data.otp;
 };
 return {extra,route,committed,plan,made,otp};
}
async function assertRejectedStock(f){
 const balance=await db.inventoryBalance.findUniqueOrThrow({where:{id:st.balance.id}});
 assert(balance.onHandQty.eq(f.committed.onHandQty));
 assert(balance.reservedQty.eq(f.committed.reservedQty));
 assert.equal(balance.version,f.committed.version);
 const reservation=await db.inventoryReservation.findUniqueOrThrow({where:{id:f.extra.reservationId}});
 assert.equal(reservation.state,'COMMITTED');
 assert(reservation.quantity.eq(f.extra.item.quantity));
 assert.equal(await db.stockMovement.count({where:{referenceKey:'sale:'+reservation.id}}),1);
 assert.equal(await db.refundRequest.count({where:{purchaseOrderId:f.extra.parent.id}}),0);
 assert.equal(await db.settlementLine.count({where:{supplierOrderId:f.extra.child.id}}),0);
}
test('all rejected OTP records one failed handover, retains consumed stock and previous deliveries, opens scoped review',async()=>{
 const f=await rejectionFixture('4');
 const first=await f.made('1'),failed=await f.made('2'),last=await f.made('1');
 await advance(ship(first));
 const accepted=await send('post',ship(first)+'/handover','fulfillment',{method:'OTP',otp:await f.otp(first)});
 assert.equal(accepted.status,200,JSON.stringify(accepted.body));
 await advance(ship(failed));
 const endpoint=ship(failed)+'/handover';
 const expired=await f.otp(failed);
 const lines=[{orderItemId:f.extra.item.id,deliveredQty:'0',rejectedQty:'2',rejectionReason:'DAMAGED'}];
 await db.shipment.update({where:{id:failed},data:{otpExpiresAt:new Date(Date.now()-1000)}});
 const stale=await send('post',endpoint,'fulfillment',{method:'OTP',otp:expired,lines});
 assert.equal(stale.status,409,JSON.stringify(stale.body));
 assert.equal(stale.body.error.code,'OTP_EXPIRED');
 assert.equal(await db.supportCase.count({where:{purchaseOrderId:f.extra.parent.id}}),0);
 const code=await f.otp(failed);
 const body={method:'OTP',otp:code,lines};
 assert.equal((await send('post',endpoint,'outsider',body)).status,404);
 assert.equal((await send('post',endpoint,'viewer',body)).status,403);
 assert.equal((await send('post',endpoint,'fulfillment',{...body,lines:[{...lines[0],rejectionReason:undefined}]})).status,400);
 assert.equal((await send('post',endpoint,'fulfillment',{...body,otp:code==='123456'?'123457':'123456'})).status,422);
 assert.equal((await send('post',ship(failed)+'/cancel','fulfillment',{reason:'Cannot cancel a dispatched shipment'})).status,409);
 const responses=await Promise.all([send('post',endpoint,'fulfillment',body),send('post',endpoint,'fulfillment',body)]);
 for(const r of responses){assert.equal(r.status,200,JSON.stringify(r.body));assert.equal(r.body.data.status,'FAILED');}
 assert.equal(responses.filter(r=>r.body.data.replayed===false).length,1);
 assert.equal(responses.filter(r=>r.body.data.replayed===true).length,1);
 const review=responses[0].body.data.failureReview;
 assert.deepEqual(responses[1].body.data.failureReview,review);
 assert.equal(await db.supportCase.count({where:{purchaseOrderId:f.extra.parent.id}}),1);
 assert.equal(await db.shipmentEvent.count({where:{shipmentId:failed,toStatus:'FAILED'}}),1);
 const shipment=await db.shipment.findUniqueOrThrow({where:{id:failed},include:{items:true}});
 assert.equal(shipment.deliveredAt,null);assert(shipment.otpVerifiedAt);
 assert.equal(shipment.items[0].deliveredQty.toString(),'0');
 assert.equal(shipment.items[0].rejectedQty.toString(),'2');
 assert.equal((await db.supplierOrderItem.findUniqueOrThrow({where:{id:f.extra.item.id}})).allocatedShipmentQty.toString(),'2');
 assert.equal((await db.supplierOrder.findUniqueOrThrow({where:{id:f.extra.child.id}})).status,'PARTIALLY_DELIVERED');
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:first}})).status,'DELIVERED');
 const replay=await send('post',endpoint,'fulfillment',body);
 assert.equal(replay.body.data.replayed,true);
 assert.equal((await send('post',endpoint,'fulfillment',{...body,lines:[{...lines[0],rejectionReason:'OTHER'}]})).status,409);
 assert.equal((await send('post',endpoint,'fulfillment',{...body,otp:code==='123456'?'123457':'123456'})).status,409);
 assert.equal((await send('post',endpoint,'fulfillment',{method:'EXCEPTION',lines})).status,409);
 assert.equal((await send('post',endpoint,'fulfillment',{method:'OTP',otp:code})).status,409);
 const blocked=await f.plan('2');assert.equal(blocked.status,409,JSON.stringify(blocked.body));
 assert.equal(blocked.body.error.code,'REJECTED_HANDOVER_REVIEW_REQUIRED');
 const own=await send('get','/api/v2/orders/'+f.extra.parent.id+'/shipments','customer');
 const supView=await send('get',f.route+'/shipments','fulfillment');
 for(const r of [own,supView]){
  assert.equal(r.status,200,JSON.stringify(r.body));
  const found=r.body.data.find(x=>x.id===failed);
  assert.equal(found.status,'FAILED');assert.equal(found.deliveredAt,null);
  assert.deepEqual(found.failureReview,review);
  assert.equal(found.deliveryOtpHash,undefined);
  assert.equal(found.events.find(x=>x.toStatus==='FAILED').rejectedLines[0].reason,'DAMAGED');
 }
 const adminPath='/api/v2/admin/support/cases/'+review.caseId;
 assert.equal((await send('get',adminPath,'viewer')).status,403);
 const admin=await send('get',adminPath,'admin');
 assert.equal(admin.status,200,JSON.stringify(admin.body));
 assert.match(admin.body.data.subject,/All materials rejected/);
 assert.match(admin.body.data.messages[0].body,/DAMAGED/);
 const customerPath='/api/v2/support/cases/'+review.caseId;
 assert.equal((await send('get',customerPath,'outsider')).status,404);
 assert.equal((await send('get',customerPath,'customer')).status,200);
 assert.equal((await send('patch',adminPath,'admin',{status:'IN_PROGRESS',note:'Review carrier custody and authorized disposition.'})).status,200);
 assert.equal((await send('get',customerPath,'customer')).body.data.status,'IN_PROGRESS');
 await advance(ship(last));
 const final=await send('post',ship(last)+'/handover','fulfillment',{method:'OTP',otp:await f.otp(last)});
 assert.equal(final.status,200,JSON.stringify(final.body));
 assert.equal(final.body.data.supplierOrderStatus,'PARTIALLY_DELIVERED');
 assert.notEqual((await db.purchaseOrder.findUniqueOrThrow({where:{id:f.extra.parent.id}})).status,'FULFILLED');
 await assertRejectedStock(f);
});
test('zero accepted approved exception stays failed, with no delivery or financial result',async()=>{
 const f=await rejectionFixture('1');
 const shipmentId=await f.made('1');
 await advance(ship(shipmentId));
 const endpoint=ship(shipmentId)+'/handover';
 const lines=[{orderItemId:f.extra.item.id,deliveredQty:'0',rejectedQty:'1',rejectionReason:'WRONG_MATERIAL'}];
 const body={method:'EXCEPTION',lines};
 assert.equal((await send('post',endpoint,'fulfillment',body)).status,409);
 const approval='/api/v2/admin/shipments/'+shipmentId+'/exception-approve';
 const note={reason:'Independently verified all goods rejected at site.'};
 assert.equal((await send('post',approval,'conflicted',note)).status,403);
 assert.equal((await send('post',approval,'admin',note)).status,200);
 const done=await send('post',endpoint,'fulfillment',body);
 assert.equal(done.status,200,JSON.stringify(done.body));
 assert.equal(done.body.data.status,'FAILED');
 assert.equal(done.body.data.supplierOrderStatus,'DISPATCHED');
 assert.equal(done.body.data.handoverMethod,'APPROVED_EXCEPTION');
 assert.equal((await send('post',endpoint,'fulfillment',body)).body.data.replayed,true);
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:shipmentId}})).deliveredAt,null);
 assert.equal((await db.supplierOrderItem.findUniqueOrThrow({where:{id:f.extra.item.id}})).allocatedShipmentQty.toString(),'0');
 assert.equal((await db.purchaseOrder.findUniqueOrThrow({where:{id:f.extra.parent.id}})).status,'CONFIRMED');
 assert.equal(await db.supportCase.count({where:{purchaseOrderId:f.extra.parent.id}}),1);
 assert.equal((await f.plan('1')).status,409);
 await assertRejectedStock(f);
});

test('explicit disposition survives generic closure and allocates genuine replacement stock exactly once',async(t)=>{
 const previousApi=api;api=freshApi();t.after(()=>{api=previousApi;});
 const f=await rejectionFixture('3');
 const first=await f.made('1'),failed=await f.made('1');
 await advance(ship(first));
 assert.equal((await send('post',ship(first)+'/handover','fulfillment',
  {method:'OTP',otp:await f.otp(first)})).status,200);
 await advance(ship(failed));
 const handover={method:'OTP',otp:await f.otp(failed),
  lines:[{orderItemId:f.extra.item.id,deliveredQty:'0',rejectedQty:'1',rejectionReason:'DAMAGED'}]};
 const done=await send('post',ship(failed)+'/handover','fulfillment',handover);
 assert.equal(done.status,200,JSON.stringify(done.body));
 const review=done.body.data.failureReview;
 const path='/api/v2/admin/support/cases/'+review.caseId;
 const decision=path+'/shipment-disposition';
 const body={disposition:'REPLACE',note:'Customer agreed to exact replacement of the damaged material.',custody:'Carrier retains damaged goods separately from sellable stock.'};
 assert.equal((await f.plan('1')).body.error.code,'REJECTED_HANDOVER_REVIEW_REQUIRED');
 for(const status of ['RESOLVED','CLOSED']){
  const r=await send('patch',path,'admin',{status,note:'Generic case state only, not shipment authorization.'});
  assert.equal(r.status,200,JSON.stringify(r.body));
 }
 assert.equal((await f.plan('1')).body.error.code,'REJECTED_HANDOVER_REVIEW_REQUIRED');
 const queue=await send('get','/api/v2/admin/support/cases?page=true','admin');
 assert(queue.body.data.items.some(c=>c.id===review.caseId));
 assert.equal((await send('get',path,'admin')).body.data.shipmentReview.disposition,'PENDING');
 for(const actor of ['customer','viewer','conflicted']){
  assert.equal((await send('post',decision,actor,body)).status,403);
 }
 assert.equal((await send('post',decision,'admin',{...body,custody:'short'})).status,400);
 await assertRejectedStock(f);
 const balance=await db.inventoryBalance.findUniqueOrThrow({where:{id:st.balance.id}});
 await db.inventoryBalance.update({where:{id:balance.id},data:{onHandQty:balance.reservedQty,version:{increment:1}}});
 const insufficient=await send('post',decision,'admin',body);
 assert.equal(insufficient.status,409,JSON.stringify(insufficient.body));
 assert.equal(insufficient.body.error.code,'REPLACEMENT_STOCK_UNAVAILABLE');
 assert.equal(await db.shipment.count({where:{supplierOrderId:f.extra.child.id}}),2);
 assert.equal((await send('get',path,'admin')).body.data.shipmentReview.disposition,'PENDING');
 await db.inventoryBalance.update({where:{id:balance.id},data:{onHandQty:balance.onHandQty,version:{increment:1}}});
 const before=await db.inventoryBalance.findUniqueOrThrow({where:{id:balance.id}});
 const pair=await Promise.all([send('post',decision,'admin',body),send('post',decision,'admin',body)]);
 for(const r of pair)assert.equal(r.status,200,JSON.stringify(r.body));
 assert.equal(pair.filter(r=>r.body.data.replayed===false).length,1);
 assert.equal(pair.filter(r=>r.body.data.replayed===true).length,1);
 const replacementId=pair[0].body.data.replacementShipmentId;
 assert.equal(pair[1].body.data.replacementShipmentId,replacementId);
 const safe='Replacement authorized. Check shipment tracking or contact Support for the current status.';
 const publicReview={caseId:review.caseId,caseNumber:review.caseNumber,disposition:'REPLACE',replacementShipmentId:replacementId,nextStep:safe};
 const noPrivate=value=>{assert(!JSON.stringify(value).includes(body.note));assert(!JSON.stringify(value).includes(body.custody));};
 for(const result of pair){noPrivate(result.body);assert.equal(result.body.data.nextStep,safe);}
 const handoverReplay=await send('post',ship(failed)+'/handover','fulfillment',handover);
 assert.equal(handoverReplay.status,200,JSON.stringify(handoverReplay.body));
 assert.equal(handoverReplay.body.data.replayed,true);
 assert.deepEqual(handoverReplay.body.data.failureReview,publicReview);
 const adminDetail=await send('get',path,'admin');
 assert.equal(adminDetail.status,200,JSON.stringify(adminDetail.body));
 assert.equal(adminDetail.body.data.shipmentReview.note,body.note);
 assert.equal(adminDetail.body.data.shipmentReview.custody,body.custody);
 assert.equal(adminDetail.body.data.messages.filter(m=>m.internal&&m.body.includes(body.note)&&m.body.includes(body.custody)).length,1);
 const customerPath='/api/v2/support/cases/'+review.caseId;
 const customerDetail=await send('get',customerPath,'customer');
 assert.equal(customerDetail.status,200,JSON.stringify(customerDetail.body));noPrivate(customerDetail.body);
 assert.equal(customerDetail.body.data.messages.filter(m=>m.body===safe).length,1);
 const audit=await db.auditEvent.findFirstOrThrow({where:{entityType:'Shipment',entityId:failed,action:'REJECTED_SHIPMENT_DISPOSITION'}});
 assert.equal(audit.afterState.note,body.note);assert.equal(audit.afterState.custody,body.custody);
 // Simulate the pre-fix generated history exactly, without modifying the event or audit.
 const legacyBody='Replacement planned with newly allocated stock: '+replacementId+' Custody: '+body.custody+'. Decision: '+body.note;
 const legacy=await db.supportMessage.create({data:{caseId:review.caseId,authorId:users.admin.id,internal:false,body:legacyBody,createdAt:audit.createdAt}});
 const reply=await db.supportMessage.create({data:{caseId:review.caseId,authorId:users.admin.id,internal:false,
  body:legacyBody,createdAt:new Date(audit.createdAt.getTime()+1000)}});
 const other=await db.supportMessage.create({data:{caseId:review.caseId,authorId:users.customer.id,internal:false,
  body:'Custody: Please contact me. Decision: I need assistance.',createdAt:audit.createdAt}});
 const history=await send('get',customerPath,'customer');
 assert.equal(history.status,200,JSON.stringify(history.body));
 assert.equal(history.body.data.messages.find(m=>m.id===legacy.id).body,safe);
 assert.equal(history.body.data.messages.find(m=>m.id===reply.id).body,legacyBody);
 assert.equal(history.body.data.messages.find(m=>m.id===other.id).body,other.body);
 assert.equal((await db.supportMessage.findUniqueOrThrow({where:{id:legacy.id}})).body,legacyBody);
 const older=await send('get',customerPath+'?before='+reply.id,'customer');
 assert.equal(older.status,200,JSON.stringify(older.body));
 assert.equal(older.body.data.messages.find(m=>m.id===legacy.id).body,safe);
 assert(!older.body.data.messages.some(m=>m.id===reply.id));
 const after=await db.inventoryBalance.findUniqueOrThrow({where:{id:balance.id}});
 assert(after.onHandQty.eq(before.onHandQty.minus(qty('1'))));
 assert(after.reservedQty.eq(before.reservedQty));
 assert.equal(after.version,before.version+1);
 assert.equal(await db.stockMovement.count({where:{referenceKey:'replacement:'+failed+':'+f.extra.item.id}}),1);
 assert.equal((await db.inventoryReservation.findUniqueOrThrow({where:{id:f.extra.reservationId}})).state,'COMMITTED');
 assert.equal((await send('post',decision,'admin',{...body,disposition:'LEAVE_UNDELIVERED'})).status,409);
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:failed}})).status,'FAILED');
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:first}})).status,'DELIVERED');
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:replacementId}})).status,'PLANNED');
 assert.equal((await send('post',ship(replacementId)+'/cancel','fulfillment',{reason:'Do not silently release consumed replacement stock'})).status,409);
 for(const [url,actor] of [[f.route+'/shipments','fulfillment'],['/api/v2/orders/'+f.extra.parent.id+'/shipments','customer']]){
  const visible=await send('get',url,actor);
  assert.equal(visible.status,200,JSON.stringify(visible.body));
  assert.deepEqual(visible.body.data.find(s=>s.id===failed).failureReview,publicReview);
  noPrivate(visible.body);
  assert.equal(visible.body.data.find(s=>s.id===replacementId).replacementForShipmentId,failed);
 }
 const remaining=await f.made('1');
 assert.equal((await f.plan('1')).status,409);
 for(const shipmentId of [remaining,replacementId]){
  await advance(ship(shipmentId));
  const result=await send('post',ship(shipmentId)+'/handover','fulfillment',{method:'OTP',otp:await f.otp(shipmentId)});
  assert.equal(result.status,200,JSON.stringify(result.body));
 }
 assert.equal((await db.purchaseOrder.findUniqueOrThrow({where:{id:f.extra.parent.id}})).status,'FULFILLED');
 assert.equal(await db.refundRequest.count({where:{purchaseOrderId:f.extra.parent.id}}),0);
 assert.equal(await db.settlementLine.count({where:{supplierOrderId:f.extra.child.id}}),0);
});
test('reviewed undelivered disposition never reuses rejected stock or marks it delivered',async(t)=>{
 const previousApi=api;api=freshApi();t.after(()=>{api=previousApi;});
 const f=await rejectionFixture('2');
 const failed=await f.made('1');await advance(ship(failed));
 const done=await send('post',ship(failed)+'/handover','fulfillment',{
  method:'OTP',otp:await f.otp(failed),lines:[{orderItemId:f.extra.item.id,deliveredQty:'0',rejectedQty:'1',rejectionReason:'WRONG_MATERIAL'}]
 });
 assert.equal(done.status,200,JSON.stringify(done.body));
 const review=done.body.data.failureReview;
 const path='/api/v2/admin/support/cases/'+review.caseId+'/shipment-disposition';
 const body={disposition:'LEAVE_UNDELIVERED',note:'No replacement authorized; separately review financial obligations.',custody:'Wrong materials remain segregated with carrier.'};
 const result=await send('post',path,'admin',body);
 assert.equal(result.status,200,JSON.stringify(result.body));
 assert.equal(result.body.data.replacementShipmentId,null);
 const retry=await send('post',path,'admin',body);
 assert.equal(retry.body.data.replayed,true);
 const safe='Reviewed outcome: rejected quantities remain undelivered. Contact Support for next steps.';
 for(const response of [result,retry]){
  assert.equal(response.body.data.nextStep,safe);
  assert.equal(response.body.data.note,undefined);assert.equal(response.body.data.custody,undefined);
 }
 const customer=await send('get','/api/v2/support/cases/'+review.caseId,'customer');
 assert.equal(customer.status,200,JSON.stringify(customer.body));
 assert(!JSON.stringify(customer.body).includes(body.note));assert(!JSON.stringify(customer.body).includes(body.custody));
 assert(customer.body.data.messages.some(m=>m.body===safe&&!m.internal));
 assert.equal((await f.plan('2')).status,409);
 const remaining=await f.made('1');
 assert.equal((await f.plan('1')).status,409);
 await advance(ship(remaining));
 const delivery=await send('post',ship(remaining)+'/handover','fulfillment',{method:'OTP',otp:await f.otp(remaining)});
 assert.equal(delivery.status,200,JSON.stringify(delivery.body));
 assert.equal(delivery.body.data.supplierOrderStatus,'PARTIALLY_DELIVERED');
 assert.notEqual((await db.purchaseOrder.findUniqueOrThrow({where:{id:f.extra.parent.id}})).status,'FULFILLED');
 assert.equal((await db.shipment.findUniqueOrThrow({where:{id:failed}})).deliveredAt,null);
 await assertRejectedStock(f);
});

for(const scenario of [
 {state:'PLANNED',credit:'1',segregated:'0'},
 {state:'PACKED',credit:'0',segregated:'1'},
 {state:'PACKED',credit:'0.5',segregated:'0.5'},
 {state:'DISPATCHED',credit:'1',segregated:'0'}
]){
 test('replacement custody '+scenario.state+' verified '+scenario.credit,async(t)=>{
  // Keep real HTTP authorization and rate limits, but isolate each scenario's counters.
  const previousApi=api;
  api=freshApi();
  t.after(()=>{api=previousApi;});
  const f=await rejectionFixture('2');
  const first=await f.made('1'),failed=await f.made('1');
  await advance(ship(first));
  assert.equal((await send('post',ship(first)+'/handover','fulfillment',{method:'OTP',otp:await f.otp(first)})).status,200);
  await advance(ship(failed));
  const rejected=await send('post',ship(failed)+'/handover','fulfillment',{
   method:'OTP',otp:await f.otp(failed),lines:[{orderItemId:f.extra.item.id,deliveredQty:'0',rejectedQty:'1',rejectionReason:'DAMAGED'}]
  });
  assert.equal(rejected.status,200,JSON.stringify(rejected.body));
  const caseId=rejected.body.data.failureReview.caseId;
  const base='/api/v2/admin/support/cases/'+caseId;
  const authorization={disposition:'REPLACE',note:'Authorize exact new replacement material.',custody:'Originally rejected stock remains segregated.'};
  const approved=await send('post',base+'/shipment-disposition','admin',authorization);
  assert.equal(approved.status,200,JSON.stringify(approved.body));
  const replacement=approved.body.data.replacementShipmentId;
  if(scenario.state!=='PLANNED')assert.equal((await send('post',ship(replacement)+'/pack','fulfillment',{})).status,200);
  if(scenario.state==='DISPATCHED')assert.equal((await send('post',ship(replacement)+'/dispatch','fulfillment',{})).status,200);
  const read=await send('get',base,'admin');
  assert.equal(read.status,200,JSON.stringify(read.body));
  const review=read.body.data.shipmentReview;
  assert.equal(review.disposition,'REPLACE');
  assert.equal(review.replacementShipmentId,replacement);
  assert.equal(review.replacement.id,replacement);
  assert.equal(review.replacement.status,scenario.state);
  assert.equal(review.replacement.warehouseId,st.warehouse.id);
  assert.equal(review.replacement.warehouseName,st.warehouse.name);
  assert.equal(review.replacement.canCancel,scenario.state!=='DISPATCHED');
  assert.equal(review.replacement.items.length,1);
  assert.equal(review.replacement.items[0].orderItemId,f.extra.item.id);
  assert.equal(review.replacement.items[0].quantity,'1');
  assert.equal(review.replacement.items[0].minSellableQty,'0');
  assert.equal(review.replacement.items[0].maxSellableQty,scenario.state==='DISPATCHED'?'0':'1');
  const conflictedRead=await send('get',base,'conflicted');
  assert.equal(conflictedRead.status,200,JSON.stringify(conflictedRead.body));
  assert.equal(conflictedRead.body.data.shipmentReview.replacement.canCancel,false);
  assert.equal((await send('get',base,'viewer')).status,403);
  const customerCase='/api/v2/support/cases/'+caseId;
  const customerBefore=await send('get',customerCase,'customer');
  assert.equal(customerBefore.status,200,JSON.stringify(customerBefore.body));
  assert.equal(customerBefore.body.data.shipmentReview.replacement,undefined);
  const endpoint=base+'/replacements/'+replacement+'/cancel';
  const body={warehouseId:st.warehouse.id,lines:[{orderItemId:f.extra.item.id,sellableQty:scenario.credit}],
   note:'Replacement cannot proceed; independently reconciled quantities.',custody:'Verified sellable quantity returned to original warehouse; remainder segregated.'};
  const before=await db.inventoryBalance.findUniqueOrThrow({where:{id:st.balance.id}});
  const snapshot=async()=>({
   original:await db.shipment.findUniqueOrThrow({where:{id:failed},include:{items:true,events:{orderBy:{id:'asc'}}}}),
   delivered:await db.shipment.findUniqueOrThrow({where:{id:first},include:{items:true,events:{orderBy:{id:'asc'}}}}),
   parent:await db.purchaseOrder.findUniqueOrThrow({where:{id:f.extra.parent.id}}),
   order:await db.supplierOrder.findUniqueOrThrow({where:{id:f.extra.child.id}}),
   reservation:await db.inventoryReservation.findUniqueOrThrow({where:{id:f.extra.reservationId}}),
   payments:await db.paymentAttempt.findMany({where:{purchaseOrderId:f.extra.parent.id},orderBy:{id:'asc'}}),
   refunds:await db.refundRequest.count({where:{purchaseOrderId:f.extra.parent.id}}),
   settlements:await db.settlementLine.count({where:{supplierOrderId:f.extra.child.id}})
  });
  const unchanged=await snapshot();
  for(const actor of ['customer','viewer','conflicted','fulfillment'])
   assert.equal((await send('post',endpoint,actor,body)).status,403);
  assert.equal((await send('post',base+'/replacements/'+failed+'/cancel','admin',body)).status,409);
  assert.equal((await send('post',endpoint,'admin',{...body,warehouseId:id()})).status,409);
  assert.equal((await send('post',endpoint,'admin',{...body,lines:[{orderItemId:f.extra.item.id,sellableQty:'1.001'}]})).status,409);
  assert.equal((await send('post',endpoint,'admin',{...body,lines:[]})).status,400);
  assert.equal((await send('post',ship(replacement)+'/cancel','fulfillment',{reason:'Supplier cannot decide replacement custody'})).status,409);
  const creditKey='replacement-cancel:'+failed+':'+f.extra.item.id;
  const debitKey='replacement:'+failed+':'+f.extra.item.id;
  const debit=await db.stockMovement.findUniqueOrThrow({where:{referenceKey:debitKey}});
  assert.equal(debit.delta.toString(),'-1');
  if(scenario.state==='DISPATCHED'){
   assert.equal((await send('post',endpoint,'admin',body)).status,409);
   assert.equal((await db.shipment.findUniqueOrThrow({where:{id:replacement}})).status,'DISPATCHED');
   assert.deepEqual(await db.inventoryBalance.findUniqueOrThrow({where:{id:before.id}}),before);
   assert.deepEqual(await snapshot(),unchanged);
   assert.equal(await db.stockMovement.count({where:{referenceKey:creditKey}}),0);
   return;
  }
  const pair=await Promise.all([send('post',endpoint,'admin',body),send('post',endpoint,'admin',body)]);
  for(const result of pair){
   assert.equal(result.status,200,JSON.stringify(result.body));
   assert.equal(result.body.data.status,'CANCELLED');
   assert.equal(result.body.data.lines[0].sellableQty,scenario.credit);
   assert.equal(result.body.data.lines[0].segregatedQty,scenario.segregated);
   assert.equal(result.body.data.lines[0].debitId,debit.id);
  }
  assert.equal(pair.filter(x=>!x.body.data.replayed).length,1);
  assert.equal(pair.filter(x=>x.body.data.replayed).length,1);
  assert.equal((await send('post',endpoint,'admin',body)).body.data.replayed,true);
  assert.equal((await send('post',endpoint,'admin',{...body,note:'Conflicting attempted second custody decision.'})).status,409);
  const after=await db.inventoryBalance.findUniqueOrThrow({where:{id:before.id}});
  assert(after.onHandQty.eq(before.onHandQty.plus(qty(scenario.credit))));
  assert(after.reservedQty.eq(before.reservedQty));
  assert.equal(after.version,before.version+(qty(scenario.credit).gt(0)?1:0));
  const credit=await db.stockMovement.findUnique({where:{referenceKey:creditKey}});
  if(qty(scenario.credit).gt(0)){
   assert(credit);assert(credit.delta.eq(qty(scenario.credit)));assert.equal(credit.balanceId,debit.balanceId);
  }else assert.equal(credit,null);
  assert.deepEqual(await db.stockMovement.findUniqueOrThrow({where:{referenceKey:debitKey}}),debit);
  const cancelled=await db.shipment.findUniqueOrThrow({where:{id:replacement},include:{items:true}});
  assert.equal(cancelled.status,'CANCELLED');assert.equal(cancelled.deliveredAt,null);
  assert.equal(cancelled.items[0].deliveredQty.toString(),'0');
  assert.equal((await db.supplierOrderItem.findUniqueOrThrow({where:{id:f.extra.item.id}})).allocatedShipmentQty.toString(),'1');
  assert.equal(await db.shipmentEvent.count({where:{shipmentId:replacement,toStatus:'CANCELLED'}}),1);
  assert.equal(await db.auditEvent.count({where:{entityType:'Shipment',entityId:replacement,action:'REPLACEMENT_CUSTODY_CANCELLED'}}),1);
  const reload=await send('get',base,'admin');
  assert.equal(reload.status,200,JSON.stringify(reload.body));
  const current=reload.body.data.shipmentReview;
  assert.equal(current.disposition,'REPLACE');
  assert.equal(current.replacementShipmentId,replacement);
  assert.equal(current.replacement.id,replacement);
  assert.equal(current.replacement.status,'CANCELLED');
  assert.equal(current.replacement.canCancel,false);
  assert.equal(current.replacement.items[0].sellableQty,scenario.credit);
  assert.equal(current.replacement.items[0].segregatedQty,scenario.segregated);
  assert.equal(current.replacement.items[0].maxSellableQty,'0');
  const internal=reload.body.data.messages.filter(m=>m.internal&&m.body.includes(body.note)&&m.body.includes(body.custody));
  assert.equal(internal.length,1);
  const customer=await send('get',customerCase,'customer');
  assert.equal(customer.status,200,JSON.stringify(customer.body));
  assert.equal(customer.body.data.shipmentReview.replacement,undefined);
  assert.equal(customer.body.data.shipmentReview.disposition,'REPLACE');
  assert.equal(customer.body.data.messages.filter(m=>m.body==='Authorized replacement cancelled before dispatch. Contact Support for next steps.').length,1);
  assert(customer.body.data.messages.every(m=>!m.internal));
  assert(!JSON.stringify(customer.body).includes(body.note));
  assert(!JSON.stringify(customer.body).includes(body.custody));
  assert.equal((await send('post',base+'/shipment-disposition','admin',authorization)).body.data.replacementShipmentId,replacement);
  assert.equal(await db.shipment.count({where:{supplierOrderId:f.extra.child.id}}),3);
  assert.equal((await f.plan('1')).status,409);
  assert.equal((await send('post',ship(replacement)+'/dispatch','fulfillment',{})).status,409);
  assert.deepEqual(await snapshot(),unchanged);
 });
}
