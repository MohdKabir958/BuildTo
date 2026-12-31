'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(()=>db.$disconnect());
const k=()=>randomUUID();
const weekly=()=>[[[540,780],[840,1080]],[[540,1080]],[[540,1080]],[[540,1080]],[[540,1080]],[[540,720]],[]];
async function rollback(work){
 const marker=new Error('fixture rollback');
 await assert.rejects(db.$transaction(async tx=>{await work(tx);throw marker;},{timeout:20000}),e=>e===marker);
}
async function invalid(work,code='23514'){
 await assert.rejects(db.$transaction(work,{timeout:20000}),e=>e?.code==='P2010'&&e.meta?.code===code);
}
const supplier=tx=>tx.supplier.create({data:{slug:k(),legalName:'Fixture supplier',displayName:'Fixture supplier',approval:'APPROVED'}});
const reviewer=tx=>tx.user.create({data:{displayName:'Fixture reviewer'}});
const schedule=(tx,s,extra={})=>tx.supplierOperatingSchedule.create({data:{supplierId:s.id,revision:1,timezone:'Asia/Kolkata',weeklyHours:weekly(),exceptions:{'2026-12-25':[],'2026-12-26':[[600,720]]},...extra}});
async function offerFixture(tx){
 const s=await supplier(tx);
 const other=await supplier(tx);
 const c=await tx.category.create({data:{slug:k(),name:'Fixture category'}});
 const p=await tx.product.create({data:{code:k(),name:'Fixture product',categoryId:c.id}});
 const u=await tx.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 const listing=await tx.supplierListing.create({data:{supplierId:s.id,productId:p.id,sku:k(),unitCode:u.code,packSize:'2.000',unitPrice:'100.00'}});
 const city=await tx.city.create({data:{code:'CI'+k().slice(0,8),name:'Fixture city',stateCode:'TG',countryCode:'IN',active:true}});
 const area=await tx.serviceArea.create({data:{cityId:city.id,name:'Fixture area',postalCodes:['500001'],active:true}});
 const rate=await tx.supplierDeliveryRate.create({data:{supplierId:s.id,areaId:area.id,active:true}});
 const foreignRate=await tx.supplierDeliveryRate.create({data:{supplierId:other.id,areaId:area.id,active:true}});
 return {s,other,listing,rate,foreignRate};
}
function sla(tx,f,extra={}){
 return tx.supplierOfferDeliverySla.create({data:{supplierId:f.s.id,listingId:f.listing.id,rateId:f.rate.id,revision:1,saleUnitCode:f.listing.unitCode,packSize:f.listing.packSize,maxQuantity:'20.000',dispatchMinMinutes:20,dispatchMaxMinutes:40,transitMinMinutes:30,transitMaxMinutes:60,validFrom:new Date('2026-12-01T00:00:00Z'),validUntil:new Date('2027-01-01T00:00:00Z'),...extra}});
}
test('supplier schedule stores split shifts, explicit closed weekdays and dated holiday overrides; no schedule assumed',()=>rollback(async tx=>{
 const s=await supplier(tx);assert.equal(await tx.supplierOperatingSchedule.count({where:{supplierId:s.id}}),0);
 const draft=await schedule(tx,s);
 assert.equal(draft.reviewStatus,'DRAFT');assert.equal(draft.effectiveFrom,null);assert.deepEqual(draft.weeklyHours,weekly());assert.deepEqual(draft.exceptions['2026-12-25'],[]);
 const r=await reviewer(tx);const approved=await tx.supplierOperatingSchedule.update({where:{id:draft.id},data:{reviewStatus:'APPROVED',reviewedAt:new Date('2026-12-01T00:00:00Z'),reviewedByUserId:r.id,effectiveFrom:new Date('2026-12-02T00:00:00Z')}});
 assert.equal(approved.reviewStatus,'APPROVED');
 const revision=await schedule(tx,s,{revision:2,weeklyHours:Array.from({length:7},()=>[])});
 assert.equal(revision.reviewStatus,'DRAFT');assert.deepEqual((await tx.supplierOperatingSchedule.findUniqueOrThrow({where:{id:approved.id}})).weeklyHours,weekly());
}));
test('reject incomplete weeks, overlapping or inverted windows, invalid holiday dates and unsupported timezone',async()=>{
 for(const val of [[],[[[540,780],[770,900]],[],[],[],[],[],[]],[[[900,800]],[],[],[],[],[],[]],[[[0,1441]],[],[],[],[],[],[]],[[[1.5,60]],[],[],[],[],[],[]]]){
  await invalid(async tx=>{const s=await supplier(tx);const row=await schedule(tx,s);await tx.$executeRaw`UPDATE "SupplierOperatingSchedule" SET "weeklyHours"=${JSON.stringify(val)}::jsonb WHERE id=${row.id}::uuid`;});
 }
 await invalid(async tx=>{const row=await schedule(tx,await supplier(tx));await tx.$executeRaw`UPDATE "SupplierOperatingSchedule" SET "exceptions"='{"2026-02-30":[]}'::jsonb WHERE id=${row.id}::uuid`;});
 await invalid(async tx=>{const row=await schedule(tx,await supplier(tx));await tx.$executeRaw`UPDATE "SupplierOperatingSchedule" SET "timezone"='Not/AZone' WHERE id=${row.id}::uuid`;});
});
test('schedule requires review proof and approved versions cannot be edited or deleted',async()=>{
 await invalid(async tx=>{const row=await schedule(tx,await supplier(tx));await tx.$executeRaw`UPDATE "SupplierOperatingSchedule" SET "reviewStatus"='APPROVED' WHERE id=${row.id}::uuid`;});
 for(const mode of ['edit','delete']){
  await invalid(async tx=>{const row=await schedule(tx,await supplier(tx));const r=await reviewer(tx);await tx.supplierOperatingSchedule.update({where:{id:row.id},data:{reviewStatus:'APPROVED',reviewedByUserId:r.id,reviewedAt:new Date('2026-12-01T00:00:00Z'),effectiveFrom:new Date('2026-12-02T00:00:00Z')}});
   if(mode==='edit')await tx.$executeRaw`UPDATE "SupplierOperatingSchedule" SET "exceptions"='{}'::jsonb WHERE id=${row.id}::uuid`;else await tx.$executeRaw`DELETE FROM "SupplierOperatingSchedule" WHERE id=${row.id}::uuid`;});
 }
});
test('delivery SLA is explicitly bounded to offer, rate, exact unit/pack, quantity, time window and review',()=>rollback(async tx=>{
 const f=await offerFixture(tx);assert.equal(await tx.supplierOfferDeliverySla.count({where:{listingId:f.listing.id}}),0);
 const draft=await sla(tx,f);assert.equal(draft.reviewStatus,'DRAFT');assert.equal(draft.maxQuantity.toFixed(3),'20.000');assert.equal(draft.packSize.toFixed(3),'2.000');
 const r=await reviewer(tx);const approved=await tx.supplierOfferDeliverySla.update({where:{id:draft.id},data:{reviewStatus:'APPROVED',reviewedByUserId:r.id,reviewedAt:new Date('2026-12-02T00:00:00Z')}});
 assert.equal(approved.reviewStatus,'APPROVED');assert.equal(approved.dispatchMinMinutes+approved.transitMinMinutes,50);assert.equal(approved.dispatchMaxMinutes+approved.transitMaxMinutes,100);
}));
test('delivery SLA rejects wrong supplier rate, selling unit, pack, nonpositive capacity, inverted estimate and missing review',async()=>{
 for(const mode of ['foreign','unit','pack','capacity','range','expiry','review']){
  await invalid(async tx=>{const f=await offerFixture(tx);const row=await sla(tx,f);
   if(mode==='foreign')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "rateId"=${f.foreignRate.id}::uuid WHERE id=${row.id}::uuid`;
   if(mode==='unit')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "saleUnitCode"='WRONG' WHERE id=${row.id}::uuid`;
   if(mode==='pack')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "packSize"=1 WHERE id=${row.id}::uuid`;
   if(mode==='capacity')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "maxQuantity"=0 WHERE id=${row.id}::uuid`;
   if(mode==='range')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "dispatchMaxMinutes"=1 WHERE id=${row.id}::uuid`;
   if(mode==='expiry')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "validUntil"="validFrom" WHERE id=${row.id}::uuid`;
   if(mode==='review')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "reviewStatus"='APPROVED' WHERE id=${row.id}::uuid`;
  });
 }
 // The composite FK rejects mismatched supplier on insert (not only reassignment).
 await invalid(async tx=>{const f=await offerFixture(tx);const row=await sla(tx,f);
 await tx.$executeRaw`INSERT INTO "SupplierOfferDeliverySla" ("id","supplierId","listingId","rateId","revision","saleUnitCode","packSize","maxQuantity","dispatchMinMinutes","dispatchMaxMinutes","transitMinMinutes","transitMaxMinutes","validFrom","validUntil","updatedAt") SELECT ${k()}::uuid,"supplierId","listingId",${f.foreignRate.id}::uuid,2,"saleUnitCode","packSize","maxQuantity","dispatchMinMinutes","dispatchMaxMinutes","transitMinMinutes","transitMaxMinutes","validFrom","validUntil",now() FROM "SupplierOfferDeliverySla" WHERE id=${row.id}::uuid`;},'23503');
});
test('reviewed SLA cannot be changed or removed; new revision remains separate',async()=>{
 for(const mode of ['edit','delete']){
  await invalid(async tx=>{const f=await offerFixture(tx);const row=await sla(tx,f);const r=await reviewer(tx);await tx.supplierOfferDeliverySla.update({where:{id:row.id},data:{reviewStatus:'APPROVED',reviewedByUserId:r.id,reviewedAt:new Date('2026-12-02T00:00:00Z')}});
   if(mode==='edit')await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "transitMaxMinutes"=120 WHERE id=${row.id}::uuid`;else await tx.$executeRaw`DELETE FROM "SupplierOfferDeliverySla" WHERE id=${row.id}::uuid`;});
 }
 await rollback(async tx=>{const f=await offerFixture(tx);const old=await sla(tx,f);const r=await reviewer(tx);await tx.supplierOfferDeliverySla.update({where:{id:old.id},data:{reviewStatus:'APPROVED',reviewedByUserId:r.id,reviewedAt:new Date('2026-12-02T00:00:00Z')}});const next=await sla(tx,f,{revision:2,transitMaxMinutes:90});assert.equal(next.reviewStatus,'DRAFT');assert.equal((await tx.supplierOfferDeliverySla.findUniqueOrThrow({where:{id:old.id}})).transitMaxMinutes,60);});
});

