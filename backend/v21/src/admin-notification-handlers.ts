import {PrismaClient} from '../../generated/buildto-v21';
import type {OutboxHandler,OutboxMessage} from './outbox';
import {notifyUser,notifySupplierTeam} from './supplier-notification-handlers';

/**
 * Admin / support / refund / COD notification fan-out.
 *
 * These outbox events were published with no registered handler, so they
 * sat PENDING forever: finance never learned a refund was waiting, support
 * never learned a case opened, and customers never learned support replied.
 * Recipients are resolved from live memberships at delivery time and
 * keyset-paginated over userId until exhausted (no take-cap dropping).
 * Payloads and notices carry IDs only — no names, phones, addresses or
 * amounts. Every recipient write is idempotent on the outbox eventKey
 * (see notifyUser), so handler replay cannot duplicate notices.
 */
export const SUPPORT_NOTIFY_ROLES=['OWNER','OPERATIONS','SUPPORT'] as const;
export const FINANCE_NOTIFY_ROLES=['OWNER','FINANCE'] as const;

type Notice={kind:string;title:string;body:string;deepLink:string;
 payload:Record<string,string>};

async function notifyAdmins(db:PrismaClient,event:OutboxMessage,
 roles:readonly string[],notice:Notice,extraUserIds:readonly string[]=[]){
 const seen=new Set<string>();
 let count=0;let cursor:string|null=null;
 for(;;){
  const members:any[]=await db.adminMembership.findMany({
   where:{active:true,revokedAt:null,role:{in:[...roles] as any},
    user:{status:'ACTIVE',deletedAt:null},
    ...(cursor?{userId:{gt:cursor}}:{})},
   select:{userId:true},orderBy:{userId:'asc'},take:100});
  for(const m of members){
   if(seen.has(m.userId))continue;
   seen.add(m.userId);
   await notifyUser(db,event,m.userId,notice);
   count++;
  }
  if(members.length<100)break;
  cursor=members[members.length-1].userId;
 }
 // A support assignee whose role changed after assignment still gets the
 // update on their own case, exactly once — but only while they are still
 // an active admin. A revoked/inactive assignee (or a deleted/suspended
 // user) must never receive admin notices.
 for(const userId of extraUserIds){
  if(seen.has(userId))continue;
  seen.add(userId);
  const member=await db.adminMembership.findFirst({
   where:{userId,active:true,revokedAt:null,
    user:{status:'ACTIVE',deletedAt:null}},select:{userId:true}});
  if(!member)continue;
  await notifyUser(db,event,userId,notice);
  count++;
 }
 return count;
}

function payload(event:OutboxMessage):Record<string,unknown>{
 const p=event.payload;
 return p&&typeof p==='object'&&!Array.isArray(p)
  ?p as Record<string,unknown>:{};
}
const str=(v:unknown)=>typeof v==='string'&&v?v:null;

