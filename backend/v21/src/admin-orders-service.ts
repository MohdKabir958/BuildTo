import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {requireAdminPermission,isUuid} from './permissions';
import {serializable} from './transaction';
import {cancelSupplierChild} from './order-cancellation';
import {codChildFields} from './cod-child';
const STATUSES=['PLACED','CONFIRMED','PARTIALLY_FULFILLED','PARTIALLY_CANCELLED','FULFILLED','CANCELLED','CLOSED'] as const;
type Status=typeof STATUSES[number];

async function authorize(db:PrismaClient,actor:string){
 const access=await requireAdminPermission(db,actor,'ADMIN_READ');
 // Audit-only and catalogue administrators may not browse all customer orders.
 if(!['OWNER','OPERATIONS','SUPPORT','FINANCE'].includes(access.role))
  throw new ApiError(403,'ORDER_READ_DENIED','Order oversight is not available for this role.');
 return access;
}
const invalid=(what:string)=>{throw new ApiError(400,'INVALID_QUERY','Invalid '+what+'.');};
const number=(v:bigint)=>v.toString();
const orderBase=(x:{
 id:string;publicNumber:string;status:Status;currency:string;totalPaise:bigint;placedAt:Date;
})=>({
 id:x.id,publicNumber:x.publicNumber,status:x.status,currency:x.currency,
 totalPaise:number(x.totalPaise),placedAt:x.placedAt.toISOString()
});
export async function adminOrders(db:PrismaClient,actor:string,q:{limit?:number;cursor?:string;status?:string;number?:string}){
 await authorize(db,actor);
 const limit=q.limit??25;
 if(!Number.isSafeInteger(limit)||limit<1||limit>50)invalid('limit');
 if(q.cursor!==undefined&&!isUuid(q.cursor))invalid('cursor');
 if(q.status!==undefined&&!STATUSES.includes(q.status as Status))invalid('status');
 if(q.number!==undefined&&(q.number.length<3||q.number.length>40||!/^[A-Za-z0-9-]+$/.test(q.number)))invalid('order number');
 const where={
   ...(q.status?{status:q.status as Status}:{}),
   ...(q.number?{publicNumber:q.number}:{}),
 };
 // True (placedAt,id) keyset: a bare Prisma id-cursor does not define a
 // position in placedAt order and can skip/repeat rows sharing a timestamp.
 let anchor:{id:string;placedAt:Date}|null=null;
 if(q.cursor){
  anchor=await db.purchaseOrder.findFirst({where:{...where,id:q.cursor},
   select:{id:true,placedAt:true}});
  if(!anchor)invalid('cursor');
 }
 const rows=await db.purchaseOrder.findMany({
  where:{AND:[where,...(anchor?[{OR:[{placedAt:{lt:anchor.placedAt}},
   {placedAt:anchor.placedAt,id:{lt:anchor.id}}]}]:[])]},
  orderBy:[{placedAt:'desc'},{id:'desc'}],
  take:limit+1,
  select:{id:true,publicNumber:true,status:true,currency:true,totalPaise:true,placedAt:true}
 });
 const page=rows.slice(0,limit);
 // Every supplier child of the page, keyset-fetched in batches: the old
 // nested take:30 silently dropped children beyond 30 per order.
 const childrenByOrder=new Map<string,{id:string;supplierId:string;
  supplierName:string;status:string}[]>();
 if(page.length){
  let childCursor:string|null=null;
  for(;;){
   const batch:any[]=await db.supplierOrder.findMany({
    where:{purchaseOrderId:{in:page.map((x:any)=>x.id)},
     ...(childCursor?{id:{gt:childCursor}}:{})},
    select:{id:true,purchaseOrderId:true,supplierId:true,status:true,
     supplier:{select:{displayName:true}}},
    orderBy:{id:'asc'},take:100});
   for(const c of batch){
    const list=childrenByOrder.get(c.purchaseOrderId)??[];
    list.push({id:c.id,supplierId:c.supplierId,
     supplierName:c.supplier.displayName,status:c.status});
    childrenByOrder.set(c.purchaseOrderId,list);
   }
   if(batch.length<100)break;
   childCursor=batch[batch.length-1].id;
  }
 }
 const visible=page.map((x:any)=>({...orderBase(x),
  supplierOrders:childrenByOrder.get(x.id)??[]}));
 return {asOf:new Date().toISOString(),items:visible,nextCursor:rows.length>limit?rows[limit-1].id:null,
  note:'Counts and supplier groups reflect current database state; never imply successful collection.'};
}
export async function adminOrderDetail(db:PrismaClient,actor:string,orderId:string){
 await authorize(db,actor);
 if(!isUuid(orderId))throw new ApiError(404,'NOT_FOUND','Order not found.');
 const row=await db.purchaseOrder.findUnique({where:{id:orderId},select:{
  id:true,publicNumber:true,status:true,currency:true,totalPaise:true,subtotalPaise:true,
  discountPaise:true,taxPaise:true,deliveryPaise:true,placedAt:true}});
 if(!row)throw new ApiError(404,'NOT_FOUND','Order not found.');
 // Children, items, shipments and payments are keyset-fetched in batches
 // until exhausted. Nested take:100 caps silently dropped rows beyond 100
 // from an oversight screen whose whole job is completeness.
 const children=[];let childCursor:{createdAt:Date;id:string}|null=null;
 for(;;){
  const batch:any[]=await db.supplierOrder.findMany({
   where:{purchaseOrderId:orderId,
    ...(childCursor?{OR:[{createdAt:{gt:childCursor.createdAt}},
     {createdAt:childCursor.createdAt,id:{gt:childCursor.id}}]}:{})},
   select:{id:true,supplierId:true,status:true,totalPaise:true,subtotalPaise:true,codRecordedPaise:true,codVerifiedPaise:true,
    deliveryPaise:true,createdAt:true,supplier:{select:{displayName:true}}},
   orderBy:[{createdAt:'asc'},{id:'asc'}],take:100});
  children.push(...batch);
  if(batch.length<100)break;
  const last=batch[batch.length-1];
  childCursor={createdAt:last.createdAt,id:last.id};
 }
 const childIds=children.map(c=>c.id);
 const itemsByChild=new Map<string,any[]>();
 if(childIds.length){
  let cursor:string|null=null;
  for(;;){
   const batch:any[]=await db.supplierOrderItem.findMany({
    where:{supplierOrderId:{in:childIds},...(cursor?{id:{gt:cursor}}:{})},
    select:{id:true,supplierOrderId:true,skuSnapshot:true,nameSnapshot:true,
     quantity:true,unitCode:true,unitPrice:true,taxRateBps:true,lineTotalPaise:true},
    orderBy:{id:'asc'},take:100});
   for(const i of batch){
    const list=itemsByChild.get(i.supplierOrderId)??[];
    list.push(i);itemsByChild.set(i.supplierOrderId,list);
   }
   if(batch.length<100)break;
   cursor=batch[batch.length-1].id;
  }
 }
 const shipmentsByChild=new Map<string,any[]>();
 if(childIds.length){
  let cursor:{createdAt:Date;id:string}|null=null;
  for(;;){
   const batch:any[]=await db.shipment.findMany({
    where:{supplierOrderId:{in:childIds},
     ...(cursor?{OR:[{createdAt:{gt:cursor.createdAt}},
      {createdAt:cursor.createdAt,id:{gt:cursor.id}}]}:{})},
    select:{id:true,supplierOrderId:true,shipmentNumber:true,status:true,
     createdAt:true,deliveredAt:true,handoverMethod:true,exceptionApprovedAt:true},
    orderBy:[{createdAt:'asc'},{id:'asc'}],take:100});
   for(const sh of batch){
    const list=shipmentsByChild.get(sh.supplierOrderId)??[];
    list.push(sh);shipmentsByChild.set(sh.supplierOrderId,list);
   }
   if(batch.length<100)break;
   const last=batch[batch.length-1];
   cursor={createdAt:last.createdAt,id:last.id};
  }
 }
 const payments:any[]=[];let payCursor:{createdAt:Date;id:string}|null=null;
 for(;;){
  const batch:any[]=await db.paymentAttempt.findMany({
   where:{purchaseOrderId:orderId,
    ...(payCursor?{OR:[{createdAt:{lt:payCursor.createdAt}},
     {createdAt:payCursor.createdAt,id:{lt:payCursor.id}}]}:{})},
   select:{id:true,status:true,provider:true,paymentMethod:true,amountPaise:true,
    capturedPaise:true,currency:true,verifiedAt:true,createdAt:true},
   orderBy:[{createdAt:'desc'},{id:'desc'}],take:100});
  payments.push(...batch);
  if(batch.length<100)break;
  const last=batch[batch.length-1];
  payCursor={createdAt:last.createdAt,id:last.id};
 }
 return {...orderBase(row),
  subtotalPaise:number(row.subtotalPaise),taxPaise:number(row.taxPaise),
  deliveryPaise:number(row.deliveryPaise),discountPaise:number(row.discountPaise),
  supplierOrders:children.map(s=>({
   id:s.id,supplierId:s.supplierId,supplierName:s.supplier.displayName,status:s.status,
   ...codChildFields(s,payments),
   totalPaise:number(s.totalPaise),subtotalPaise:number(s.subtotalPaise),deliveryPaise:number(s.deliveryPaise),
   items:(itemsByChild.get(s.id)??[]).map(i=>({
    id:i.id,sku:i.skuSnapshot,name:i.nameSnapshot,quantity:i.quantity.toString(),unitCode:i.unitCode,
    unitPrice:i.unitPrice.toString(),taxRateBps:i.taxRateBps,lineTotalPaise:number(i.lineTotalPaise)
   })),
   shipments:(shipmentsByChild.get(s.id)??[]).map(sh=>({
    id:sh.id,number:sh.shipmentNumber,status:sh.status,createdAt:sh.createdAt.toISOString(),
    deliveredAt:sh.deliveredAt?.toISOString()??null,handoverMethod:sh.handoverMethod,
    exceptionApproved:sh.exceptionApprovedAt!==null
   }))
  })),
  payments:payments.map(p=>({
   id:p.id,status:p.status,provider:p.provider,paymentMethod:p.paymentMethod,
   amountPaise:number(p.amountPaise),capturedPaise:number(p.capturedPaise),currency:p.currency,
   verifiedAt:p.verifiedAt?.toISOString()??null,createdAt:p.createdAt.toISOString()
  })),
  privacy:'Customer address and contact, provider references, OTPs, evidence and bank details intentionally omitted.',
  executionAllowed:false
 };
}

