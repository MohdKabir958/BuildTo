'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(()=>db.$disconnect());
const k=()=>randomUUID();
const t1=new Date('2026-12-01T00:00:00Z'),t2=new Date('2026-12-02T00:00:00Z'),t3=new Date('2026-12-03T00:00:00Z'),t4=new Date('2026-12-04T00:00:00Z');
async function rollback(fn){const stop=new Error('fixture rollback');await assert.rejects(db.$transaction(async tx=>{await fn(tx);throw stop;},{timeout:20000}),e=>e===stop);}
async function invalid(fn){await assert.rejects(db.$transaction(fn,{timeout:20000}),e=>e?.code==='P2010'&&e.meta?.code==='23514');}
async function fixture(tx){
 // Serialize all platform policy fixtures, then rollback to avoid polluting other tests.
 await tx.$queryRaw`SELECT pg_advisory_xact_lock(541922,1107)::text AS locked`;
 const admin=await tx.user.create({data:{displayName:'Policy admin'}}),customer=await tx.user.create({data:{displayName:'Policy customer'}});
 await tx.adminMembership.create({data:{userId:admin.id,role:'OPERATIONS',active:true}});
 const s=await tx.supplier.create({data:{slug:k(),legalName:'Policy supplier',displayName:'Policy supplier',approval:'APPROVED'}});
 const c=await tx.category.create({data:{slug:k(),name:'Parent',active:true}}),leaf=await tx.category.create({data:{slug:k(),name:'Leaf',parentId:c.id,active:true}});
 const p=await tx.product.create({data:{code:k(),name:'Material',categoryId:leaf.id,active:true}});
 const unit=await tx.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 const listing=await tx.supplierListing.create({data:{supplierId:s.id,productId:p.id,sku:k(),unitCode:unit.code,unitPrice:'100'}});
 return {admin,customer,s,c,leaf,p,unit,listing};
}
const draft=(tx,extra={})=>tx.returnPolicyVersion.create({data:{scopeKey:'PLATFORM',scope:'PLATFORM',version:1,title:'Test policy',returnsAllowed:true,exchangeAllowed:true,windowDays:7,conditions:'Fixture conditions only',exclusions:'Fixture exclusions only',supportInstructions:'Contact support',...extra}});
const approve=(tx,f,p,effectiveFrom=t1)=>tx.returnPolicyVersion.update({where:{id:p.id},data:{reviewStatus:'APPROVED',reviewedByUserId:f.admin.id,reviewedAt:t1,effectiveFrom}});
const resolve=async(tx,f,at)=>{const r=await tx.$queryRaw`SELECT buildto_v11_resolve_return_policy(${f.listing.id}::uuid,${at}::timestamptz) AS id`;return r[0].id;};
const category=(tx,f,root,which=f.c,extra={})=>draft(tx,{scope:'CATEGORY',scopeKey:'CATEGORY:'+which.id,categoryId:which.id,platformVersionId:root.id,...extra});
const listing=(tx,f,root,extra={})=>draft(tx,{scope:'LISTING',scopeKey:'LISTING:'+f.listing.id,listingId:f.listing.id,platformVersionId:root.id,...extra});
async function order(tx,f,policyId,extra={}){
 const parent=await tx.purchaseOrder.create({data:{customerId:f.customer.id,publicNumber:'BT-'+k().slice(0,24),clientRequestId:k(),status:'PLACED',currency:'INR',addressSnapshot:{},subtotalPaise:10000n,totalPaise:10000n,placedAt:t3}});
 const child=await tx.supplierOrder.create({data:{purchaseOrderId:parent.id,supplierId:f.s.id,subtotalPaise:10000n,totalPaise:10000n}});
 return tx.supplierOrderItem.create({data:{supplierOrderId:child.id,listingId:f.listing.id,skuSnapshot:f.listing.sku,nameSnapshot:'Material',unitCode:f.unit.code,packSizeSnapshot:'1',quantity:'1',unitPrice:'100',taxRateBps:0,taxablePaise:10000n,taxPaise:0n,lineTotalPaise:10000n,...(policyId?{returnPolicyVersionId:policyId}:{}),...extra}});
}
test('policy is unknown with no approved version; draft remains private and approved root resolves',()=>rollback(async tx=>{
 const f=await fixture(tx);assert.equal(await resolve(tx,f,t3),null);const p=await draft(tx);assert.equal(await resolve(tx,f,t3),null);
 await approve(tx,f,p);assert.equal(await resolve(tx,f,t3),p.id);
}));
test('effective listing override beats nearest category and platform; new root invalidates unreviewed old overrides',()=>rollback(async tx=>{
 const f=await fixture(tx);const root=await approve(tx,f,await draft(tx));
 const parent=await approve(tx,f,await category(tx,f,root));assert.equal(await resolve(tx,f,t3),parent.id);
 const leaf=await approve(tx,f,await category(tx,f,root,f.leaf));assert.equal(await resolve(tx,f,t3),leaf.id);
 const own=await approve(tx,f,await listing(tx,f,root),t2);assert.equal(await resolve(tx,f,t1),leaf.id);assert.equal(await resolve(tx,f,t3),own.id);
 const next=await approve(tx,f,await draft(tx,{version:2,windowDays:10}),t4);assert.equal(await resolve(tx,f,t4),next.id);
}));
test('reject wrong scope, invalid window, unauthorized reviewer or override with draft root',async()=>{
 for(const mode of ['scope','window','review','root'])await invalid(async tx=>{
 const f=await fixture(tx);const p=await draft(tx);
 if(mode==='scope')await tx.$executeRaw`UPDATE "ReturnPolicyVersion" SET scope='LISTING' WHERE id=${p.id}::uuid`;
 if(mode==='window')await tx.$executeRaw`UPDATE "ReturnPolicyVersion" SET "windowDays"=-1 WHERE id=${p.id}::uuid`;
 if(mode==='review')await tx.$executeRaw`UPDATE "ReturnPolicyVersion" SET "reviewStatus"='APPROVED',"reviewedByUserId"=${f.customer.id}::uuid,"reviewedAt"=${t1},"effectiveFrom"=${t1} WHERE id=${p.id}::uuid`;
 if(mode==='root'){const d=await listing(tx,f,p);await tx.$executeRaw`UPDATE "ReturnPolicyVersion" SET "reviewStatus"='APPROVED',"reviewedByUserId"=${f.admin.id}::uuid,"reviewedAt"=${t1},"effectiveFrom"=${t1} WHERE id=${d.id}::uuid`;}
 });
});
test('actual order line captures reviewed terms, unchanged after new policy or revocation; legacy line remains null',()=>rollback(async tx=>{
 const f=await fixture(tx);const root=await approve(tx,f,await draft(tx));const item=await order(tx,f,root.id);
 assert.equal(item.returnPolicySnapshot.id,root.id);assert.equal(item.returnPolicySnapshot.windowDays,7);assert.equal(item.returnPolicySnapshot.conditions,'Fixture conditions only');
 await approve(tx,f,await draft(tx,{version:2,windowDays:10}),t4);
 await tx.returnPolicyVersion.update({where:{id:root.id},data:{reviewStatus:'REVOKED',revokedAt:t4,revokedByUserId:f.admin.id}});
 const saved=await tx.supplierOrderItem.findUniqueOrThrow({where:{id:item.id}});assert.deepEqual(saved.returnPolicySnapshot,item.returnPolicySnapshot);
 const legacy=await order(tx,f,null);assert.equal(legacy.returnPolicyVersionId,null);assert.equal(legacy.returnPolicySnapshot,null);
}));
test('reviewed terms and order snapshot cannot be rewritten or removed',async()=>{
 for(const mode of ['terms','delete','snapshot','detach'])await invalid(async tx=>{
 const f=await fixture(tx);const root=await approve(tx,f,await draft(tx));
 if(mode==='terms')await tx.$executeRaw`UPDATE "ReturnPolicyVersion" SET "windowDays"=1 WHERE id=${root.id}::uuid`;
 if(mode==='delete')await tx.$executeRaw`DELETE FROM "ReturnPolicyVersion" WHERE id=${root.id}::uuid`;
 if(mode==='snapshot'||mode==='detach'){const item=await order(tx,f,root.id);if(mode==='snapshot')await tx.$executeRaw`UPDATE "SupplierOrderItem" SET "returnPolicySnapshot"='{}'::jsonb WHERE id=${item.id}::uuid`;else await tx.$executeRaw`UPDATE "SupplierOrderItem" SET "returnPolicyVersionId"=NULL,"returnPolicySnapshot"=NULL WHERE id=${item.id}::uuid`;}
 });
});
test('reject mismatched order policy and forged snapshot',async()=>{
 for(const mode of ['mismatch','forgery'])await invalid(async tx=>{
 const f=await fixture(tx);const root=await approve(tx,f,await draft(tx));const override=await approve(tx,f,await listing(tx,f,root));
 const parent=await tx.purchaseOrder.create({data:{customerId:f.customer.id,publicNumber:'BT-'+k().slice(0,24),clientRequestId:k(),status:'PLACED',currency:'INR',addressSnapshot:{},subtotalPaise:10000n,totalPaise:10000n,placedAt:t3}});
 const child=await tx.supplierOrder.create({data:{purchaseOrderId:parent.id,supplierId:f.s.id,subtotalPaise:10000n,totalPaise:10000n}});
 await tx.$executeRaw`INSERT INTO "SupplierOrderItem" (id,"supplierOrderId","listingId","skuSnapshot","nameSnapshot","unitCode","packSizeSnapshot",quantity,"unitPrice","taxRateBps","taxablePaise","taxPaise","lineTotalPaise","returnPolicyVersionId","returnPolicySnapshot") VALUES (${k()}::uuid,${child.id}::uuid,${f.listing.id}::uuid,${f.listing.sku},'Material',${f.unit.code},1,1,100,0,10000,0,10000,${mode==='mismatch'?root.id:override.id}::uuid,${mode==='forgery'?'{}':null}::jsonb)`;
 });
});

