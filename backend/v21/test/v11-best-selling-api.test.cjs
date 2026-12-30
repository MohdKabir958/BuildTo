'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),{randomUUID}=require('node:crypto'),request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21'),{createV21App}=require('../dist/app'),{InMemoryTestLimiter}=require('../dist/rateLimit'),{ApiError}=require('../dist/errors'),{bestSellingFeed}=require('../dist/best-selling');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();test.after(()=>db.$disconnect());const k=()=>randomUUID(),tokens={},f={};
const api=request(createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid token');return {subject:tokens[token],sessionId:'sess_featured_test'};}}}));
const admin='/api/v2/admin/home/featured',home='/api/v2/me/home/best-selling';
const req=(method,url,who,body,idem)=>{const r=api[method](url);if(who)r.set('Authorization','Bearer '+who);if(idem)r.set('Idempotency-Key',idem);return body===undefined?r:r.send(body);};
const path=(area=f.area.id,address=f.address.id)=>home+'?areaId='+area+'&addressId='+address;
const read=async(url=path())=>{const r=await req('get',url,'customer');assert.equal(r.status,200,JSON.stringify(r.body));return r.body.data;};
const iso=ms=>new Date(ms).toISOString();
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

const DAY=86400000,now=Date.now(),from=now-30*DAY,at=ms=>new Date(ms),recent=now-DAY,older=now-2*DAY;
const rank=async(t=Date.now(),limit=50,cursor,area=f.area.id,address=f.address.id)=>bestSellingFeed(db,f.customer.id,address,area,cursor,limit,at(t));
async function parent(){
 return db.purchaseOrder.create({data:{customerId:f.customer.id,publicNumber:'BS-'+k(),clientRequestId:k(),placedAt:at(from-10*DAY),addressSnapshot:{city:'Fixture'},subtotalPaise:100000n,totalPaise:100000n}});
}
async function child(p,s,status='DELIVERED'){
 return db.supplierOrder.create({data:{purchaseOrderId:p.id,supplierId:s.s.id,status,subtotalPaise:50000n,totalPaise:50000n}});
}
async function line(c,l,qty='4'){
 return db.supplierOrderItem.create({data:{supplierOrderId:c.id,listingId:l?.id??null,skuSnapshot:l?.sku??'RFQ',nameSnapshot:'Snapshot only',unitCode:f.unit.code,quantity:qty,packSizeSnapshot:'1',unitPrice:'50',taxRateBps:0,taxablePaise:20000n,taxPaise:0n,lineTotalPaise:20000n}});
}
async function shipment(c,li,date,qty='2',delivered=qty,status='DELIVERED',returned='0',verified=true){
 const s=await db.shipment.create({data:{supplierOrderId:c.id,supplierId:c.supplierId,shipmentNumber:'BS-'+k(),status,createdAt:at(date-60000),deliveredAt:at(date),
 ...(verified?{handoverMethod:'APPROVED_EXCEPTION',exceptionApprovedById:f.operations.id,exceptionApprovedAt:at(date-1),exceptionReason:'Independent fixture handover confirmed'}:{})}});
 await db.shipmentItem.create({data:{shipmentId:s.id,supplierOrderItemId:li.id,quantity:qty,deliveredQty:delivered,rejectedQty:String(Number(qty)-Number(delivered)),returnedQty:returned}});
 return s;
}
async function sale(offer,date,opts={}){
 const p=await parent(),c=await child(p,offer.s,opts.childStatus??'DELIVERED'),li=await line(c,offer.l,opts.qty??'4');
 if(date!==null)await shipment(c,li,date,opts.shipQty??'2',opts.delivered??opts.shipQty??'2',opts.shipStatus??'DELIVERED',opts.returned??'0',opts.verified??true);
 return {p,c,li};
}
async function receive(s,qty,decision='APPROVE',receipt=true){
 const ret=await req('post','/api/v2/orders/'+s.p.id+'/returns','customer',{supplierOrderId:s.c.id,reason:'Material damaged after verified handover',items:[{orderItemId:s.li.id,quantity:qty}]},k());
 assert.equal(ret.status,201,JSON.stringify(ret.body));const id=ret.body.data.id;
 if(decision){const review=await req('post','/api/v2/admin/returns/'+id+'/review','operations',{decision,note:'Verified return claim evidence and quantities'});assert.equal(review.status,200,JSON.stringify(review.body));}
 if(receipt){const r=await req('post','/api/v2/suppliers/'+s.c.supplierId+'/returns/'+id+'/receive','seller',{lines:[{orderItemId:s.li.id,receivedQuantity:qty,condition:'Damaged material inspected'}]});assert.equal(r.status,200,JSON.stringify(r.body));}
 return id;
}
test('best selling fixtures isolate chosen saved address and use exact physical options',async()=>{
 for(const role of ['operations','customer','other','seller']){
  const u=await db.user.create({data:{clerkUserId:'user_'+k().replaceAll('-',''),displayName:role}});tokens[role]=u.clerkUserId;f[role]=u;
 }
 await db.adminMembership.create({data:{userId:f.operations.id,role:'OPERATIONS',active:true}});
 f.city=await db.city.create({data:{code:'CI'+k().slice(0,8),name:'Rank city',stateCode:'TG',countryCode:'IN',active:true}});
 f.area=await db.serviceArea.create({data:{cityId:f.city.id,name:'Selected',postalCodes:['500001'],active:true}});
 f.otherArea=await db.serviceArea.create({data:{cityId:f.city.id,name:'Other',postalCodes:['500002'],active:true}});
 const addr=(user,postalCode)=>db.address.create({data:{userId:user.id,cityId:f.city.id,label:'Site',recipientName:'Test',phoneE164:'+919876543210',line1:'Test',locality:'Site',postalCode}});
 f.address=await addr(f.customer,'500001');f.outside=await addr(f.customer,'500009');f.foreign=await addr(f.other,'500001');
 f.root=await db.category.create({data:{slug:k(),name:'Rank parent',active:true}});
 f.category=await db.category.create({data:{slug:k(),name:'Rank leaf',active:true,parentId:f.root.id}});
 f.family=await db.productFamily.create({data:{code:k(),name:'Blocks',categoryId:f.category.id,active:true}});
 const product=(name,extra={})=>db.product.create({data:{code:k(),name,categoryId:f.category.id,active:true,...extra}});
 f.a=await product('4 inch block',{familyId:f.family.id,optionKey:'4',optionLabel:'4 inch'});
 f.b=await product('6 inch block',{familyId:f.family.id,optionKey:'6',optionLabel:'6 inch'});
 f.c=await product('Cement');f.d=await product('Sand');f.e=await product('No qualifying sale');f.hidden=await product('Unavailable popular item');
 for(const p of [f.a,f.b,f.c,f.d,f.e,f.hidden])await approveProductPhoto(db,p.id);
 f.unit=await db.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 f.s1=await supplier('Seller one',f.area);f.s2=await supplier('Seller two',f.area);f.s3=await supplier('Different area',f.otherArea);
 await db.supplierMember.create({data:{supplierId:f.s1.s.id,userId:f.seller.id,role:'FULFILLMENT',active:true}});
 for(const [key,p,s,price,stock] of [['a1',f.a,f.s1,'50','20'],['a2',f.a,f.s2,'40','20'],['aOther',f.a,f.s3,'1','20'],['b1',f.b,f.s1,'60','20'],['c1',f.c,f.s1,'100','20'],['d1',f.d,f.s1,'200','20'],['e1',f.e,f.s1,'90','20'],['hidden1',f.hidden,f.s3,'10','20']]){
  f[key]={...await listing(s,p,price,stock),s};
 }
 assert.deepEqual((await read()).items,[]);
 assert.equal((await req('get',path(),null)).status,401);
 assert.equal((await req('get',path(f.area.id,f.foreign.id),'customer')).status,404);
 assert.deepEqual((await read(path(f.area.id,f.outside.id))).items,[]);
});
test('distinct purchase orders, duplicate lines, split suppliers, accepted partial handover and actual delivery timestamps',async()=>{
 const p=await parent(),c=await child(p,f.s1,'PARTIALLY_DELIVERED'),other=await child(p,f.s2,'DELIVERED');
 const l1=await line(c,f.a1.l),l2=await line(c,f.a1.l),l3=await line(other,f.a2.l);
 await shipment(c,l1,older,'2');await shipment(c,l1,recent,'2');await shipment(c,l2,recent,'2');
 await shipment(other,l3,recent,'2');
 const partial=await sale(f.a1,recent,{childStatus:'PARTIALLY_DELIVERED',shipQty:'4',delivered:'1',shipStatus:'PARTIALLY_DELIVERED'});
 await sale(f.b1,recent);await sale(f.b1,recent);
 await sale(f.c1,recent);await sale(f.d1,recent);
 // A popular product with no orderable supplier at the chosen address.
 for(let i=0;i<4;i++)await sale(f.hidden1,recent);
 await sale(f.e1,from-1);await sale(f.e1,now+DAY);
 await sale(f.e1,null); // status alone is not evidence
 await sale(f.e1,recent,{shipStatus:'DISPATCHED',delivered:'0',verified:false});
 await sale(f.e1,recent,{shipStatus:'PARTIALLY_DELIVERED',shipQty:'2',delivered:'1',verified:false});
 await sale(f.e1,recent,{childStatus:'CANCELLED'});
 const cancelled=await sale(f.e1,recent);await db.purchaseOrder.update({where:{id:cancelled.p.id},data:{status:'CANCELLED'}});
 const rfq=await parent(),rc=await child(rfq,f.s1);await shipment(rc,await line(rc,null),recent);
 const partialCancel=await sale(f.d1,older);
 await child(partialCancel.p,f.s2,'CANCELLED');
 assert.equal((await db.purchaseOrder.findUniqueOrThrow({where:{id:partialCancel.p.id}})).status,'PARTIALLY_CANCELLED');
 const data=await rank(Date.now());
 assert.equal(data.items.find(x=>x.id===f.d.id).deliveredOrderCount,2);
 assert.equal(data.items.find(x=>x.id===f.a.id).deliveredOrderCount,2);
 assert.equal(data.items.find(x=>x.id===f.b.id).deliveredOrderCount,2);
 assert.equal(data.items.find(x=>x.id===f.a.id).latestDeliveryAt,at(recent).toISOString());
 assert(!data.items.some(x=>[f.hidden.id,f.e.id].includes(x.id)));
 assert.equal(data.items.find(x=>x.id===f.a.id).fromPrice,'40');
 assert.equal(data.items.find(x=>x.id===f.a.id).supplierCount,2);
 assert.equal(data.items.find(x=>x.id===f.a.id).optionCount,2);
 f.partial=partial;
});
test('received returns subtract net quantity; pending approved rejected and cancelled claims do not',async()=>{
 const full=await sale(f.c1,recent),part=await sale(f.d1,recent);
 const initial=await read();assert.equal(initial.items.find(x=>x.id===f.c.id).deliveredOrderCount,2);
 const pending=await receive(full,'2',null,false);
 assert.equal((await read()).items.find(x=>x.id===f.c.id).deliveredOrderCount,2);
 const approval=await req('post','/api/v2/admin/returns/'+pending+'/review','operations',{decision:'APPROVE',note:'Verified full physical return claim'});assert.equal(approval.status,200,JSON.stringify(approval.body));
 assert.equal((await read()).items.find(x=>x.id===f.c.id).deliveredOrderCount,2);
 const rec=await req('post','/api/v2/suppliers/'+full.c.supplierId+'/returns/'+pending+'/receive','seller',{lines:[{orderItemId:full.li.id,receivedQuantity:'2',condition:'Damaged material inspected'}]});assert.equal(rec.status,200,JSON.stringify(rec.body));
 assert.equal((await read()).items.find(x=>x.id===f.c.id).deliveredOrderCount,1);
 await receive(part,'1');
 assert.equal((await read()).items.find(x=>x.id===f.d.id).deliveredOrderCount,3);
 const rejected=await receive(part,'1','REJECT',false);
 assert.equal((await read()).items.find(x=>x.id===f.d.id).deliveredOrderCount,3);
 const cancel=await receive(part,'1',null,false);
 assert.equal((await req('post','/api/v2/returns/'+cancel+'/cancel','customer',{})).status,200);
 assert.equal((await read()).items.find(x=>x.id===f.d.id).deliveredOrderCount,3);
 await receive(part,'1');assert.equal((await read()).items.find(x=>x.id===f.d.id).deliveredOrderCount,2);
 const physicallyReturned=await sale(f.c1,recent,{returned:'2'});
 assert.equal((await read()).items.find(x=>x.id===f.c.id).deliveredOrderCount,1);
 // A return of one duplicate line cannot remove a different retained line.
 const p=await parent(),c=await child(p,f.s1),one=await line(c,f.c1.l),two=await line(c,f.c1.l);
 await shipment(c,one,recent);await shipment(c,two,recent);await receive({p,c,li:one},'2');
 assert.equal((await read()).items.find(x=>x.id===f.c.id).deliveredOrderCount,2);
});
test('rolling boundary, latest qualifying delivery, stable ties and keyset pagination',async()=>{
 // Fixed clock sufficiently after fixture rate/publication timestamps.
 const t=Date.now(),cut=t-30*DAY;
 await sale(f.e1,cut-1);const boundary=await sale(f.e1,cut);
 const r=await rank(t);
 assert.equal(r.items.find(x=>x.id===f.e.id).deliveredOrderCount,1);
 assert(!((await rank(t+1)).items.some(x=>x.id===f.e.id)));
 const recentFull=await sale(f.c1,t-1000);await receive(recentFull,'2');
 const upper=await sale(f.e1,t);assert.equal((await rank(t)).items.find(x=>x.id===f.e.id).deliveredOrderCount,2);assert.equal((await rank(t-1)).items.find(x=>x.id===f.e.id).deliveredOrderCount,2); // cut and cut-1; upper excluded
 await db.purchaseOrder.update({where:{id:upper.p.id},data:{status:'CANCELLED'}});
 const all=(await rank(t)).items;
 const expected=[...all].sort((a,b)=>b.deliveredOrderCount-a.deliveredOrderCount||b.latestDeliveryAt.localeCompare(a.latestDeliveryAt)||a.id.localeCompare(b.id));
 assert.deepEqual(all.map(x=>x.id),expected.map(x=>x.id));
 const c=all.find(x=>x.id===f.c.id);assert.equal(c.latestDeliveryAt,at(recent).toISOString());
 const paged=[];let cursor;
 do{const page=await rank(t,1,cursor);paged.push(...page.items.map(x=>x.id));cursor=page.nextCursor??undefined;}while(cursor);
 assert.deepEqual(paged,all.map(x=>x.id));
 const first=await read(path()+'&limit=1');if(first.nextCursor)assert.equal((await req('get',path(f.otherArea.id)+'&cursor='+first.nextCursor,'customer')).status,400);
});
test('current address eligibility before pagination, price and supplier count; no paid placement or empty fallback',async()=>{
 const before=await read();assert(before.items.length>=4);
 await db.supplierDeliveryRate.update({where:{id:f.s2.rate.id},data:{perKmPaise:100n}});
 const a=(await read()).items.find(x=>x.id===f.a.id);assert.equal(a.fromPrice,'50');assert.equal(a.supplierCount,1);
 await db.inventoryBalance.update({where:{id:f.a1.b.id},data:{onHandQty:'1'}});
 assert(!(await read()).items.some(x=>x.id===f.a.id));
 const page=await read(path()+'&limit=1');assert.equal(page.items.length,1);assert.notEqual(page.items[0].id,f.a.id);
 await db.inventoryBalance.update({where:{id:f.a1.b.id},data:{onHandQty:'20'}});
 await schedule(f.s1.s,true);assert.deepEqual((await read()).items,[]);
 await schedule(f.s1.s,false);
 await db.productFamily.update({where:{id:f.family.id},data:{active:false}});
 assert(!(await read()).items.some(x=>[f.a.id,f.b.id].includes(x.id)));
 await db.productFamily.update({where:{id:f.family.id},data:{active:true}});
 await db.supplier.update({where:{id:f.s1.s.id},data:{suspendedAt:new Date()}});
 assert.deepEqual((await read()).items,[]);
 await db.supplier.update({where:{id:f.s1.s.id},data:{suspendedAt:null}});
 await db.category.update({where:{id:f.root.id},data:{active:false}});assert.deepEqual((await read()).items,[]);
 await db.category.update({where:{id:f.root.id},data:{active:true}});
 const featured=await db.homeFeaturedPlacement.create({data:{productId:f.e.id,displayOrder:0}});
 await db.homeFeaturedPlacement.update({where:{id:featured.id},data:{active:true,reviewedByUserId:f.operations.id,reviewedAt:new Date()}});
 const unsold=await db.product.create({data:{code:k(),name:'Paid placement only',categoryId:f.category.id,active:true}});
 await approveProductPhoto(db,unsold.id);await listing(f.s1,unsold,'80');
 const paid=await db.homeFeaturedPlacement.create({data:{productId:unsold.id,displayOrder:0}});
 await db.homeFeaturedPlacement.update({where:{id:paid.id},data:{active:true,reviewedByUserId:f.operations.id,reviewedAt:new Date()}});
 assert(!(await read()).items.some(x=>x.id===unsold.id));
 const empty=await read(path(f.area.id,f.outside.id));assert.deepEqual(empty.items,[]);assert.equal(empty.nextCursor,null);
});

test('admin ranking preview uses own saved address and operations authorization',async()=>{
 const address=await db.address.create({data:{userId:f.operations.id,cityId:f.city.id,label:'Admin preview',recipientName:'Test',phoneE164:'+919876543210',line1:'Test',locality:'Site',postalCode:'500001'}});
 const root='/api/v2/admin/home/best-selling',choices=await req('get',root+'/addresses','operations');assert.equal(choices.status,200);assert(choices.body.data.items.some(x=>x.id===address.id));assert(!choices.body.data.items.some(x=>x.id===f.address.id));
 assert.equal((await req('get',root+'/addresses','customer')).status,403);
 assert.equal((await req('get',root+'?addressId='+f.address.id,'operations')).status,404);
 const actual=await req('get',root+'?addressId='+address.id+'&areaId='+f.area.id,'operations');assert.equal(actual.status,200,JSON.stringify(actual.body));assert.equal(actual.body.data.windowDays,30);assert(Array.isArray(actual.body.data.items));
});
