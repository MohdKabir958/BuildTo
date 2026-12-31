import {PrismaClient} from '../../generated/buildto-v21';
import {executeIdempotently} from './idempotency';
import type {OutboxHandler,OutboxMessage} from './outbox';
import {assertDeepLink} from './notification-links';

// Only customer-safe, order-scoped events are routed here. Unknown event types remain
// PENDING for future explicitly registered integrations, not marked delivered.
const orderEvents={
 ORDER_AWAITING_PAYMENT:{kind:'ORDER',title:'Order awaiting payment',body:'Complete payment to confirm your material order.'},
 ORDER_CANCELLED:{kind:'ORDER',title:'Order cancelled',body:'Your materials order has been cancelled.'},
 ORDER_RESERVATION_EXPIRED:{kind:'ORDER',title:'Order expired',body:'Your pending order expired and its stock hold was released.'},
 PAYMENT_CAPTURED_ORDER_CONFIRMED:{kind:'PAYMENT',title:'Payment confirmed',body:'Your payment was verified and the materials order is confirmed.'},
 ORDER_COD_SELECTED:{kind:'ORDER',title:'Cash on delivery selected',body:'Your supplier order is confirmed for cash on delivery.'},
} as const;
export function customerNotificationHandlers(db:PrismaClient):ReadonlyMap<string,OutboxHandler>{
 const handlers=new Map<string,OutboxHandler>();
 for(const [eventType,copy] of Object.entries(orderEvents)){
  handlers.set(eventType,async(event:OutboxMessage)=>{
   if(event.aggregateType!=='PurchaseOrder')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
   const order=await db.purchaseOrder.findUnique({
    where:{id:event.aggregateId},select:{customerId:true}
   });
   if(!order)throw new Error('OUTBOX_ORDER_NOT_FOUND');
   await executeIdempotently(db,{
    actorId:order.customerId,scope:'outbox-notification',requestKey:event.eventKey,
    requestPayload:{eventType,eventId:event.id,orderId:event.aggregateId},
    expiresAt:new Date(Date.now()+365*86400000),
    execute:async tx=>{
     const notice=await tx.notification.create({data:{
      userId:order.customerId,kind:copy.kind,title:copy.title,body:copy.body,
      deepLink:assertDeepLink('/orders/'+event.aggregateId),
      payload:{orderId:event.aggregateId,eventType}
     },select:{id:true}});
     return {result:notice.id,resultRef:notice.id,responseCode:201};
    }
   });
  });
 }
 // Supplier child decisions: aggregate is the SupplierOrder, recipient is
 // the parent order's customer. IDs only, no contact details.
 const childEvents={
  SUPPLIER_ORDER_ACCEPTED:{title:'Supplier accepted your order',
   body:'The supplier accepted your order and will prepare delivery.'},
  SUPPLIER_ORDER_REJECTED:{title:'Supplier cannot supply this order',
   body:'The supplier rejected this order. If you paid online, refund will be processed.'},
 } as const;
 for(const [eventType,copy] of Object.entries(childEvents)){
  handlers.set(eventType,async(event:OutboxMessage)=>{
   if(event.aggregateType!=='SupplierOrder')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
   const child=await db.supplierOrder.findUnique({
    where:{id:event.aggregateId},
    select:{id:true,purchaseOrderId:true,status:true,
     purchaseOrder:{select:{customerId:true}}}});
   if(!child)throw new Error('OUTBOX_SUPPLIER_ORDER_NOT_FOUND');
   const expected=eventType==='SUPPLIER_ORDER_ACCEPTED'
    ?['CONFIRMED','PACKING','READY','DISPATCHED','PARTIALLY_DELIVERED','DELIVERED']
    :['REJECTED'];
   if(!expected.includes(child.status))return;
   await executeIdempotently(db,{
    actorId:child.purchaseOrder.customerId,scope:'outbox-notification',
    requestKey:event.eventKey,
    requestPayload:{eventType,eventId:event.id,supplierOrderId:child.id},
    expiresAt:new Date(Date.now()+365*86400000),
    execute:async tx=>{
     const notice=await tx.notification.create({data:{
      userId:child.purchaseOrder.customerId,kind:'ORDER',
      title:copy.title,body:copy.body,
      deepLink:assertDeepLink('/orders/'+child.purchaseOrderId),
      payload:{orderId:child.purchaseOrderId,supplierOrderId:child.id,eventType}
     },select:{id:true}});
     return {result:notice.id,resultRef:notice.id,responseCode:201};
    }
   });
  });
 }
 return handlers;
}
