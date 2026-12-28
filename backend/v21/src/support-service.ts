import {randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {executeIdempotently} from './idempotency';
import {publishOutbox} from './outbox';
import {isUuid,requireAdminPermission} from './permissions';
import {legacyDispositionMessage,shipmentReviewForCase} from './fulfillment-service';

type Tx=Prisma.TransactionClient;
const summarySelect={id:true,publicNumber:true,customerId:true,purchaseOrderId:true,
 subject:true,priority:true,status:true,assigneeId:true,createdAt:true,resolvedAt:true} as const;
const messageSelect={id:true,authorId:true,body:true,internal:true,createdAt:true} as const;
function summary(c:any){return {id:c.id,publicNumber:c.publicNumber,
 orderId:c.purchaseOrderId,subject:c.subject,priority:c.priority,status:c.status,
 createdAt:c.createdAt.toISOString(),resolvedAt:c.resolvedAt?.toISOString()??null};}
function message(m:any){return {id:m.id,authorId:m.authorId,body:m.body,
 internal:m.internal,createdAt:m.createdAt.toISOString()};}
function uuid(v:unknown){if(!isUuid(v))throw new ApiError(404,'NOT_FOUND','Resource not found.');return v;}
function record(v:unknown,allowed:string[]){
 if(!v||typeof v!=='object'||Array.isArray(v)||
   Object.keys(v).some(k=>!allowed.includes(k)))
  throw new ApiError(400,'INVALID_SUPPORT_REQUEST','Unexpected support request fields.');
 return v as Record<string,unknown>;
}
function text(v:unknown,min:number,max:number){
 if(typeof v!=='string'||v.trim().length<min||v.trim().length>max||
  /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(v))
  throw new ApiError(400,'INVALID_SUPPORT_TEXT','Support text has an invalid format.');
 return v.trim();
}
async function event(tx:Tx,id:string,actorId:string,action:string,role:string,
 extra:Record<string,string|boolean>={}){
 await tx.auditEvent.create({data:{entityType:'SupportCase',entityId:id,
  actorUserId:actorId,actorRole:role,action}});
 await publishOutbox(tx,{eventKey:'support:'+randomUUID(),eventType:action,
  aggregateType:'SupportCase',aggregateId:id,payload:{caseId:id,...extra}});
}
async function lock(tx:Tx,id:string){
 const rows=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
  SELECT id FROM "SupportCase" WHERE id=${id}::uuid FOR UPDATE`);
 if(!rows.length)throw new ApiError(404,'NOT_FOUND','Support case not found.');
}
export async function createSupportCase(db:PrismaClient,userId:string,key:string,body:unknown){
 const data=record(body,['orderId','subject','message']);
 const orderId=data.orderId===undefined||data.orderId===null?null:uuid(data.orderId);
 const subject=text(data.subject,8,250),initial=text(data.message,8,3000);
 const result=await executeIdempotently(db,{actorId:userId,scope:'support-case',
  requestKey:key,requestPayload:body,expiresAt:new Date(Date.now()+86400000),
  execute:async tx=>{
   if(orderId&&!await tx.purchaseOrder.findFirst({where:{id:orderId,customerId:userId},
      select:{id:true}}))
    throw new ApiError(404,'NOT_FOUND','Order not found.');
   const row=await tx.supportCase.create({data:{
    publicNumber:'SUP-'+randomUUID().replaceAll('-','').slice(0,28).toUpperCase(),
    customerId:userId,purchaseOrderId:orderId,subject,status:'OPEN',
    messages:{create:{authorId:userId,body:initial,internal:false}}
   },select:{id:true}});
   await event(tx,row.id,userId,'CUSTOMER_SUPPORT_CASE_OPENED','CUSTOMER');
   return {result:row.id,resultRef:row.id,responseCode:201};
  }});
 const c=await db.supportCase.findFirst({where:{id:result.resultRef,customerId:userId},
  select:summarySelect});
 if(!c)throw new ApiError(404,'NOT_FOUND','Support case not found.');
 return {value:summary(c),replayed:result.kind==='replayed'};
}
export async function customerCases(db:PrismaClient,userId:string,order?:unknown,
 page?:unknown,cursor?:unknown){
 const orderId=order===undefined?undefined:uuid(order);
 if(page!==undefined&&page!=='true')throw new ApiError(400,'INVALID_QUERY','Use page=true.');
 if(cursor!==undefined&&page!=='true')
  throw new ApiError(400,'INVALID_QUERY','Pagination requires page=true.');
 const where={customerId:userId,...(orderId?{purchaseOrderId:orderId}:{})};
 let anchor:{id:string;createdAt:Date}|null=null;
 if(cursor!==undefined){
  anchor=await db.supportCase.findFirst({where:{...where,id:uuid(cursor)},
   select:{id:true,createdAt:true}});
  if(!anchor)throw new ApiError(404,'NOT_FOUND','Support cursor not found.');
 }
 const rows=await db.supportCase.findMany({
  where:{AND:[where,...(anchor?[{OR:[{createdAt:{lt:anchor.createdAt}},
   {createdAt:anchor.createdAt,id:{lt:anchor.id}}]}]:[])]},
  select:summarySelect,orderBy:[{createdAt:'desc'},{id:'desc'}],
  take:page==='true'?101:100});
 const items=rows.slice(0,100).map(summary);
 return page==='true'?{items,nextCursor:rows.length>100?rows[99].id:null}:items;
}
export async function getSupportCase(db:PrismaClient,userId:string,id:string,admin=false,before?:unknown){
 uuid(id);
 if(admin)await requireAdminPermission(db,userId,'SUPPORT_MANAGE');
 const row=await db.supportCase.findFirst({where:{id,...(admin?{}:{customerId:userId})},select:summarySelect});
 if(!row)throw new ApiError(404,'NOT_FOUND','Support case not found.');
 const scope={caseId:id,...(admin?{}:{internal:false})};
 const anchor=before===undefined?null:await db.supportMessage.findFirst({where:{...scope,id:uuid(before)},select:{id:true,createdAt:true}});
 if(before!==undefined&&!anchor)throw new ApiError(404,'NOT_FOUND','Message cursor not found.');
 const messages=await db.supportMessage.findMany({where:{...scope,...(anchor?{OR:[{createdAt:{lt:anchor.createdAt}},{createdAt:anchor.createdAt,id:{lt:anchor.id}}]}:{})},
  select:messageSelect,orderBy:[{createdAt:'desc'},{id:'desc'}],take:201});
 const page=messages.slice(0,200);
 const legacy=await legacyDispositionMessage(db,row);
 return {...summary(row),shipmentReview:await shipmentReviewForCase(db,row,admin?userId:undefined),
  messages:page.reverse().map(m=>message(legacy?.id===m.id&&!admin?{...m,body:legacy.body}:m)),
  previousCursor:messages.length>200?messages[199].id:null};
}
export async function postSupportMessage(db:PrismaClient,userId:string,id:string,body:unknown,admin=false){
 uuid(id);
 const input=record(body,admin?['message','internal']:['message']);
 const content=text(input.message,2,3000);
 if(admin&&input.internal!==undefined&&typeof input.internal!=='boolean')
  throw new ApiError(400,'INVALID_SUPPORT_VISIBILITY','Internal visibility must be boolean.');
 const access=admin?await requireAdminPermission(db,userId,'SUPPORT_MANAGE'):null;
 return serializable(db,async tx=>{
  // Re-check inside the transaction: role used for audit must be the role
  // actually held when the write commits, not a stale pre-check.
  const txAccess=admin?await requireAdminPermission(tx,userId,'SUPPORT_MANAGE'):access;
  await lock(tx,id);
  const c=await tx.supportCase.findUniqueOrThrow({where:{id}});
  if(!admin&&c.customerId!==userId)throw new ApiError(404,'NOT_FOUND','Support case not found.');
  if(c.status==='CLOSED')throw new ApiError(409,'SUPPORT_CASE_CLOSED','Closed cases cannot accept messages.');
  if(c.status==='RESOLVED'&&!admin)
   await tx.supportCase.update({where:{id},data:{status:'IN_PROGRESS',resolvedAt:null}});
  const entry=await tx.supportMessage.create({data:{
   caseId:id,authorId:userId,body:content,internal:admin&&input.internal===true
  },select:messageSelect});
  await event(tx,id,userId,admin?'ADMIN_SUPPORT_MESSAGE':'CUSTOMER_SUPPORT_MESSAGE',
   admin?'ADMIN_'+txAccess!.role:'CUSTOMER',
   {messageId:entry.id,internal:entry.internal});
  return message(entry);
 });
}
export async function adminCases(db:PrismaClient,adminId:string,page?:unknown,cursor?:unknown){
 await requireAdminPermission(db,adminId,'SUPPORT_MANAGE');
 if(page!==undefined&&page!=='true')throw new ApiError(400,'INVALID_QUERY','Use page=true.');
 if(cursor!==undefined&&page!=='true')throw new ApiError(400,'INVALID_QUERY','Pagination requires page=true.');
 const anchor=cursor===undefined?null:await db.supportCase.findUnique({where:{id:uuid(cursor)},select:{id:true,createdAt:true}});
 if(cursor!==undefined&&!anchor)throw new ApiError(404,'NOT_FOUND','Support cursor not found.');
 const rows=await db.supportCase.findMany({where:{AND:[
  {OR:[{status:{not:'CLOSED'}},{publicNumber:{startsWith:'SUP-SH-'}}]},
  ...(anchor?[{OR:[{createdAt:{gt:anchor.createdAt}},{createdAt:anchor.createdAt,id:{gt:anchor.id}}]}]:[])]},
  select:summarySelect,orderBy:[{createdAt:'asc'},{id:'asc'}],take:page==='true'?101:100});
 const items=rows.slice(0,100).map(summary);
 return page==='true'?{items,nextCursor:rows.length>100?rows[99].id:null}:items;
}
export async function adminUpdateCase(db:PrismaClient,adminId:string,id:string,body:unknown){
 uuid(id);
 const input=record(body,['status','note']);
 const status=input.status;
 if(!['ASSIGNED','IN_PROGRESS','WAITING_CUSTOMER','RESOLVED','CLOSED'].includes(status as string))
  throw new ApiError(400,'INVALID_SUPPORT_STATUS','Invalid support status.');
 const note=input.note===undefined?null:text(input.note,8,3000);
 if((status==='RESOLVED'||status==='CLOSED')&&!note)
  throw new ApiError(400,'SUPPORT_RESOLUTION_NOTE_REQUIRED','A customer-visible resolution note is required.');
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,adminId,'SUPPORT_MANAGE');
  await lock(tx,id);
  const c=await tx.supportCase.findUniqueOrThrow({where:{id}});
  if(c.status==='CLOSED')throw new ApiError(409,'SUPPORT_CASE_CLOSED','Closed cases are terminal.');
  if(status==='CLOSED'&&c.status!=='RESOLVED')
   throw new ApiError(409,'SUPPORT_RESOLVE_FIRST','Resolve a case before closing it.');
  if(c.status==='RESOLVED'&&status!=='CLOSED'&&status!=='IN_PROGRESS')
   throw new ApiError(409,'SUPPORT_STATE_CONFLICT','Resolved case cannot skip re-opening.');
  const next=status as 'ASSIGNED'|'IN_PROGRESS'|'WAITING_CUSTOMER'|'RESOLVED'|'CLOSED';
  const updated=await tx.supportCase.update({where:{id},data:{
   status:next,assigneeId:adminId,
   resolvedAt:['RESOLVED','CLOSED'].includes(next)?(c.resolvedAt??new Date()):null
  },select:summarySelect});
  if(note)await tx.supportMessage.create({data:{caseId:id,
   authorId:adminId,body:note,internal:false}});
  await event(tx,id,adminId,'ADMIN_SUPPORT_'+next,'ADMIN_'+access.role,{status:next});
  return summary(updated);
 });
}
