'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {reviewSupplierApplication,submitSupplierApplication,supplierTestApprovalEnabled}=require('../dist/admin-supplier-service.js');

function fixture({self=false,admin=true}={}){
 const id=randomUUID(),owner=randomUUID(),actor=randomUUID();
 const applications=[],audits=[],notifications=[];
 const supplier={id,slug:'materials',legalName:'Materials Company',displayName:'Materials',
  approval:'PENDING',gstRegistration:'REGULAR',gstin:'36ABCDE1234F1Z5',
  contactEmail:'supplier+clerk_test@example.com',billingAddress:{city:'Hyderabad'},
  createdAt:new Date(),verifiedAt:null,suspendedAt:null};
 const tx={
  $queryRaw:async()=>[{id}],
  adminMembership:{findUnique:async()=>admin?{role:'OPERATIONS',active:true,revokedAt:null}:null},
  supplierMember:{findUnique:async()=>self?{userId:actor}:null,count:async()=>1,
   updateMany:async()=>({count:1}),findMany:async()=>[{userId:owner}]},
  supplierDocument:{findMany:async()=>[]},
  supplier:{findUniqueOrThrow:async()=>supplier,update:async({data})=>({...supplier,...data}),
   create:async({data})=>{const saved={...supplier,...data,id:randomUUID()};applications.push(saved);return saved;}},
  user:{findUnique:async()=>({email:supplier.contactEmail,clerkUserId:'user_TestSupplier',status:'ACTIVE',deletedAt:null})},
  auditEvent:{create:async({data})=>{audits.push(data);return data;}},
  notification:{createMany:async({data})=>{notifications.push(...data);return {count:data.length};}},
 };
 return {id,actor,applications,audits,notifications,db:{$transaction:async(work)=>work(tx)}};
}
async function inEnvironment(value,work){
 const previous=process.env.BUILDTO_V21_ENV;
 process.env.BUILDTO_V21_ENV=value;
 try{return await work();}finally{
  if(previous===undefined)delete process.env.BUILDTO_V21_ENV;
  else process.env.BUILDTO_V21_ENV=previous;
 }
}

test('staging approval with both certificates missing activates the owner and records a notification',async()=>{
 await inEnvironment('staging',async()=>{
  const f=fixture();
  const result=await reviewSupplierApplication(f.db,f.actor,f.id,{decision:'APPROVED',reason:'Testing supplier onboarding and orders'});
  assert.equal(result.approval,'APPROVED');
  assert(f.audits.some(a=>a.action==='STAGING_SUPPLIER_APPROVAL_WITHOUT_DOCUMENTS'));
  assert.equal(f.notifications[0].title,'Supplier application approved');
  assert.equal(f.notifications[0].payload.supplierId,f.id);
 });
});

test('production document checks and independent admin permissions still apply',async()=>{
 assert.equal(supplierTestApprovalEnabled(undefined),false);
 await inEnvironment('production',async()=>{
  const f=fixture();
  await assert.rejects(reviewSupplierApplication(f.db,f.actor,f.id,{decision:'APPROVED',reason:'Testing approval safeguards'}),e=>e.code==='VERIFIED_DOCUMENTS_REQUIRED');
  assert.equal(f.notifications.length,0);
 });
 await inEnvironment('staging',async()=>{
  for(const options of [{self:true},{admin:false}]){
   const f=fixture(options);
   await assert.rejects(reviewSupplierApplication(f.db,f.actor,f.id,{decision:'APPROVED',reason:'Testing approval safeguards'}),e=>e.status===403||e.statusCode===403);
   assert.equal(f.notifications.length,0);
  }
 });
});

test('one owner can submit another distinct application before the first is approved',async()=>{
 const f=fixture();
 const application={legalName:'Materials Company',displayName:'Materials',
  contactEmail:'supplier+clerk_test@example.com',gstRegistration:'UNREGISTERED',
  billingAddress:{line1:'Business Road 12',city:'Hyderabad',state:'Telangana',pinCode:'500001'}};
 await submitSupplierApplication(f.db,f.actor,{...application,slug:'first-business'});
 await submitSupplierApplication(f.db,f.actor,{...application,slug:'second-business'});
 assert.equal(f.applications.length,2);
 assert(f.applications.every(a=>a.approval==='PENDING'&&a.members.create.active===false));
});
