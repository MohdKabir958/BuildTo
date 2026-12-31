
import {createHmac,randomInt,randomUUID,timingSafeEqual} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {executeIdempotently} from './idempotency';
import {publishOutbox} from './outbox';
import {verifiedFulfillmentPayment} from './payment-funding';
import {isUuid,requireAdminPermission,requireSupplierPermission} from './permissions';
import {resolveSettingsSnapshot,readMarketplaceSettings} from './marketplace-settings';
import {cancelSupplierChild,acceptByFor} from './order-cancellation';
import {fundingAnchor} from './payment-funding';
import {assertPageFlag,parseLimit} from './pagination';
import {codChildFields} from './cod-child';

type Tx=Prisma.TransactionClient;
const zero=()=>new Prisma.Decimal(0);
const active=['PLANNED','PACKED','DISPATCHED','OUT_FOR_DELIVERY','PARTIALLY_DELIVERED','DELIVERED'] as const;
const shipBaseSelect={
 id:true,shipmentNumber:true,supplierOrderId:true,supplierId:true,warehouseId:true,status:true,
 carrierName:true,carrierPhoneE164:true,vehicleLabel:true,trackingReference:true,
 scheduledFrom:true,scheduledTo:true,dispatchedAt:true,deliveredAt:true,createdAt:true,
 handoverMethod:true,otpVerifiedAt:true,exceptionApprovedAt:true,
 items:{select:{id:true,supplierOrderItemId:true,quantity:true,deliveredQty:true,rejectedQty:true},
  orderBy:{supplierOrderItemId:'asc' as const}},
};
const shipSelect={
 ...shipBaseSelect,
 events:{select:{id:true,fromStatus:true,toStatus:true,createdAt:true,detail:true},orderBy:[{createdAt:'asc' as const},{id:'asc' as const}]}
};
function eventDetail(events:readonly {detail:unknown}[],kind:string){
 return events.map(e=>e.detail as Record<string,any>|null).find(d=>d?.kind===kind);
}
function rejectionReview(events:readonly {detail:unknown}[]){
 return eventDetail(events,'ALL_REJECTED_HANDOVER')??eventDetail(events,'REPLACEMENT_PARTIAL_REJECTION');
}
function publicDispositionMessage(decision:unknown){
 return decision==='REPLACE'
  ?'Replacement authorized. Check shipment tracking or contact Support for the current status.'
  :decision==='LEAVE_UNDELIVERED'
   ?'Reviewed outcome: rejected quantities remain undelivered. Contact Support for next steps.'
   :'Awaiting Support review. Contact Support with the case reference.';
}
function publicReview(original:{caseId:string;caseNumber:string},decision?:Record<string,any>){
 const approved=decision?.disposition==='REPLACE'||decision?.disposition==='LEAVE_UNDELIVERED';
 const disposition=approved?decision!.disposition as 'REPLACE'|'LEAVE_UNDELIVERED':'PENDING';
 return {caseId:original.caseId,caseNumber:original.caseNumber,disposition,
  ...(approved?{replacementShipmentId:disposition==='REPLACE'&&isUuid(decision!.replacementShipmentId)
   ?decision!.replacementShipmentId:null}:{}),
  nextStep:publicDispositionMessage(disposition)};
}
function reviewState(events:readonly {detail:unknown}[]){
 const original=rejectionReview(events)?.failureReview;
 if(!original)return null;
 return publicReview(original,eventDetail(events,'REJECTION_DISPOSITION')??undefined);
}
function dto(s:any){
 const failure=reviewState(s.events);
 const replacement=eventDetail(s.events,'REPLACEMENT_PLANNED');
 return {id:s.id,shipmentNumber:s.shipmentNumber,supplierOrderId:s.supplierOrderId,
  supplierId:s.supplierId,warehouseId:s.warehouseId,status:s.status,
  carrierName:s.carrierName,carrierPhoneE164:s.carrierPhoneE164,
  vehicleLabel:s.vehicleLabel,trackingReference:s.trackingReference,
  scheduledFrom:s.scheduledFrom?.toISOString()??null,scheduledTo:s.scheduledTo?.toISOString()??null,
  dispatchedAt:s.dispatchedAt?.toISOString()??null,deliveredAt:s.deliveredAt?.toISOString()??null,
  createdAt:s.createdAt.toISOString(),handoverMethod:s.handoverMethod,
  handoverVerified:Boolean(s.otpVerifiedAt||s.exceptionApprovedAt),
  failureReview:failure??null,replacementForShipmentId:replacement?.failedShipmentId??null,
  items:s.items.map((x:any)=>({id:x.id,orderItemId:x.supplierOrderItemId,
   quantity:x.quantity.toString(),deliveredQty:x.deliveredQty.toString(),
   rejectedQty:x.rejectedQty.toString()})),
  events:s.events.map((x:any)=>({fromStatus:x.fromStatus,toStatus:x.toStatus,
   at:x.createdAt.toISOString(),
   rejectedLines:Array.isArray(x.detail?.rejectedLines)?x.detail.rejectedLines:[]}))};
}
function record(value:unknown,keys:string[]){
 if(!value||typeof value!=='object'||Array.isArray(value)||
   Object.keys(value).some(k=>!keys.includes(k)))
  throw new ApiError(400,'INVALID_FULFILLMENT_REQUEST','Unexpected fulfillment request fields.');
 return value as Record<string,unknown>;
}
function requiredText(v:unknown,name:string,min:number,max:number){
 if(typeof v!=='string'||v.trim().length<min||v.trim().length>max||
    /[\x00-\x1f\x7f]/.test(v))
  throw new ApiError(400,'INVALID_'+name.toUpperCase(),'Invalid '+name+'.');
 return v.trim();
}
function optText(v:unknown,name:string,max:number){
 return v===undefined||v===null?null:requiredText(v,name,1,max);
}
function quantity(v:unknown){
 if(typeof v!=='string'||!/^[0-9]{1,14}(?:\.[0-9]{1,3})?$/.test(v))
  throw new ApiError(400,'INVALID_SHIPMENT_QUANTITY','Quantities must be exact decimal strings.');
 const x=new Prisma.Decimal(v);
 if(!x.gt(0))throw new ApiError(400,'INVALID_SHIPMENT_QUANTITY','Quantities must be positive.');
 return x;
}
function uuid(v:unknown,name:string):string{
 if(!isUuid(v))throw new ApiError(404,'NOT_FOUND','Invalid '+name+'.');
 return v;
}
function parsePlan(body:unknown){
 const input=record(body,['warehouseId','lines','carrierName','carrierPhoneE164','vehicleLabel','trackingReference','scheduledFrom','scheduledTo']);
 const warehouseId=uuid(input.warehouseId,'warehouseId');
 if(!Array.isArray(input.lines)||input.lines.length===0||input.lines.length>40)
  throw new ApiError(400,'SHIPMENT_LINES_REQUIRED','Shipment requires 1-40 order lines.');
 const seen=new Set<string>();
 const lines=input.lines.map(value=>{
  const row=record(value,['orderItemId','quantity']);
  const orderItemId=uuid(row.orderItemId,'orderItemId');
  if(seen.has(orderItemId))throw new ApiError(400,'DUPLICATE_SHIPMENT_LINE','Repeated shipment item.');
  seen.add(orderItemId);
  return {orderItemId,quantity:quantity(row.quantity)};
 });
 const carrierName=optText(input.carrierName,'carrierName',160);
 const carrierPhoneE164=optText(input.carrierPhoneE164,'carrierPhoneE164',20);
 if(carrierPhoneE164&&!/^\+[1-9][0-9]{7,14}$/.test(carrierPhoneE164))
  throw new ApiError(400,'INVALID_CARRIER_PHONE','Carrier phone must use E.164.');
 const vehicleLabel=optText(input.vehicleLabel,'vehicleLabel',80);
 const trackingReference=optText(input.trackingReference,'trackingReference',100);
 function date(value:unknown):Date|null{
  if(value===undefined||value===null)return null;
  if(typeof value!=='string'||!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,3})?Z$/.test(value))
   throw new ApiError(400,'INVALID_SHIPMENT_DATE','Shipment schedules require UTC ISO timestamps.');
  const result=new Date(value);
  if(Number.isNaN(result.getTime()))throw new ApiError(400,'INVALID_SHIPMENT_DATE','Invalid schedule timestamp.');
  return result;
 }
 const scheduledFrom=date(input.scheduledFrom),scheduledTo=date(input.scheduledTo);
 if(scheduledFrom&&scheduledTo&&scheduledFrom>scheduledTo)
  throw new ApiError(400,'INVALID_SHIPMENT_DATE','Shipment schedule end precedes start.');
 return {warehouseId,lines,carrierName,carrierPhoneE164,vehicleLabel,trackingReference,
  scheduledFrom,scheduledTo};
}
async function lockParent(tx:Tx,id:string){
 const rows=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
  SELECT id FROM "PurchaseOrder" WHERE id=${id}::uuid FOR UPDATE`);
 if(!rows.length)throw new ApiError(404,'NOT_FOUND','Order not found.');
}
async function source(tx:Tx,supplierId:string,supplierOrderId:string){
 const row=await tx.supplierOrder.findFirst({where:{id:supplierOrderId,supplierId},
  select:{id:true,purchaseOrderId:true}});
 if(!row)throw new ApiError(404,'NOT_FOUND','Supplier order not found.');
 await lockParent(tx,row.purchaseOrderId);
 return tx.supplierOrder.findUniqueOrThrow({where:{id:supplierOrderId},select:{
  id:true,supplierId:true,status:true,acceptedAt:true,purchaseOrderId:true,
  purchaseOrder:{select:{customerId:true,status:true,currency:true,totalPaise:true,placedAt:true,addressSnapshot:true,payments:{
   select:{provider:true,paymentMethod:true,status:true,amountPaise:true,
    capturedPaise:true,verifiedAt:true,providerPayRef:true,createdAt:true}}}},
  items:{select:{id:true,listingId:true,quantity:true,allocatedShipmentQty:true,
   reservations:{select:{state:true,quantity:true,balance:{select:{warehouseId:true}}}},
   shipmentLines:{select:{quantity:true,rejectedQty:true,shipment:{select:{status:true,warehouseId:true,events:{select:{detail:true}}}}}}
  }}
 }});
}
function paymentReady(order:Awaited<ReturnType<typeof source>>){
 const parent=order.purchaseOrder;
 if(!['CONFIRMED','PARTIALLY_CANCELLED','PARTIALLY_FULFILLED','FULFILLED'].includes(parent.status)||
   parent.currency!=='INR'||
   !verifiedFulfillmentPayment(parent.payments,parent.totalPaise))
  throw new ApiError(409,'FULFILLMENT_PAYMENT_REQUIRED','Order has no reconciled payment or selected COD.');
 if(!order.items.length||order.items.some(item=>
  !item.listingId || !item.reservations.filter(r=>r.state==='COMMITTED')
    .reduce((s,r)=>s.plus(r.quantity),zero()).eq(item.quantity)))
  throw new ApiError(409,'FULFILLMENT_STOCK_REQUIRED','All listed order items must have committed stock.');
}
async function audit(tx:Tx,orderId:string,actorId:string,action:string,role:string){
 await tx.auditEvent.create({data:{entityType:'PurchaseOrder',entityId:orderId,
  action,actorUserId:actorId,actorRole:role}});
 await publishOutbox(tx,{eventKey:'ship:'+randomUUID(),eventType:action,
  aggregateType:'PurchaseOrder',aggregateId:orderId,payload:{orderId}});
}
async function supplierEvent(tx:Tx,supplierOrderId:string,
 from:string,to:'CONFIRMED'|'PACKING'|'READY'|'DISPATCHED'|'PARTIALLY_DELIVERED'|'DELIVERED'|'REJECTED',
 actor:string,reason?:string){
 await tx.supplierOrder.update({where:{id:supplierOrderId},data:{
  status:to,...(to==='CONFIRMED'?{acceptedAt:new Date()}:{} )
 }});
 await tx.supplierOrderEvent.create({data:{supplierOrderId,
  fromStatus:from as any,toStatus:to,actorUserId:actor,reason}});
}
async function shipmentEvent(tx:Tx,id:string,from:string|null,to:
 'PLANNED'|'PACKED'|'DISPATCHED'|'OUT_FOR_DELIVERY'|'PARTIALLY_DELIVERED'|'DELIVERED'|'FAILED'|'CANCELLED',
 actor:string,detail?:Prisma.InputJsonObject){
 await tx.shipmentEvent.create({data:{shipmentId:id,fromStatus:from as any,
  toStatus:to,actorId:actor,...(detail?{detail}:{})}});
}
export async function supplierOrders(db:PrismaClient,userId:string,supplierId:string,
 q?:{page?:unknown;cursor?:unknown;limit?:unknown}){
 const access=await requireSupplierPermission(db,userId,supplierId,'SUPPLIER_READ');
 // Customer contact is role-gated: only team members who act on orders.
 const canSeeContact=['OWNER','MANAGER','FULFILLMENT'].includes(access.role);
 assertPageFlag(q?.page);
 const limit=parseLimit(q?.limit,100,100,'Supplier order');
 let pageAnchor:{id:string;createdAt:Date}|null=null;
 if(q?.cursor!==undefined){
  pageAnchor=await db.supplierOrder.findFirst({where:{supplierId,id:uuid(q.cursor,'cursor')},
   select:{id:true,createdAt:true}});
  if(!pageAnchor)throw new ApiError(404,'NOT_FOUND','Supplier order cursor not found.');
 }
 const rows=await db.supplierOrder.findMany({
  where:{supplierId,...(pageAnchor?{OR:[{createdAt:{lt:pageAnchor.createdAt}},
   {createdAt:pageAnchor.createdAt,id:{lt:pageAnchor.id}}]}:{})},
  select:{id:true,purchaseOrderId:true,status:true,totalPaise:true,codRecordedPaise:true,codVerifiedPaise:true,createdAt:true,
   deliveryConfirmation:{select:{deliveryFrom:true,deliveryUntil:true}},
   purchaseOrder:{select:{status:true,currency:true,totalPaise:true,placedAt:true,addressSnapshot:true,payments:{select:{provider:true,paymentMethod:true,status:true,amountPaise:true,capturedPaise:true,verifiedAt:true,providerPayRef:true,createdAt:true}}}},
   items:{select:{id:true,skuSnapshot:true,nameSnapshot:true,listingId:true,quantity:true,unitCode:true,unitPrice:true,discountPaise:true,lineTotalPaise:true,dailyDealId:true,returnPolicyVersionId:true,returnPolicySnapshot:true,reservations:{select:{state:true,quantity:true}}}}},
  orderBy:[{createdAt:'desc'},{id:'desc'}],take:limit+1});
 const settings=await readMarketplaceSettings(db).catch(()=>null);
 const items=rows.slice(0,limit).map((s:any)=>{
  const snap=s.purchaseOrder.addressSnapshot&&typeof s.purchaseOrder.addressSnapshot==='object'&&!Array.isArray(s.purchaseOrder.addressSnapshot)?s.purchaseOrder.addressSnapshot:null;
  const funded=Boolean(verifiedFulfillmentPayment(s.purchaseOrder.payments,s.purchaseOrder.totalPaise));
  const anchor=fundingAnchor(s.purchaseOrder.payments,s.purchaseOrder.totalPaise);
  // Invalid snapshot fails closed (acceptBy null, canAccept still gated by
  // acceptSupplierOrder's acceptByFor throw): never show a deadline
  // computed from current settings the order was not placed under.
  const resolved=resolveSettingsSnapshot(s.purchaseOrder.addressSnapshot);
  const minutes=resolved.kind==='valid'?resolved.snapshot.acceptDeadlineMinutes
   :resolved.kind==='absent'&&settings?.configured?settings.acceptDeadlineMinutes:null;
  // State-gated: contact only after funding (COD selected / paid) and while
  // the child is live; never for unpaid, rejected or cancelled orders.
  const contactVisible=canSeeContact&&funded&&
   !['REJECTED','CANCELLED'].includes(s.status);
  const text=(v:unknown)=>typeof v==='string'&&v?v:null;
  return {id:s.id,purchaseOrderId:s.purchaseOrderId,status:s.status,
  ...codChildFields(s,s.purchaseOrder.payments),
  snapshotInvalid:resolved.kind==='invalid',
  settingsSnapshotState:resolved.kind==='valid'?'VALID':resolved.kind==='absent'?'ABSENT':'INVALID',
  totalPaise:s.totalPaise.toString(),createdAt:s.createdAt.toISOString(),
  placedAt:s.purchaseOrder.placedAt.toISOString(),
  acceptBy:s.status==='PENDING_ACCEPTANCE'&&anchor&&minutes!==null
   ?new Date(anchor.getTime()+minutes*60000).toISOString():null,
  deliveryWindow:s.deliveryConfirmation
   ?{deliveryFrom:s.deliveryConfirmation.deliveryFrom.toISOString(),
     deliveryUntil:s.deliveryConfirmation.deliveryUntil.toISOString()}:null,
  customerContact:contactVisible?{
   name:text(snap?.recipientName),phone:text(snap?.phoneE164),
   line1:text(snap?.line1),line2:text(snap?.line2),locality:text(snap?.locality),
   city:text(snap?.city),postalCode:text(snap?.postalCode),
   instructions:text(snap?.instructions)}:null,
  // Site access notes are as private as the contact itself (gate codes,
  // entry instructions): same role + funded + live-state gate, never bulk-
  // leaked to VIEWER/FINANCE/CATALOG/INVENTORY or unpaid/rejected orders.
  siteAccessNotes:contactVisible?text(snap?.siteAccessNotes):null,
  canAccept:s.status==='PENDING_ACCEPTANCE'&&['CONFIRMED','PARTIALLY_CANCELLED','PARTIALLY_FULFILLED','FULFILLED'].includes(s.purchaseOrder.status)&&s.purchaseOrder.currency==='INR'&&funded&&s.items.length>0&&s.items.every((i:any)=>!!i.listingId&&i.reservations.filter((r:any)=>r.state==='COMMITTED').reduce((sum:any,r:any)=>sum.plus(r.quantity),zero()).eq(i.quantity)),
  canReject:s.status==='PENDING_ACCEPTANCE'&&(funded||!s.purchaseOrder.payments.some((p:any)=>!['FAILED','CANCELLED'].includes(p.status))),
  canRejectUnpaid:s.status==='PENDING_ACCEPTANCE'&&!s.purchaseOrder.payments.length,
  acceptanceBlockReason:s.status==='PENDING_ACCEPTANCE'&&s.items.some((i:any)=>!i.listingId)?'Custom materials need a verified warehouse-backed fulfillment plan. Contact support.':null,
  items:s.items.map((i:any)=>({id:i.id,sku:i.skuSnapshot,name:i.nameSnapshot,
   quantity:i.quantity.toString(),unitCode:i.unitCode,unitPrice:i.unitPrice.toString(),discountPaise:i.discountPaise.toString(),lineTotalPaise:i.lineTotalPaise.toString(),dailyDealId:i.dailyDealId,returnPolicyVersionId:i.returnPolicyVersionId,returnPolicySnapshot:i.returnPolicySnapshot}))};});
 return {items,nextCursor:rows.length>limit?rows[limit-1].id:null};
}
export async function acceptSupplierOrder(db:PrismaClient,userId:string,
 supplierId:string,supplierOrderId:string){
 uuid(supplierId,'supplierId');uuid(supplierOrderId,'supplierOrderId');
 return serializable(db,async tx=>{
  const access=await requireSupplierPermission(tx,userId,supplierId,'ORDERS_FULFILL');
  const s=await source(tx,supplierId,supplierOrderId);
  paymentReady(s);
  if(s.status==='CONFIRMED')return {id:s.id,status:s.status,replayed:true};
  if(s.status!=='PENDING_ACCEPTANCE')
   throw new ApiError(409,'ORDER_STATE_CONFLICT','Supplier order cannot be newly accepted.');
  // Accept deadline anchors at funding (COD selection / verified capture),
  // not placedAt. Snapshot minutes win; legacy orders use current settings
  // and fail closed when unconfigured/invalid.
  const acceptBy=await acceptByFor(tx,s.purchaseOrder);
  if(!acceptBy)throw new ApiError(409,'MARKETPLACE_SETTINGS_NOT_CONFIGURED',
   'Marketplace settings must be configured by admin before this action.');
  if(Date.now()>acceptBy.getTime())
   throw new ApiError(409,'ACCEPT_DEADLINE_PASSED','Accept time for this order is over. Contact support.');
  await supplierEvent(tx,s.id,s.status,'CONFIRMED',userId);
  await tx.auditEvent.create({data:{entityType:'PurchaseOrder',entityId:s.purchaseOrderId,
   action:'SUPPLIER_ORDER_ACCEPTED',actorUserId:userId,actorRole:'SUPPLIER_'+access.role}});
  await publishOutbox(tx,{eventKey:'supplier-order-accepted:'+s.id,
   eventType:'SUPPLIER_ORDER_ACCEPTED',aggregateType:'SupplierOrder',aggregateId:s.id,
   payload:{supplierOrderId:s.id,orderId:s.purchaseOrderId,supplierId}});
  return {id:s.id,status:'CONFIRMED',replayed:false};
 });
}
/** Supplier refusal before acceptance. Unpaid: release holds. Funded
 * (COD-selected / captured): restore committed stock and, for captured
 * money, reserve a child refund request for independent finance approval. */
export async function rejectSupplierOrder(db:PrismaClient,userId:string,
 supplierId:string,supplierOrderId:string,body:unknown){
 uuid(supplierId,'supplierId');uuid(supplierOrderId,'supplierOrderId');
 const input=record(body,['reason']);
 const reason=requiredText(input.reason,'reason',12,200);
 return serializable(db,async tx=>{
  const access=await requireSupplierPermission(tx,userId,supplierId,'ORDERS_FULFILL');
  const s=await source(tx,supplierId,supplierOrderId);
  const funded=Boolean(verifiedFulfillmentPayment(
   s.purchaseOrder.payments,s.purchaseOrder.totalPaise));
  const result=await cancelSupplierChild(tx,{supplierOrderId,toStatus:'REJECTED',
   actorId:userId,actorRole:'SUPPLIER_'+access.role,reason,
   eventType:'SUPPLIER_ORDER_REJECTED',
   auditAction:funded?'FUNDED_SUPPLIER_ORDER_REJECTED':'UNPAID_SUPPLIER_ORDER_REJECTED'});
  return {id:result.id,status:result.status,parentStatus:result.parentStatus,
   refundRequestId:result.refundRequestId,
   refundAmountPaise:result.refundAmountPaise,replayed:result.replayed,
   codObligationAmountPaise:result.codObligationAmountPaise,
   codCollectionDuePaise:result.codCollectionDuePaise,
   codStatus:result.codStatus};
 });
}
export const rejectUnpaidSupplierOrder=rejectSupplierOrder;
/** Atomic shipment line allocation, checked again by DB triggers under row locks. */
export async function planShipment(db:PrismaClient,userId:string,supplierId:string,
 supplierOrderId:string,key:string,body:unknown){
 uuid(supplierId,'supplierId');uuid(supplierOrderId,'supplierOrderId');
 const input=parsePlan(body);
 const result=await executeIdempotently(db,{actorId:userId,
  scope:'ship:'+supplierOrderId,requestKey:key,requestPayload:body,
  expiresAt:new Date(Date.now()+86400000),
  execute:async tx=>{
   const access=await requireSupplierPermission(tx,userId,supplierId,'ORDERS_FULFILL');
   const order=await source(tx,supplierId,supplierOrderId);
   paymentReady(order);
   // A failed handover consumes physical stock even though the allocation trigger
   // releases its assignment. Do not reuse the original committed reservation
   // for a new shipment while replacement/refund disposition is unresolved.
   const historical=await tx.shipment.findMany({where:{supplierOrderId,
    status:{in:['FAILED','PARTIALLY_DELIVERED']}},select:{status:true,handoverMethod:true,events:{select:{detail:true}}}});
   if(historical.some(s=>(s.status==='FAILED'&&s.handoverMethod!==null||
       rejectionReview(s.events))&&!eventDetail(s.events,'REJECTION_DISPOSITION')))
    throw new ApiError(409,'REJECTED_HANDOVER_REVIEW_REQUIRED',
     'Rejected handover requires explicit shipment disposition before new allocation.');
   if(!['CONFIRMED','PACKING','READY','DISPATCHED','PARTIALLY_DELIVERED'].includes(order.status))
    throw new ApiError(409,'ORDER_STATE_CONFLICT','Supplier order cannot allocate shipment.');
   const wh=await tx.warehouse.findFirst({where:{
    id:input.warehouseId,supplierId,active:true},select:{id:true}});
   if(!wh)throw new ApiError(404,'NOT_FOUND','Warehouse not available.');
   const byId=new Map(order.items.map(i=>[i.id,i]));
   for(const line of input.lines){
    const item=byId.get(line.orderItemId);
    if(!item||!item.listingId)throw new ApiError(404,'NOT_FOUND','Supplier line not found.');
    const committed=item.reservations.filter(r=>r.state==='COMMITTED'&&
      r.balance.warehouseId===input.warehouseId).reduce((s,r)=>s.plus(r.quantity),zero());
    // Original failed stock is still consumed. Replacements have independent
    // stock movements and must never be counted against the original stock twice.
    const already=item.shipmentLines.filter(r=>r.shipment.warehouseId===input.warehouseId&&
      !eventDetail(r.shipment.events,'REPLACEMENT_PLANNED')&&
      (active.includes(r.shipment.status as typeof active[number])||
       (r.shipment.status==='FAILED'&&Boolean(rejectionReview(r.shipment.events)))))
      .reduce((s,r)=>s.plus(r.quantity.minus(r.shipment.status==='PARTIALLY_DELIVERED'?r.rejectedQty:zero())),zero());
    if(!committed.gte(already.plus(line.quantity))||
      !item.quantity.gte(item.allocatedShipmentQty.plus(line.quantity)))
     throw new ApiError(409,'SHIPMENT_ALLOCATION_EXCEEDED','Requested shipment exceeds committed unallocated stock.');
   }
   const created=await tx.shipment.create({data:{
    shipmentNumber:'SH-'+randomUUID().replaceAll('-','').slice(0,28).toUpperCase(),
    supplierOrderId,supplierId,warehouseId:input.warehouseId,
    status:'PLANNED',carrierName:input.carrierName,carrierPhoneE164:input.carrierPhoneE164,
    vehicleLabel:input.vehicleLabel,trackingReference:input.trackingReference,
    scheduledFrom:input.scheduledFrom,scheduledTo:input.scheduledTo
   },select:{id:true}});
   for(const line of input.lines.sort((a,b)=>a.orderItemId.localeCompare(b.orderItemId)))
    await tx.shipmentItem.create({data:{shipmentId:created.id,
     supplierOrderItemId:line.orderItemId,quantity:line.quantity}});
   await shipmentEvent(tx,created.id,null,'PLANNED',userId);
   if(order.status==='CONFIRMED')
    await supplierEvent(tx,supplierOrderId,order.status,'PACKING',userId);
   await audit(tx,order.purchaseOrderId,userId,'SHIPMENT_PLANNED','SUPPLIER_'+access.role);
   return {result:created.id,resultRef:created.id,responseCode:201};
  }});
 await requireSupplierPermission(db,userId,supplierId,'ORDERS_FULFILL');
 const s=await db.shipment.findFirst({where:{id:result.resultRef,supplierId,supplierOrderId},select:shipSelect});
 if(!s)throw new ApiError(404,'NOT_FOUND','Shipment unavailable.');
 return {shipment:dto(s),replayed:result.kind==='replayed'};
}
async function shipmentSource(tx:Tx,supplierId:string,shipmentId:string){
 const found=await tx.shipment.findFirst({where:{id:shipmentId,supplierId},
  select:{id:true,supplierOrderId:true}});
 if(!found)throw new ApiError(404,'NOT_FOUND','Shipment unavailable.');
 const order=await source(tx,supplierId,found.supplierOrderId);
 const shipment=await tx.shipment.findUniqueOrThrow({where:{id:shipmentId},
  select:{id:true,supplierOrderId:true,status:true,otpIssuedAt:true,otpExpiresAt:true,
   deliveryOtpHash:true,otpVerifiedAt:true,otpAttempts:true,otpLockedUntil:true,
   exceptionApprovedAt:true,exceptionApprovedById:true,deliveredAt:true,handoverMethod:true,
   items:{select:{id:true,supplierOrderItemId:true,quantity:true,deliveredQty:true,rejectedQty:true}}
  }});
 return {order,shipment};
}
export async function progressShipment(db:PrismaClient,userId:string,supplierId:string,
 shipmentId:string,action:'pack'|'dispatch'|'out-for-delivery'){
 uuid(supplierId,'supplierId');uuid(shipmentId,'shipmentId');
 const choices={
  pack:{from:'PLANNED',to:'PACKED'},dispatch:{from:'PACKED',to:'DISPATCHED'},
  'out-for-delivery':{from:'DISPATCHED',to:'OUT_FOR_DELIVERY'}
 } as const;
 const step=choices[action];
 return serializable(db,async tx=>{
  const access=await requireSupplierPermission(tx,userId,supplierId,'ORDERS_FULFILL');
  const {order,shipment}=await shipmentSource(tx,supplierId,shipmentId);
  paymentReady(order);
  if(shipment.status===step.to)return {id:shipment.id,status:step.to,replayed:true};
  if(shipment.status!==step.from)
   throw new ApiError(409,'SHIPMENT_STATE_CONFLICT','Shipment cannot make that transition.');
  await tx.shipment.update({where:{id:shipment.id},data:{
   status:step.to,...(step.to==='DISPATCHED'?{dispatchedAt:new Date()}:{})
  }});
  await shipmentEvent(tx,shipment.id,step.from,step.to,userId);
  if(step.to==='PACKED'&&order.status==='PACKING')
   await supplierEvent(tx,order.id,order.status,'READY',userId);
  if(step.to==='DISPATCHED'&&['READY','PACKING','CONFIRMED'].includes(order.status))
   await supplierEvent(tx,order.id,order.status,'DISPATCHED',userId);
  await audit(tx,order.purchaseOrderId,userId,'SHIPMENT_'+step.to,'SUPPLIER_'+access.role);
  return {id:shipment.id,status:step.to,replayed:false};
 });
}

/** Cancel before dispatch only. Database status trigger releases allocation. */
export async function cancelShipment(db:PrismaClient,userId:string,
 supplierId:string,shipmentId:string,body:unknown){
 uuid(supplierId,'supplierId');uuid(shipmentId,'shipmentId');
 const input=record(body,['reason']);
 const reason=requiredText(input.reason,'reason',8,500);
 return serializable(db,async tx=>{
  const access=await requireSupplierPermission(tx,userId,supplierId,'ORDERS_FULFILL');
  const {order,shipment}=await shipmentSource(tx,supplierId,shipmentId);
  if(shipment.status==='CANCELLED')
   return {shipmentId,status:'CANCELLED',replayed:true};
  const history=await tx.shipmentEvent.findMany({where:{shipmentId},select:{detail:true}});
  if(eventDetail(history,'REPLACEMENT_PLANNED'))
   throw new ApiError(409,'REPLACEMENT_CUSTODY_REVIEW_REQUIRED',
    'Reviewed replacement stock requires support custody reconciliation before cancellation.');
  if(!['PLANNED','PACKED'].includes(shipment.status))
   throw new ApiError(409,'SHIPMENT_ALREADY_DISPATCHED',
    'Dispatched loads require a separate carrier reconciliation.');
  await tx.shipment.update({where:{id:shipmentId},data:{status:'CANCELLED'}});
  await shipmentEvent(tx,shipmentId,shipment.status,'CANCELLED',userId,{reason});
  await audit(tx,order.purchaseOrderId,userId,'SHIPMENT_CANCELLED_BEFORE_DISPATCH',
   'SUPPLIER_'+access.role);
  return {shipmentId,status:'CANCELLED',replayed:false};
 });
}

function otpHash(secret:string,shipmentId:string,time:Date,otp:string){
 return createHmac('sha256',secret).update('buildto:v21:delivery:'+
  shipmentId+':'+time.getTime()+':'+otp).digest('hex');
}
export async function issueCustomerHandoverOtp(db:PrismaClient,customerId:string,
 orderId:string,shipmentId:string,body:unknown,secret:string|undefined){
 uuid(orderId,'orderId');uuid(shipmentId,'shipmentId');
 const input=record(body,['replace']);
 if(input.replace!==undefined&&typeof input.replace!=='boolean')throw new ApiError(400,'INVALID_OTP_REPLACEMENT','Invalid replacement request.');
 if(!secret||Buffer.byteLength(secret)<32)
  throw new ApiError(503,'OTP_SERVICE_NOT_CONFIGURED','Delivery verification is unavailable.');
 return serializable(db,async tx=>{
  const own=await tx.purchaseOrder.findFirst({where:{id:orderId,customerId},
   select:{id:true}});
  if(!own)throw new ApiError(404,'NOT_FOUND','Order not found.');
  await lockParent(tx,orderId);
  const found=await tx.shipment.findFirst({where:{
   id:shipmentId,supplierOrder:{purchaseOrderId:orderId}},
   select:{id:true,status:true,otpIssuedAt:true,otpExpiresAt:true,
    otpAttempts:true,otpLockedUntil:true,deliveryOtpHash:true}});
  if(!found)throw new ApiError(404,'NOT_FOUND','Shipment not found.');
  if(found.status!=='OUT_FOR_DELIVERY')
   throw new ApiError(409,'OTP_NOT_AVAILABLE','Shipment is not ready for handover.');
  const now=new Date();
  if(found.otpLockedUntil&&found.otpLockedUntil>now)
   throw new ApiError(429,'OTP_LOCKED','Too many delivery OTP attempts.');
  const active=Boolean(found.otpExpiresAt&&found.otpExpiresAt>now);
  if(active&&input.replace!==true)
   throw new ApiError(409,'OTP_ALREADY_ISSUED','Existing delivery code is still valid. Request a replacement if lost.');
  if(active&&(!found.otpIssuedAt||now.getTime()-found.otpIssuedAt.getTime()<60000))
   throw new ApiError(429,'OTP_REPLACEMENT_COOLDOWN','Wait one minute after issuing a delivery code before replacing it.');
  let otp:string;
  do{otp=String(randomInt(0,1000000)).padStart(6,'0');}
  while(found.otpIssuedAt&&found.deliveryOtpHash===otpHash(secret,shipmentId,found.otpIssuedAt,otp));
  const expiresAt=new Date(now.getTime()+5*60000);
  await tx.shipment.update({where:{id:shipmentId},data:{
   deliveryOtpHash:otpHash(secret,shipmentId,now,otp),
   otpIssuedAt:now,otpExpiresAt:expiresAt,otpVerifiedAt:null,
   otpAttempts:active?found.otpAttempts:0,otpLockedUntil:null
  }});
  await audit(tx,orderId,customerId,active?'CUSTOMER_DELIVERY_OTP_REPLACED':'CUSTOMER_DELIVERY_OTP_ISSUED','CUSTOMER');
  // Returned to the authenticated CUSTOMER exactly once, NEVER to supplier.
  return {shipmentId,otp,expiresAt:expiresAt.toISOString()};
 });
}
const rejectionReasons=['DAMAGED','WRONG_MATERIAL','SHORT_DELIVERY','CUSTOMER_REFUSED','OTHER'] as const;
type HandoverLine={orderItemId:string;deliveredQty:Prisma.Decimal;rejectedQty:Prisma.Decimal;rejectionReason:string|null};
function handoverLines(value:unknown):HandoverLine[]|null{
 if(value===undefined)return null; // backward-compatible full delivery
 if(!Array.isArray(value)||!value.length||value.length>40)
  throw new ApiError(400,'INVALID_HANDOVER_LINES','Provide 1-40 shipment lines.');
 const seen=new Set<string>();
 const number=(value:unknown)=>{
  if(typeof value!=='string'||!/^(?:0|[1-9][0-9]{0,13})(?:\.[0-9]{1,3})?$/.test(value))
   throw new ApiError(400,'INVALID_HANDOVER_QUANTITY','Quantities must be nonnegative exact decimal strings.');
  return new Prisma.Decimal(value);
 };
 return value.map(raw=>{
  const row=record(raw,['orderItemId','deliveredQty','rejectedQty','rejectionReason']);
  const orderItemId=uuid(row.orderItemId,'orderItemId');
  if(seen.has(orderItemId))
   throw new ApiError(400,'DUPLICATE_SHIPMENT_LINE','Handover lines must be unique.');
  seen.add(orderItemId);
  const deliveredQty=number(row.deliveredQty),rejectedQty=number(row.rejectedQty);
  const reason=row.rejectionReason;
  if(rejectedQty.gt(0)&&!rejectionReasons.includes(reason as typeof rejectionReasons[number]))throw new ApiError(400,'REJECTION_REASON_REQUIRED','Choose a reason for every rejected material quantity.');
  if(rejectedQty.eq(0)&&reason!==undefined&&reason!==null)throw new ApiError(400,'INVALID_REJECTION_REASON','Fully accepted lines cannot have a rejection reason.');
  return {orderItemId,deliveredQty,rejectedQty,rejectionReason:rejectedQty.gt(0)?reason as string:null};
 }).sort((a,b)=>a.orderItemId.localeCompare(b.orderItemId));
}
async function reconcileHandover(tx:Tx,order:Awaited<ReturnType<typeof source>>,
 shipmentId:string,actor:string,actorRole:string,method:'OTP'|'APPROVED_EXCEPTION',data:{
 otpVerifiedAt?:Date},submitted:HandoverLine[]|null){
 const ship=await tx.shipment.findUniqueOrThrow({where:{id:shipmentId},select:{
  status:true,shipmentNumber:true,events:{select:{detail:true}},items:{select:{id:true,supplierOrderItemId:true,quantity:true,deliveredQty:true,rejectedQty:true}}
 }});
 if(!ship.items.length||ship.items.some(i=>i.deliveredQty.gt(0)||i.rejectedQty.gt(0)))
  throw new ApiError(409,'SHIPMENT_QUANTITY_CONFLICT','Shipment already reconciled.');
 const byId=new Map((submitted??[]).map(l=>[l.orderItemId,l]));
 if(submitted&&submitted.length!==ship.items.length)
  throw new ApiError(409,'SHIPMENT_QUANTITY_CONFLICT','Every shipment item needs a quantity reconciliation.');
 let delivered=zero(),rejected=zero();
 const effective=ship.items.map(i=>{
  const line=submitted?byId.get(i.supplierOrderItemId):null;
  if(submitted&&!line)throw new ApiError(409,'SHIPMENT_QUANTITY_CONFLICT','Unknown shipment item.');
  const received=line?.deliveredQty??i.quantity,damaged=line?.rejectedQty??zero();
  if(!received.plus(damaged).eq(i.quantity))
   throw new ApiError(409,'SHIPMENT_QUANTITY_CONFLICT','Accepted plus rejected must equal shipped.');
  delivered=delivered.plus(received);rejected=rejected.plus(damaged);
  return {id:i.id,deliveredQty:received,rejectedQty:damaged};
 });
 const target=delivered.eq(0)?'FAILED':rejected.gt(0)?'PARTIALLY_DELIVERED':'DELIVERED';
 // Apply accepted/rejected quantities before the status transition. The SQL
 // trigger deallocates rejected quantities only when status changes.
 for(const line of effective)
  await tx.shipmentItem.update({where:{id:line.id},data:{
   deliveredQty:line.deliveredQty,rejectedQty:line.rejectedQty
  }});
 const now=new Date();
 await tx.shipment.update({where:{id:shipmentId},data:{
  status:target,deliveredAt:target==='FAILED'?null:now,handoverMethod:method,...data
 }});
 const rejectedLines=(submitted??[]).filter(l=>l.rejectedQty.gt(0)).map(l=>({
  orderItemId:l.orderItemId,rejectedQty:l.rejectedQty.toString(),reason:l.rejectionReason
 }));
 let failureReview:{caseId:string;caseNumber:string}|null=null;
 if(target==='FAILED'||(target==='PARTIALLY_DELIVERED'&&eventDetail(ship.events,'REPLACEMENT_PLANNED'))){
  // Checkout or approved replacement already deducted stock. The FAILED status releases
  // shipment allocation only; do not credit inventory or release sale stock.
  // A single support case, event and audit commit with this transition.
  const caseNumber='SUP-SH-'+shipmentId.replaceAll('-','').toUpperCase();
  const support=await tx.supportCase.create({data:{
   publicNumber:caseNumber,customerId:order.purchaseOrder.customerId,
   purchaseOrderId:order.purchaseOrderId,subject:(target==='FAILED'?'All materials rejected: ':'Replacement partially rejected: ')+ship.shipmentNumber,
   priority:'HIGH',status:'OPEN',messages:{create:{
    authorId:actor,internal:false,body:
     'Verified handover: '+(target==='FAILED'?'no materials accepted':'replacement partially accepted')+' on shipment '+ship.shipmentNumber+
     ' ('+shipmentId+'). '+rejectedLines.map(l=>
      'Order item '+l.orderItemId+': rejected '+l.rejectedQty+' ('+l.reason+').').join(' ')+
     ' Support must review carrier custody, stock disposition and any authorized replacement or refund. No money or sellable stock was restored.'
   }}
  },select:{id:true}});
  failureReview={caseId:support.id,caseNumber};
  await tx.auditEvent.create({data:{entityType:'SupportCase',entityId:support.id,
   actorUserId:actor,actorRole,action:'SHIPMENT_REJECTION_REVIEW_OPENED',
   afterState:{shipmentId,supplierOrderId:order.id}}});
  await publishOutbox(tx,{eventKey:'shipment-rejection-review:'+shipmentId,
   eventType:'SHIPMENT_REJECTION_REVIEW_OPENED',aggregateType:'SupportCase',
   aggregateId:support.id,payload:{caseId:support.id,shipmentId}});
 }
 await shipmentEvent(tx,shipmentId,ship.status,target,actor,{
  method,kind:target==='FAILED'?'ALL_REJECTED_HANDOVER':
   failureReview?'REPLACEMENT_PARTIAL_REJECTION':
   target==='DELIVERED'?'COMPLETE_SHIPMENT_HANDOVER':'PARTIAL_SHIPMENT_HANDOVER',
  deliveredQty:delivered.toString(),rejectedQty:rejected.toString(),rejectedLines,
  ...(failureReview?{failureReview,stockDisposition:'COMMITTED_STOCK_RETAINED_REVIEW_REQUIRED'}:{})
 });
 // Accepted quantities on partial shipments count toward final fulfillment.
 const lines=await tx.supplierOrderItem.findMany({where:{supplierOrderId:order.id},
  select:{quantity:true,shipmentLines:{select:{deliveredQty:true,shipment:{select:{status:true}}}}}});
 const complete=lines.length>0&&lines.every(i=>i.shipmentLines
  .filter(s=>s.shipment.status==='DELIVERED'||s.shipment.status==='PARTIALLY_DELIVERED')
  .reduce((sum,s)=>sum.plus(s.deliveredQty),zero()).eq(i.quantity));
 const anyAccepted=lines.some(i=>i.shipmentLines.some(s=>
  (s.shipment.status==='DELIVERED'||s.shipment.status==='PARTIALLY_DELIVERED')&&s.deliveredQty.gt(0)));
 const next=complete?'DELIVERED':anyAccepted?'PARTIALLY_DELIVERED':'DISPATCHED';
 if(order.status!==next)await supplierEvent(tx,order.id,order.status,next,actor);
 await audit(tx,order.purchaseOrderId,actor,
  (target==='FAILED'?'SHIPMENT_ALL_REJECTED_':target==='DELIVERED'?'SHIPMENT_DELIVERED_':'SHIPMENT_PARTIAL_DELIVERY_')+method,
  actorRole);
 return {id:shipmentId,status:target,supplierOrderStatus:next,
  handoverMethod:method,deliveredQty:delivered.toString(),
  rejectedQty:rejected.toString(),...(failureReview?{failureReview:publicReview(failureReview)}:{}),replayed:false};
}
export async function confirmShipmentHandover(db:PrismaClient,userId:string,
 supplierId:string,shipmentId:string,body:unknown,secret:string|undefined){
 uuid(supplierId,'supplierId');uuid(shipmentId,'shipmentId');
 const input=record(body,['method','otp','mediaId','receivedBy','lines']);
 const submitted=handoverLines(input.lines);
 if(input.method!=='OTP'&&input.method!=='EXCEPTION')
  throw new ApiError(400,'INVALID_HANDOVER_METHOD','Use OTP or EXCEPTION.');
 const receivedBy=input.receivedBy===undefined?null:requiredText(input.receivedBy,'receivedBy',2,160);
 const mediaId=input.mediaId===undefined?null:uuid(input.mediaId,'mediaId');
 if(input.method==='OTP'&&(typeof input.otp!=='string'||!/^[0-9]{6}$/.test(input.otp)))
  throw new ApiError(400,'INVALID_OTP','Enter the six digit delivery OTP.');
 if(input.method==='EXCEPTION'&&input.otp!==undefined)
  throw new ApiError(400,'INVALID_HANDOVER_REQUEST','Exception handover does not accept OTP.');
 if(input.method==='OTP'&&(!secret||Buffer.byteLength(secret)<32))
  throw new ApiError(503,'OTP_SERVICE_NOT_CONFIGURED','Delivery verification is unavailable.');
 const response=await serializable(db,async tx=>{
  const access=await requireSupplierPermission(tx,userId,supplierId,'ORDERS_FULFILL');
  const {order,shipment}=await shipmentSource(tx,supplierId,shipmentId);
  if(shipment.status==='FAILED'){
   // An exact retry after a lost response is read-only, even after expiry.
   // Never accept different reasons, quantities, methods or a different OTP.
   const history=await tx.shipmentEvent.findMany({where:{shipmentId},select:{detail:true}});
   const detail=eventDetail(history,'ALL_REJECTED_HANDOVER') as {kind?:string;failureReview?:{caseId:string;caseNumber:string};
    rejectedLines?:{orderItemId:string;rejectedQty:string;reason:string}[]}|undefined;
   const method=input.method==='OTP'?'OTP':'APPROVED_EXCEPTION';
   if(detail?.kind!=='ALL_REJECTED_HANDOVER'||!detail.failureReview||
     shipment.handoverMethod!==method||!submitted||submitted.length!==shipment.items.length||
     !submitted.every(l=>shipment.items.some(i=>i.supplierOrderItemId===l.orderItemId&&
       i.deliveredQty.eq(l.deliveredQty)&&i.rejectedQty.eq(l.rejectedQty))&&
       detail.rejectedLines?.some(r=>r.orderItemId===l.orderItemId&&r.reason===l.rejectionReason)))
    throw new ApiError(409,'SHIPMENT_ALREADY_RECONCILED','Recorded rejected handover cannot be modified.');
   if(input.method==='OTP'){
    const expected=Buffer.from(shipment.deliveryOtpHash??'','hex');
    if(!shipment.otpVerifiedAt||!shipment.otpIssuedAt||expected.length!==32||
     !timingSafeEqual(expected,Buffer.from(otpHash(secret!,shipmentId,shipment.otpIssuedAt,input.otp as string),'hex')))
     throw new ApiError(409,'SHIPMENT_ALREADY_RECONCILED','Recorded rejected handover cannot be modified.');
   }else if(!shipment.exceptionApprovedAt||!shipment.exceptionApprovedById){
    throw new ApiError(409,'EXCEPTION_APPROVAL_REQUIRED','Independent exception approval is required.');
   }
   return {kind:'success' as const,result:{id:shipmentId,status:shipment.status,
    failureReview:reviewState(history),replayed:true}};
  }
  paymentReady(order);
  if(shipment.status==='DELIVERED'||shipment.status==='PARTIALLY_DELIVERED'){
   if(shipment.status==='PARTIALLY_DELIVERED'&&
     (!submitted||submitted.length!==shipment.items.length||
      !submitted.every(l=>shipment.items.some(i=>i.supplierOrderItemId===l.orderItemId&&
        i.deliveredQty.eq(l.deliveredQty)&&i.rejectedQty.eq(l.rejectedQty)))))
    throw new ApiError(409,'SHIPMENT_ALREADY_RECONCILED','Recorded partial delivery cannot be modified.');
   return {kind:'success' as const,result:{
    id:shipmentId,status:shipment.status,replayed:true}};
  }
  if(shipment.status!=='OUT_FOR_DELIVERY')
   throw new ApiError(409,'SHIPMENT_STATE_CONFLICT','Shipment is not awaiting handover.');
  if(mediaId){
   const asset=await tx.mediaAsset.findFirst({where:{id:mediaId,ownerUserId:userId},
    select:{id:true}});
   if(!asset)throw new ApiError(404,'NOT_FOUND','Owned evidence media not found.');
  }
  const now=new Date();
  if(input.method==='OTP'){
   if(shipment.otpLockedUntil&&shipment.otpLockedUntil>now)
    throw new ApiError(429,'OTP_LOCKED','Too many failed OTP submissions.');
   if(!shipment.otpIssuedAt||!shipment.deliveryOtpHash||!shipment.otpExpiresAt||
    shipment.otpExpiresAt<=now)
    throw new ApiError(409,'OTP_EXPIRED','Customer must issue a new delivery OTP.');
   const expected=Buffer.from(shipment.deliveryOtpHash,'hex');
   const got=Buffer.from(otpHash(secret!,shipmentId,shipment.otpIssuedAt,input.otp as string),'hex');
   if(expected.length!==32||!timingSafeEqual(expected,got)){
    const attempts=shipment.otpAttempts+1;
    const lockedUntil=attempts>=5?new Date(now.getTime()+30*60000):null;
    await tx.shipment.update({where:{id:shipmentId},data:{
     otpAttempts:Math.min(5,attempts),otpLockedUntil:lockedUntil
    }});
    await audit(tx,order.purchaseOrderId,userId,'SHIPMENT_OTP_ATTEMPT_FAILED','SUPPLIER_'+access.role);
    return {kind:'bad' as const,locked:Boolean(lockedUntil)};
   }
   const done=await reconcileHandover(tx,order,shipmentId,userId,'SUPPLIER_'+access.role,'OTP',{otpVerifiedAt:now},submitted);
   if(mediaId)await tx.deliveryProof.create({data:{shipmentId,mediaId,
    type:'HANDOVER_PHOTO',receivedBy}});
   return {kind:'success' as const,result:done};
  }
  if(!shipment.exceptionApprovedAt||!shipment.exceptionApprovedById)
   throw new ApiError(409,'EXCEPTION_APPROVAL_REQUIRED','Independent exception approval is required.');
  const done=await reconcileHandover(tx,order,shipmentId,userId,'SUPPLIER_'+access.role,'APPROVED_EXCEPTION',{},submitted);
  if(mediaId)await tx.deliveryProof.create({data:{shipmentId,mediaId,
   type:'HANDOVER_PHOTO',receivedBy}});
  return {kind:'success' as const,result:done};
 });
 // Wrong attempts must commit the counter even though the API returns an error.
 if(response.kind==='bad')
  throw new ApiError(response.locked?429:422,response.locked?'OTP_LOCKED':'OTP_INCORRECT',
   response.locked?'Too many failed delivery OTP attempts.':'Delivery OTP did not match.');
 return response.result;
}
export async function approveDeliveryException(db:PrismaClient,adminId:string,
 shipmentId:string,body:unknown){
 uuid(shipmentId,'shipmentId');
 const input=record(body,['reason']);
 const reason=requiredText(input.reason,'reason',12,500);
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,adminId,'SUPPORT_MANAGE');
  const found=await tx.shipment.findFirst({where:{id:shipmentId},
   select:{id:true,supplierId:true,supplierOrderId:true,
    supplierOrder:{select:{purchaseOrderId:true}}}});
  if(!found)throw new ApiError(404,'NOT_FOUND','Shipment not found.');
  await lockParent(tx,found.supplierOrder.purchaseOrderId);
  const member=await tx.supplierMember.findUnique({where:{
   supplierId_userId:{supplierId:found.supplierId,userId:adminId}},
   select:{active:true,revokedAt:true}});
  if(member?.active&&!member.revokedAt)
   throw new ApiError(403,'EXCEPTION_REQUIRES_INDEPENDENT_ADMIN',
    'Supplier personnel cannot approve their own delivery exception.');
  const s=await tx.shipment.findUniqueOrThrow({where:{id:shipmentId},
   select:{status:true,exceptionApprovedAt:true,exceptionApprovedById:true}});
  if(s.status!=='OUT_FOR_DELIVERY')
   throw new ApiError(409,'SHIPMENT_STATE_CONFLICT','Exceptions require a shipment awaiting handover.');
  if(s.exceptionApprovedAt)
   return {shipmentId,approved:true,replayed:true};
  await tx.shipment.update({where:{id:shipmentId},data:{
   exceptionReason:reason,exceptionApprovedById:adminId,exceptionApprovedAt:new Date()
  }});
  await audit(tx,found.supplierOrder.purchaseOrderId,adminId,
   'SHIPMENT_EXCEPTION_INDEPENDENTLY_APPROVED','ADMIN_'+access.role);
  return {shipmentId,approved:true,replayed:false};
 });
}
/** Every shipment matching where, keyset-fetched in batches, with every
 * shipment event attached the same way. take:100 caps dropped shipments
 * and events beyond 100 from tracking views. */
async function allShipments(db:PrismaClient,where:Prisma.ShipmentWhereInput){
 const list:any[]=[];let cursor:{createdAt:Date;id:string}|null=null;
 for(;;){
  const batch:any[]=await db.shipment.findMany({
   where:{AND:[where,...(cursor?[{OR:[{createdAt:{gt:cursor.createdAt}},
    {createdAt:cursor.createdAt,id:{gt:cursor.id}}]}]:[])]},
   select:shipBaseSelect,orderBy:[{createdAt:'asc'},{id:'asc'}],take:100});
  list.push(...batch);
  if(batch.length<100)break;
  const last=batch[batch.length-1];
  cursor={createdAt:last.createdAt,id:last.id};
 }
 if(list.length){
  const byId=new Map(list.map(x=>[x.id,x]));
  for(const x of list)x.events=[];
  let eventCursor:{createdAt:Date;id:string}|null=null;
  for(;;){
   const batch:any[]=await db.shipmentEvent.findMany({
    where:{shipmentId:{in:list.map(x=>x.id)},
     ...(eventCursor?{OR:[{createdAt:{gt:eventCursor.createdAt}},
      {createdAt:eventCursor.createdAt,id:{gt:eventCursor.id}}]}:{})},
    select:{id:true,shipmentId:true,fromStatus:true,toStatus:true,createdAt:true,detail:true},
    orderBy:[{createdAt:'asc'},{id:'asc'}],take:100});
   for(const e of batch)byId.get(e.shipmentId)?.events.push(e);
   if(batch.length<100)break;
   const last=batch[batch.length-1];
   eventCursor={createdAt:last.createdAt,id:last.id};
  }
 }
 return list.map(dto);
}
export async function supplierShipments(db:PrismaClient,userId:string,supplierId:string,
 supplierOrderId:string){
 uuid(supplierId,'supplierId');uuid(supplierOrderId,'supplierOrderId');
 await requireSupplierPermission(db,userId,supplierId,'SUPPLIER_READ');
 const order=await db.supplierOrder.findFirst({where:{id:supplierOrderId,supplierId},
  select:{id:true}});
 if(!order)throw new ApiError(404,'NOT_FOUND','Supplier order not found.');
 return allShipments(db,{supplierOrderId,supplierId});
}
export async function customerShipments(db:PrismaClient,customerId:string,orderId:string){
 uuid(orderId,'orderId');
 const owner=await db.purchaseOrder.findFirst({where:{id:orderId,customerId},
  select:{id:true}});
 if(!owner)throw new ApiError(404,'NOT_FOUND','Order not found.');
 return allShipments(db,{supplierOrder:{purchaseOrderId:orderId}});
}

/** Deterministic support number is only a locator; the immutable handover event
 * and owned order must also match before exposing or recording disposition. */
function reviewShipmentId(publicNumber:string){
 const m=/^SUP-SH-([0-9A-F]{8})([0-9A-F]{4})([0-9A-F]{4})([0-9A-F]{4})([0-9A-F]{12})$/.exec(publicNumber);
 return m?m.slice(1).join('-').toLowerCase():null;
}
async function linkedRejection(db:Pick<PrismaClient,'shipment'>,c:{
 id:string;publicNumber:string;purchaseOrderId:string|null;customerId:string}){
 const shipmentId=reviewShipmentId(c.publicNumber);
 if(!shipmentId||!c.purchaseOrderId)return null;
 const ship=await db.shipment.findFirst({where:{id:shipmentId,
  supplierOrder:{purchaseOrderId:c.purchaseOrderId,purchaseOrder:{customerId:c.customerId}},
  status:{in:['FAILED','PARTIALLY_DELIVERED']}},select:{id:true,supplierId:true,supplierOrderId:true,
  warehouseId:true,status:true,handoverMethod:true,otpVerifiedAt:true,exceptionApprovedAt:true,
  events:{select:{detail:true}},items:{select:{supplierOrderItemId:true,quantity:true,deliveredQty:true,rejectedQty:true}}}});
 if(!ship||rejectionReview(ship.events)?.failureReview?.caseId!==c.id||
   rejectionReview(ship.events)?.failureReview?.caseNumber!==c.publicNumber)return null;
 return ship;
}
/** Historical automatic messages had no explicit source ID. Match the exact
 * immutable decision, actor and transaction timestamp, corroborated by its
 * audit record. A later or merely similar human reply is not rewritten. */
export async function legacyDispositionMessage(db:PrismaClient,c:{
 id:string;publicNumber:string;purchaseOrderId:string|null;customerId:string}){
 const ship=await linkedRejection(db,c);
 if(!ship)return null;
 const d=eventDetail(ship.events,'REJECTION_DISPOSITION');
 if(!d||d.caseId!==c.id||typeof d.note!=='string'||typeof d.custody!=='string'||
    (d.disposition!=='REPLACE'&&d.disposition!=='LEAVE_UNDELIVERED')||
    (d.disposition==='REPLACE'&&!isUuid(d.replacementShipmentId)))return null;
 const events=await db.shipmentEvent.findMany({where:{shipmentId:ship.id},
  select:{actorId:true,createdAt:true,detail:true}});
 const matching=events.filter(e=>{
  const x=e.detail as Record<string,any>|null;
  return x?.kind==='REJECTION_DISPOSITION'&&x.caseId===c.id&&x.disposition===d.disposition&&
   x.replacementShipmentId===d.replacementShipmentId&&x.note===d.note&&x.custody===d.custody;
 });
 if(matching.length!==1||!matching[0].actorId)return null;
 const {actorId,createdAt}=matching[0];
 const audit=await db.auditEvent.findMany({where:{entityType:'Shipment',entityId:ship.id,
  action:'REJECTED_SHIPMENT_DISPOSITION',
  actorRole:{in:['ADMIN_OWNER','ADMIN_OPERATIONS','ADMIN_SUPPORT','ADMIN_FINANCE','ADMIN_CATALOG','ADMIN_AUDITOR']},actorUserId:actorId},
  select:{afterState:true,createdAt:true}});
 if(audit.length!==1)return null;
 const a=audit[0].afterState as Record<string,any>|null;
 if(!a||a.caseId!==c.id||a.disposition!==d.disposition||a.replacementShipmentId!==d.replacementShipmentId||
    a.note!==d.note||a.custody!==d.custody)return null;
 const body=(d.disposition==='REPLACE'?'Replacement planned with newly allocated stock: '+d.replacementShipmentId:
  'Reviewed outcome: rejected quantities remain undelivered. Any financial adjustment requires separate authorized review.')+
  ' Custody: '+d.custody+'. Decision: '+d.note;
 // Shipment event and audit timestamps can differ; use both exact immutable
 // timestamps only after the full decision and unique audit are corroborated.
 const messages=await db.supportMessage.findMany({where:{caseId:c.id,authorId:actorId,
  createdAt:{in:[createdAt,audit[0].createdAt]},internal:false,body},select:{id:true},take:2});
 if(messages.length!==1)return null;
 return {id:messages[0].id,body:publicDispositionMessage(d.disposition)};
}
export async function shipmentReviewForCase(db:PrismaClient,c:{
 id:string;publicNumber:string;purchaseOrderId:string|null;customerId:string},adminId?:string){
 const ship=await linkedRejection(db,c);
 if(!ship)return null;
 const review={shipmentId:ship.id,warehouseId:ship.warehouseId,...reviewState(ship.events),
  items:ship.items.filter(i=>i.rejectedQty.gt(0)).map(i=>({
   orderItemId:i.supplierOrderItemId,quantity:i.rejectedQty.toString()
  }))};
 if(!adminId)return review;
 await requireAdminPermission(db,adminId,'SUPPORT_MANAGE');
 const disposition=eventDetail(ship.events,'REJECTION_DISPOSITION');
 const privateReview={...review,...(disposition?{note:disposition.note,custody:disposition.custody}:{})};
 const replacementId=disposition?.replacementShipmentId;
 if(disposition?.disposition!=='REPLACE'||disposition.caseId!==c.id||!isUuid(replacementId))
  return {...privateReview,replacement:null};
 const replacement=await db.shipment.findFirst({where:{id:replacementId,supplierId:ship.supplierId,
  supplierOrderId:ship.supplierOrderId},select:{id:true,shipmentNumber:true,status:true,warehouseId:true,
  dispatchedAt:true,deliveredAt:true,handoverMethod:true,otpVerifiedAt:true,exceptionApprovedAt:true,
  warehouse:{select:{name:true}},events:{select:{detail:true}},
  items:{select:{supplierOrderItemId:true,quantity:true,deliveredQty:true,rejectedQty:true,returnedQty:true,
   orderItem:{select:{listingId:true,skuSnapshot:true,nameSnapshot:true,unitCode:true}}},orderBy:{supplierOrderItemId:'asc'}}}});
 const planned=replacement&&eventDetail(replacement.events,'REPLACEMENT_PLANNED');
 if(!replacement||planned?.failedShipmentId!==ship.id||planned.caseId!==c.id||
    !replacement.warehouseId||replacement.warehouseId!==ship.warehouseId)
  return {...privateReview,replacement:null};
 const member=await db.supplierMember.findUnique({where:{supplierId_userId:{supplierId:ship.supplierId,userId:adminId}},
  select:{active:true,revokedAt:true}});
 const independent=adminId!==c.customerId&&!(member?.active&&!member.revokedAt);
 const prior=eventDetail(replacement.events,'REPLACEMENT_CUSTODY_CANCELLED');
 const originalLines=ship.items.filter(i=>i.rejectedQty.gt(0));
 const eligibleState=['PLANNED','PACKED'].includes(replacement.status)&&!replacement.dispatchedAt&&
  !replacement.deliveredAt&&!replacement.handoverMethod&&!replacement.otpVerifiedAt&&!replacement.exceptionApprovedAt&&!prior;
 let validEvidence=replacement.items.length>0&&replacement.items.length===originalLines.length;
 const items=[];
 for(const line of replacement.items){
  const original=originalLines.find(i=>i.supplierOrderItemId===line.supplierOrderItemId);
  let maxSellableQty='0';
  if(eligibleState){
   const debit=await db.stockMovement.findUnique({where:{referenceKey:'replacement:'+ship.id+':'+line.supplierOrderItemId},
    select:{kind:true,delta:true,balance:{select:{listingId:true,warehouseId:true}}}});
   const credit=await db.stockMovement.findUnique({where:{referenceKey:'replacement-cancel:'+ship.id+':'+line.supplierOrderItemId},select:{id:true}});
   const valid=Boolean(original&&line.quantity.eq(original.rejectedQty)&&line.orderItem.listingId&&
    line.deliveredQty.eq(0)&&line.rejectedQty.eq(0)&&line.returnedQty.eq(0)&&
    debit&&debit.kind==='ADJUSTMENT'&&debit.delta.eq(line.quantity.neg())&&
    debit.balance.listingId===line.orderItem.listingId&&debit.balance.warehouseId===replacement.warehouseId&&!credit);
   validEvidence=validEvidence&&valid;
   if(valid&&line.orderItem.listingId){
    const warehouse=await db.warehouse.findFirst({where:{id:replacement.warehouseId,supplierId:ship.supplierId,active:true},select:{id:true}});
    const listing=await db.supplierListing.findFirst({where:{id:line.orderItem.listingId,supplierId:ship.supplierId,
     status:'APPROVED',active:true,deletedAt:null,product:{active:true,category:{active:true}}},select:{id:true}});
    if(warehouse&&listing)maxSellableQty=line.quantity.toString();
   }
  }
  const reconciled=Array.isArray(prior?.lines)?prior.lines.find((x:any)=>x.orderItemId===line.supplierOrderItemId):null;
  items.push({orderItemId:line.supplierOrderItemId,sku:line.orderItem.skuSnapshot,name:line.orderItem.nameSnapshot,
   unitCode:line.orderItem.unitCode,quantity:line.quantity.toString(),minSellableQty:'0',maxSellableQty,
   ...(reconciled?{sellableQty:reconciled.sellableQty,segregatedQty:reconciled.segregatedQty}:{})});
 }
 return {...privateReview,replacement:{id:replacement.id,shipmentNumber:replacement.shipmentNumber,status:replacement.status,
  warehouseId:replacement.warehouseId,warehouseName:replacement.warehouse?.name??null,items,
  canCancel:independent&&eligibleState&&validEvidence}};
}
export async function disposeRejectedShipment(db:PrismaClient,adminId:string,caseId:string,body:unknown){
 uuid(caseId,'caseId');
 const input=record(body,['disposition','note','custody']);
 const decision=input.disposition;
 if(decision!=='REPLACE'&&decision!=='LEAVE_UNDELIVERED')
  throw new ApiError(400,'INVALID_REJECTION_DISPOSITION','Choose replacement or reviewed undelivered outcome.');
 const note=requiredText(input.note,'note',12,500);
 const custody=requiredText(input.custody,'custody',12,500);
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,adminId,'SUPPORT_MANAGE');
  const c=await tx.supportCase.findUnique({where:{id:caseId}});
  if(!c?.purchaseOrderId)throw new ApiError(404,'NOT_FOUND','Rejected shipment case not found.');
  await lockParent(tx,c.purchaseOrderId);
  const locked=await tx.$queryRaw<{id:string}[]>(Prisma.sql`SELECT id FROM "SupportCase" WHERE id=${caseId}::uuid FOR UPDATE`);
  if(!locked.length)throw new ApiError(404,'NOT_FOUND','Rejected shipment case not found.');
  const ship=await linkedRejection(tx,c);
  if(!ship)throw new ApiError(409,'REJECTION_EVIDENCE_REQUIRED','Verified linked rejection is required.');
  const member=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:ship.supplierId,userId:adminId}},select:{active:true,revokedAt:true}});
  if(adminId===c.customerId||(member?.active&&!member.revokedAt))
   throw new ApiError(403,'INDEPENDENT_REVIEW_REQUIRED','Independent Support review is required.');
  const prior=eventDetail(ship.events,'REJECTION_DISPOSITION');
  if(prior){
   if(prior.disposition!==decision||prior.note!==note||prior.custody!==custody)
    throw new ApiError(409,'REJECTION_ALREADY_REVIEWED','Recorded disposition is immutable.');
   return {shipmentId:ship.id,...reviewState(ship.events),replayed:true};
  }
  if(!((ship.handoverMethod==='OTP'&&ship.otpVerifiedAt)||
    (ship.handoverMethod==='APPROVED_EXCEPTION'&&ship.exceptionApprovedAt))||
    !ship.items.length||ship.items.some(i=>!i.deliveredQty.plus(i.rejectedQty).eq(i.quantity))||
    !ship.items.some(i=>i.rejectedQty.gt(0)))
   throw new ApiError(409,'REJECTION_EVIDENCE_REQUIRED','Verified rejected quantities are required.');
  const order=await source(tx,ship.supplierId,ship.supplierOrderId);
  const lines=ship.items.filter(i=>i.rejectedQty.gt(0)).sort((a,b)=>a.supplierOrderItemId.localeCompare(b.supplierOrderItemId));
  let replacementShipmentId:string|null=null;
  if(decision==='REPLACE'){
   paymentReady(order);
   if(!['DISPATCHED','PARTIALLY_DELIVERED','READY','PACKING','CONFIRMED'].includes(order.status))
    throw new ApiError(409,'ORDER_STATE_CONFLICT','Order cannot receive a replacement.');
   const supplier=await tx.supplier.findFirst({where:{id:ship.supplierId,approval:'APPROVED',suspendedAt:null},select:{id:true}});
   const warehouse=ship.warehouseId&&await tx.warehouse.findFirst({where:{id:ship.warehouseId,supplierId:ship.supplierId,active:true},select:{id:true}});
   if(!supplier||!warehouse)throw new ApiError(409,'REPLACEMENT_STOCK_UNAVAILABLE','Eligible original warehouse is required.');
   const replacement=await tx.shipment.create({data:{
    shipmentNumber:'SH-'+randomUUID().replaceAll('-','').slice(0,28).toUpperCase(),
    supplierOrderId:ship.supplierOrderId,supplierId:ship.supplierId,warehouseId:warehouse.id,status:'PLANNED'
   },select:{id:true}});
   replacementShipmentId=replacement.id;
   for(const line of lines){
    const item=order.items.find(i=>i.id===line.supplierOrderItemId);
    if(!item?.listingId||item.allocatedShipmentQty.plus(line.rejectedQty).gt(item.quantity))
     throw new ApiError(409,'SHIPMENT_ALLOCATION_EXCEEDED','Replacement exceeds undelivered quantity.');
    const listing=await tx.supplierListing.findFirst({where:{id:item.listingId,supplierId:ship.supplierId,
     status:'APPROVED',active:true,deletedAt:null,product:{active:true,category:{active:true}}},select:{id:true}});
    if(!listing)throw new ApiError(409,'REPLACEMENT_STOCK_UNAVAILABLE','Original listed material is not eligible.');
    const balance=await tx.inventoryBalance.findUnique({where:{listingId_warehouseId:{listingId:listing.id,warehouseId:warehouse.id}},select:{id:true,version:true,onHandQty:true,reservedQty:true}});
    if(!balance||balance.onHandQty.minus(balance.reservedQty).lt(line.rejectedQty))
     throw new ApiError(409,'REPLACEMENT_STOCK_UNAVAILABLE','Insufficient new unreserved stock for exact replacement.');
    const changed=await tx.inventoryBalance.updateMany({where:{id:balance.id,version:balance.version},
     data:{onHandQty:{decrement:line.rejectedQty},version:{increment:1}}});
    if(changed.count!==1)throw new ApiError(409,'STOCK_VERSION_CONFLICT','Stock changed; refresh and review.');
    await tx.stockMovement.create({data:{balanceId:balance.id,kind:'ADJUSTMENT',delta:line.rejectedQty.neg(),
     referenceKey:'replacement:'+ship.id+':'+item.id,actorUserId:adminId,
     reason:'Approved replacement allocation; no new sale charge or original stock credit'}});
    await tx.shipmentItem.create({data:{shipmentId:replacement.id,supplierOrderItemId:item.id,quantity:line.rejectedQty}});
   }
   await shipmentEvent(tx,replacement.id,null,'PLANNED',adminId,{kind:'REPLACEMENT_PLANNED',failedShipmentId:ship.id,caseId});
  }
  const quantities=lines.map(i=>({orderItemId:i.supplierOrderItemId,quantity:i.rejectedQty.toString()}));
  const status=ship.status==='FAILED'?'FAILED':'PARTIALLY_DELIVERED';
  await shipmentEvent(tx,ship.id,status,status,adminId,{kind:'REJECTION_DISPOSITION',
   disposition:decision,note,custody,caseId,replacementShipmentId,quantities});
  await tx.auditEvent.create({data:{entityType:'Shipment',entityId:ship.id,actorUserId:adminId,
   actorRole:'ADMIN_'+access.role,action:'REJECTED_SHIPMENT_DISPOSITION',
   afterState:{caseId,disposition:decision,replacementShipmentId,quantities,note,custody}}});
  // An explicit disposition may reopen a closed conversation so the customer
  // can ask about the actual next action; generic closure never authorizes it.
  await tx.supportCase.update({where:{id:caseId},data:{
   status:'IN_PROGRESS',assigneeId:adminId,resolvedAt:null}});
  await tx.supportMessage.create({data:{caseId,authorId:adminId,internal:true,
   body:'Rejected shipment custody: '+custody+'. Decision: '+note}});
  await tx.supportMessage.create({data:{caseId,authorId:adminId,internal:false,
   body:publicDispositionMessage(decision)}});
  await publishOutbox(tx,{eventKey:'shipment-disposition:'+ship.id,eventType:'REJECTED_SHIPMENT_DISPOSITION',
   aggregateType:'Shipment',aggregateId:ship.id,payload:{shipmentId:ship.id,caseId,disposition:decision,replacementShipmentId}});
  return {shipmentId:ship.id,...publicReview({caseId,caseNumber:c.publicNumber},
   {disposition:decision,replacementShipmentId}),replayed:false};
 });
}

/** Cancel an independently authorized replacement before dispatch. The original
 * rejection and disposition stay immutable; no new replacement is authorized. */
export async function cancelReviewedReplacement(db:PrismaClient,adminId:string,caseId:string,shipmentId:string,body:unknown){
 uuid(caseId,'caseId');uuid(shipmentId,'shipmentId');
 const input=record(body,['warehouseId','lines','note','custody']);
 const warehouseId=uuid(input.warehouseId,'warehouseId');
 const note=requiredText(input.note,'note',12,500);
 const custody=requiredText(input.custody,'custody',12,500);
 if(!Array.isArray(input.lines)||!input.lines.length||input.lines.length>40)
  throw new ApiError(400,'SHIPMENT_LINES_REQUIRED','Reconcile every replacement line.');
 const seen=new Set<string>();
 const lines=input.lines.map(v=>{
  const row=record(v,['orderItemId','sellableQty']);
  const orderItemId=uuid(row.orderItemId,'orderItemId');
  if(seen.has(orderItemId))throw new ApiError(400,'DUPLICATE_SHIPMENT_LINE','Repeated replacement line.');
  seen.add(orderItemId);
  if(typeof row.sellableQty!=='string'||!/^\d{1,14}(?:\.\d{1,3})?$/.test(row.sellableQty))
   throw new ApiError(400,'INVALID_SHIPMENT_QUANTITY','Verified sellable quantities must be nonnegative decimal strings.');
  return {orderItemId,sellableQty:new Prisma.Decimal(row.sellableQty)};
 }).sort((a,b)=>a.orderItemId.localeCompare(b.orderItemId));
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,adminId,'SUPPORT_MANAGE');
  const c=await tx.supportCase.findUnique({where:{id:caseId}});
  if(!c?.purchaseOrderId)throw new ApiError(404,'NOT_FOUND','Rejected shipment case not found.');
  await lockParent(tx,c.purchaseOrderId);
  const locked=await tx.$queryRaw<{id:string}[]>(Prisma.sql`SELECT id FROM "SupportCase" WHERE id=${caseId}::uuid FOR UPDATE`);
  if(!locked.length)throw new ApiError(404,'NOT_FOUND','Rejected shipment case not found.');
  const original=await linkedRejection(tx,c);
  const disposition=original&&eventDetail(original.events,'REJECTION_DISPOSITION');
  if(!original||disposition?.disposition!=='REPLACE'||disposition.replacementShipmentId!==shipmentId||disposition.caseId!==caseId)
   throw new ApiError(409,'REPLACEMENT_EVIDENCE_REQUIRED','Exact authorized replacement required.');
  const member=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:original.supplierId,userId:adminId}},select:{active:true,revokedAt:true}});
  if(adminId===c.customerId||(member?.active&&!member.revokedAt))
   throw new ApiError(403,'INDEPENDENT_REVIEW_REQUIRED','Independent Support review is required.');
  const replacement=await tx.shipment.findFirst({where:{id:shipmentId,supplierId:original.supplierId,
   supplierOrderId:original.supplierOrderId},select:{id:true,status:true,warehouseId:true,dispatchedAt:true,
   deliveredAt:true,handoverMethod:true,otpVerifiedAt:true,exceptionApprovedAt:true,
   items:{select:{supplierOrderItemId:true,quantity:true,deliveredQty:true,rejectedQty:true,returnedQty:true}},
   events:{select:{detail:true}}}});
  const planned=replacement&&eventDetail(replacement.events,'REPLACEMENT_PLANNED');
  if(!replacement||planned?.failedShipmentId!==original.id||planned.caseId!==caseId||
     replacement.warehouseId!==warehouseId||original.warehouseId!==warehouseId)
   throw new ApiError(409,'REPLACEMENT_EVIDENCE_REQUIRED','Replacement and original warehouse evidence must match.');
  const prior=eventDetail(replacement.events,'REPLACEMENT_CUSTODY_CANCELLED');
  if(prior){
   if(replacement.status!=='CANCELLED'||prior.caseId!==caseId||
      prior.warehouseId!==warehouseId||prior.note!==note||prior.custody!==custody||
      !Array.isArray(prior.lines)||prior.lines.length!==lines.length||
      lines.some((x,i)=>prior.lines[i].orderItemId!==x.orderItemId||
       prior.lines[i].sellableQty!==x.sellableQty.toString()))
    throw new ApiError(409,'REPLACEMENT_ALREADY_REVIEWED','Recorded custody decision is immutable.');
   return {shipmentId,status:'CANCELLED',caseId,lines:prior.lines,replayed:true};
  }
  if(!['PLANNED','PACKED'].includes(replacement.status)||replacement.dispatchedAt||
     replacement.deliveredAt||replacement.handoverMethod||replacement.otpVerifiedAt||replacement.exceptionApprovedAt)
   throw new ApiError(409,'SHIPMENT_ALREADY_DISPATCHED','Only an undispatched replacement can be cancelled.');
  const order=await source(tx,original.supplierId,original.supplierOrderId);
  const originalLines=original.items.filter(i=>i.rejectedQty.gt(0));
  if(lines.length!==replacement.items.length||lines.length!==originalLines.length)
   throw new ApiError(409,'REPLACEMENT_EVIDENCE_REQUIRED','Reconcile the exact replacement quantities.');
  const evidence=[];
  for(const line of lines){
   const item=order.items.find(i=>i.id===line.orderItemId);
   const assigned=replacement.items.find(i=>i.supplierOrderItemId===line.orderItemId);
   const rejected=originalLines.find(i=>i.supplierOrderItemId===line.orderItemId);
   if(!item?.listingId||!assigned||!rejected||!assigned.quantity.eq(rejected.rejectedQty)||
      !assigned.deliveredQty.eq(0)||!assigned.rejectedQty.eq(0)||!assigned.returnedQty.eq(0)||
      line.sellableQty.gt(assigned.quantity))
    throw new ApiError(409,'REPLACEMENT_EVIDENCE_REQUIRED','Verified quantities must match the replacement debit.');
   const debitKey='replacement:'+original.id+':'+item.id;
   const creditKey='replacement-cancel:'+original.id+':'+item.id;
   const debit=await tx.stockMovement.findUnique({where:{referenceKey:debitKey},select:{
    id:true,kind:true,delta:true,balance:{select:{id:true,listingId:true,warehouseId:true,version:true}}}});
   if(!debit||debit.kind!=='ADJUSTMENT'||!debit.delta.eq(assigned.quantity.neg())||
      debit.balance.listingId!==item.listingId||debit.balance.warehouseId!==warehouseId||
      await tx.stockMovement.findUnique({where:{referenceKey:creditKey},select:{id:true}}))
    throw new ApiError(409,'REPLACEMENT_EVIDENCE_REQUIRED','Original replacement debit is missing or already reconciled.');
   if(line.sellableQty.gt(0)){
    const warehouse=await tx.warehouse.findFirst({where:{id:warehouseId,supplierId:original.supplierId,active:true},select:{id:true}});
    const listing=await tx.supplierListing.findFirst({where:{id:item.listingId,supplierId:original.supplierId,
     status:'APPROVED',active:true,deletedAt:null,product:{active:true,category:{active:true}}},select:{id:true}});
    if(!warehouse||!listing)throw new ApiError(409,'REPLACEMENT_STOCK_UNAVAILABLE','Verified sellable stock needs an eligible listing and warehouse.');
    const changed=await tx.inventoryBalance.updateMany({where:{id:debit.balance.id,version:debit.balance.version},
     data:{onHandQty:{increment:line.sellableQty},version:{increment:1}}});
    if(changed.count!==1)throw new ApiError(409,'STOCK_VERSION_CONFLICT','Stock changed; refresh and review.');
    await tx.stockMovement.create({data:{balanceId:debit.balance.id,kind:'ADJUSTMENT',delta:line.sellableQty,
     referenceKey:creditKey,actorUserId:adminId,reason:'Verified sellable replacement custody; reverses debit '+debit.id}});
   }
   evidence.push({orderItemId:item.id,quantity:assigned.quantity.toString(),sellableQty:line.sellableQty.toString(),
    segregatedQty:assigned.quantity.minus(line.sellableQty).toString(),debitId:debit.id});
  }
  // The existing status trigger releases allocation. No reservation, delivery,
  // order-state or financial record is written by this action.
  await tx.shipment.update({where:{id:shipmentId},data:{status:'CANCELLED'}});
  const detail={kind:'REPLACEMENT_CUSTODY_CANCELLED',caseId,originalShipmentId:original.id,
   warehouseId,note,custody,lines:evidence};
  await shipmentEvent(tx,shipmentId,replacement.status,'CANCELLED',adminId,detail);
  await tx.auditEvent.create({data:{entityType:'Shipment',entityId:shipmentId,actorUserId:adminId,
   actorRole:'ADMIN_'+access.role,action:'REPLACEMENT_CUSTODY_CANCELLED',afterState:detail}});
  await tx.supportCase.update({where:{id:caseId},data:{status:'IN_PROGRESS',assigneeId:adminId,resolvedAt:null}});
  await tx.supportMessage.create({data:{caseId,authorId:adminId,internal:true,
   body:'Replacement custody: '+custody+'. Decision: '+note}});
  await tx.supportMessage.create({data:{caseId,authorId:adminId,internal:false,
   body:'Authorized replacement cancelled before dispatch. Contact Support for next steps.'}});
  await publishOutbox(tx,{eventKey:'replacement-custody-cancel:'+shipmentId,eventType:'REPLACEMENT_CUSTODY_CANCELLED',
   aggregateType:'Shipment',aggregateId:shipmentId,payload:{shipmentId,caseId,originalShipmentId:original.id}});
  return {shipmentId,status:'CANCELLED',caseId,lines:evidence,replayed:false};
 });
}
