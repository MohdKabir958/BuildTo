'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(()=>db.$disconnect());
const k=()=>randomUUID();
async function rollback(fn){const stop=new Error('fixture rollback');await assert.rejects(db.$transaction(async tx=>{await fn(tx);throw stop;},{timeout:20000}),e=>e===stop);}
async function invalid(fn,code='23514'){await assert.rejects(db.$transaction(fn,{timeout:20000}),e=>e?.code==='P2010'&&e.meta?.code===code);}
async function fixture(tx){
 const customer=await tx.user.create({data:{displayName:'Sourcing customer'}});
 const other=await tx.user.create({data:{displayName:'Other customer'}});
 const admin=await tx.user.create({data:{displayName:'Catalog reviewer'}});
 await tx.adminMembership.create({data:{userId:admin.id,role:'CATALOG',active:true}});
 const supplier=await tx.supplier.create({data:{slug:k(),legalName:'Sourcing supplier',displayName:'Sourcing supplier',approval:'APPROVED'}});
 const category=await tx.category.create({data:{slug:k(),name:'Sourcing category',active:true}});
 const product=await tx.product.create({data:{code:k(),name:'Approved item',categoryId:category.id,active:true}});
 return {customer,other,admin,supplier,category,product};
}
const data=(f,extra={})=>({publicNumber:'SRC-'+k().replaceAll('-','').toUpperCase(),customerId:f.customer.id,lastActorId:f.customer.id,requestKey:k(),requestHash:'a'.repeat(64),categoryId:f.category.id,searchContext:'AAC',materialName:'AAC block',brandText:'Example',sizeText:'6 inch',quantityText:'100 pieces',notes:'Private note',...extra});
const create=(tx,f,extra)=>tx.productSourcingRequest.create({data:data(f,extra)});
const open=(tx,f,row)=>tx.productSourcingRequest.update({where:{id:row.id},data:{status:'UNDER_REVIEW',version:1,lastActorId:f.admin.id,assignedAdminId:f.admin.id,assignedSupplierId:f.supplier.id}});
test('sourcing submission preserves ownership, context and initial history; idempotency key scoped to customer',()=>rollback(async tx=>{
 const f=await fixture(tx);const a=await create(tx,f);
 const b=await create(tx,f,{customerId:f.other.id,lastActorId:f.other.id,requestKey:a.requestKey});
 assert.equal(a.status,'NEW');assert.equal(a.searchContext,'AAC');assert.equal(a.categoryId,f.category.id);assert.notEqual(a.customerId,b.customerId);
 const history=await tx.productSourcingHistory.findMany({where:{requestId:a.id}});assert.equal(history.length,1);assert.equal(history[0].actorId,f.customer.id);assert.equal(history[0].version,0);
}));
test('same owner retry key cannot create another row; ownership/context cannot be changed',async()=>{
 await invalid(async tx=>{const f=await fixture(tx);const a=await create(tx,f);await tx.$executeRaw`INSERT INTO "ProductSourcingRequest" ("id","publicNumber","customerId","lastActorId","requestKey","requestHash","materialName","updatedAt") VALUES (${k()}::uuid,${'SRC-'+k().replaceAll('-','').toUpperCase()},${f.customer.id}::uuid,${f.customer.id}::uuid,${a.requestKey},${a.requestHash},'Other request',now())`;},'23505');
 await invalid(async tx=>{const f=await fixture(tx);const a=await create(tx,f);await tx.$executeRaw`UPDATE "ProductSourcingRequest" SET "customerId"=${f.other.id}::uuid WHERE id=${a.id}::uuid`;});
});
test('admin assignment and sourced resolution append versioned history',()=>rollback(async tx=>{
 const f=await fixture(tx);const a=await create(tx,f);const b=await open(tx,f,a);
 assert.equal(b.assignedSupplierId,f.supplier.id);
 const c=await tx.productSourcingRequest.update({where:{id:a.id},data:{status:'SOURCED',version:2,lastActorId:f.admin.id,sourcedProductId:f.product.id}});
 assert.equal(c.sourcedProductId,f.product.id);
 const history=await tx.productSourcingHistory.findMany({where:{requestId:a.id},orderBy:{version:'asc'}});
 assert.deepEqual(history.map(x=>x.status),['NEW','UNDER_REVIEW','SOURCED']);assert.equal(history[1].assignedSupplierId,f.supplier.id);
 assert.equal(history[2].actorId,f.admin.id);assert.equal(history[2].sourcedProductId,f.product.id);
}));
test('reject customer assignment, skipped lifecycle, stale version and inactive supplier',async()=>{
 for(const mode of ['customer','skip','stale','supplier']){
 await invalid(async tx=>{const f=await fixture(tx);const a=await create(tx,f);
  if(mode==='supplier')await tx.supplier.update({where:{id:f.supplier.id},data:{suspendedAt:new Date()}});
  if(mode==='skip'){await tx.$executeRaw`UPDATE "ProductSourcingRequest" SET status='SOURCED',version=1,"lastActorId"=${f.admin.id}::uuid,"assignedAdminId"=${f.admin.id}::uuid,"sourcedProductId"=${f.product.id}::uuid WHERE id=${a.id}::uuid`;return;}
  await tx.$executeRaw`UPDATE "ProductSourcingRequest" SET status='UNDER_REVIEW',version=${mode==='stale'?0:1},"lastActorId"=${mode==='customer'?f.customer.id:f.admin.id}::uuid,"assignedAdminId"=${f.admin.id}::uuid,"assignedSupplierId"=${f.supplier.id}::uuid WHERE id=${a.id}::uuid`;
 });
 }
});
test('decline needs reason; duplicate points to resolved canonical request; no automatic product',()=>rollback(async tx=>{
 const f=await fixture(tx);const a=await create(tx,f);await open(tx,f,a);
 await tx.productSourcingRequest.update({where:{id:a.id},data:{status:'DECLINED',version:2,resolutionNote:'Material unavailable',lastActorId:f.admin.id}});
 const b=await create(tx,f,{customerId:f.other.id,lastActorId:f.other.id});await open(tx,f,b);
 const dupe=await tx.productSourcingRequest.update({where:{id:b.id},data:{status:'DUPLICATE',version:2,duplicateOfId:a.id,lastActorId:f.admin.id}});
 assert.equal(dupe.duplicateOfId,a.id);assert.equal(dupe.sourcedProductId,null);assert.equal(await tx.product.count({where:{categoryId:f.category.id}}),1);
}));
test('reject inactive product, unresolved duplicate, missing decline reason, terminal rewrite and history forgery',async()=>{
 for(const mode of ['inactive','duplicate','decline','terminal','history','delete']){
 await invalid(async tx=>{const f=await fixture(tx);const a=await create(tx,f);await open(tx,f,a);
  if(mode==='inactive'){await tx.product.update({where:{id:f.product.id},data:{active:false}});await tx.$executeRaw`UPDATE "ProductSourcingRequest" SET status='SOURCED',version=2,"sourcedProductId"=${f.product.id}::uuid WHERE id=${a.id}::uuid`;}
  if(mode==='duplicate'){const b=await create(tx,f);await tx.$executeRaw`UPDATE "ProductSourcingRequest" SET status='DUPLICATE',version=2,"duplicateOfId"=${b.id}::uuid WHERE id=${a.id}::uuid`;}
  if(mode==='decline')await tx.$executeRaw`UPDATE "ProductSourcingRequest" SET status='DECLINED',version=2 WHERE id=${a.id}::uuid`;
  if(mode==='terminal'){await tx.productSourcingRequest.update({where:{id:a.id},data:{status:'DECLINED',version:2,resolutionNote:'Unavailable'}});await tx.$executeRaw`UPDATE "ProductSourcingRequest" SET status='UNDER_REVIEW',version=3,"resolutionNote"=NULL WHERE id=${a.id}::uuid`;}
  if(mode==='history')await tx.$executeRaw`UPDATE "ProductSourcingHistory" SET status='SOURCED' WHERE "requestId"=${a.id}::uuid`;
  if(mode==='delete')await tx.$executeRaw`DELETE FROM "ProductSourcingRequest" WHERE id=${a.id}::uuid`;
 });
 }
});
