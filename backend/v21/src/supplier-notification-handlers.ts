import {PrismaClient} from '../../generated/buildto-v21';
import {executeIdempotently} from './idempotency';
import {publishOutbox} from './outbox';
import type {OutboxHandler,OutboxMessage} from './outbox';
import {assertDeepLink} from './notification-links';

/**
 * Batch 5 in-app notifications (no push claim yet).
 * Supplier team = active OWNER / MANAGER / FULFILLMENT members only.
 * Payloads carry IDs only — never names, phones, addresses or amounts.
 * Every recipient is created through executeIdempotently keyed by the
 * deterministic outbox eventKey, so handler replay cannot duplicate notices.
 */
export const SUPPLIER_NOTIFY_ROLES=['OWNER','MANAGER','FULFILLMENT'] as const;

function payloadIds(event:OutboxMessage):Record<string,string>{
 const p=event.payload;
 if(!p||typeof p!=='object'||Array.isArray(p))throw new Error('OUTBOX_PAYLOAD_INVALID');
 const out:Record<string,string>={};
 for(const [k,v] of Object.entries(p as Record<string,unknown>))
  if(typeof v==='string')out[k]=v;
 return out;
}

export async function notifyUser(db:PrismaClient,event:OutboxMessage,userId:string,
 notice:{kind:string;title:string;body:string;deepLink:string;
  payload:Record<string,string>}){
 // Cap + allowlist every stored deep link, whoever built the notice.
 assertDeepLink(notice.deepLink);
 await executeIdempotently(db,{
  actorId:userId,scope:'outbox-notification',requestKey:event.eventKey,
  requestPayload:{eventType:event.eventType,eventId:event.id,...notice.payload},
  expiresAt:new Date(Date.now()+365*86400000),
  execute:async tx=>{
   const row=await tx.notification.create({data:{
    userId,kind:notice.kind as any,title:notice.title,body:notice.body,
    deepLink:notice.deepLink,payload:notice.payload,
   },select:{id:true}});
   return {result:row.id,resultRef:row.id,responseCode:201};
  }});
}

export async function notifySupplierTeam(db:PrismaClient,event:OutboxMessage,supplierId:string,
 notice:{kind:string;title:string;body:string;deepLink:string;
  payload:Record<string,string>}){
 // Keyset over userId until exhausted: take:100 silently dropped every
 // team member past the first 100 from order alerts.
 let count=0;let cursor:string|null=null;
 for(;;){
  const members:any[]=await db.supplierMember.findMany({
   where:{supplierId,active:true,revokedAt:null,
    role:{in:[...SUPPLIER_NOTIFY_ROLES]},
    user:{status:'ACTIVE',deletedAt:null},
    ...(cursor?{userId:{gt:cursor}}:{})},
   select:{userId:true},orderBy:{userId:'asc'},take:100});
  for(const m of members)await notifyUser(db,event,m.userId,notice);
  count+=members.length;
  if(members.length<100)break;
  cursor=members[members.length-1].userId;
 }
 return count;
}