test('stale SLA rejection preserves original input and cannot rewrite it',async()=>{
 await rollback(async tx=>{const f=await offerFixture(tx);const row=await sla(tx,f);const r=await reviewer(tx);await tx.supplierListing.update({where:{id:f.listing.id},data:{packSize:'4'}});const rejected=await tx.supplierOfferDeliverySla.update({where:{id:row.id},data:{reviewStatus:'REJECTED',reviewedByUserId:r.id,reviewedAt:new Date()}});assert.equal(rejected.packSize.toFixed(3),'2.000');assert.equal(rejected.reviewStatus,'REJECTED');});
 await invalid(async tx=>{const f=await offerFixture(tx);const row=await sla(tx,f);const r=await reviewer(tx);await tx.supplierListing.update({where:{id:f.listing.id},data:{packSize:'4'}});await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "reviewStatus"='APPROVED',"reviewedByUserId"=${r.id}::uuid,"reviewedAt"=now() WHERE id=${row.id}::uuid`;});
 await invalid(async tx=>{const f=await offerFixture(tx);const row=await sla(tx,f);const r=await reviewer(tx);await tx.supplierListing.update({where:{id:f.listing.id},data:{packSize:'4'}});await tx.$executeRaw`UPDATE "SupplierOfferDeliverySla" SET "reviewStatus"='REJECTED',"reviewedByUserId"=${r.id}::uuid,"reviewedAt"=now(),"packSize"=4 WHERE id=${row.id}::uuid`;});
});
