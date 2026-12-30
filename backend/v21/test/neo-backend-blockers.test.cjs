'use strict';
// Unit tests (fake DB, no Postgres) for Neo backend blockers:
// pagination ceilings, expiry keyset, snapshot fail-closed, admin/support/
// refund notification fan-out, COD child obligation, actual audit roles.
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
// Local generated-client stub lacks Prisma.sql/isolation levels; fake-DB
// tests never execute SQL, so fill those two seams when absent. A real
// generated client is left untouched.
const generated=require('../../generated/buildto-v21');
if(!generated.Prisma.TransactionIsolationLevel)
 generated.Prisma.TransactionIsolationLevel={Serializable:'Serializable'};
try{generated.Prisma.sql`SELECT 1`;}catch{
 generated.Prisma.sql=(strings,...values)=>({strings,values});}
const {parseSettingsSnapshot,resolveSettingsSnapshot,
 requireValidSettingsSnapshot}=require('../dist/marketplace-settings.js');
const {acceptByFor,recoverExpiredAcceptance,cancelSupplierChild}
 =require('../dist/order-cancellation.js');
const {adminNotificationHandlers}=require('../dist/admin-notification-handlers.js');
const {supplierNotificationHandlers}=require('../dist/supplier-notification-handlers.js');
const {financeRefundQueue}=require('../dist/refund-service.js');
const {adminCancelSupplierChild}=require('../dist/admin-orders-service.js');

const validSnapshot={version:3,codEnabled:true,codLimitPaise:500000,
 supportPhone:'+919876543210',supportWhatsapp:null,acceptDeadlineMinutes:90};

test('settings snapshot: strict shape, absent vs invalid fail-closed',()=>{
 assert.deepEqual(parseSettingsSnapshot(validSnapshot),validSnapshot);
 // Missing field, extra admin-command field, wrong type: all invalid.
 const {supportWhatsapp,...missing}=validSnapshot;
 assert.equal(parseSettingsSnapshot(missing),null);
 assert.equal(parseSettingsSnapshot({...validSnapshot,reason:'because reasons'}),null);
 assert.equal(parseSettingsSnapshot({...validSnapshot,codEnabled:'yes'}),null);
 assert.equal(parseSettingsSnapshot({...validSnapshot,acceptDeadlineMinutes:4}),null);
 assert.equal(resolveSettingsSnapshot({}).kind,'absent');
 assert.equal(resolveSettingsSnapshot(null).kind,'invalid'); // non-object snapshot is corruption, fail closed
 assert.equal(resolveSettingsSnapshot({marketplaceSettings:null}).kind,'invalid'); // present null = corrupt, writers never write null
 assert.equal(resolveSettingsSnapshot({marketplaceSettings:{bogus:true}}).kind,'invalid');
 assert.equal(resolveSettingsSnapshot({marketplaceSettings:validSnapshot}).kind,'valid');
 assert.throws(()=>requireValidSettingsSnapshot({marketplaceSettings:{bogus:true}}),
  e=>e.code==='MARKETPLACE_SETTINGS_SNAPSHOT_INVALID');
 assert.equal(requireValidSettingsSnapshot({}),null);
});

const codPayment=(createdAt,total=10000n)=>({id:randomUUID(),provider:'MANUAL',
 paymentMethod:'COD',status:'PENDING',amountPaise:total,capturedPaise:0n,
 verifiedAt:null,providerPayRef:null,createdAt});

test('acceptByFor: invalid snapshot throws, absent+unconfigured is null',async()=>{
 const fundedAt=new Date(Date.now()-3600000);
 const order={totalPaise:10000n,payments:[codPayment(fundedAt)],
  addressSnapshot:{marketplaceSettings:{bogus:true}}};
 await assert.rejects(()=>acceptByFor({},order),
  e=>e.code==='MARKETPLACE_SETTINGS_SNAPSHOT_INVALID');
 const legacy={...order,addressSnapshot:{}};
 const tx={appSetting:{findUnique:async()=>null}};
 assert.equal(await acceptByFor(tx,legacy),null);
 const good={...order,addressSnapshot:{marketplaceSettings:validSnapshot}};
 assert.equal((await acceptByFor(tx,good)).getTime(),fundedAt.getTime()+90*60000);
});

