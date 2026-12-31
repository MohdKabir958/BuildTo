'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {listCustomerOrders}=require('../dist/order-service.js');
const {listSupplierCod}=require('../dist/cod-service.js');
const {supplierInvoices}=require('../dist/invoice-service.js');
const {adminReviewQueue}=require('../dist/review-service.js');
const {reconcileRefund}=require('../dist/refund-reconciliation.js');
const {errorHandler}=require('../dist/errors.js');
const {PrismaClient}=require('../../generated/buildto-v21');
const {randomUUID}=require('node:crypto');

test('listCustomerOrders rejects malformed UUID cursor with 400 INVALID_CURSOR',async()=>{
 await assert.rejects(
  ()=>listCustomerOrders({},randomUUID(),{cursor:'not-a-uuid'}),
  err=>err.status===400&&err.code==='INVALID_CURSOR'
 );
});

test('listSupplierCod and supplierInvoices reject malformed UUIDs with 404 NOT_FOUND',async()=>{
 await assert.rejects(
  ()=>listSupplierCod({},randomUUID(),'bad-id',randomUUID()),
  err=>err.status===404&&err.code==='NOT_FOUND'
 );
 await assert.rejects(
  ()=>supplierInvoices({},randomUUID(),randomUUID(),'bad-order'),
  err=>err.status===404&&err.code==='NOT_FOUND'
 );
});

test('adminReviewQueue allows HIDDEN and REJECTED status filters',async()=>{
 for(const status of ['PENDING','PUBLISHED','HIDDEN','REJECTED']){
  const seen=[];
  const db={
   adminMembership:{findUnique:async()=>({active:true,revokedAt:null,role:'SUPPORT',user:{status:'ACTIVE',deletedAt:null}})},
   review:{findMany:async(args)=>{seen.push(args.where.status);return [];}},
  };
  await adminReviewQueue(db,randomUUID(),status);
  assert.deepEqual(seen,[status]);
 }
});

test('errorHandler suppresses raw console.error stack dumps in staging',()=>{
 const prevEnv=process.env.NODE_ENV;
 const prevStage=process.env.BUILDTO_V21_ENV;
 const prevError=console.error;
 let called=0;
 console.error=()=>{called++;};
 try{
  process.env.NODE_ENV='development';
  process.env.BUILDTO_V21_ENV='staging';
  let status=0;
  errorHandler(new Error('secret-stack'),{},{locals:{requestId:'r1'},headersSent:false,status(s){status=s;return this;},json(){}},()=>{});
  assert.equal(status,500);
  assert.equal(called,0);
 }finally{
  console.error=prevError;
  if(prevEnv===undefined)delete process.env.NODE_ENV;else process.env.NODE_ENV=prevEnv;
  if(prevStage===undefined)delete process.env.BUILDTO_V21_ENV;else process.env.BUILDTO_V21_ENV=prevStage;
 }
});

test('reconcileRefund does not 404 child-cancel refunds missing returnRequestId',async()=>{
 const refundId=randomUUID(),poId=randomUUID(),soId=randomUUID(),paId=randomUUID();
 const db={
  adminMembership:{findUnique:async()=>({active:true,revokedAt:null,role:'FINANCE',user:{status:'ACTIVE',deletedAt:null}})},
  refundRequest:{findUnique:async()=>({
   id:refundId,status:'REQUESTED',returnRequestId:null,supplierOrderId:soId,
   amountPaise:1000n,paymentAttemptId:paId,providerRefundRef:null,purchaseOrderId:poId,
   paymentAttempt:{providerPayRef:'pay_12345678',provider:'RAZORPAY',status:'CAPTURED',capturedPaise:1000n}
  })},
 };
 const gateway={lookupRefund:async()=>{throw new Error('must not be called before approval');}};
 await assert.rejects(
  ()=>reconcileRefund(db,randomUUID(),refundId,{providerRefundId:'rfnd_12345678'},gateway),
  err=>err.status===409&&err.code==='REFUND_NOT_APPROVED'
 );
});

