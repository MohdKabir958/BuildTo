import {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {requireAdminPermission} from './permissions';
import type {PaymentGateway,GatewayRefund} from './payment-gateway';
import {uuid,input,refundSelect,refundDTO,lockParent,independent,
 refundEvent,refundEvidence,childRefundEvidence,Tx} from './refund-service';

/** This API ONLY looks up a refund created outside Buildto in Razorpay Dashboard.
 * It cannot issue a provider refund POST. No network call inside Postgres TX.
 * A matching pending refund is NOT a success; customer bank credit is not attested.
 */
export async function reconcileRefund(db:PrismaClient,userId:string,
 refundId:string,body:unknown,gateway:PaymentGateway|undefined){
 uuid(refundId);
 const b=input(body,['providerRefundId','reviewNote','replacementOf']);
 if(typeof b.providerRefundId!=='string'||!/^rfnd_[A-Za-z0-9]{8,60}$/.test(b.providerRefundId))
  throw new ApiError(400,'INVALID_PROVIDER_REFUND_ID','Valid Razorpay refund ID required.');
 const note=b.reviewNote;
 const replacementOf=b.replacementOf;
 if(replacementOf!==undefined&&(typeof replacementOf!=='string'||!/^rfnd_[A-Za-z0-9]{8,60}$/.test(replacementOf)||replacementOf===b.providerRefundId))throw new ApiError(400,'INVALID_REFUND_REPLACEMENT','Enter the recorded failed refund reference.');
 if(note!==undefined&&(typeof note!=='string'||note.trim().length<12||note.trim().length>500||/[\x00-\x1f\x7f]/.test(note)))throw new ApiError(400,'INVALID_REVIEW_NOTE','Enter a review note of 12–500 characters.');
 await requireAdminPermission(db,userId,'FINANCE_MANAGE');
 if(!gateway?.lookupRefund)
  throw new ApiError(503,'REFUND_PROVIDER_LOOKUP_REQUIRED','Configured read-only Razorpay refund lookup is mandatory.');
 const before=await db.refundRequest.findUnique({where:{id:refundId},
  select:{id:true,status:true,returnRequestId:true,supplierOrderId:true,amountPaise:true,
   paymentAttemptId:true,providerRefundRef:true,purchaseOrderId:true,
   paymentAttempt:{select:{providerPayRef:true,provider:true,status:true,capturedPaise:true}}}});
 if(!before||(!before.returnRequestId&&!before.supplierOrderId))throw new ApiError(404,'NOT_FOUND','Refund unavailable.');
 if(!['APPROVED','PROCESSING','SUCCEEDED','MANUAL_REVIEW'].includes(before.status))
  throw new ApiError(409,'REFUND_NOT_APPROVED','Refund requires independent approval.');
 const replacing=before.providerRefundRef!==null&&before.providerRefundRef!==b.providerRefundId;
 if(replacing&&(before.status!=='MANUAL_REVIEW'||replacementOf!==before.providerRefundRef))
  throw new ApiError(409,'REFUND_PROVIDER_REF_CONFLICT','Only the recorded failed refund may be recovered with verified replacement evidence.');
 if(replacementOf!==undefined&&!replacing&&before.status!=='SUCCEEDED')
  throw new ApiError(409,'REFUND_PROVIDER_REF_CONFLICT','Replacement must identify the currently recorded failed refund.');
 if((replacing||before.status==='MANUAL_REVIEW')&&typeof note!=='string')
  throw new ApiError(400,'REFUND_REVIEW_NOTE_REQUIRED','Record the provider investigation before rechecking this refund.');
 const provider=await gateway.lookupRefund(b.providerRefundId);
 if(provider.id!==b.providerRefundId||provider.currency!=='INR'||
   provider.amount!==before.amountPaise||
   provider.paymentId!==before.paymentAttempt.providerPayRef||
   before.paymentAttempt.provider!=='RAZORPAY'||
   before.paymentAttempt.status!=='CAPTURED'||
   !['processed','pending','failed'].includes(provider.status))
  throw new ApiError(409,'REFUND_PROVIDER_EVIDENCE_MISMATCH',
   'Razorpay payment, refund status, currency and exact paise must match authorized refund.');
 let history:GatewayRefund[]=[];
 if(replacing){
  if(!gateway.listPaymentRefunds)throw new ApiError(503,'REFUND_HISTORY_UNAVAILABLE','Complete read-only provider refund history is required.');
  const original=await gateway.lookupRefund(before.providerRefundRef!);
  if(original.id!==before.providerRefundRef||original.status!=='failed'||original.currency!=='INR'||
     original.paymentId!==provider.paymentId||original.amount!==provider.amount)
   throw new ApiError(409,'REFUND_ORIGINAL_NOT_FAILED','Original refund must be independently confirmed failed for the exact payment and amount.');
  if(provider.status!=='processed')
   throw new ApiError(409,'REFUND_REPLACEMENT_NOT_PROCESSED','Replacement is not processed. Leave the original reservation unchanged and investigate with the provider.');
  history=await gateway.listPaymentRefunds(provider.paymentId);
  const ids=new Set(history.map(x=>x.id));
  if(ids.size!==history.length||history.length>=100||history.some(x=>x.paymentId!==provider.paymentId||
     x.currency!=='INR'||x.amount<=0n||!['processed','pending','failed'].includes(x.status))||
     !history.some(x=>x.id===original.id&&x.status==='failed'&&x.amount===original.amount)||
     !history.some(x=>x.id===provider.id&&x.status==='processed'&&x.amount===provider.amount))
   throw new ApiError(409,'REFUND_HISTORY_CONFLICT','Provider refund history does not corroborate both references.');
  if(history.filter(x=>x.status!=='failed').reduce((sum,x)=>sum+x.amount,0n)>before.paymentAttempt.capturedPaise)
   throw new ApiError(409,'REFUND_PROVIDER_BUDGET_CONFLICT','Provider refund history exceeds verified captured funds.');
 }
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,userId,'FINANCE_MANAGE');
  await lockParent(tx,before.purchaseOrderId);
  const state=await tx.refundRequest.findUniqueOrThrow({where:{id:refundId},
   select:refundSelect});
  const proof=before.returnRequestId
   ?await refundEvidence(tx,before.returnRequestId)
   :await childRefundEvidence(tx,before.supplierOrderId!,before);
  await independent(tx,userId,proof.supplierId);
  if(state.amountPaise!==proof.amountPaise||
   state.paymentAttemptId!==proof.paymentId||
   state.purchaseOrderId!==proof.purchaseOrderId)
   throw new ApiError(409,'REFUND_SNAPSHOT_CHANGED','Source payment or invoice changed.');
  const associated=await tx.refundProviderReference.findUnique({where:{providerRef:provider.id}});
  if(associated&&associated.refundId!==refundId)
   throw new ApiError(409,'REFUND_PROVIDER_REF_CONFLICT','Provider reference belongs to another refund.');
  if(replacing){
   if(state.status!=='MANUAL_REVIEW'||state.providerRefundRef!==before.providerRefundRef)
    throw new ApiError(409,'REFUND_RECOVERY_STATE_CHANGED','Refund changed during verification; reload before reviewing again.');
   if(associated)
    throw new ApiError(409,'REFUND_PROVIDER_REF_CONFLICT','Replacement reference has already been associated with a refund.');
   const others=await tx.refundRequest.findMany({where:{paymentAttemptId:proof.paymentId,id:{not:refundId}},select:{providerRefundRef:true,amountPaise:true,status:true}});
   for(const attempt of history.filter(x=>x.id!==provider.id&&x.status!=='failed')){
    // Every other non-failed provider refund must be accounted for by a distinct,
    // approved reservation on this payment. Ambiguous external refunds block.
    if(!others.some(x=>x.providerRefundRef===attempt.id&&x.amountPaise===attempt.amount&&
      ((attempt.status==='processed'&&x.status==='SUCCEEDED')||
       (attempt.status==='pending'&&x.status==='PROCESSING'))))
     throw new ApiError(409,'REFUND_HISTORY_CONFLICT','Another active or processed refund is not independently reconciled.');
   }
   await tx.refundProviderReference.create({data:{providerRef:provider.id,refundId,
    supersedesRef:state.providerRefundRef!,reviewerId:userId,reviewNote:(note as string).trim()}});
  }else if(state.providerRefundRef&&state.providerRefundRef!==provider.id)
   throw new ApiError(409,'REFUND_PROVIDER_REF_CONFLICT','Refund belongs to another provider reference.');
  if(state.status==='SUCCEEDED'){
   if(state.providerRefundRef!==provider.id||provider.status!=='processed')
    throw new ApiError(409,'REFUND_FINALIZED','Verified refund status is immutable.');
   return {refund:refundDTO(state),replayed:true,providerStatus:'processed'};
  }
  if(!['APPROVED','PROCESSING','MANUAL_REVIEW'].includes(state.status))
   throw new ApiError(409,'REFUND_NOT_APPROVED','Invalid refund reconciliation transition.');
  if(state.status==='MANUAL_REVIEW'&&typeof note!=='string')throw new ApiError(400,'REFUND_REVIEW_NOTE_REQUIRED','Record the provider investigation before rechecking this refund.');
  const next=provider.status==='processed'?'SUCCEEDED':
   provider.status==='pending'?'PROCESSING':'MANUAL_REVIEW';
  if(next==='SUCCEEDED')await postRefundMemo(tx,refundId,proof.supplierId,
   proof.amountPaise,provider);
  const saved=await tx.refundRequest.update({where:{id:refundId},data:{
   status:next,providerRefundRef:provider.id,
   ...(next==='SUCCEEDED'?{completedAt:new Date()}:{})
  },select:refundSelect});
  await refundEvent(tx,userId,refundId,next==='SUCCEEDED'?
   'RAZORPAY_REFUND_PROCESSED_CONFIRMED':next==='PROCESSING'?
   'RAZORPAY_REFUND_PENDING':'RAZORPAY_REFUND_MANUAL_REVIEW','ADMIN_'+access.role,{
   providerRefundId:provider.id,providerStatus:provider.status,
   amountPaise:provider.amount.toString(),customerBankCreditVerified:false,
   refundCreatedByBuildto:false,...(state.status==='MANUAL_REVIEW'?{reviewNote:(note as string).trim(),previousStatus:state.status}:{}),
   ...(replacing?{replacedFailedProviderRef:before.providerRefundRef!,providerHistory:history.map(x=>({id:x.id,status:x.status,amountPaise:x.amount.toString()}))}:{})});
  return {refund:refundDTO(saved),replayed:false,providerStatus:provider.status};
 });
}
async function postRefundMemo(tx:Tx,refundId:string,supplierId:string,
 amount:bigint,provider:GatewayRefund){
 const suffix=supplierId.replaceAll('-','');
 const info=[
  {code:'CUSTOMER_REFUND_CLEAR_'+suffix,
   name:'Razorpay processed refund memorandum clearing'},
  {code:'ONLINE_REFUND_OUTFLOW_'+suffix,
   name:'Provider refunded amount memorandum contra'}
 ];
 const accounts:string[]=[];
 for(const item of info){
  const a=await tx.ledgerAccount.upsert({where:{code:item.code},
   create:{code:item.code,name:item.name,active:true,currency:'INR'},update:{},
   select:{id:true,active:true,currency:true}});
  if(!a.active||a.currency!=='INR')
   throw new ApiError(409,'REFUND_LEDGER_ACCOUNT_CLOSED','Refund ledger is unavailable.');
  accounts.push(a.id);
 }
 const posted=await tx.ledgerJournal.create({data:{
  referenceKey:'refund:processed:'+refundId,
  eventType:'RAZORPAY_REFUND_PROCESSED_MEMORANDUM',
  lines:{create:[
   {lineNumber:1,accountId:accounts[0],debitPaise:amount,
    memo:'Razorpay refund processed; bank credit to customer not directly verified'},
   {lineNumber:2,accountId:accounts[1],creditPaise:amount,
    memo:'Provider reference '+provider.id}
  ]}},select:{id:true}});
 await tx.ledgerJournal.update({where:{id:posted.id},data:{postedAt:new Date()}});
}
