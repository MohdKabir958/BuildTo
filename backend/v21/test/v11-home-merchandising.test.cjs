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
 const admin=await tx.user.create({data:{displayName:'Merchandising admin'}});
 const outsider=await tx.user.create({data:{displayName:'Not a reviewer'}});
 await tx.adminMembership.create({data:{userId:admin.id,role:'OPERATIONS',active:true}});
 const s=await tx.supplier.create({data:{slug:k(),legalName:'Deal supplier',displayName:'Deal supplier',approval:'APPROVED'}});
 const c=await tx.category.create({data:{slug:k(),name:'Featured category',active:true}});
 const p=await tx.product.create({data:{code:k(),name:'Cement',categoryId:c.id,active:true}});
 const unit=await tx.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 const listing=await tx.supplierListing.create({data:{supplierId:s.id,productId:p.id,sku:k(),unitCode:unit.code,packSize:'1',unitPrice:'350',status:'APPROVED',active:true,publishedAt:new Date(),taxRateBps:0,taxInclusive:true}});
 return {admin,outsider,s,c,p,unit,listing};
}
const times={startsAt:new Date('2026-12-10T03:30:00Z'),endsAt:new Date('2026-12-10T18:30:00Z')};
const featured=(tx,f,extra={})=>tx.homeFeaturedPlacement.create({data:{productId:f.p.id,displayOrder:1,...times,...extra}});
const deal=(tx,f,extra={})=>tx.listingDailyDeal.create({data:{listingId:f.listing.id,saleUnitCode:f.unit.code,packSize:'1',taxRateBps:0,taxInclusive:true,referencePrice:'350',dealPrice:'320',maxOrderQty:'10',globalQtyLimit:'100',perCustomerQtyLimit:'20',...times,...extra}});
const approve=(tx,f,d)=>tx.listingDailyDeal.update({where:{id:d.id},data:{reviewStatus:'APPROVED',reviewedByUserId:f.admin.id,reviewedAt:new Date('2026-12-09T00:00:00Z')}});
test('featured placement uses explicit ordering and admin activation, not a sales rank',()=>rollback(async tx=>{
 const f=await fixture(tx);const draft=await featured(tx,f);assert.equal(draft.active,false);
 const active=await tx.homeFeaturedPlacement.update({where:{id:draft.id},data:{active:true,reviewedByUserId:f.admin.id,reviewedAt:new Date()}});
 assert.equal(active.active,true);assert.equal(active.displayOrder,1);
 await tx.homeFeaturedPlacement.update({where:{id:draft.id},data:{displayOrder:2}});
 assert.equal((await tx.homeFeaturedPlacement.findUniqueOrThrow({where:{id:draft.id}})).displayOrder,2);
}));
test('featured placement rejects unauthorized activation, negative rank and inverted window',async()=>{
 for(const mode of ['review','order','window'])await invalid(async tx=>{const f=await fixture(tx);const d=await featured(tx,f);
 if(mode==='review')await tx.$executeRaw`UPDATE "HomeFeaturedPlacement" SET active=true,"reviewedByUserId"=${f.outsider.id}::uuid,"reviewedAt"=now() WHERE id=${d.id}::uuid`;
 if(mode==='order')await tx.$executeRaw`UPDATE "HomeFeaturedPlacement" SET "displayOrder"=-1 WHERE id=${d.id}::uuid`;
 if(mode==='window')await tx.$executeRaw`UPDATE "HomeFeaturedPlacement" SET "endsAt"="startsAt" WHERE id=${d.id}::uuid`;
 });
});
test('daily deal captures exact listing price basis and ends at next IST midnight',()=>rollback(async tx=>{
 const f=await fixture(tx);const d=await deal(tx,f);assert.equal(d.reviewStatus,'DRAFT');
 const a=await approve(tx,f,d);assert.equal(a.reviewStatus,'APPROVED');assert.equal(a.referencePrice.toFixed(2),'350.00');assert.equal(a.dealPrice.toFixed(2),'320.00');
 const revoked=await tx.listingDailyDeal.update({where:{id:d.id},data:{reviewStatus:'REVOKED',revokedByUserId:f.admin.id,revokedAt:new Date('2026-12-10T12:00:00Z')}});
 assert.equal(revoked.reviewStatus,'REVOKED');assert.equal(revoked.dealPrice.toFixed(2),'320.00');
}));
test('daily deal rejects fake discount, invalid capacity and beyond-midnight expiry',async()=>{
 for(const mode of ['price','capacity','midnight'])await invalid(async tx=>{const f=await fixture(tx);const d=await deal(tx,f);
 if(mode==='price')await tx.$executeRaw`UPDATE "ListingDailyDeal" SET "dealPrice"="referencePrice" WHERE id=${d.id}::uuid`;
 if(mode==='capacity')await tx.$executeRaw`UPDATE "ListingDailyDeal" SET "globalQtyLimit"=1 WHERE id=${d.id}::uuid`;
 if(mode==='midnight')await tx.$executeRaw`UPDATE "ListingDailyDeal" SET "endsAt"="endsAt"+interval '1 second' WHERE id=${d.id}::uuid`;
 });
});
test('approval rejects mismatched reference, unit, pack, tax basis, unauthorized reviewer, tiers and overlapping deal',async()=>{
 for(const mode of ['reference','unit','pack','tax','reviewer','tier','overlap'])await invalid(async tx=>{const f=await fixture(tx);
 const d=await deal(tx,f,{...(mode==='reference'?{referencePrice:'360'}:{}),...(mode==='unit'?{saleUnitCode:'OTHER'}:{}),...(mode==='pack'?{packSize:'2'}:{}),...(mode==='tax'?{taxInclusive:false}:{})});
 if(mode==='tier')await tx.supplierPriceTier.create({data:{listingId:f.listing.id,minQty:'5',pricePerUnit:'300',active:true,effectiveFrom:new Date('2026-12-09T00:00:00Z')}});
 if(mode==='overlap')await approve(tx,f,await deal(tx,f));
 await tx.$executeRaw`UPDATE "ListingDailyDeal" SET "reviewStatus"='APPROVED',"reviewedByUserId"=${mode==='reviewer'?f.outsider.id:f.admin.id}::uuid,"reviewedAt"=now() WHERE id=${d.id}::uuid`;
 });
});
test('approved deal economics cannot be changed or deleted; revoke retains history',async()=>{
 for(const mode of ['price','delete','revoke'])await invalid(async tx=>{const f=await fixture(tx);const d=await approve(tx,f,await deal(tx,f));
 if(mode==='price')await tx.$executeRaw`UPDATE "ListingDailyDeal" SET "dealPrice"=310 WHERE id=${d.id}::uuid`;
 if(mode==='delete')await tx.$executeRaw`DELETE FROM "ListingDailyDeal" WHERE id=${d.id}::uuid`;
 if(mode==='revoke')await tx.$executeRaw`UPDATE "ListingDailyDeal" SET "reviewStatus"='REVOKED',"revokedByUserId"=${f.outsider.id}::uuid,"revokedAt"=now() WHERE id=${d.id}::uuid`;
 });
});
