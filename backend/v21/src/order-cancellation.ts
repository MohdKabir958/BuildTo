import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {publishOutbox} from './outbox';
import {releaseOrderItemStock,restoreCommittedOrderItemStock} from './inventory-reservations';
import {verifiedCapturedPayment,verifiedFulfillmentPayment,fundingAnchor} from './payment-funding';
import {requireValidSettingsSnapshot,requireMarketplaceSettings} from './marketplace-settings';

type Tx=Prisma.TransactionClient;

/**
 * Batch 5 child-order cancellation core, shared by:
 *  - supplier funded reject (COD-selected or Razorpay-captured),
 *  - admin cancel of one supplier child,
 *  - accept-deadline expiry recovery.
 *
 * Reassignment decision: a supplier order is NEVER moved to another supplier
 * (SupplierOrder.supplierId is immutable, also enforced by DB trigger). The
 * supported path is cancel this child + refund request (captured money) +
 * customer places a new order with another supplier. Prices, freight, tax
 * and stock holds are snapshots of the original supplier, so mutating
 * supplierId would silently corrupt all of them.
 *
 * Only PENDING_ACCEPTANCE children can be cancelled here: nothing has been
 * packed or shipped yet, so committed stock can be restored exactly.
 */
export interface ChildCancelCommand{
 supplierOrderId:string;
 toStatus:'REJECTED'|'CANCELLED';
 actorId:string|null;
 actorRole:string;
 reason:string;
 /** Outbox event for customer (+ supplier team for CANCELLED). */
 eventType:'SUPPLIER_ORDER_REJECTED'|'SUPPLIER_ORDER_CANCELLED';
 auditAction:string;
}
export interface ChildCancelResult{
 id:string;status:string;parentStatus:string;
 refundRequestId:string|null;refundAmountPaise:string|null;replayed:boolean;
 /** COD-funded child: amount that must NOT be collected for this child.
  * No cash was captured, so no RefundRequest can exist (the DB refund
  * budget guard caps refunds at capturedPaise=0); the obligation is the
  * audit + outbox record finance is notified from. */
 codObligationAmountPaise:string|null;
 codCollectionDuePaise:string|null;
 codStatus:'VOID'|'NOT_COD';
}

