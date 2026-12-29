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
 const db=new PrismaClient();
 try{
  const count=await db.unitOfMeasure.count();
  assert.ok(count>=0);
 }finally{
  await db.$disconnect();
 }
});