test('HTTP policy governance: draft privacy, independent review, current override, revocation and scoped visibility',()=>rollback(async tx=>{
 const f=await fixture(tx);
 await tx.supplierListing.update({where:{id:f.listing.id},data:{active:true,status:'APPROVED',publishedAt:new Date(Date.now()-1000)}});
 const maker=await tx.user.create({data:{displayName:'Maker',clerkUserId:'user_'+k().replaceAll('-','')}}),reviewer=await tx.user.create({data:{displayName:'Reviewer',clerkUserId:'user_'+k().replaceAll('-','')}}),customer=await tx.user.create({data:{displayName:'Customer',clerkUserId:'user_'+k().replaceAll('-','')}});
 await tx.adminMembership.create({data:{userId:maker.id,role:'OWNER',active:true}});
 await tx.adminMembership.create({data:{userId:reviewer.id,role:'OPERATIONS',active:true}});
 // The actual HTTP handlers operate on the same real PostgreSQL transaction;
 // rollback avoids leaking approved fixture policy versions into other suites.
 const scoped=new Proxy(tx,{get(target,key){if(key==='$transaction')return async work=>work(tx);const value=target[key];return typeof value==='function'?value.bind(target):value;}});
 const {createV21App}=require('../dist/app'),{InMemoryTestLimiter}=require('../dist/rateLimit'),request=require('supertest');
 const principals={maker,reviewer,customer};
 const api=request(createV21App({db:scoped,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>({subject:principals[token].clerkUserId,sessionId:'sess_testpolicy'})}}));
 const path='/api/v2/admin/return-policies',pub='/api/v2/catalog/listings/'+f.listing.id+'/return-policy';
 const req=(method,url,who,body)=>{const r=api[method](url).set('Authorization','Bearer '+who);return body===undefined?r:r.send(body);};
 const terms={title:'Fixture terms',returnsAllowed:true,exchangeAllowed:false,windowDays:7,conditions:'Fixture only',exclusions:'Fixture only',supportInstructions:'Contact fixture support'};
 assert.equal((await api.get(pub)).body.data.status,'UNKNOWN');
 assert.equal((await api.get(path)).status,401);assert.equal((await req('get',path,'customer')).status,403);
 assert.equal((await req('post',path,'maker',{scope:'PLATFORM',...terms,windowDays:-1})).status,400);
 const draft=await req('post',path,'maker',{scope:'PLATFORM',...terms});assert.equal(draft.status,201,JSON.stringify(draft.body));const root=draft.body.data;
 assert.equal(root.reviewStatus,'DRAFT');assert.equal((await api.get(pub)).body.data.status,'UNKNOWN');
 assert.equal((await req('patch',path+'/'+root.id,'maker',{decision:'APPROVED'})).status,403);
 const approval=await req('patch',path+'/'+root.id,'reviewer',{decision:'APPROVED'});assert.equal(approval.status,200,JSON.stringify(approval.body));
 const publicRoot=(await api.get(pub)).body.data;assert.equal(publicRoot.policy.id,root.id);assert.equal(publicRoot.policy.reviewedByUserId,undefined);
 const child=await req('post',path,'maker',{scope:'LISTING',listingId:f.listing.id,platformVersionId:root.id,...terms,windowDays:10});assert.equal(child.status,201,JSON.stringify(child.body));
 const childId=child.body.data.id;
 const approved=await req('patch',path+'/'+childId,'reviewer',{decision:'APPROVED'});assert.equal(approved.status,200,JSON.stringify(approved.body));
 assert.equal((await api.get(pub)).body.data.policy.id,childId);
 assert.equal((await req('patch',path+'/'+childId,'reviewer',{decision:'REJECTED'})).status,409);
 assert.equal((await req('patch',path+'/'+childId,'reviewer',{decision:'REVOKED'})).status,200);
 assert.equal((await api.get(pub)).body.data.status,'UNKNOWN');
 assert.equal((await req('get',path+'?status=REVOKED','reviewer')).body.data.items.some(x=>x.id===childId),true);
 assert.equal(await tx.auditEvent.count({where:{entityId:childId}}),3);
 await tx.category.update({where:{id:f.c.id},data:{active:false}});
 assert.equal((await api.get(pub)).status,404);
}));