async function lockParent(tx:Tx,id:string){
 const rows=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
  SELECT id FROM "PurchaseOrder" WHERE id=${id}::uuid FOR UPDATE`);
 if(!rows.length)throw new ApiError(404,'NOT_FOUND','Order not found.');
}

export async function cancelSupplierChild(tx:Tx,cmd:ChildCancelCommand):Promise<ChildCancelResult>{
 const lookup=await tx.supplierOrder.findUnique({where:{id:cmd.supplierOrderId},
  select:{purchaseOrderId:true}});
 if(!lookup)throw new ApiError(404,'NOT_FOUND','Supplier order not found.');
 await lockParent(tx,lookup.purchaseOrderId);
 const child=await tx.supplierOrder.findUniqueOrThrow({where:{id:cmd.supplierOrderId},select:{
  id:true,supplierId:true,status:true,totalPaise:true,purchaseOrderId:true,
  purchaseOrder:{select:{id:true,customerId:true,status:true,currency:true,totalPaise:true,
   payments:{select:{id:true,provider:true,paymentMethod:true,status:true,amountPaise:true,
    capturedPaise:true,verifiedAt:true,providerPayRef:true,createdAt:true}}}},
  items:{select:{id:true,reservations:{select:{id:true,state:true,orderItemId:true,balanceId:true}}}},
  shipments:{select:{id:true},take:1},
  refundRequests:{select:{id:true,amountPaise:true},take:1},
 }});
 const parentStatus=async()=>(await tx.purchaseOrder.findUniqueOrThrow({
  where:{id:child.purchaseOrderId},select:{status:true}})).status;
 const fundedPayment=verifiedFulfillmentPayment(
  child.purchaseOrder.payments,child.purchaseOrder.totalPaise);
 const codPayment:any=fundedPayment&&fundedPayment.provider==='MANUAL'&&
  fundedPayment.paymentMethod==='COD'?fundedPayment:null;
 if(child.status===cmd.toStatus){
  const refund=child.refundRequests[0];
  return {id:child.id,status:child.status,parentStatus:await parentStatus(),
   refundRequestId:refund?.id??null,
   refundAmountPaise:refund?refund.amountPaise.toString():null,replayed:true,
   codObligationAmountPaise:codPayment?child.totalPaise.toString():null,
   codCollectionDuePaise:codPayment?'0':null,codStatus:codPayment?'VOID':'NOT_COD'};
 }
 if(child.status!=='PENDING_ACCEPTANCE'||child.shipments.length)
  throw new ApiError(409,'ORDER_STATE_CONFLICT',
   'Only a supplier order waiting for acceptance can be cancelled this way.');
 const payments=child.purchaseOrder.payments;
 const captured=verifiedCapturedPayment(payments,child.purchaseOrder.totalPaise);
 const funded=fundedPayment;
 const activePayments=payments.filter((p:any)=>!['FAILED','CANCELLED'].includes(p.status));
 if(activePayments.length&&!funded)
  throw new ApiError(409,'FINANCIAL_ADJUSTMENT_REQUIRED',
   'Payment is not reconciled yet. Finance must review before cancellation.');
 const reservations=child.items.flatMap((i:any)=>i.reservations)
  .sort((a:any,b:any)=>a.balanceId.localeCompare(b.balanceId)||
   a.orderItemId.localeCompare(b.orderItemId)||a.id.localeCompare(b.id));
 for(const r of reservations){
  if(r.state==='COMMITTED')await restoreCommittedOrderItemStock(tx,r.id);
  else if(r.state==='HELD')await releaseOrderItemStock(tx,r.id);
 }
 // Parent status is derived from child statuses by DB trigger.
 await tx.supplierOrder.update({where:{id:child.id},data:{
  status:cmd.toStatus,...(cmd.toStatus==='CANCELLED'?{cancelledAt:new Date()}:{})}});
 await tx.supplierOrderEvent.create({data:{supplierOrderId:child.id,
  fromStatus:'PENDING_ACCEPTANCE',toStatus:cmd.toStatus,
  actorUserId:cmd.actorId,reason:cmd.reason}});
 let refundRequestId:string|null=null,refundAmountPaise:string|null=null;
 if(captured){
  // Captured money: reserve a refund for exactly this child. Finance still
  // approves independently; execution stays manual/external (no auto-refund).
  const refund=await tx.refundRequest.create({data:{
   purchaseOrderId:child.purchaseOrderId,paymentAttemptId:captured.id,
   supplierOrderId:child.id,requestKey:'supplier-order-cancel:'+child.id,
   amountPaise:child.totalPaise,status:'REQUESTED',
   reason:(cmd.toStatus==='REJECTED'?'Supplier rejected funded order: ':'Supplier order cancelled: ')+cmd.reason,
  },select:{id:true}});
  refundRequestId=refund.id;refundAmountPaise=child.totalPaise.toString();
  await tx.auditEvent.create({data:{entityType:'RefundRequest',entityId:refund.id,
   actorUserId:cmd.actorId,actorRole:cmd.actorRole,action:'REFUND_REQUESTED_RESERVED',
   afterState:{supplierOrderId:child.id,amountPaise:refundAmountPaise,providerRefundCreated:false}}});
  await publishOutbox(tx,{eventKey:'refund-requested:'+refund.id,
   eventType:'REFUND_REQUESTED_RESERVED',aggregateType:'RefundRequest',
   aggregateId:refund.id,payload:{refundId:refund.id,supplierOrderId:child.id,
    orderId:child.purchaseOrderId}});
 }
 let codObligationAmountPaise:string|null=null;
 if(codPayment&&!captured){
  // COD child cancelled/rejected/expired: customer owes nothing for this
  // child and supplier must not collect it. Record the obligation where
  // finance can see it (audit + outbox fan-out); a RefundRequest would be
  // rejected by the captured-amount budget guard and would falsely imply
  // captured money is being returned.
  codObligationAmountPaise=child.totalPaise.toString();
  await tx.auditEvent.create({data:{entityType:'SupplierOrder',entityId:child.id,
   actorUserId:cmd.actorId,actorRole:cmd.actorRole,
   action:'COD_CHILD_CANCELLATION_OBLIGATION',
   afterState:{supplierOrderId:child.id,orderId:child.purchaseOrderId,
    supplierId:child.supplierId,amountPaise:codObligationAmountPaise,
    collectionDuePaise:'0',cashCapturedPaise:'0',
    refundRequestCreated:false,paymentAttemptId:codPayment.id}}});
  await publishOutbox(tx,{eventKey:'cod-child-cancellation-obligation:'+child.id,
   eventType:'COD_CHILD_CANCELLATION_OBLIGATION',aggregateType:'SupplierOrder',
   aggregateId:child.id,payload:{supplierOrderId:child.id,
    orderId:child.purchaseOrderId,supplierId:child.supplierId,
    amountPaise:codObligationAmountPaise}});
 }
 await tx.auditEvent.create({data:{entityType:'PurchaseOrder',entityId:child.purchaseOrderId,
  actorUserId:cmd.actorId,actorRole:cmd.actorRole,action:cmd.auditAction,
  afterState:{supplierOrderId:child.id,supplierId:child.supplierId,
   refundRequestId,refundAmountPaise,codObligationAmountPaise}}});
 await publishOutbox(tx,{eventKey:cmd.eventType.toLowerCase().replaceAll('_','-')+':'+child.id,
  eventType:cmd.eventType,aggregateType:'SupplierOrder',aggregateId:child.id,
  payload:{supplierOrderId:child.id,orderId:child.purchaseOrderId,supplierId:child.supplierId}});
 const status=await parentStatus();
 if(status==='CANCELLED'){
  await tx.purchaseOrder.update({where:{id:child.purchaseOrderId},
   data:{cancelledAt:new Date()}});
  // Whole order cancelled: the COD selection itself is void, so nothing
  // remains COLLECTION_DUE. (Partial cancel keeps the attempt: remaining
  // children still fund against the parent total; the per-child
  // obligation above records the amount excluded from collection.)
  if(codPayment)await tx.paymentAttempt.updateMany({
   where:{id:codPayment.id,status:'PENDING'},data:{status:'CANCELLED'}});
 }
 return {id:child.id,status:cmd.toStatus,parentStatus:status,
  refundRequestId,refundAmountPaise,replayed:false,
  codObligationAmountPaise,
  codCollectionDuePaise:codPayment?'0':null,codStatus:codPayment?'VOID':'NOT_COD'};
}

/** Accept deadline for one order: funding anchor + snapshot minutes.
 * Legacy orders without a settings snapshot use current admin settings and
 * fail closed (null) when settings are not configured. */
export async function acceptByFor(tx:Tx|PrismaClient,order:{
 addressSnapshot:unknown;totalPaise:bigint;
 payments:readonly any[];
}):Promise<Date|null>{
 const anchor=fundingAnchor(order.payments,order.totalPaise);
 if(!anchor)return null;
 // A present-but-invalid snapshot fails closed: never silently fall back to
 // current settings for accept or expiry-cancel decisions.
 const snap=requireValidSettingsSnapshot(order.addressSnapshot);
 let minutes=snap?.acceptDeadlineMinutes;
 if(minutes===undefined){
  try{minutes=(await requireMarketplaceSettings(tx)).acceptDeadlineMinutes;}
  catch{return null;}
 }
 return new Date(anchor.getTime()+minutes*60000);
}

/**
 * Bounded recovery: funded children still PENDING_ACCEPTANCE after their
 * accept deadline are auto-cancelled (stock restored, refund requested for
 * captured money, customer + supplier team notified). One child per
 * transaction so a single bad row cannot block the batch.
 */
export async function recoverExpiredAcceptance(db:PrismaClient,limit=10){
 if(!Number.isInteger(limit)||limit<1||limit>25)throw new Error('INVALID_RECOVERY_LIMIT');
 let cancelled=0,skipped=0,scanned=0;
 // Keyset-scan ALL pending children in (createdAt,id) batches. A fixed
 // take:200 window starved expired children queued behind >200 fresh
 // pending orders: they were never reached, run after run.
 let cursor:{createdAt:Date;id:string}|null=null;
 while(cancelled<limit){
  const candidates:any[]=await db.supplierOrder.findMany({
   where:{status:'PENDING_ACCEPTANCE',
    purchaseOrder:{status:{in:['CONFIRMED','PARTIALLY_CANCELLED','PARTIALLY_FULFILLED']}},
    ...(cursor?{OR:[{createdAt:{gt:cursor.createdAt}},
     {createdAt:cursor.createdAt,id:{gt:cursor.id}}]}:{})},
   select:{id:true,createdAt:true,
    purchaseOrder:{select:{addressSnapshot:true,totalPaise:true,
     payments:{select:{provider:true,paymentMethod:true,status:true,amountPaise:true,
      capturedPaise:true,verifiedAt:true,providerPayRef:true,createdAt:true}}}}},
   orderBy:[{createdAt:'asc'},{id:'asc'}],take:50});
  if(!candidates.length)break;
  cursor={createdAt:candidates[candidates.length-1].createdAt,
   id:candidates[candidates.length-1].id};
  for(const candidate of candidates){
   if(cancelled>=limit)break;
   scanned++;
   try{
    // Cheap pre-check outside a transaction; the cancel transaction
    // re-reads and re-validates state under the parent lock.
    const acceptBy=await acceptByFor(db,candidate.purchaseOrder);
    if(!acceptBy||acceptBy.getTime()>Date.now()){skipped++;continue;}
    const done=await serializable(db,async tx=>{
     const child=await tx.supplierOrder.findUnique({where:{id:candidate.id},select:{
      id:true,status:true,purchaseOrder:{select:{addressSnapshot:true,totalPaise:true,
       payments:{select:{provider:true,paymentMethod:true,status:true,amountPaise:true,
        capturedPaise:true,verifiedAt:true,providerPayRef:true,createdAt:true}}}}}});
     if(!child||child.status!=='PENDING_ACCEPTANCE')return false;
     const deadline=await acceptByFor(tx,child.purchaseOrder);
     if(!deadline||deadline.getTime()>Date.now())return false;
     await cancelSupplierChild(tx,{supplierOrderId:child.id,toStatus:'CANCELLED',
      actorId:null,actorRole:'SYSTEM_ACCEPT_DEADLINE',
      reason:'Supplier did not accept before the accept deadline.',
      eventType:'SUPPLIER_ORDER_CANCELLED',auditAction:'SUPPLIER_ORDER_ACCEPT_DEADLINE_EXPIRED'});
     return true;
    });
    if(done)cancelled++;else skipped++;
   }catch(err){
    if(err instanceof ApiError&&['ORDER_STATE_CONFLICT','FINANCIAL_ADJUSTMENT_REQUIRED',
       'MARKETPLACE_SETTINGS_SNAPSHOT_INVALID'].includes(err.code)){
     skipped++;continue;
    }
    throw err;
   }
  }
  if(candidates.length<50)break;
 }
 return {cancelled,skipped,scanned};
}
