'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),{randomUUID}=require('node:crypto'),request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21'),{createV21App}=require('../dist/app'),{InMemoryTestLimiter}=require('../dist/rateLimit'),{ApiError}=require('../dist/errors'),{featuredFeed}=require('../dist/featured');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();test.after(()=>db.$disconnect());const k=()=>randomUUID(),tokens={},f={};
const api=request(createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid token');return {subject:tokens[token],sessionId:'sess_featured_test'};}}}));
const admin='/api/v2/admin/home/featured',home='/api/v2/me/home/featured';
const req=(method,url,who,body)=>{const r=api[method](url);if(who)r.set('Authorization','Bearer '+who);return body===undefined?r:r.send(body);};
const path=(area=f.area.id,address=f.address.id)=>home+'?areaId='+area+'&addressId='+address;
const read=async(url=path())=>{const r=await req('get',url,'customer');assert.equal(r.status,200,JSON.stringify(r.body));return r.body.data;};
const iso=ms=>new Date(ms).toISOString();
async function draft(p,order,extra={},who='owner'){const r=await req('post',admin,who,{productId:p.id,areaId:f.area.id,displayOrder:order,...extra});assert.equal(r.status,201,JSON.stringify(r.body));return r.body.data;}
async function patch(row,changes,who='operations'){const r=await req('patch',admin+'/'+row.id,who,{expectedUpdatedAt:row.updatedAt,...changes});assert.equal(r.status,200,JSON.stringify(r.body));return r.body.data;}
async function supplier(name,area){
 const s=await db.supplier.create({data:{slug:k(),legalName:name,displayName:name,approval:'APPROVED'}});
 const warehouse=await db.warehouse.create({data:{supplierId:s.id,code:k(),name:'Warehouse',active:true}});
 const coverage=await db.supplierServiceArea.create({data:{supplierId:s.id,areaId:area.id,active:true}});
 const rate=await db.supplierDeliveryRate.create({data:{supplierId:s.id,areaId:area.id,active:true,effectiveFrom:new Date(Date.now()-60000)}});
 await schedule(s,false);
 return {s,warehouse,coverage,rate};
}
async function schedule(s,closed){
 const prior=await db.supplierOperatingSchedule.findFirst({where:{supplierId:s.id},orderBy:{revision:'desc'}});
 const draft=await db.supplierOperatingSchedule.create({data:{supplierId:s.id,revision:(prior?.revision??0)+1,timezone:'Asia/Kolkata',weeklyHours:Array.from({length:7},()=>closed?[]:[[0,1440]]),exceptions:{}}});
 const at=new Date(Math.max(Date.now()-1000,(prior?.effectiveFrom?.getTime()??0)+1));return db.supplierOperatingSchedule.update({where:{id:draft.id},data:{reviewStatus:'APPROVED',reviewedByUserId:f.operations.id,reviewedAt:at,effectiveFrom:at}});
}
async function listing(s,p,price,qty='20',extra={}){
 const l=await db.supplierListing.create({data:{supplierId:s.s.id,productId:p.id,sku:k(),unitCode:f.unit.code,unitPrice:price,minOrderQty:'2',active:true,status:'APPROVED',publishedAt:new Date(Date.now()-60000),...extra}});
 const b=await db.inventoryBalance.create({data:{listingId:l.id,warehouseId:s.warehouse.id,onHandQty:qty}});
 return {l,b};
}
test('featured fixtures: selected area, owned address, physical options, approved and ineligible offers',async()=>{
 for(const role of ['owner','operations','catalog','auditor','customer','other','seller','revoked']){
  const user=await db.user.create({data:{clerkUserId:'user_'+k().replaceAll('-',''),displayName:role}});tokens[role]=user.clerkUserId;f[role]=user;
  if(['owner','operations','catalog','auditor','revoked'].includes(role))await db.adminMembership.create({data:{userId:user.id,role:role==='revoked'?'OPERATIONS':role.toUpperCase(),active:role!=='revoked',...(role==='revoked'?{revokedAt:new Date()}: {})}});
 }
 f.city=await db.city.create({data:{code:'CI'+k().slice(0,8),name:'Featured city',stateCode:'TG',countryCode:'IN',active:true}});
 f.area=await db.serviceArea.create({data:{cityId:f.city.id,name:'Selected',postalCodes:['500001'],active:true}});
 f.otherArea=await db.serviceArea.create({data:{cityId:f.city.id,name:'Other',postalCodes:['500001'],active:true}});
 f.geo=await db.serviceArea.create({data:{cityId:f.city.id,name:'Geo',postalCodes:['500001'],active:true,centerLat:'17.3850000',centerLng:'78.4867000',radiusKm:'4.00'}});
 const address=(u,postalCode,extra={})=>db.address.create({data:{userId:u.id,cityId:f.city.id,label:'Site',recipientName:'Test',phoneE164:'+919876543210',line1:'Test',locality:'Site',postalCode,...extra}});
 f.address=await address(f.customer,'500001');f.outside=await address(f.customer,'500009');f.foreign=await address(f.other,'500001');
 const gps={gpsAccuracyM:'20',gpsCapturedAt:new Date(),gpsConsentAt:new Date()};f.near=await address(f.customer,'500001',{latitude:'17.3850000',longitude:'78.4867000',...gps});f.far=await address(f.customer,'500001',{latitude:'18.3850000',longitude:'78.4867000',...gps});
 f.root=await db.category.create({data:{slug:k(),name:'Featured parent',active:true}});
 f.category=await db.category.create({data:{slug:k(),name:'Featured leaf',active:true,parentId:f.root.id}});
 f.brand=await db.brand.create({data:{slug:k(),name:'Fixture brand'}});
 f.family=await db.productFamily.create({data:{code:k(),name:'Blocks',categoryId:f.category.id,brandId:f.brand.id,active:true}});
 const product=(name,extra={})=>db.product.create({data:{code:k(),name,categoryId:f.category.id,brandId:f.brand.id,active:true,...extra}});
 f.a=await product('Block 4',{familyId:f.family.id,optionKey:'4',optionLabel:'4 inch'});
 f.variant=await product('Block 6',{familyId:f.family.id,optionKey:'6',optionLabel:'6 inch'});
 f.b=await product('Cement');f.c=await product('Sand');f.noStock=await product('No stock');
 f.unit=await db.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 f.s1=await supplier('Eligible',f.area);f.s2=await supplier('Other area',f.otherArea);f.s3=await supplier('Alternate',f.area);f.sg=await supplier('Geo supplier',f.geo);
 await db.supplierMember.create({data:{supplierId:f.s1.s.id,userId:f.seller.id,role:'OWNER',active:true}});
 f.a1=await listing(f.s1,f.a,'50');f.a2=await listing(f.s2,f.a,'1');f.a3=await listing(f.s3,f.a,'40','1');
 f.variant1=await listing(f.s1,f.variant,'60');f.b1=await listing(f.s1,f.b,'100');f.c1=await listing(f.s1,f.c,'200');
 f.none=await listing(f.s1,f.noStock,'10','1');
 f.geoOffer=await listing(f.sg,f.c,'70');
 await listing(f.s1,f.a,'2','20',{status:'PENDING',active:false,publishedAt:null});
 await listing(await supplier('Future area',f.area),f.a,'3','20',{publishedAt:new Date(Date.now()+86400000)});
 f.photo=await db.catalogImage.create({data:{mimeType:'image/png',bytes:Buffer.from([137,80,78,71]),reviewStatus:'APPROVED',decodeVerifiedAt:new Date()}});
 await db.productGalleryImage.create({data:{productId:f.a.id,imageId:f.photo.id,position:0}});
 for(const p of [f.variant,f.b,f.c,f.noStock])await approveProductPhoto(db,p.id);
});
test('featured starts clean, admin permissions and validation are enforced; drafts never leak',async()=>{
 assert.deepEqual((await read()).items,[]);
 assert.equal((await req('get',path(),null)).status,401);
 assert.equal((await req('get',path(f.area.id,f.foreign.id),'customer')).status,404);
 assert.equal((await req('get',home+'?areaId='+f.area.id,'customer')).status,400);
 const body={productId:f.a.id,areaId:f.area.id,displayOrder:2};
 for(const who of ['catalog','auditor','customer','seller','revoked']){
  assert.equal((await req('get',admin,who)).status,403);
  assert.equal((await req('post',admin,who,body)).status,403);
 }
 assert.equal((await req('post',admin,null,body)).status,401);
 assert.equal((await req('post',admin,'owner',{...body,active:true})).status,400);
 assert.equal((await req('post',admin,'owner',{...body,displayOrder:-1})).status,400);
 assert.equal((await req('post',admin,'owner',{...body,startsAt:'2026-02-30T00:00:00Z'})).status,400);
 f.pa=await draft(f.a,2);f.pb=await draft(f.b,1);f.pn=await draft(f.noStock,0);
 assert.equal(f.pa.active,false);assert.deepEqual((await read()).items,[]);
 for(const who of ['catalog','auditor','customer','seller','revoked'])assert.equal((await req('patch',admin+'/'+f.pa.id,who,{expectedUpdatedAt:f.pa.updatedAt,active:true})).status,403);
 f.pa=await patch(f.pa,{active:true});f.pb=await patch(f.pb,{active:true});f.pn=await patch(f.pn,{active:true});
 assert.equal(f.pa.reviewedByUserId,f.operations.id);
 const r=await req('get',admin,'owner');assert.equal(r.status,200);assert(r.body.data.items.some(x=>x.id===f.pa.id));
});
test('ordered feed returns only real eligible offers, physical option count, common card and same pagination',async()=>{
 let d=await read();assert.deepEqual(d.items.map(x=>x.id),[f.b.id,f.a.id]);
 const a=d.items[1];assert.equal(a.fromPrice,'50');assert.equal(a.fromListingId,f.a1.l.id);assert.equal(a.optionCount,2);assert.equal(a.supplierCount,1);assert.equal(a.offerCount,1);
 assert.deepEqual(a.eligibleOffers.map(x=>x.listingId),[f.a1.l.id]);assert.equal(a.imageUrl,'/api/v2/catalog/images/'+f.photo.id);assert.equal(a.brand.name,'Fixture brand');
 assert.equal(a.requiresOfferSelection,true);assert.equal(a.canAdd,false);assert.equal(a.eta,null);assert.equal(a.requiresDeliveryConfirmation,true);
 const first=await read(path()+'&limit=1');assert.equal(first.items[0].id,f.b.id);assert(first.nextCursor);
 const second=await read(path()+'&limit=1&cursor='+first.nextCursor);assert.equal(second.items[0].id,f.a.id);assert.equal(second.nextCursor,null);
 assert.equal((await req('get',path(f.otherArea.id)+'&cursor='+first.nextCursor,'customer')).status,400);
 assert.deepEqual((await read(path(f.area.id,f.outside.id))).items,[]);
 const old=f.pa;f.pa=await patch(f.pa,{displayOrder:0});assert.deepEqual((await read()).items.map(x=>x.id),[f.a.id,f.b.id]);
 assert.equal((await req('patch',admin+'/'+old.id,'owner',{expectedUpdatedAt:old.updatedAt,displayOrder:8})).status,409);
 const dupe=await draft(f.a,7);assert.equal((await req('patch',admin+'/'+dupe.id,'operations',{expectedUpdatedAt:dupe.updatedAt,active:true})).status,409);
 assert.equal(await db.auditEvent.count({where:{entityId:f.pa.id,entityType:'HomeFeaturedPlacement'}}),3);
});
test('global/scoped placement deduplication, exact schedule start inclusive and end exclusive',async()=>{
 const start=Date.now()+60000,end=start+60000;
 let pc=await draft(f.c,3,{areaId:null,startsAt:iso(start),endsAt:iso(end)});pc=await patch(pc,{active:true});
 const at=ms=>featuredFeed(db,f.customer.id,f.area.id,f.address.id,undefined,50,new Date(ms));
 assert(!(await at(start-1)).items.some(x=>x.id===f.c.id));
 assert((await at(start)).items.some(x=>x.id===f.c.id));
 assert((await at(end-1)).items.some(x=>x.id===f.c.id));
 assert(!(await at(end)).items.some(x=>x.id===f.c.id));
 let local=await draft(f.c,0,{startsAt:iso(start),endsAt:iso(end)});local=await patch(local,{active:true});
 const rows=(await at(start)).items.filter(x=>x.id===f.c.id);assert.equal(rows.length,1);assert.equal(rows[0].placementId,local.id);
 assert.equal((await req('patch',admin+'/'+local.id,'operations',{expectedUpdatedAt:local.updatedAt,endsAt:iso(start)})).status,400);
 // PIN match alone cannot establish geographic serviceability.
 assert.deepEqual((await featuredFeed(db,f.customer.id,f.geo.id,f.address.id,undefined,50,new Date(start))).items,[]);
 assert.deepEqual((await featuredFeed(db,f.customer.id,f.geo.id,f.far.id,undefined,50,new Date(start))).items,[]);
 assert((await featuredFeed(db,f.customer.id,f.geo.id,f.near.id,undefined,50,new Date(start))).items.some(x=>x.id===f.c.id));
});
test('quote-only freight excluded before pagination, price, Add and all eligible counts',async()=>{
 const freight=await supplier('Freight quote only',f.area);
 await db.supplierDeliveryRate.update({where:{id:freight.rate.id},data:{perKmPaise:100n}});
 const product=await db.product.create({data:{code:k(),name:'Quote-only gravel',categoryId:f.category.id,active:true}});
 const variant=await db.product.create({data:{code:k(),name:'Quote-only block 8',categoryId:f.category.id,brandId:f.brand.id,familyId:f.family.id,optionKey:'8',optionLabel:'8 inch',active:true}});
 const quote=await listing(freight,product,'5'),cheap=await listing(freight,f.b,'1'),cheapFamily=await listing(freight,f.a,'2');
 await listing(freight,variant,'3');
 let placement=await draft(product,0);placement=await patch(placement,{active:true});
 let variantPlacement=await draft(variant,0);variantPlacement=await patch(variantPlacement,{active:true});
 const data=await read();assert.deepEqual(data.items.map(x=>x.id),[f.a.id,f.b.id]);
 const b=data.items.find(x=>x.id===f.b.id),a=data.items.find(x=>x.id===f.a.id);
 assert.equal(b.fromPrice,'100');assert.equal(b.fromListingId,f.b1.l.id);assert.equal(b.offerCount,1);assert.equal(b.supplierCount,1);assert.equal(b.optionCount,1);assert.equal(b.canAdd,true);assert.equal(b.requiresOfferSelection,false);
 assert.deepEqual(b.eligibleOffers.map(x=>x.listingId),[f.b1.l.id]);assert.equal(b.eligibleOffers[0].deliveryMode,'FLAT');assert.equal(b.eligibleOffers[0].unitPrice,'100');
 assert.equal(a.fromPrice,'50');assert.equal(a.fromListingId,f.a1.l.id);assert.equal(a.offerCount,1);assert.equal(a.supplierCount,1);assert.equal(a.optionCount,2);
 assert.deepEqual(a.eligibleOffers.map(x=>x.listingId),[f.a1.l.id]);
 assert(!data.items.some(x=>[product.id,variant.id].includes(x.id)));
 const first=await read(path()+'&limit=1');assert.equal(first.items.length,1);assert.equal(first.items[0].id,f.a.id);assert(first.nextCursor);
 const next=await read(path()+'&limit=1&cursor='+first.nextCursor);assert.equal(next.items.length,1);assert.equal(next.items[0].id,f.b.id);assert.equal(next.nextCursor,null);
 // If the only direct-order rate disappears, an otherwise stocked quote
 // offer must not keep a placement visible or leak into the count.
 await db.supplierDeliveryRate.update({where:{id:f.s1.rate.id},data:{perKmPaise:100n}});
 assert.deepEqual((await read()).items,[]);
 await db.supplierDeliveryRate.update({where:{id:f.s1.rate.id},data:{perKmPaise:0n}});
 assert.deepEqual((await read()).items.map(x=>x.id),[f.a.id,f.b.id]);
 // Restore fixture state without deleting placement history.
 await patch(placement,{active:false});await patch(variantPlacement,{active:false});
});
test('feed rechecks stock/reservations, supplier approval and suspension, coverage/rate/hours and catalog visibility',async()=>{
 const a=async()=>(await read()).items.find(x=>x.id===f.a.id);
 await db.inventoryBalance.update({where:{id:f.a1.b.id},data:{reservedQty:'19'}});assert.equal(await a(),undefined);
 await db.inventoryBalance.update({where:{id:f.a3.b.id},data:{onHandQty:'5'}});assert.equal((await a()).fromPrice,'40');assert.equal((await a()).fromListingId,f.a3.l.id);
 await db.supplier.update({where:{id:f.s3.s.id},data:{suspendedAt:new Date()}});assert.equal(await a(),undefined);
 await db.inventoryBalance.update({where:{id:f.a1.b.id},data:{reservedQty:'0'}});assert.equal((await a()).fromPrice,'50');
 await db.supplierServiceArea.update({where:{supplierId_areaId:{supplierId:f.s1.s.id,areaId:f.area.id}},data:{active:false}});assert.equal(await a(),undefined);
 await db.supplierServiceArea.update({where:{supplierId_areaId:{supplierId:f.s1.s.id,areaId:f.area.id}},data:{active:true}});
 await db.supplierDeliveryRate.update({where:{id:f.s1.rate.id},data:{active:false}});assert.equal(await a(),undefined);
 await db.supplierDeliveryRate.update({where:{id:f.s1.rate.id},data:{active:true}});
 await schedule(f.s1.s,true);assert.equal(await a(),undefined);
 await schedule(f.s1.s,false);assert((await a()));
 await db.warehouse.update({where:{id:f.s1.warehouse.id},data:{active:false}});assert.equal(await a(),undefined);
 await db.warehouse.update({where:{id:f.s1.warehouse.id},data:{active:true}});
 await db.productFamily.update({where:{id:f.family.id},data:{active:false}});assert.equal(await a(),undefined);
 await db.productFamily.update({where:{id:f.family.id},data:{active:true}});
 await db.category.update({where:{id:f.root.id},data:{active:false}});assert.deepEqual((await read()).items,[]);
 f.pa=await patch(f.pa,{active:false}); // stale hidden product can still be disabled
 await db.category.update({where:{id:f.root.id},data:{active:true}});
 f.pb=await patch(f.pb,{active:false});assert.deepEqual((await read()).items,[]);assert.equal((await read()).nextCursor,null);
});