test('expiry recovery keyset-scans past 200 fresh pending children',async()=>{
 const base=Date.now()-10*86400000;
 const rows=[];
 for(let i=0;i<250;i++)rows.push({id:randomUUID(),
  createdAt:new Date(base+i*1000),
  purchaseOrder:{addressSnapshot:{marketplaceSettings:validSnapshot},
   totalPaise:10000n,payments:[codPayment(new Date())]}});
 const expiredId=randomUUID();
 rows.push({id:expiredId,createdAt:new Date(base+250000),
  purchaseOrder:{addressSnapshot:{marketplaceSettings:validSnapshot},
   totalPaise:10000n,payments:[codPayment(new Date(Date.now()-86400000))]}});
 let findManyCalls=0;
 const db={
  supplierOrder:{findMany:async({where,take})=>{
   findManyCalls++;
   let out=rows;
   const or=where.OR;
   if(or){
    const gt=or[0].createdAt.gt,eq=or[1].createdAt,idGt=or[1].id.gt;
    out=rows.filter(r=>r.createdAt>gt||(r.createdAt.getTime()===eq.getTime()&&r.id>idGt));
   }
   return out.slice(0,take);
  },findUnique:async()=>({id:expiredId,status:'CONFIRMED',
   purchaseOrder:rows[250].purchaseOrder})},
  $transaction:async work=>work(db),
 };
 const result=await recoverExpiredAcceptance(db,10);
 // The expired child sits behind 250 fresh ones: a take:200 window would
 // never reach it. Keyset scan reaches and examines every candidate.
 assert.equal(result.scanned,251);
 assert.ok(findManyCalls>=6,'batched keyset calls: '+findManyCalls);
});

// Fake idempotency + notification store shared by handler tests.
function noticeDb(){
 const notices=[];const records=new Map();
 const tx={
  $queryRaw:async()=>[{locked:true}],
  idempotencyRecord:{
   findUnique:async({where})=>{
    const k=where.actorId_scope_requestKey;
    return records.get(k.actorId+':'+k.scope+':'+k.requestKey)??null;},
   create:async({data})=>{
    const row={id:randomUUID(),...data,resultRef:null,responseCode:null};
    records.set(data.actorId+':'+data.scope+':'+data.requestKey,row);
    records.set('id:'+row.id,row);
    return row;},
   update:async({where,data})=>{
    const row=records.get('id:'+where.id);
    Object.assign(row,data);return row;},
   delete:async()=>({}),
  },
  notification:{create:async({data})=>{
   const row={id:randomUUID(),...data};notices.push(row);return {id:row.id};}},
 };
 return {notices,tx,$transaction:async work=>work(tx)};
}
const keysetMembers=(ids)=>async({where,take})=>{
 const after=where.userId?.gt;
 return ids.filter(id=>!after||id>after).slice(0,take).map(userId=>({userId}));
};

test('refund-requested fan-out reaches >100 finance admins, replay-safe',async()=>{
 const db=noticeDb();
 const adminIds=Array.from({length:250},()=>randomUUID()).sort();
 const refundId=randomUUID(),orderId=randomUUID();
 db.adminMembership={findMany:keysetMembers(adminIds)};
 db.refundRequest={findUnique:async()=>({id:refundId,status:'REQUESTED',
  purchaseOrderId:orderId,supplierOrderId:null,returnRequestId:null,
  purchaseOrder:{customerId:randomUUID()},supplierOrder:null,returnRequest:null})};
 const handler=adminNotificationHandlers(db).get('REFUND_REQUESTED_RESERVED');
 const event={id:randomUUID(),eventKey:'refund-requested:'+refundId,
  eventType:'REFUND_REQUESTED_RESERVED',aggregateType:'RefundRequest',
  aggregateId:refundId,payload:{refundId},attempts:1};
 await handler(event);
 assert.equal(db.notices.length,250);
 assert.equal(new Set(db.notices.map(n=>n.userId)).size,250);
 await handler({...event,attempts:2});
 assert.equal(db.notices.length,250,'replay creates no duplicates');
});