export function supplierNotificationHandlers(db:PrismaClient):ReadonlyMap<string,OutboxHandler>{
 const handlers=new Map<string,OutboxHandler>();

 handlers.set('SUPPLIER_ORDER_READY_TO_ACCEPT',async event=>{
  if(event.aggregateType!=='SupplierOrder')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const ids=payloadIds(event);
  const child=await db.supplierOrder.findUnique({where:{id:event.aggregateId},
   select:{id:true,supplierId:true,purchaseOrderId:true,status:true}});
  if(!child)throw new Error('OUTBOX_SUPPLIER_ORDER_NOT_FOUND');
  if(ids.supplierId&&ids.supplierId!==child.supplierId)throw new Error('OUTBOX_SUPPLIER_MISMATCH');
  // Already accepted/rejected/cancelled: a "please accept" notice is stale.
  if(child.status!=='PENDING_ACCEPTANCE')return;
  await notifySupplierTeam(db,event,child.supplierId,{
   kind:'ORDER',title:'New order to accept',
   body:'A paid or COD order is waiting. Please accept it in time.',
   deepLink:'/supplier/orders/'+child.id,
   payload:{supplierOrderId:child.id,orderId:child.purchaseOrderId,eventType:event.eventType}});
 });

 handlers.set('CHECKOUT_DELIVERY_REQUESTED',async event=>{
  if(event.aggregateType!=='CheckoutQuote')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const ids=payloadIds(event);
  if(!ids.supplierId)throw new Error('OUTBOX_PAYLOAD_INVALID');
  const quote=await db.checkoutQuote.findUnique({where:{id:event.aggregateId},
   select:{id:true,status:true,expiresAt:true,quoteSnapshot:true}});
  if(!quote)throw new Error('OUTBOX_QUOTE_NOT_FOUND');
  if(quote.status!=='OPEN'||quote.expiresAt.getTime()<=Date.now())return;
  const snapshot=quote.quoteSnapshot as any;
  const suppliers=Array.isArray(snapshot?.suppliers)?snapshot.suppliers:[];
  if(!suppliers.some((s:any)=>s?.supplierId===ids.supplierId))
   throw new Error('OUTBOX_SUPPLIER_MISMATCH');
  await notifySupplierTeam(db,event,ids.supplierId,{
   kind:'ORDER',title:'Delivery time requested',
   body:'A customer is waiting for your delivery time. Please reply soon.',
   deepLink:'/supplier/checkout-requests/'+quote.id,
   payload:{quoteId:quote.id,supplierId:ids.supplierId,eventType:event.eventType}});
 });

 const deliveryDecision=(confirmed:boolean):OutboxHandler=>async event=>{
  if(event.aggregateType!=='CheckoutDeliveryConfirmation')
   throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const row=await db.checkoutDeliveryConfirmation.findUnique({
   where:{id:event.aggregateId},
   select:{id:true,quoteId:true,supplierId:true,revokedAt:true,
    quote:{select:{customerId:true}}}});
  if(!row)throw new Error('OUTBOX_CONFIRMATION_NOT_FOUND');
  // Superseded state: confirmed-then-revoked must not send a stale confirm.
  if(confirmed&&row.revokedAt)return;
  if(!confirmed&&!row.revokedAt)return;
  const payload={confirmationId:row.id,quoteId:row.quoteId,
   supplierId:row.supplierId,eventType:event.eventType};
  await notifyUser(db,event,row.quote.customerId,{
   kind:'ORDER',
   title:confirmed?'Delivery time confirmed':'Delivery time cancelled',
   body:confirmed
    ?'The supplier confirmed your delivery time. Please check and place the order.'
    :'The supplier cancelled the delivery time. Please request a new time.',
   deepLink:'/checkouts/'+row.quoteId,payload});
  await notifySupplierTeam(db,event,row.supplierId,{
   kind:'ORDER',
   title:confirmed?'Delivery time confirmed':'Delivery time cancelled',
   body:confirmed
    ?'Your team confirmed a delivery time for a customer.'
    :'Your team cancelled a delivery time for a customer.',
   deepLink:'/supplier/checkout-requests/'+row.quoteId,payload});
 };
 handlers.set('CHECKOUT_DELIVERY_CONFIRMED',deliveryDecision(true));
 handlers.set('CHECKOUT_DELIVERY_REVOKED',deliveryDecision(false));

 handlers.set('SUPPLIER_ORDER_CANCELLED',async event=>{
  if(event.aggregateType!=='SupplierOrder')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const child=await db.supplierOrder.findUnique({where:{id:event.aggregateId},
   select:{id:true,supplierId:true,purchaseOrderId:true,status:true,
    purchaseOrder:{select:{customerId:true}}}});
  if(!child)throw new Error('OUTBOX_SUPPLIER_ORDER_NOT_FOUND');
  if(child.status!=='CANCELLED')return;
  const payload={supplierOrderId:child.id,orderId:child.purchaseOrderId,
   supplierId:child.supplierId,eventType:event.eventType};
  await notifyUser(db,event,child.purchaseOrder.customerId,{
   kind:'ORDER',title:'Supplier order cancelled',
   body:'One supplier order was cancelled. If you paid online, refund will be processed.',
   deepLink:'/orders/'+child.purchaseOrderId,payload});
  await notifySupplierTeam(db,event,child.supplierId,{
   kind:'ORDER',title:'Supplier order cancelled',
   body:'One of your supplier orders was cancelled. Stock was returned.',
   deepLink:'/supplier/orders/'+child.id,payload});
 });

 return handlers;
}

/** Funded (COD-selected or capture-verified) children are ready to accept.
 * Deterministic per-child key: funding replays cannot duplicate the alert. */
export async function publishSupplierReadyToAccept(
 tx:Parameters<typeof publishOutbox>[0],
 orderId:string,
 children:readonly {id:string;supplierId:string}[]){
 for(const child of children)
  await publishOutbox(tx,{
   eventKey:'supplier-order-ready:'+child.id,
   eventType:'SUPPLIER_ORDER_READY_TO_ACCEPT',aggregateType:'SupplierOrder',
   aggregateId:child.id,
   payload:{supplierOrderId:child.id,orderId,supplierId:child.supplierId}});
}