export function adminNotificationHandlers(db:PrismaClient):ReadonlyMap<string,OutboxHandler>{
 const handlers=new Map<string,OutboxHandler>();

 // ---- Support ------------------------------------------------------------
 const supportCase=async(event:OutboxMessage)=>{
  if(event.aggregateType!=='SupportCase')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const row=await db.supportCase.findUnique({where:{id:event.aggregateId},
   select:{id:true,customerId:true,assigneeId:true,status:true,
    purchaseOrderId:true}});
  if(!row)throw new Error('OUTBOX_SUPPORT_CASE_NOT_FOUND');
  return row;
 };
 const supportPayload=(row:{id:string;purchaseOrderId:string|null},event:OutboxMessage)=>({
  caseId:row.id,eventType:event.eventType,
  ...(row.purchaseOrderId?{orderId:row.purchaseOrderId}:{})});

 handlers.set('CUSTOMER_SUPPORT_CASE_OPENED',async event=>{
  const row=await supportCase(event);
  await notifyAdmins(db,event,SUPPORT_NOTIFY_ROLES,{
   kind:'SUPPORT',title:'New support case',
   body:'A customer opened a support case. Please reply soon.',
   deepLink:'/admin/support/cases/'+row.id,
   payload:supportPayload(row,event)},row.assigneeId?[row.assigneeId]:[]);
 });
 handlers.set('CUSTOMER_SUPPORT_MESSAGE',async event=>{
  const row=await supportCase(event);
  await notifyAdmins(db,event,SUPPORT_NOTIFY_ROLES,{
   kind:'SUPPORT',title:'Customer replied on a support case',
   body:'A customer sent a new message on a support case.',
   deepLink:'/admin/support/cases/'+row.id,
   payload:supportPayload(row,event)},row.assigneeId?[row.assigneeId]:[]);
 });
 handlers.set('ADMIN_SUPPORT_MESSAGE',async event=>{
  // Internal notes must never notify the customer. New events carry the
  // internal flag; legacy events without it fail closed (skip) rather
  // than risk leaking an internal note.
  if(payload(event).internal!==false)return;
  const row=await supportCase(event);
  await notifyUser(db,event,row.customerId,{
   kind:'SUPPORT',title:'Support replied',
   body:'Support sent you a message about your case.',
   deepLink:'/support/cases/'+row.id,
   payload:supportPayload(row,event)});
 });
 const supportStatus:Record<string,{title:string;body:string}>={
  ADMIN_SUPPORT_ASSIGNED:{title:'Support case assigned',
   body:'Your support case has been assigned. We will update you soon.'},
  ADMIN_SUPPORT_IN_PROGRESS:{title:'Support is working on your case',
   body:'Support is working on your case.'},
  ADMIN_SUPPORT_WAITING_CUSTOMER:{title:'Support needs your reply',
   body:'Support is waiting for your reply on your case.'},
  ADMIN_SUPPORT_RESOLVED:{title:'Support case resolved',
   body:'Your support case is resolved. Please check the reply.'},
  ADMIN_SUPPORT_CLOSED:{title:'Support case closed',
   body:'Your support case is closed.'},
 };
 for(const [eventType,copy] of Object.entries(supportStatus)){
  handlers.set(eventType,async event=>{
   const row=await supportCase(event);
   await notifyUser(db,event,row.customerId,{
    kind:'SUPPORT',title:copy.title,body:copy.body,
    deepLink:'/support/cases/'+row.id,
    payload:supportPayload(row,event)});
  });
 }
 handlers.set('SHIPMENT_REJECTION_REVIEW_OPENED',async event=>{
  const row=await supportCase(event);
  await notifyAdmins(db,event,SUPPORT_NOTIFY_ROLES,{
   kind:'SUPPORT',title:'Rejected shipment needs review',
   body:'A delivery was rejected and needs support review.',
   deepLink:'/admin/support/cases/'+row.id,
   payload:supportPayload(row,event)},row.assigneeId?[row.assigneeId]:[]);
 });

 // ---- Refunds ------------------------------------------------------------
 const refund=async(event:OutboxMessage)=>{
  if(event.aggregateType!=='RefundRequest')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const row=await db.refundRequest.findUnique({where:{id:event.aggregateId},
   select:{id:true,status:true,purchaseOrderId:true,supplierOrderId:true,
    returnRequestId:true,
    purchaseOrder:{select:{customerId:true}},
    supplierOrder:{select:{supplierId:true}},
    returnRequest:{select:{supplierOrder:{select:{supplierId:true}}}}}});
  if(!row)throw new Error('OUTBOX_REFUND_NOT_FOUND');
  return row;
 };
 const refundPayload=(row:{id:string;purchaseOrderId:string;
  supplierOrderId:string|null},event:OutboxMessage)=>({
  refundId:row.id,orderId:row.purchaseOrderId,eventType:event.eventType,
  ...(row.supplierOrderId?{supplierOrderId:row.supplierOrderId}:{})});

 handlers.set('REFUND_REQUESTED_RESERVED',async event=>{
  const row=await refund(event);
  // Already decided before delivery: a "please approve" alert is stale.
  if(row.status!=='REQUESTED')return;
  await notifyAdmins(db,event,FINANCE_NOTIFY_ROLES,{
   kind:'PAYMENT',title:'Refund approval needed',
   body:'A refund request is waiting for independent finance approval.',
   deepLink:'/admin/finance/refunds/'+row.id,
   payload:refundPayload(row,event)});
 });
 handlers.set('REFUND_INDEPENDENTLY_APPROVED',async event=>{
  const row=await refund(event);
  if(!['APPROVED','PROCESSING','SUCCEEDED','MANUAL_REVIEW'].includes(row.status))return;
  await notifyUser(db,event,row.purchaseOrder.customerId,{
   kind:'PAYMENT',title:'Refund approved',
   body:'Your refund is approved and being processed. Bank credit timing depends on your bank.',
   deepLink:'/orders/'+row.purchaseOrderId,
   payload:refundPayload(row,event)});
  await notifyAdmins(db,event,FINANCE_NOTIFY_ROLES,{
   kind:'PAYMENT',title:'Refund approved',
   body:'A refund was independently approved and needs processing.',
   deepLink:'/admin/finance/refunds/'+row.id,
   payload:refundPayload(row,event)});
 });
 const refundProgress:Record<string,{title:string;body:string}>={
  RAZORPAY_REFUND_PROCESSED_CONFIRMED:{title:'Refund processed',
   body:'Your refund was processed by the payment provider. Bank credit timing depends on your bank.'},
  RAZORPAY_REFUND_PENDING:{title:'Refund processing',
   body:'Your refund is processing with the payment provider.'},
  RAZORPAY_REFUND_MANUAL_REVIEW:{title:'Refund needs review',
   body:'Your refund needs a manual review. Support will update you.'},
 };
 for(const [eventType,copy] of Object.entries(refundProgress)){
  handlers.set(eventType,async event=>{
   const row=await refund(event);
   await notifyUser(db,event,row.purchaseOrder.customerId,{
    kind:'PAYMENT',title:copy.title,body:copy.body,
    deepLink:'/orders/'+row.purchaseOrderId,
    payload:refundPayload(row,event)});
   if(eventType==='RAZORPAY_REFUND_MANUAL_REVIEW')
    await notifyAdmins(db,event,FINANCE_NOTIFY_ROLES,{
     kind:'PAYMENT',title:'Refund needs manual review',
     body:'A refund needs manual finance review.',
     deepLink:'/admin/finance/refunds/'+row.id,
     payload:refundPayload(row,event)});
  });
 }

 // ---- COD ----------------------------------------------------------------
 handlers.set('COD_CHILD_CANCELLATION_OBLIGATION',async event=>{
  if(event.aggregateType!=='SupplierOrder')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const child=await db.supplierOrder.findUnique({where:{id:event.aggregateId},
   select:{id:true,supplierId:true,purchaseOrderId:true,status:true}});
  if(!child)throw new Error('OUTBOX_SUPPLIER_ORDER_NOT_FOUND');
  if(!['REJECTED','CANCELLED'].includes(child.status))return;
  const noticePayload={supplierOrderId:child.id,orderId:child.purchaseOrderId,
   supplierId:child.supplierId,eventType:event.eventType};
  await notifyAdmins(db,event,FINANCE_NOTIFY_ROLES,{
   kind:'PAYMENT',title:'COD collection voided for a cancelled order',
   body:'A COD supplier order was cancelled. No cash is due for that order; do not collect it.',
   deepLink:'/admin/orders/'+child.purchaseOrderId,payload:noticePayload});
  await notifySupplierTeam(db,event,child.supplierId,{
   kind:'PAYMENT',title:'Do not collect COD for cancelled order',
   body:'This supplier order was cancelled. No COD cash is due for it.',
   deepLink:'/supplier/orders/'+child.id,payload:noticePayload});
 });
 const codReceipt=async(event:OutboxMessage)=>{
  if(event.aggregateType!=='PurchaseOrder')throw new Error('OUTBOX_AGGREGATE_MISMATCH');
  const p=payload(event);
  const receiptId=str(p.receiptId),supplierId=str(p.supplierId),
   supplierOrderId=str(p.supplierOrderId);
  if(!receiptId||!supplierId||!supplierOrderId)
   throw new Error('OUTBOX_PAYLOAD_INVALID');
  const receipt=await db.codCollection.findUnique({where:{id:receiptId},
   select:{id:true,supplierId:true,supplierOrderId:true,status:true}});
  if(!receipt||receipt.supplierId!==supplierId||
     receipt.supplierOrderId!==supplierOrderId)
   throw new Error('OUTBOX_COD_RECEIPT_MISMATCH');
  return receipt;
 };
 handlers.set('SUPPLIER_COD_RECORDED_UNVERIFIED',async event=>{
  const receipt=await codReceipt(event);
  if(receipt.status!=='RECORDED'&&receipt.status!=='DISPUTED')return;
  await notifyAdmins(db,event,FINANCE_NOTIFY_ROLES,{
   kind:'PAYMENT',title:'COD cash recorded, verification needed',
   body:'A supplier recorded COD cash. Independent finance verification is needed.',
   deepLink:'/admin/finance/cod/'+receipt.id,
   payload:{receiptId:receipt.id,supplierOrderId:receipt.supplierOrderId,
    supplierId:receipt.supplierId,orderId:event.aggregateId,
    eventType:event.eventType}});
 });
 handlers.set('COD_COLLECTION_DISPUTED',async event=>{
  const receipt=await codReceipt(event);
  if(receipt.status!=='DISPUTED')return;
  await notifySupplierTeam(db,event,receipt.supplierId,{
   kind:'PAYMENT',title:'COD receipt disputed',
   body:'Finance disputed a COD receipt. Please check with support.',
   deepLink:'/supplier/orders/'+receipt.supplierOrderId,
   payload:{receiptId:receipt.id,supplierOrderId:receipt.supplierOrderId,
    supplierId:receipt.supplierId,orderId:event.aggregateId,
    eventType:event.eventType}});
 });
 handlers.set('COD_COLLECTION_INDEPENDENTLY_VERIFIED',async event=>{
  const receipt=await codReceipt(event);
  if(receipt.status!=='VERIFIED')return;
  await notifySupplierTeam(db,event,receipt.supplierId,{
   kind:'PAYMENT',title:'COD receipt verified',
   body:'Finance verified your COD cash receipt.',
   deepLink:'/supplier/orders/'+receipt.supplierOrderId,
   payload:{receiptId:receipt.id,supplierOrderId:receipt.supplierOrderId,
    supplierId:receipt.supplierId,orderId:event.aggregateId,
    eventType:event.eventType}});
 });

 return handlers;
}
