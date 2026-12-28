import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {publishOutbox} from './outbox';
import {releaseOrderItemStock,restoreCommittedOrderItemStock} from './inventory-reservations';
import {verifiedCapturedPayment,verifiedFulfillmentPayment,fundingAnchor} from './payment-funding';
import {parseSettingsSnapshot,requireMarketplaceSettings} from './marketplace-settings';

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
 if(child.status===cmd.toStatus){
  const refund=child.refundRequests[0];
  return {id:child.id,status:child.status,parentStatus:await parentStatus(),
   refundRequestId:refund?.id??null,
   refundAmountPaise:refund?refund.amountPaise.toString():null,replayed:true};
 }
 if(child.status!=='PENDING_ACCEPTANCE'||child.shipments.length)
  throw new ApiError(409,'ORDER_STATE_CONFLICT',
   'Only a supplier order waiting for acceptance can be cancelled this way.');
 const payments=child.purchaseOrder.payments;
 const captured=verifiedCapturedPayment(payments,child.purchaseOrder.totalPaise);
 const funded=verifiedFulfillmentPayment(payments,child.purchaseOrder.totalPaise);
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
 await tx.auditEvent.create({data:{entityType:'PurchaseOrder',entityId:child.purchaseOrderId,
  actorUserId:cmd.actorId,actorRole:cmd.actorRole,action:cmd.auditAction,
  afterState:{supplierOrderId:child.id,supplierId:child.supplierId,
   refundRequestId,refundAmountPaise}}});
 await publishOutbox(tx,{eventKey:cmd.eventType.toLowerCase().replaceAll('_','-')+':'+child.id,
  eventType:cmd.eventType,aggregateType:'SupplierOrder',aggregateId:child.id,
  payload:{supplierOrderId:child.id,orderId:child.purchaseOrderId,supplierId:child.supplierId}});
 const status=await parentStatus();
 if(status==='CANCELLED')
  await tx.purchaseOrder.update({where:{id:child.purchaseOrderId},
   data:{cancelledAt:new Date()}});
 return {id:child.id,status:cmd.toStatus,parentStatus:status,
  refundRequestId,refundAmountPaise,replayed:false};
}

/** Accept deadline for one order: funding anchor + snapshot minutes.
 * Legacy orders without a settings snapshot use current admin settings and
 * fail closed (null) when settings are not configured. */
export async function acceptByFor(tx:Tx,order:{
 addressSnapshot:unknown;totalPaise:bigint;
 payments:readonly any[];
}):Promise<Date|null>{
 const anchor=fundingAnchor(order.payments,order.totalPaise);
 if(!anchor)return null;
 const rawSnapshot=order.addressSnapshot&&
  typeof order.addressSnapshot==='object'&&!Array.isArray(order.addressSnapshot)
  ?(order.addressSnapshot as Record<string,unknown>).marketplaceSettings:undefined;
 const snap=parseSettingsSnapshot(rawSnapshot??null);
 // A present-but-invalid snapshot fails closed: never silently fall back to
 // current settings for accept or expiry-cancel decisions.
 if(rawSnapshot!==undefined&&rawSnapshot!==null&&!snap)
  throw new ApiError(409,'MARKETPLACE_SETTINGS_SNAPSHOT_INVALID',
   'Order settings snapshot is invalid. Contact support.');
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
 const candidates=await db.supplierOrder.findMany({
  where:{status:'PENDING_ACCEPTANCE',
   purchaseOrder:{status:{in:['CONFIRMED','PARTIALLY_CANCELLED','PARTIALLY_FULFILLED']}}},
  select:{id:true},orderBy:{createdAt:'asc'},take:200});
 let cancelled=0,skipped=0;
 for(const candidate of candidates){
  if(cancelled>=limit)break;
  try{
   const done=await serializable(db,async tx=>{
    const child=await tx.supplierOrder.findUnique({where:{id:candidate.id},select:{
     id:true,status:true,purchaseOrder:{select:{addressSnapshot:true,totalPaise:true,
      payments:{select:{provider:true,paymentMethod:true,status:true,amountPaise:true,
       capturedPaise:true,verifiedAt:true,providerPayRef:true,createdAt:true}}}}}});
    if(!child||child.status!=='PENDING_ACCEPTANCE')return false;
    const acceptBy=await acceptByFor(tx,child.purchaseOrder);
    if(!acceptBy||acceptBy.getTime()>Date.now())return false;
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
 return {cancelled,skipped};
}
