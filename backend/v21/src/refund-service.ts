import {randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {verifiedCapturedPayment} from './payment-funding';
import {executeIdempotently} from './idempotency';
import {publishOutbox} from './outbox';
import {isUuid,requireAdminPermission} from './permissions';

export type Tx=Prisma.TransactionClient;
export function uuid(x:unknown):string{
 if(!isUuid(x))throw new ApiError(404,'NOT_FOUND','Refund unavailable.');
 return x;
}
export function input(x:unknown,fields:string[]):Record<string,unknown>{
 if(!x||typeof x!=='object'||Array.isArray(x)||
  Object.keys(x).some(k=>!fields.includes(k)))
  throw new ApiError(400,'INVALID_REFUND_COMMAND','Unexpected refund fields.');
 return x as Record<string,unknown>;
}
export const refundSelect={
 id:true,purchaseOrderId:true,paymentAttemptId:true,returnRequestId:true,supplierOrderId:true,
 amountPaise:true,status:true,providerRefundRef:true,reason:true,
 approvedAt:true,completedAt:true,createdAt:true
} as const;
export function refundDTO(row:{id:string;purchaseOrderId:string;returnRequestId:string|null;supplierOrderId?:string|null;
 amountPaise:bigint;status:string;providerRefundRef:string|null;reason:string;
 approvedAt:Date|null;completedAt:Date|null;createdAt:Date}){
 return {id:row.id,orderId:row.purchaseOrderId,returnRequestId:row.returnRequestId,
  supplierOrderId:row.supplierOrderId??null,
  status:row.status,provider:'RAZORPAY',currency:'INR',
  amountPaise:row.amountPaise.toString(),providerRefundId:row.providerRefundRef,
  approvalAt:row.approvedAt?.toISOString()??null,
  providerCompletedAt:row.completedAt?.toISOString()??null,
  customerBankCredit:'NOT_VERIFIED',
  createdAt:row.createdAt.toISOString(),reason:row.reason};
}
export async function lockParent(tx:Tx,orderId:string){
 const rows=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
 SELECT id FROM "PurchaseOrder" WHERE id=${orderId}::uuid FOR UPDATE`);
 if(!rows.length)throw new ApiError(404,'NOT_FOUND','Refund order unavailable.');
}
export async function independent(tx:Tx,userId:string,supplierId:string){
 const member=await tx.supplierMember.findUnique({where:{
  supplierId_userId:{supplierId,userId}},select:{active:true,revokedAt:true}});
 if(member?.active&&!member.revokedAt)
  throw new ApiError(403,'INDEPENDENT_REFUND_FINANCE_REQUIRED',
   'Supplier personnel cannot authorize refunds against their own seller.');
}
export async function refundEvent(tx:Tx,userId:string,refundId:string,action:string,
 actorRole:string,fields?:Prisma.InputJsonObject){
 await tx.auditEvent.create({data:{entityType:'RefundRequest',entityId:refundId,
  actorUserId:userId,actorRole,action,
  ...(fields?{afterState:fields}:{})}});
 await publishOutbox(tx,{eventKey:'refund:'+randomUUID(),eventType:action,
  aggregateType:'RefundRequest',aggregateId:refundId,payload:{refundId}});
}
export type RefundEvidence={
 returnId:string;supplierId:string;purchaseOrderId:string;amountPaise:bigint;
 paymentId:string;providerPayRef:string;creditNoteId:string;sourceInvoiceId:string;
};
/** Complete physical return + legal GST note + one verified parent Razorpay capture. */
export async function refundEvidence(tx:Tx,returnId:string):Promise<RefundEvidence>{
 const r=await tx.returnRequest.findUnique({where:{id:returnId},select:{
  id:true,status:true,customerId:true,items:{select:{quantity:true,receivedQuantity:true,receiptCondition:true}},
  supplierOrder:{select:{supplierId:true,purchaseOrderId:true,status:true,
   totalPaise:true,
   settlementLines:{where:{settlement:{status:{not:'CANCELLED'}}},select:{id:true}},
   purchaseOrder:{select:{currency:true,totalPaise:true,customerId:true,
    payments:{select:{id:true,provider:true,status:true,capturedPaise:true,
     amountPaise:true,providerPayRef:true,verifiedAt:true}}
   }}
  }},
  creditNote:{select:{id:true,kind:true,status:true,sourceInvoiceId:true,
   totalPaise:true,taxablePaise:true,taxPaise:true,sourceInvoice:{select:{
    id:true,kind:true,status:true,totalPaise:true}}}}
 }});
 if(!r||r.status!=='RECEIVED'||!r.items.length||r.items.some(i=>!i.receivedQuantity?.eq(i.quantity)||!i.receiptCondition)||!r.creditNote||
   r.supplierOrder.status!=='DELIVERED'||r.creditNote.kind!=='CREDIT_NOTE'||
   r.creditNote.status!=='ISSUED'||!r.creditNote.sourceInvoice||
   r.creditNote.sourceInvoice.kind!=='TAX_INVOICE'||
   r.creditNote.sourceInvoice.status!=='ISSUED'||
   r.creditNote.sourceInvoice.totalPaise!==r.creditNote.totalPaise||
   r.creditNote.taxablePaise+r.creditNote.taxPaise!==r.creditNote.totalPaise||
   r.creditNote.totalPaise!==r.supplierOrder.totalPaise||
   r.customerId!==r.supplierOrder.purchaseOrder.customerId||
   r.supplierOrder.settlementLines.length)
  throw new ApiError(409,'REFUND_EVIDENCE_INCOMPLETE',
   'Verified full return, issued statutory credit note and unsettled seller required.');
 const order=r.supplierOrder.purchaseOrder;
 const payment=verifiedCapturedPayment(order.payments,order.totalPaise);
 if(order.currency!=='INR'||!payment)
  throw new ApiError(409,'REFUND_VERIFIED_CAPTURE_REQUIRED',
   'One exact captured payment required; previous failed attempts do not count.');
 return {returnId:r.id,supplierId:r.supplierOrder.supplierId,
  purchaseOrderId:r.supplierOrder.purchaseOrderId,
  amountPaise:r.supplierOrder.totalPaise,paymentId:payment.id,
  providerPayRef:payment.providerPayRef!,creditNoteId:r.creditNote.id,
  sourceInvoiceId:r.creditNote.sourceInvoiceId!};
}
export async function requestFullRefund(db:PrismaClient,userId:string,
 returnId:string,key:string,body:unknown){
 uuid(returnId);input(body,[]);
 const result=await executeIdempotently(db,{actorId:userId,
  scope:'finance:refund:'+returnId,requestKey:key,requestPayload:body,
  expiresAt:new Date(Date.now()+86400000),execute:async tx=>{
   const access=await requireAdminPermission(tx,userId,'FINANCE_MANAGE');
   const found=await tx.returnRequest.findUnique({where:{id:returnId},
    select:{supplierOrder:{select:{purchaseOrderId:true}}}});
   if(!found)throw new ApiError(404,'NOT_FOUND','Return unavailable.');
   await lockParent(tx,found.supplierOrder.purchaseOrderId);
   const proof=await refundEvidence(tx,returnId);
   await independent(tx,userId,proof.supplierId);
   if(await tx.refundRequest.findUnique({where:{returnRequestId:returnId}}))
    throw new ApiError(409,'RETURN_REFUND_ALREADY_REQUESTED','One refund per returned supplier order.');
   const row=await tx.refundRequest.create({data:{
    purchaseOrderId:proof.purchaseOrderId,paymentAttemptId:proof.paymentId,
    returnRequestId:returnId,requestKey:key,amountPaise:proof.amountPaise,
    reason:'Full supplier-order return: '+returnId,status:'REQUESTED'
   },select:{id:true}});
   await refundEvent(tx,userId,row.id,'REFUND_REQUESTED_RESERVED','ADMIN_'+access.role,{
    returnRequestId:returnId,creditNoteId:proof.creditNoteId,
    amountPaise:proof.amountPaise.toString(),providerRefundCreated:false});
   return {result:row.id,resultRef:row.id,responseCode:201};
  }});
 const row=await db.refundRequest.findUnique({where:{id:result.resultRef},select:refundSelect});
 if(!row)throw new ApiError(404,'NOT_FOUND','Refund unavailable.');
 return {refund:refundDTO(row),replayed:result.kind==='replayed'};
}
export async function approveFullRefund(db:PrismaClient,userId:string,refundId:string,body:unknown){
 uuid(refundId);input(body,[]);
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,userId,'FINANCE_MANAGE');
  const before=await tx.refundRequest.findUnique({where:{id:refundId},
   select:{returnRequestId:true,supplierOrderId:true,purchaseOrderId:true,status:true,
    amountPaise:true,paymentAttemptId:true}});
  if(!before||(!before.returnRequestId&&!before.supplierOrderId))
   throw new ApiError(404,'NOT_FOUND','Refund unavailable.');
  await lockParent(tx,before.purchaseOrderId);
  // Return refunds need full return+credit-note evidence. Child-cancel
  // refunds need the cancelled/rejected child at exactly the refund amount
  // plus one verified capture (DB guard enforces the same on insert).
  const proof=before.returnRequestId
   ?await refundEvidence(tx,before.returnRequestId)
   :await (async()=>{
     const child=await tx.supplierOrder.findUnique({
      where:{id:before.supplierOrderId!},
      select:{supplierId:true,purchaseOrderId:true,status:true,totalPaise:true,
       purchaseOrder:{select:{currency:true,totalPaise:true,payments:{
        select:{id:true,provider:true,status:true,capturedPaise:true,
         amountPaise:true,providerPayRef:true,verifiedAt:true}}}}}});
     const payment=child?verifiedCapturedPayment(
      child.purchaseOrder.payments,child.purchaseOrder.totalPaise):null;
     if(!child||child.purchaseOrderId!==before.purchaseOrderId||
        !['REJECTED','CANCELLED'].includes(child.status)||
        child.totalPaise!==before.amountPaise||
        child.purchaseOrder.currency!=='INR'||!payment||
        payment.id!==before.paymentAttemptId)
      throw new ApiError(409,'REFUND_EVIDENCE_INCOMPLETE',
       'Cancelled supplier order and one exact captured payment required.');
     return {supplierId:child.supplierId,amountPaise:child.totalPaise,
      paymentId:payment.id,purchaseOrderId:child.purchaseOrderId,
      creditNoteId:null as string|null,sourceInvoiceId:null as string|null};
    })();
  await independent(tx,userId,proof.supplierId);
  const maker=await tx.auditEvent.findFirst({where:{
   entityType:'RefundRequest',entityId:refundId,action:'REFUND_REQUESTED_RESERVED'
  },select:{actorUserId:true}});
  if(!maker||maker.actorUserId===userId)
   throw new ApiError(403,'INDEPENDENT_REFUND_APPROVAL_REQUIRED','Requester cannot approve own refund.');
  if(before.status!=='REQUESTED')
   throw new ApiError(409,'REFUND_ALREADY_DECIDED','Only requested refunds may be approved.');
  if(before.amountPaise!==proof.amountPaise||
   before.paymentAttemptId!==proof.paymentId||
   before.purchaseOrderId!==proof.purchaseOrderId)
   throw new ApiError(409,'REFUND_SNAPSHOT_MISMATCH','Refund amount or capture changed.');
  const approved=await tx.refundRequest.update({where:{id:refundId},
   data:{status:'APPROVED',approvedById:userId,approvedAt:new Date()},
   select:refundSelect});
  await refundEvent(tx,userId,refundId,'REFUND_INDEPENDENTLY_APPROVED','ADMIN_'+access.role,{
   creditNoteId:proof.creditNoteId,sourceInvoiceId:proof.sourceInvoiceId,
   supplierOrderId:before.supplierOrderId,
   providerRefundCreated:false,refundExecution:'EXTERNAL_MANUAL_ONLY'});
  return refundDTO(approved);
 });
}
export interface RefundPageQuery{page?:unknown;cursor?:unknown;limit?:unknown}
function pageQuery(q:RefundPageQuery|undefined,defaultLimit:number){
 if(q?.page!==undefined&&q.page!=='true')
  throw new ApiError(400,'INVALID_QUERY','Use page=true.');
 if(q?.cursor!==undefined&&q?.page!=='true')
  throw new ApiError(400,'INVALID_QUERY','Pagination requires page=true.');
 const limit=q?.limit===undefined?defaultLimit:Number(q.limit);
 if(!Number.isSafeInteger(limit)||limit<1||limit>100)
  throw new ApiError(400,'INVALID_LIMIT','Refund page size must be 1-100.');
 const cursor=q?.cursor===undefined?undefined:uuid(q.cursor);
 return {paged:q?.page==='true',cursor,limit};
}
/** Keyset page over (createdAt,id); anchor must exist in the same scope so
 * a cursor from another order/queue cannot skip or leak rows. */
async function refundPage(db:PrismaClient,where:Prisma.RefundRequestWhereInput,
 order:'asc'|'desc',q:RefundPageQuery|undefined,defaultLimit:number){
 const {paged,cursor,limit}=pageQuery(q,defaultLimit);
 let anchor:{id:string;createdAt:Date}|null=null;
 if(cursor){
  anchor=await db.refundRequest.findFirst({where:{AND:[where,{id:cursor}]},
   select:{id:true,createdAt:true}});
  if(!anchor)throw new ApiError(404,'NOT_FOUND','Refund cursor not found.');
 }
 const keyset=!anchor?{}:order==='desc'
  ?{OR:[{createdAt:{lt:anchor.createdAt}},{createdAt:anchor.createdAt,id:{lt:anchor.id}}]}
  :{OR:[{createdAt:{gt:anchor.createdAt}},{createdAt:anchor.createdAt,id:{gt:anchor.id}}]};
 const rows=await db.refundRequest.findMany({
  where:{AND:[where,keyset]},select:refundSelect,
  orderBy:[{createdAt:order},{id:order}],take:paged?limit+1:limit});
 const items=rows.slice(0,limit).map(refundDTO);
 return paged?{items,nextCursor:rows.length>limit?rows[limit-1].id:null}:items;
}
export async function customerRefunds(db:PrismaClient,userId:string,orderId:string,
 q?:RefundPageQuery){
 uuid(orderId);
 const order=await db.purchaseOrder.findFirst({where:{id:orderId,customerId:userId},
  select:{id:true}});
 if(!order)throw new ApiError(404,'NOT_FOUND','Order unavailable.');
 return refundPage(db,{purchaseOrderId:orderId},'desc',q,50);
}
export async function financeRefundQueue(db:PrismaClient,userId:string,
 q?:RefundPageQuery){
 await requireAdminPermission(db,userId,'FINANCE_MANAGE');
 return refundPage(db,{status:{in:['REQUESTED','APPROVED','PROCESSING','MANUAL_REVIEW']}},
  'asc',q,100);
}