/**
 * Admin cancel of ONE supplier child (Batch 5). Reassignment is cancel +
 * refund + customer reorders with another supplier; supplierId is never
 * mutated. Only PENDING_ACCEPTANCE children; captured money reserves a
 * child refund request for independent finance approval.
 */
export async function adminCancelSupplierChild(db:PrismaClient,actor:string,
 orderId:string,supplierOrderId:string,body:unknown){
 if(!isUuid(orderId)||!isUuid(supplierOrderId))
  throw new ApiError(404,'NOT_FOUND','Order not found.');
 if(!body||typeof body!=='object'||Array.isArray(body)||
    Object.keys(body).some(k=>k!=='reason'))
  throw new ApiError(400,'INVALID_CANCEL_REQUEST','Only reason is accepted.');
 const reason=(body as {reason?:unknown}).reason;
 if(typeof reason!=='string'||reason.trim().length<12||reason.trim().length>200||
    /[\x00-\x1f\x7f]/.test(reason))
  throw new ApiError(400,'INVALID_REASON','Give a clear reason (12-200 characters).');
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,actor,'ADMIN_READ');
  if(!['OWNER','OPERATIONS'].includes(access.role))
   throw new ApiError(403,'ORDER_CANCEL_DENIED',
    'Only owner or operations admin can cancel a supplier order.');
  const child=await tx.supplierOrder.findFirst({
   where:{id:supplierOrderId,purchaseOrderId:orderId},select:{id:true}});
  if(!child)throw new ApiError(404,'NOT_FOUND','Supplier order not found.');
  const result=await cancelSupplierChild(tx,{supplierOrderId,toStatus:'CANCELLED',
   actorId:actor,actorRole:'ADMIN_'+access.role,reason:reason.trim(),
   eventType:'SUPPLIER_ORDER_CANCELLED',auditAction:'ADMIN_SUPPLIER_ORDER_CANCELLED'});
  return {...result,orderId,
   reassign:'Cancel done (captured money: refund requested; COD: collection obligation voided for this child). Customer must place a new order with another supplier; supplier is never changed on this order.'};
 });
}
