'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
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