test('support fan-out: customer case to support admins; internal note never to customer',async()=>{
 const db=noticeDb();
 const adminIds=Array.from({length:3},()=>randomUUID()).sort();
 const caseId=randomUUID(),customerId=randomUUID();
 db.adminMembership={findMany:keysetMembers(adminIds)};
 db.supportCase={findUnique:async()=>({id:caseId,customerId,
  assigneeId:null,status:'OPEN',purchaseOrderId:null})};
 const handlers=adminNotificationHandlers(db);
 await handlers.get('CUSTOMER_SUPPORT_CASE_OPENED')({id:randomUUID(),
  eventKey:'support:'+randomUUID(),eventType:'CUSTOMER_SUPPORT_CASE_OPENED',
  aggregateType:'SupportCase',aggregateId:caseId,payload:{caseId},attempts:1});
 assert.equal(db.notices.length,3);
 const msg=handlers.get('ADMIN_SUPPORT_MESSAGE');
 const base={id:randomUUID(),eventType:'ADMIN_SUPPORT_MESSAGE',
  aggregateType:'SupportCase',aggregateId:caseId,attempts:1};
 await msg({...base,eventKey:'support:'+randomUUID(),
  payload:{caseId,internal:true}});
 await msg({...base,eventKey:'support:'+randomUUID(),payload:{caseId}});
 assert.equal(db.notices.length,3,'internal and legacy-flagless notes stay private');
 await msg({...base,eventKey:'support:'+randomUUID(),
  payload:{caseId,internal:false}});
 assert.equal(db.notices.length,4);
 assert.equal(db.notices[3].userId,customerId);
});

test('supplier team alert fan-out reaches >100 members',async()=>{
 const db=noticeDb();
 const memberIds=Array.from({length:150},()=>randomUUID()).sort();
 const childId=randomUUID(),supplierId=randomUUID(),orderId=randomUUID();
 db.supplierMember={findMany:keysetMembers(memberIds)};
 db.supplierOrder={findUnique:async()=>({id:childId,supplierId,
  purchaseOrderId:orderId,status:'PENDING_ACCEPTANCE'})};
 const handler=supplierNotificationHandlers(db).get('SUPPLIER_ORDER_READY_TO_ACCEPT');
 await handler({id:randomUUID(),eventKey:'supplier-order-ready:'+childId,
  eventType:'SUPPLIER_ORDER_READY_TO_ACCEPT',aggregateType:'SupplierOrder',
  aggregateId:childId,payload:{supplierOrderId:childId,orderId,supplierId},
  attempts:1});
 assert.equal(db.notices.length,150);
});

test('finance refund queue cursor pages without dropping or repeating',async()=>{
 const base=Date.now()-86400000;
 const rows=Array.from({length:5},(_,i)=>({id:randomUUID(),
  purchaseOrderId:randomUUID(),paymentAttemptId:randomUUID(),
  returnRequestId:null,supplierOrderId:randomUUID(),amountPaise:1000n,
  status:'REQUESTED',providerRefundRef:null,reason:'test',
  approvedAt:null,completedAt:null,createdAt:new Date(base+i*1000)}));
 const db={
  adminMembership:{findUnique:async()=>({role:'FINANCE',active:true,revokedAt:null})},
  refundRequest:{
   findFirst:async({where})=>rows.find(r=>r.id===where.AND[1].id)??null,
   findMany:async({where,take})=>{
    let out=rows;
    const keyset=where.AND[1];
    if(keyset.OR){
     const gt=keyset.OR[0].createdAt.gt,eq=keyset.OR[1].createdAt,idGt=keyset.OR[1].id.gt;
     out=rows.filter(r=>r.createdAt>gt||
      (r.createdAt.getTime()===eq.getTime()&&r.id>idGt));
    }
    return out.slice(0,take);
   }}};
 const seen=[];
 let cursor;
 for(let page=0;page<3;page++){
  const result=await financeRefundQueue(db,randomUUID(),
   {page:'true',cursor,limit:2});
  seen.push(...result.items.map(r=>r.id));
  cursor=result.nextCursor;
  if(page<2)assert.ok(cursor,'more pages expected');
 }
 assert.equal(cursor,null);
 assert.deepEqual(seen,rows.map(r=>r.id));
 await assert.rejects(()=>financeRefundQueue(db,randomUUID(),
  {page:'true',cursor:randomUUID(),limit:2}),
  e=>e.code==='NOT_FOUND');
});