test('revoking newest effective platform or override never resurrects earlier terms; historical reads remain stable',()=>rollback(async tx=>{
 const f=await fixture(tx);const root=await approve(tx,f,await draft(tx));
 const next=await approve(tx,f,await draft(tx,{version:2,windowDays:10}),t2);
 const old=await approve(tx,f,await listing(tx,f,next),t2);
 const newer=await approve(tx,f,await listing(tx,f,next,{version:2,windowDays:14}),t3);
 await tx.returnPolicyVersion.update({where:{id:newer.id},data:{reviewStatus:'REVOKED',revokedAt:t4,revokedByUserId:f.admin.id}});
 assert.equal(await resolve(tx,f,t2),old.id);assert.equal(await resolve(tx,f,t3),newer.id);assert.equal(await resolve(tx,f,t4),null);
 await tx.returnPolicyVersion.update({where:{id:next.id},data:{reviewStatus:'REVOKED',revokedAt:t4,revokedByUserId:f.admin.id}});
 assert.equal(await resolve(tx,f,t1),root.id);assert.equal(await resolve(tx,f,t4),null);
}));

test('cancelled future replacement never takes effect, current withdrawal still fails closed and snapshots stay intact',()=>rollback(async tx=>{
 const f=await fixture(tx);const root=await approve(tx,f,await draft(tx));
 const active=await approve(tx,f,await listing(tx,f,root),t2);
 const original=await order(tx,f,active.id);
 const futureRoot=await approve(tx,f,await draft(tx,{version:2,windowDays:14}),t4);
 const futureListing=await approve(tx,f,await listing(tx,f,root,{version:2,windowDays:10}),t4);
 for(const p of [futureRoot,futureListing])await tx.returnPolicyVersion.update({where:{id:p.id},data:{reviewStatus:'REVOKED',revokedAt:t3,revokedByUserId:f.admin.id}});
 assert.equal(await resolve(tx,f,t2),active.id);
 assert.equal(await resolve(tx,f,t3),active.id);
 assert.equal(await resolve(tx,f,t4),active.id);
 assert.deepEqual((await tx.supplierOrderItem.findUniqueOrThrow({where:{id:original.id}})).returnPolicySnapshot,original.returnPolicySnapshot);
 await tx.returnPolicyVersion.update({where:{id:active.id},data:{reviewStatus:'REVOKED',revokedAt:t4,revokedByUserId:f.admin.id}});
 assert.equal(await resolve(tx,f,t4),null);
 assert.deepEqual((await tx.supplierOrderItem.findUniqueOrThrow({where:{id:original.id}})).returnPolicySnapshot,original.returnPolicySnapshot);
}));
