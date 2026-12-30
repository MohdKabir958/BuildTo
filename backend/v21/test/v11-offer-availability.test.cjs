'use strict';
const test=require('node:test');const assert=require('node:assert/strict');const {randomUUID}=require('node:crypto');
const request=require('supertest');const {PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app');const {InMemoryTestLimiter}=require('../dist/rateLimit');const {ApiError}=require('../dist/errors');
const {evaluateOperatingHours}=require('../dist/operating-hours');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();test.after(()=>db.$disconnect());
const k=()=>randomUUID(),tokens={},f={};
const all=(w)=>Array.from({length:7},()=>w);
const version=(hours,exceptions={},effective='2026-12-01T00:00:00Z')=>({id:k(),effectiveFrom:new Date(effective),timezone:'Asia/Kolkata',weeklyHours:hours,exceptions});
test('IST operating hours: split shifts, closed day, holiday exception, exact boundary and future revision',()=>{
 const week=all([[540,780],[840,1080]]);week[6]=[];
 const row=version(week,{'2026-12-07':[]});
 assert.equal(evaluateOperatingHours([],new Date('2026-12-05T00:00:00Z')).status,'UNVERIFIED');
 assert.equal(evaluateOperatingHours([row],new Date('2026-12-05T03:30:00Z')).status,'OPEN');
 const lunch=evaluateOperatingHours([row],new Date('2026-12-05T07:30:00Z'));assert.equal(lunch.status,'CLOSED');assert.equal(lunch.nextOpening,'2026-12-05T08:30:00.000Z');
 const sunday=evaluateOperatingHours([row],new Date('2026-12-06T05:00:00Z'));assert.equal(sunday.nextOpening,'2026-12-08T03:30:00.000Z');
 const future=version(all([[0,1440]]),{},'2026-12-06T06:00:00Z');
 assert.equal(evaluateOperatingHours([row,future],new Date('2026-12-06T05:00:00Z')).nextOpening,'2026-12-06T06:00:00.000Z');
 assert.equal(evaluateOperatingHours([version(all([]))],new Date('2026-12-05T05:00:00Z')).nextOpening,null);
});
const api=request(createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{
 if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid token');return {subject:tokens[token],sessionId:'sess_availabilitytest'};
}}}));
const path=(listing,address,qty='1')=>'/api/v2/me/offers/'+listing+'/availability?addressId='+address+'&quantity='+qty;
const get=(actor,address=f.address.id,qty='1')=>api.get(path(f.listing.id,address,qty)).set('Authorization','Bearer '+actor);
async function schedule(weeklyHours,exceptions={},reviewStatus='APPROVED'){
 const revision=++f.revision;
 const draft=await db.supplierOperatingSchedule.create({data:{supplierId:f.s.id,revision,timezone:'Asia/Kolkata',weeklyHours,exceptions}});
 if(reviewStatus==='DRAFT')return draft;
 const effectiveFrom=new Date(Date.now()-1000+revision);
 return db.supplierOperatingSchedule.update({where:{id:draft.id},data:{reviewStatus:'APPROVED',reviewedByUserId:f.admin.id,reviewedAt:new Date(effectiveFrom.getTime()-1000),effectiveFrom}});
}
test('offer availability fixtures with independent customers, verified coverage and exact offer',async()=>{
 for(const role of ['customer','other','admin']){
 const user=await db.user.create({data:{clerkUserId:'user_'+k().replaceAll('-',''),displayName:role}});tokens[role]=user.clerkUserId;f[role]=user;
 }
 f.s=await db.supplier.create({data:{slug:k(),legalName:'Supplier',displayName:'Supplier',approval:'APPROVED'}});
 f.category=await db.category.create({data:{slug:k(),name:'Availability',active:true}});
 f.family=await db.productFamily.create({data:{code:k(),name:'Cement family',categoryId:f.category.id,active:true}});
 f.product=await db.product.create({data:{code:k(),name:'Cement',categoryId:f.category.id,familyId:f.family.id,optionKey:'bag',optionLabel:'Bag',active:true}});
 const unit=await db.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 f.listing=await db.supplierListing.create({data:{supplierId:f.s.id,productId:f.product.id,sku:k(),unitCode:unit.code,unitPrice:'100',packSize:'2',status:'APPROVED',active:true,publishedAt:new Date(Date.now()-1000)}});
 await approveProductPhoto(db,f.product.id);
 f.city=await db.city.create({data:{code:'CI'+k().slice(0,8),name:'Availability city',stateCode:'TG',countryCode:'IN',active:true}});
 f.area=await db.serviceArea.create({data:{cityId:f.city.id,name:'Coverage',postalCodes:['500001'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:f.s.id,areaId:f.area.id,active:true}});
 f.rate=await db.supplierDeliveryRate.create({data:{supplierId:f.s.id,areaId:f.area.id,active:true,effectiveFrom:new Date(Date.now()-1000)}});
 const address=(userId,postalCode)=>db.address.create({data:{userId,cityId:f.city.id,label:'Site',recipientName:'Test',phoneE164:'+919876543210',line1:'Test',locality:'Site',postalCode}});
 f.address=await address(f.customer.id,'500001');f.outside=await address(f.customer.id,'500009');f.foreign=await address(f.other.id,'500001');
 f.warehouse=await db.warehouse.create({data:{supplierId:f.s.id,code:k(),name:'Warehouse',active:true}});
 f.revision=0;
});
test('unknown stock and schedule stay unverified; address ownership and quantity enforced',async()=>{
 assert.equal((await api.get(path(f.listing.id,f.address.id))).status,401);
 assert.equal((await get('customer',f.foreign.id)).status,404);
 assert.equal((await get('other',f.address.id)).status,404);
 assert.equal((await get('customer',f.address.id,'1.5')).status,422);
 const result=await get('customer');assert.equal(result.status,200,JSON.stringify(result.body));const d=result.body.data;
 assert.equal(d.status,'UNVERIFIED');assert.equal(d.serviceability,'SERVICEABLE');assert.equal(d.stockStatus,'UNVERIFIED');assert.equal(d.storeStatus,'UNVERIFIED');assert.equal(d.eta,null);
});
test('separate out-of-stock, store closed and nonserviceable reasons; address/quantity rechecked',async()=>{
 f.balance=await db.inventoryBalance.create({data:{listingId:f.listing.id,warehouseId:f.warehouse.id,onHandQty:'0',reservedQty:'0'}});
 await schedule(all([]));
 const outside=(await get('customer',f.outside.id)).body.data;assert.equal(outside.status,'NOT_SERVICEABLE');assert.deepEqual(outside.reasons,['NOT_SERVICEABLE','OUT_OF_STOCK','STORE_CLOSED']);assert.equal(outside.eta,null);
 const zero=(await get('customer')).body.data;assert.equal(zero.status,'OUT_OF_STOCK');assert.equal(zero.storeStatus,'CLOSED');
 await db.inventoryBalance.update({where:{id:f.balance.id},data:{onHandQty:'5'}});
 const closed=(await get('customer')).body.data;assert.equal(closed.status,'STORE_CLOSED');assert.equal(closed.stockStatus,'SUFFICIENT');assert.equal(closed.canAdd,false);
 assert.equal((await get('customer',f.address.id,'6')).body.data.status,'OUT_OF_STOCK');
});
test('open reviewed hours with draft override do not invent ETA; verified SLA alone is not dispatch capacity',async()=>{
 await schedule(all([[0,1440]]));await schedule(all([]),{},'DRAFT');
 const open=(await get('customer')).body.data;assert.equal(open.status,'ETA_UNKNOWN');assert.equal(open.storeStatus,'OPEN');assert.equal(open.etaReason,'NO_REVIEWED_SLA');assert.equal(open.eta,null);assert.equal(open.canAdd,true);assert.equal(open.requiresDeliveryConfirmation,true);assert.equal(open.minimumPaise,'0');assert.equal(open.deliveryFeePaise,'0');assert.equal(open.freeAbovePaise,null);
 const now=Date.now();const draft=await db.supplierOfferDeliverySla.create({data:{supplierId:f.s.id,listingId:f.listing.id,rateId:f.rate.id,revision:1,saleUnitCode:f.listing.unitCode,packSize:f.listing.packSize,maxQuantity:'2',dispatchMinMinutes:10,dispatchMaxMinutes:20,transitMinMinutes:10,transitMaxMinutes:30,validFrom:new Date(now-1000),validUntil:new Date(now+86400000)}});
 await db.supplierOfferDeliverySla.update({where:{id:draft.id},data:{reviewStatus:'APPROVED',reviewedByUserId:f.admin.id,reviewedAt:new Date(now-500)}});
 const matched=(await get('customer')).body.data;assert.equal(matched.status,'ETA_UNKNOWN');assert.equal(matched.etaReason,'CAPACITY_UNVERIFIED');assert.equal(matched.eta,null);
 const qty=(await get('customer',f.address.id,'3')).body.data;assert.equal(qty.etaReason,'SLA_QUANTITY_OR_UNIT_MISMATCH');assert.equal(qty.eta,null);
});
test('exact selected deal area is honored when approved coverage overlaps',async()=>{
 const overlap=await db.serviceArea.create({data:{cityId:f.city.id,name:'Overlap',postalCodes:['500001'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:f.s.id,areaId:overlap.id,active:true}});
 await db.supplierDeliveryRate.create({data:{supplierId:f.s.id,areaId:overlap.id,active:true,effectiveFrom:new Date(Date.now()-1000)}});
 const scoped=area=>api.get(path(f.listing.id,f.address.id)+'&areaId='+area).set('Authorization','Bearer customer');
 for(const area of [f.area.id,overlap.id]){
  const r=await scoped(area);assert.equal(r.status,200,JSON.stringify(r.body));assert.equal(r.body.data.areaId,area);assert.equal(r.body.data.canAdd,true);
 }
 const unavailable=await scoped(k());assert.equal(unavailable.body.data.canAdd,false);assert.equal(unavailable.body.data.serviceability,'NOT_SERVICEABLE');
 assert.equal((await scoped('invalid')).status,400);
 await db.serviceArea.update({where:{id:overlap.id},data:{active:false}});
});
test('nearby directory verifies saved address, coverage, stock and reviewed hours before pagination',async()=>{
 const endpoint=(address,extra='')=>'/api/v2/me/catalog/nearby-suppliers?addressId='+address+extra;
 const list=(address,actor='customer',extra='')=>api.get(endpoint(address,extra)).set('Authorization','Bearer '+actor);
 assert.equal((await api.get(endpoint(f.address.id))).status,401);
 assert.equal((await list(f.foreign.id)).status,404);
 assert.deepEqual((await list(f.outside.id)).body.data.items,[]);
 const result=await list(f.address.id);
 assert.equal(result.status,200,JSON.stringify(result.body));
 const row=result.body.data.items.find(x=>x.id===f.s.id);
 assert(row);assert.equal(row.storeStatus,'OPEN');assert.equal(row.stockStatus,'SUFFICIENT');
 assert.equal(row.serviceability,'SERVICEABLE');assert.equal(row.distanceKm,null);assert.equal(row.eta,null);
 assert.equal(row.legalName,undefined);assert.equal(row.areaId,f.area.id);
 assert.deepEqual((await list(f.address.id,'customer','&search=NoSuchSupplier')).body.data.items,[]);
 assert.deepEqual((await list(f.address.id,'customer','&categoryId='+k())).body.data.items,[]);
 const areas=await api.get('/api/v2/me/addresses/'+f.address.id+'/areas').set('Authorization','Bearer customer');
 assert.equal(areas.status,200);assert(areas.body.data.some(x=>x.id===f.area.id)); // complete area array, not a cursor page
 await schedule(all([]));
 const closed=(await list(f.address.id)).body.data.items.find(x=>x.id===f.s.id);
 assert.equal(closed,undefined,'closed supplier must not be nearby-serviceable');
 await schedule(all([[0,1440]]));
 await db.supplier.update({where:{id:f.s.id},data:{suspendedAt:new Date()}});
 assert(!(await list(f.address.id)).body.data.items.some(x=>x.id===f.s.id));
 await db.supplier.update({where:{id:f.s.id},data:{suspendedAt:null}});
 await db.supplierDeliveryRate.update({where:{id:f.rate.id},data:{active:false}});
 assert(!(await list(f.address.id)).body.data.items.some(x=>x.id===f.s.id));
 await db.supplierDeliveryRate.update({where:{id:f.rate.id},data:{active:true}});
});
test('inactive and suspended offers are hidden, not returned with false stock',async()=>{
 await db.supplier.update({where:{id:f.s.id},data:{suspendedAt:new Date()}});
 assert.equal((await get('customer')).status,404);
 await db.supplier.update({where:{id:f.s.id},data:{suspendedAt:null}});
 await db.productFamily.update({where:{id:f.family.id},data:{active:false}});
 assert.equal((await get('customer')).status,404);
 await db.productFamily.update({where:{id:f.family.id},data:{active:true}});
 await db.category.update({where:{id:f.category.id},data:{active:false}});
 assert.equal((await get('customer')).status,404);
});