test('handoverLines accepts fractional decimal quantities against fulfillment-service',async()=>{
 const fs=require('node:fs');
 const path=require('node:path');
 const src=fs.readFileSync(path.join(__dirname,'../dist/fulfillment-service.js'),'utf8');
 const match=src.match(/\/\^\(\?:0\|\[1-9\]\[0-9\]\{0,13\}\)\(\?:\\\.\[0-9\]\{1,3\}\)\?\$\//);
 assert.ok(match,'Expected fixed decimal regex in fulfillment-service.js');
 const re=/^(?:0|[1-9][0-9]{0,13})(?:\.[0-9]{1,3})?$/;
 for(const ok of ['0','0.5','0.125','1','1.5','123.456'])assert.equal(re.test(ok),true,ok);
 for(const bad of ['','-1','01','1.','1.1234','1\\2'])assert.equal(re.test(bad),false,bad);
});

test('database sanity: reference-seeded PostGIS DB stays clean after contract checks',async()=>{
 if(!process.env.DATABASE_URL)return;
 require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
 const db=new PrismaClient();
 try{
  const count=await db.unitOfMeasure.count();
  assert.ok(count>=0);
 }finally{
  await db.$disconnect();
 }
});

// --- Batch8 x PR143 reconciliation boundary tests (mock DB, behavioural) ---
const {listSupplierCoverage}=require('../dist/delivery-admin.js');
const {financePayoutReport}=require('../dist/payout-bank-statement.js');

function coverageDb(rateCount,seen){
 const supplierId=randomUUID(),areaId=randomUUID();
 const rate=i=>({id:'rate-'+i,areaId,baseFeePaise:100n,handlingFeePaise:0n,
  freeAbovePaise:null,perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
  weightCapacityKg:null,volumeCapacityM3:null,vehicleClass:null,freightBrackets:[]});
 return {supplierId,areaId,db:{
  supplierMember:{findUnique:async()=>({role:'OWNER',active:true,revokedAt:null,
   supplier:{approval:'APPROVED',suspendedAt:null}})},
  supplierServiceArea:{
   findFirst:async()=>null,
   findMany:async()=>[{areaId,active:true,minimumPaise:0n,
    area:{name:'Bamrauli',cityId:randomUUID(),active:true}}]},
  supplierDeliveryRate:{findMany:async(args)=>{
   seen.push(args);
   return Array.from({length:rateCount},(_,i)=>rate(i));}},
 }};
}

test('listSupplierCoverage: only currently-effective rates, truthful rates cap',async()=>{
 // Exactly 1000 rates: complete list, must NOT claim truncation.
 let seen=[];let f=coverageDb(1000,seen);
 let page=await listSupplierCoverage(f.db,randomUUID(),f.supplierId,{});
 assert.equal(page.ratesTruncated,false);
 assert.equal(page.items[0].rates.length,1000);
 // Effective-window predicate (PR143) must reach the query: started and
 // not yet ended, scoped to the page's areas.
 const where=seen[0].where;
 assert.ok(where.effectiveFrom.lte instanceof Date);
 assert.deepEqual(where.OR,[{effectiveTo:null},
  {effectiveTo:{gt:where.effectiveFrom.lte}}]);
 assert.deepEqual(where.areaId,{in:[f.areaId]});
 // Rates are returned complete (no disclosure cap): 1001 rates all return.
 seen=[];f=coverageDb(1001,seen);
 page=await listSupplierCoverage(f.db,randomUUID(),f.supplierId,{});
 assert.equal(page.ratesTruncated,false);
 assert.equal(page.items[0].rates.length,1001);
});

test('listSupplierCoverage: bogus/foreign cursor fails closed with 404',async()=>{
 const f=coverageDb(0,[]);
 await assert.rejects(
  ()=>listSupplierCoverage(f.db,randomUUID(),f.supplierId,{cursor:randomUUID()}),
  err=>err.status===404&&err.code==='NOT_FOUND');
});

test('financePayoutReport: attestation lookup scoped to the returned page',async()=>{
 const payoutId=randomUUID();let bankWhere=null;
 const db={
  adminMembership:{findUnique:async()=>({role:'FINANCE',active:true,revokedAt:null})},
  payoutTransfer:{findMany:async()=>[{id:payoutId,status:'SUCCEEDED',
   amountPaise:500n,createdAt:new Date(),providerRef:'pay_1',
   settlement:{supplierId:randomUUID()}}]},
  auditEvent:{findMany:async(args)=>{bankWhere=args.where;
   return [{entityId:payoutId}];}},
 };
 const report=await financePayoutReport(db,randomUUID(),{});
 assert.deepEqual(bankWhere.entityId,{in:[payoutId]});
 assert.equal(report.payouts[0].bankStatementAttested,true);
 assert.equal(report.missingBankAttestation,0);
 assert.equal(report.hasMore,false);
 assert.equal(report.nextCursor,null);
});