// COD child cancel fake transaction.
function codCancelTx({parentStatus='CANCELLED'}={}){
 const orderId=randomUUID(),childId=randomUUID(),supplierId=randomUUID();
 const payment=codPayment(new Date());
 const audits=[],outbox=[];let voided=null;
 const child={id:childId,supplierId,status:'PENDING_ACCEPTANCE',
  totalPaise:10000n,purchaseOrderId:orderId,
  purchaseOrder:{id:orderId,customerId:randomUUID(),status:'CONFIRMED',
   currency:'INR',totalPaise:10000n,payments:[payment]},
  items:[],shipments:[],refundRequests:[]};
 const tx={
  $queryRaw:async()=>[{id:orderId}],
  supplierOrder:{
   findUnique:async({where,select})=>select?.purchaseOrderId&&!select?.status
    ?{purchaseOrderId:orderId}:child,
   findUniqueOrThrow:async()=>child,
   findFirst:async()=>({id:childId}),
   update:async()=>({})},
  purchaseOrder:{findUniqueOrThrow:async()=>({status:parentStatus}),
   update:async()=>({})},
  supplierOrderEvent:{create:async()=>({})},
  refundRequest:{create:async()=>{throw new Error('COD must not create RefundRequest');}},
  auditEvent:{create:async({data})=>{audits.push(data);return data;}},
  outboxEvent:{create:async({data})=>{outbox.push(data);return data;}},
  paymentAttempt:{updateMany:async(args)=>{voided=args;return {count:1};}},
  adminMembership:{findUnique:async()=>({role:'OWNER',active:true,revokedAt:null})},
 };
 return {tx,orderId,childId,supplierId,payment,audits,outbox,
  get voided(){return voided;}};
}

test('COD child cancel records obligation, voids COD attempt, no refund request',async()=>{
 const f=codCancelTx();
 const result=await cancelSupplierChild(f.tx,{supplierOrderId:f.childId,
  toStatus:'CANCELLED',actorId:randomUUID(),actorRole:'ADMIN_OWNER',
  reason:'Customer asked to change supplier',
  eventType:'SUPPLIER_ORDER_CANCELLED',auditAction:'ADMIN_SUPPLIER_ORDER_CANCELLED'});
 assert.equal(result.refundRequestId,null);
 assert.equal(result.codObligationAmountPaise,'10000');
 assert.equal(result.codCollectionDuePaise,'0');
 const obligation=f.audits.find(a=>a.action==='COD_CHILD_CANCELLATION_OBLIGATION');
 assert.ok(obligation,'finance-visible obligation audit exists');
 assert.equal(obligation.afterState.collectionDuePaise,'0');
 assert.equal(obligation.afterState.refundRequestCreated,false);
 assert.ok(f.outbox.some(e=>e.eventType==='COD_CHILD_CANCELLATION_OBLIGATION'));
 assert.equal(f.voided.where.id,f.payment.id);
 assert.equal(f.voided.data.status,'CANCELLED');
});

test('admin cancel audit uses actual OWNER role, not hardcoded OPERATIONS',async()=>{
 const f=codCancelTx();
 const db={...f.tx,$transaction:async work=>work(f.tx)};
 const result=await adminCancelSupplierChild(db,randomUUID(),f.orderId,
  f.childId,{reason:'Customer asked to change supplier'});
 assert.equal(result.status,'CANCELLED');
 assert.ok(f.audits.length>=2);
 assert.ok(f.audits.every(a=>a.actorRole==='ADMIN_OWNER'),
  JSON.stringify(f.audits.map(a=>a.actorRole)));
});
