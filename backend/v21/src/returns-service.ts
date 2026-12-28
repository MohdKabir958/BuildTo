import {randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {executeIdempotently} from './idempotency';
import {serializable} from './transaction';
import {publishOutbox} from './outbox';
import {isUuid,requireAdminPermission,requireSupplierPermission} from './permissions';
import {parsePageQuery,pageResult,keysetWhere,type PageQuery} from './pagination';

type Tx=Prisma.TransactionClient;
const returnSelect={
 id:true,supplierOrderId:true,customerId:true,reason:true,claimKind:true,status:true,
 resolutionNote:true,createdAt:true,updatedAt:true,
 items:{select:{supplierOrderItemId:true,quantity:true,receivedQuantity:true,receiptCondition:true},orderBy:{supplierOrderItemId:'asc' as const}},
 evidence:{select:{mediaId:true},orderBy:{createdAt:'asc' as const}}
} as const;
function dto(r:any){
 return {id:r.id,supplierOrderId:r.supplierOrderId,customerId:r.customerId,
  reason:r.reason,claimKind:r.claimKind,status:r.status,resolutionNote:r.resolutionNote,
  createdAt:r.createdAt.toISOString(),updatedAt:r.updatedAt.toISOString(),
  items:r.items.map((i:any)=>({orderItemId:i.supplierOrderItemId,quantity:i.quantity.toString(),receivedQuantity:i.receivedQuantity?.toString()??null,receiptCondition:i.receiptCondition})), 
  evidenceMediaIds:r.evidence.map((e:any)=>e.mediaId),
  financialStatus:'NOT_REFUNDED'};
}
function uuid(v:unknown):string{
 if(!isUuid(v))throw new ApiError(404,'NOT_FOUND','Resource not found.');
 return v;
}
function inputRecord(v:unknown,fields:string[]):Record<string,unknown>{
 if(!v||typeof v!=='object'||Array.isArray(v)||
   Object.keys(v).some(k=>!fields.includes(k)))
  throw new ApiError(400,'INVALID_RETURN_REQUEST','Unexpected return request fields.');
 return v as Record<string,unknown>;
}
function text(v:unknown,min:number,max:number){
 if(typeof v!=='string'||v.trim().length<min||v.trim().length>max||
    /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(v))
  throw new ApiError(400,'INVALID_RETURN_REASON','Reason or resolution note has an invalid format.');
 return v.trim();
}
function decimal(v:unknown){
 if(typeof v!=='string'||!/^[0-9]{1,14}(?:\.[0-9]{1,3})?$/.test(v))
  throw new ApiError(400,'INVALID_RETURN_QUANTITY','Quantity must be an exact positive decimal string.');
 const n=new Prisma.Decimal(v);
 if(!n.gt(0))throw new ApiError(400,'INVALID_RETURN_QUANTITY','Quantity must be positive.');
 return n;
}
async function lockParent(tx:Tx,id:string){
 const rows=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
  SELECT id FROM "PurchaseOrder" WHERE id=${id}::uuid FOR UPDATE`);
 if(!rows.length)throw new ApiError(404,'NOT_FOUND','Order not found.');
}
async function event(tx:Tx,entityId:string,actorId:string,action:string,role:string){
 await tx.auditEvent.create({data:{entityType:'ReturnRequest',entityId,
  actorUserId:actorId,actorRole:role,action}});
 await publishOutbox(tx,{eventKey:'return:'+randomUUID(),eventType:action,
  aggregateType:'ReturnRequest',aggregateId:entityId,payload:{returnId:entityId}});
}
function parse(body:unknown){
 const data=inputRecord(body,['supplierOrderId','reason','items','evidenceMediaIds','claimKind']);
 const supplierOrderId=uuid(data.supplierOrderId);
 const reason=text(data.reason,12,300);
 const claimKind=data.claimKind??'LEGACY_REVIEW';
 if(typeof claimKind!=='string'||!['STANDARD','DAMAGED_OR_WRONG','LEGACY_REVIEW'].includes(claimKind)||data.claimKind==='LEGACY_REVIEW')throw new ApiError(400,'INVALID_RETURN_KIND','Choose standard return or damaged/wrong material.');
 if(!Array.isArray(data.items)||data.items.length===0||data.items.length>40)
  throw new ApiError(400,'RETURN_LINES_REQUIRED','Provide 1-40 return lines.');
 const seen=new Set<string>();
 const items=data.items.map(x=>{
  const v=inputRecord(x,['orderItemId','quantity']);
  const orderItemId=uuid(v.orderItemId);
  if(seen.has(orderItemId))throw new ApiError(400,'RETURN_ITEM_DUPLICATE','Duplicate order line.');
  seen.add(orderItemId);
  return {orderItemId,quantity:decimal(v.quantity)};
 });
 const evidenceMediaIds=data.evidenceMediaIds===undefined?[]:data.evidenceMediaIds;
 if(!Array.isArray(evidenceMediaIds)||evidenceMediaIds.length>8||
    evidenceMediaIds.some(x=>!isUuid(x))||
    new Set(evidenceMediaIds).size!==evidenceMediaIds.length)
  throw new ApiError(400,'INVALID_RETURN_EVIDENCE','Invalid evidence identifiers.');
 return {supplierOrderId,reason,claimKind,items,evidenceMediaIds:evidenceMediaIds as string[]};
}
/** Single parent-order lock serializes independent requests for the same delivered units. */
export async function createReturn(db:PrismaClient,customerId:string,orderId:string,key:string,body:unknown){
 uuid(orderId);
 const cmd=parse(body);
 const result=await executeIdempotently(db,{actorId:customerId,
  scope:'returns:'+orderId,requestKey:key,requestPayload:body,
  expiresAt:new Date(Date.now()+24*60*60*1000),
  execute:async tx=>{
   await lockParent(tx,orderId);
   const child=await tx.supplierOrder.findFirst({where:{
    id:cmd.supplierOrderId,purchaseOrderId:orderId,purchaseOrder:{customerId}
   },select:{id:true,status:true,items:{select:{
    id:true,quantity:true,returnPolicySnapshot:true,shipmentLines:{select:{
     deliveredQty:true,returnedQty:true,shipment:{select:{status:true,deliveredAt:true}}}}
   }}}});
   if(!child)throw new ApiError(404,'NOT_FOUND','Supplier order not found.');
   if(!['PARTIALLY_DELIVERED','DELIVERED'].includes(child.status))
    throw new ApiError(409,'RETURN_NOT_DELIVERED','Only delivered quantities are eligible for return review.');
   const existing=await tx.returnItem.findMany({where:{
    orderItem:{supplierOrderId:child.id},
    returnRequest:{status:{notIn:['REJECTED','CANCELLED']}}
   },select:{supplierOrderItemId:true,quantity:true}});
   const allocated=new Map<string,Prisma.Decimal>();
   for(const x of existing)allocated.set(x.supplierOrderItemId,
    (allocated.get(x.supplierOrderItemId)??new Prisma.Decimal(0)).plus(x.quantity));
   const owned=new Map(child.items.map(i=>[i.id,i]));
   for(const line of cmd.items){
    const item=owned.get(line.orderItemId);
    if(!item)throw new ApiError(404,'NOT_FOUND','Return line does not belong to this supplier order.');
    const policy=item.returnPolicySnapshot;
    if(cmd.claimKind==='LEGACY_REVIEW'&&policy&&typeof policy==='object'&&!Array.isArray(policy)&&typeof policy.returnsAllowed==='boolean')
     throw new ApiError(400,'RETURN_KIND_REQUIRED','Choose standard return or report damaged or incorrect materials.');
    if(cmd.claimKind==='STANDARD'){
     if(!policy||typeof policy!=='object'||Array.isArray(policy)||policy.returnsAllowed!==true||typeof policy.windowDays!=='number'||!Number.isInteger(policy.windowDays)||policy.windowDays<0)
      throw new ApiError(409,'STANDARD_RETURN_NOT_ALLOWED','Saved purchase terms do not confirm a standard return. Report damaged or wrong materials separately.');
     const now=Date.now();
     // Count only units still within the saved delivery-based window.
     const eligible=item.shipmentLines.filter(s=>['DELIVERED','PARTIALLY_DELIVERED'].includes(s.shipment.status)&&s.shipment.deliveredAt&&s.shipment.deliveredAt.getTime()<=now&&now-s.shipment.deliveredAt.getTime()<=(policy.windowDays as number)*86400000)
      .reduce((sum,s)=>sum.plus(s.deliveredQty.minus(s.returnedQty)),new Prisma.Decimal(0));
     if(eligible.lt(line.quantity.plus(allocated.get(line.orderItemId)??new Prisma.Decimal(0))))
      throw new ApiError(409,'STANDARD_RETURN_WINDOW_EXCEEDED','Requested quantity is outside the saved standard return window. Report damaged or wrong materials separately.');
    }
    const delivered=item.shipmentLines
      .filter(s=>s.shipment.status==='DELIVERED'||s.shipment.status==='PARTIALLY_DELIVERED')
      .reduce((sum,s)=>sum.plus(s.deliveredQty.minus(s.returnedQty)),new Prisma.Decimal(0));
    if(delivered.lt(line.quantity.plus(allocated.get(line.orderItemId)??new Prisma.Decimal(0))))
     throw new ApiError(409,'RETURN_QUANTITY_EXCEEDED','Requested units exceed available delivered, unclaimed quantities.');
   }
   if(cmd.evidenceMediaIds.length){
    const media=await tx.mediaAsset.findMany({where:{
     id:{in:cmd.evidenceMediaIds},ownerUserId:customerId
    },select:{id:true}});
    if(media.length!==cmd.evidenceMediaIds.length)
     throw new ApiError(404,'NOT_FOUND','Owned return evidence not found.');
   }
   const created=await tx.returnRequest.create({data:{
    supplierOrderId:child.id,customerId,reason:cmd.reason,claimKind:cmd.claimKind,
    items:{create:cmd.items.map(i=>({supplierOrderItemId:i.orderItemId,quantity:i.quantity}))},
    ...(cmd.evidenceMediaIds.length?{evidence:{create:cmd.evidenceMediaIds.map(mediaId=>({mediaId}))}}:{})
   },select:{id:true}});
   await event(tx,created.id,customerId,'CUSTOMER_RETURN_REQUESTED','CUSTOMER');
   return {result:created.id,resultRef:created.id,responseCode:201};
  }});
 const found=await db.returnRequest.findFirst({where:{id:result.resultRef,customerId,
  supplierOrder:{purchaseOrderId:orderId}},select:returnSelect});
 if(!found)throw new ApiError(404,'NOT_FOUND','Return not found.');
 return {value:dto(found),replayed:result.kind==='replayed'};
}
async function returnPage(db:PrismaClient,where:Prisma.ReturnRequestWhereInput,q?:PageQuery){
 const {limit,cursor}=parsePageQuery(q,'Return',100);
 const anchor=cursor?await db.returnRequest.findFirst({where:{...where,id:uuid(cursor)},
  select:{id:true,createdAt:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Return cursor not found.');
 const rows=await db.returnRequest.findMany({where:{...where,...keysetWhere('createdAt','desc',anchor)},
  select:returnSelect,orderBy:[{createdAt:'desc'},{id:'desc'}],take:limit+1});
 return pageResult(rows,limit,dto);
}
export async function customerReturns(db:PrismaClient,customerId:string,orderId:string,q?:PageQuery){
 uuid(orderId);
 const owned=await db.purchaseOrder.findFirst({where:{id:orderId,customerId},select:{id:true}});
 if(!owned)throw new ApiError(404,'NOT_FOUND','Order not found.');
 return returnPage(db,{customerId,supplierOrder:{purchaseOrderId:orderId}},q);
}
export async function supplierReturns(db:PrismaClient,userId:string,supplierId:string,childId:string,q?:PageQuery){
 uuid(supplierId);uuid(childId);
 await requireSupplierPermission(db,userId,supplierId,'SUPPLIER_READ');
 const child=await db.supplierOrder.findFirst({where:{id:childId,supplierId},select:{id:true}});
 if(!child)throw new ApiError(404,'NOT_FOUND','Supplier order not found.');
 return returnPage(db,{supplierOrderId:childId},q);
}
export async function customerCancelReturn(db:PrismaClient,customerId:string,returnId:string){
 uuid(returnId);
 return serializable(db,async tx=>{
  const found=await tx.returnRequest.findFirst({where:{id:returnId,customerId},
   select:{id:true,status:true,supplierOrder:{select:{purchaseOrderId:true}}}});
  if(!found)throw new ApiError(404,'NOT_FOUND','Return not found.');
  await lockParent(tx,found.supplierOrder.purchaseOrderId);
  const current=await tx.returnRequest.findUniqueOrThrow({where:{id:returnId}});
  if(current.status==='CANCELLED')return {id:returnId,status:'CANCELLED',replayed:true};
  if(current.status!=='REQUESTED')
   throw new ApiError(409,'RETURN_REVIEW_STARTED','A return under review cannot be cancelled without support.');
  await tx.returnRequest.update({where:{id:returnId},data:{status:'CANCELLED'}});
  await event(tx,returnId,customerId,'CUSTOMER_RETURN_CANCELLED','CUSTOMER');
  return {id:returnId,status:'CANCELLED',replayed:false};
 });
}
export async function adminReturns(db:PrismaClient,adminId:string,q?:PageQuery){
 await requireAdminPermission(db,adminId,'SUPPORT_MANAGE');
 return returnPage(db,{status:{in:['REQUESTED','UNDER_REVIEW','APPROVED','IN_TRANSIT','RECEIVED']}},q);
}
/** Support reviews the claim only. No refund or credit note is created here. */
export async function adminReviewReturn(db:PrismaClient,adminId:string,returnId:string,body:unknown){
 uuid(returnId);
 const input=inputRecord(body,['decision','note']);
 const decision=input.decision;
 if(typeof decision!=='string'||!['REVIEW','APPROVE','REJECT','RECOVER_RECEIPT'].includes(decision))
  throw new ApiError(400,'INVALID_RETURN_DECISION','Use REVIEW, APPROVE, REJECT or RECOVER_RECEIPT.');
 const note=text(input.note,12,500);
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,adminId,'SUPPORT_MANAGE');
  const found=await tx.returnRequest.findUnique({where:{id:returnId},
   select:{id:true,status:true,supplierOrder:{select:{purchaseOrderId:true,supplierId:true}}}});
  if(!found)throw new ApiError(404,'NOT_FOUND','Return not found.');
  await lockParent(tx,found.supplierOrder.purchaseOrderId);
  const current=await tx.returnRequest.findUniqueOrThrow({where:{id:returnId}});

  const member=await tx.supplierMember.findUnique({where:{
   supplierId_userId:{supplierId:found.supplierOrder.supplierId,userId:adminId}},
   select:{active:true,revokedAt:true}});
  if(member?.active&&!member.revokedAt)
   throw new ApiError(403,'INDEPENDENT_RETURN_REVIEW_REQUIRED','Supplier personnel cannot approve their own return claims.');
  if(decision==='RECOVER_RECEIPT'){
   // Legacy receipt status is not proof of physical quantities. Support may
   // reopen it for the supplier to inspect and record actual evidence, never
   // manufacture quantities or rewrite a completed financial document.
   const receipt=await tx.returnRequest.findUniqueOrThrow({where:{id:returnId},select:{
    status:true,items:{select:{quantity:true,receivedQuantity:true,receiptCondition:true}},
    creditNote:{select:{id:true}},refundRequest:{select:{id:true}}
   }});
   if(receipt.status!=='RECEIVED'||!receipt.items.length||
      receipt.items.every(i=>i.receivedQuantity?.eq(i.quantity)&&i.receiptCondition?.trim()))
    throw new ApiError(409,'RETURN_RECOVERY_NOT_REQUIRED','Only legacy received returns with incomplete physical evidence can be reopened.');
   if(receipt.creditNote||receipt.refundRequest)
    throw new ApiError(409,'RETURN_FINANCIAL_RECORD_EXISTS','Existing financial evidence requires separate finance investigation; receipt cannot be reopened.');
   const status=receipt.items.some(i=>i.receivedQuantity?.gt(0))?'IN_TRANSIT':'APPROVED';
   await tx.returnRequest.update({where:{id:returnId},data:{status}});
   await tx.auditEvent.create({data:{entityType:'ReturnRequest',entityId:returnId,actorUserId:adminId,actorRole:'ADMIN_'+access.role,action:'LEGACY_RETURN_RECEIPT_REOPENED',beforeState:{status:'RECEIVED'},afterState:{status,note}}});
   await publishOutbox(tx,{eventKey:'return:'+randomUUID(),eventType:'LEGACY_RETURN_RECEIPT_REOPENED',aggregateType:'ReturnRequest',aggregateId:returnId,payload:{returnId}});
   return {id:returnId,status,financialStatus:'NOT_REFUNDED'};
  }
  if(!['REQUESTED','UNDER_REVIEW'].includes(current.status))
   throw new ApiError(409,'RETURN_ALREADY_DECIDED','Return has already been decided.');
  const next=decision==='REVIEW'?'UNDER_REVIEW':decision==='APPROVE'?'APPROVED':'REJECTED';
  await tx.returnRequest.update({where:{id:returnId},data:{status:next,resolutionNote:note}});
  await event(tx,returnId,adminId,'RETURN_'+next,'ADMIN_'+access.role);
  return {id:returnId,status:next,financialStatus:'NOT_REFUNDED'};
 });
}
/** Physical receipt, not payment, must never restock goods without inspection. */
export async function supplierReceiveReturn(db:PrismaClient,userId:string,supplierId:string,returnId:string,body:unknown){
 uuid(supplierId);uuid(returnId);
 return serializable(db,async tx=>{
  const access=await requireSupplierPermission(tx,userId,supplierId,'ORDERS_FULFILL');
  const found=await tx.returnRequest.findFirst({where:{
   id:returnId,supplierOrder:{supplierId}
  },select:{id:true,status:true,supplierOrder:{select:{purchaseOrderId:true}}}});
  if(!found)throw new ApiError(404,'NOT_FOUND','Return not found.');
  await lockParent(tx,found.supplierOrder.purchaseOrderId);
  const current=await tx.returnRequest.findUniqueOrThrow({where:{id:returnId},include:{items:true}});
  if(!['APPROVED','IN_TRANSIT','RECEIVED'].includes(current.status))
   throw new ApiError(409,'RETURN_NOT_APPROVED','Return must be independently approved before receipt.');
  const input=inputRecord(body,['lines']);
  if(!Array.isArray(input.lines)||input.lines.length!==current.items.length||!current.items.length)
   throw new ApiError(400,'RETURN_RECEIPT_LINES_REQUIRED','Record actual cumulative received quantity and condition for every line.');
  const submitted=new Map<string,{quantity:Prisma.Decimal;condition:string}>();
  for(const raw of input.lines){
   const row=inputRecord(raw,['orderItemId','receivedQuantity','condition']);
   const id=uuid(row.orderItemId);
   if(submitted.has(id))throw new ApiError(400,'RETURN_ITEM_DUPLICATE','Duplicate receipt line.');
   const qty=row.receivedQuantity==='0'?new Prisma.Decimal(0):decimal(row.receivedQuantity);
   submitted.set(id,{quantity:qty,condition:text(row.condition,3,500)});
  }
  let full=true,changed=false,any=false;
  for(const line of current.items){
   const actual=submitted.get(line.supplierOrderItemId);
   if(!actual||actual.quantity.gt(line.quantity)||actual.quantity.lt(line.receivedQuantity??0))
    throw new ApiError(409,'RETURN_RECEIPT_QUANTITY_INVALID','Received quantities must be cumulative, non-decreasing and no greater than the approved claim.');
   full=full&&actual.quantity.eq(line.quantity);
   any=any||actual.quantity.gt(0);
   changed=changed||!line.receivedQuantity?.eq(actual.quantity)||line.receiptCondition!==actual.condition;
  }
  if(current.status==='RECEIVED'){
   if(changed||!full)throw new ApiError(409,'RETURN_RECEIPT_FINAL','Recorded receipt is final. Contact support for correction.');
   return {id:returnId,status:'RECEIVED',replayed:true,financialStatus:'NOT_REFUNDED'};
  }
  for(const line of current.items){
   const actual=submitted.get(line.supplierOrderItemId)!;
   await tx.returnItem.update({where:{id:line.id},data:{receivedQuantity:actual.quantity,receiptCondition:actual.condition}});
  }
  const status=full?'RECEIVED':any?'IN_TRANSIT':'APPROVED';
  await tx.returnRequest.update({where:{id:returnId},data:{status}});
  await tx.auditEvent.create({data:{entityType:'ReturnRequest',entityId:returnId,actorUserId:userId,actorRole:'SUPPLIER_'+access.role,action:'SUPPLIER_RETURN_RECEIPT_LINES',afterState:{lines:input.lines as Prisma.InputJsonArray}}});
  await event(tx,returnId,userId,full?'SUPPLIER_RETURN_PHYSICALLY_RECEIVED':'SUPPLIER_RETURN_RECEIPT_RECORDED','SUPPLIER_'+access.role);
  return {id:returnId,status,replayed:!changed,financialStatus:'NOT_REFUNDED'};
 });
}
