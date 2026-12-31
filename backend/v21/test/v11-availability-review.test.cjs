'use strict';
const test=require('node:test');const assert=require('node:assert/strict');const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');const request=require('supertest');
const {createV21App}=require('../dist/app');const {InMemoryTestLimiter}=require('../dist/rateLimit');const {ApiError}=require('../dist/errors');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();test.after(()=>db.$disconnect());
const k=()=>randomUUID(),tokens={},f={};
const api=request(createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid token');return {subject:tokens[token],sessionId:'sess_review'};}}}));
const sp=(kind)=>'/api/v2/suppliers/'+f.s.id+'/availability/'+kind,ad=(kind,id)=>'/api/v2/admin/availability/'+kind+(id?'/'+id:'');
const req=(method,path,actor,body)=>{let r=api[method](path).set('Authorization','Bearer '+actor);return body===undefined?r:r.send(body);};
const hours={weeklyHours:Array.from({length:7},()=>[[540,780],[840,1080]]),exceptions:{'2027-01-01':[]}};
test('availability management fixtures',async()=>{
 for(const role of ['supplier','other','admin','dual','viewer']){const u=await db.user.create({data:{clerkUserId:'user_'+k().replaceAll('-',''),displayName:role}});tokens[role]=u.clerkUserId;f[role]=u;}
 f.s=await db.supplier.create({data:{slug:k(),legalName:'Supplier',displayName:'Supplier',approval:'APPROVED'}});
 for(const [u,role] of [['supplier','OWNER'],['dual','OWNER'],['viewer','VIEWER']])await db.supplierMember.create({data:{supplierId:f.s.id,userId:f[u].id,role,active:true}});
 for(const u of ['admin','dual'])await db.adminMembership.create({data:{userId:f[u].id,role:'OPERATIONS',active:true}});
 const c=await db.category.create({data:{slug:k(),name:'Test',active:true}}),p=await db.product.create({data:{code:k(),name:'Test',categoryId:c.id,active:true}});
 const unit=await db.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 f.listing=await db.supplierListing.create({data:{supplierId:f.s.id,productId:p.id,sku:k(),unitCode:unit.code,unitPrice:'100',packSize:'2',status:'APPROVED',active:true,publishedAt:new Date(Date.now()-1000)}});
 await approveProductPhoto(db,p.id);
 const city=await db.city.create({data:{code:'CI'+k().slice(0,8),name:'City',stateCode:'TG',countryCode:'IN',active:true}});
 const area=await db.serviceArea.create({data:{cityId:city.id,name:'Area',postalCodes:['500001'],active:true}});
 await db.supplierServiceArea.create({data:{supplierId:f.s.id,areaId:area.id,active:true}});
 f.rate=await db.supplierDeliveryRate.create({data:{supplierId:f.s.id,areaId:area.id,active:true,effectiveFrom:new Date(Date.now()-1000)}});
});
test('supplier schedule ownership, input validation and independent review',async()=>{
 assert.equal((await req('post',sp('schedules'),'other',hours)).status,404);
 assert.equal((await req('post',sp('schedules'),'viewer',hours)).status,403);
 assert.equal((await req('post',sp('schedules'),'supplier',{...hours,weeklyHours:Array.from({length:7},()=>[[600,700],[650,800]])})).status,400);
 const r=await req('post',sp('schedules'),'supplier',hours);assert.equal(r.status,201,JSON.stringify(r.body));f.schedule=r.body.data;assert.equal(f.schedule.reviewStatus,'DRAFT');
 assert.equal((await req('get',ad('schedules'),'supplier')).status,403);
 assert.equal((await req('get',ad('schedules'),'admin')).body.data.items.some(x=>x.id===f.schedule.id),true);
 assert.equal((await req('patch',ad('schedules',f.schedule.id),'dual',{decision:'APPROVED'})).status,403);
 const linkedPage=await req('get','/api/v2/admin/availability-review/schedules?status=DRAFT','dual');assert.equal(linkedPage.status,200);const linkedRow=linkedPage.body.data.items.find(x=>x.id===f.schedule.id);assert.equal(linkedRow.canApprove,false);assert.equal(linkedRow.canReject,false);assert.equal((await req('patch',ad('schedules',f.schedule.id),'dual',{decision:'REJECTED'})).status,403);
 const independentPage=await req('get','/api/v2/admin/availability-review/schedules?status=DRAFT','admin');assert.equal(independentPage.body.data.items.find(x=>x.id===f.schedule.id).canReject,true);
 const approval=await req('patch',ad('schedules',f.schedule.id),'admin',{decision:'APPROVED'});assert.equal(approval.status,200,JSON.stringify(approval.body));assert.equal(approval.body.data.reviewStatus,'APPROVED');
 assert.equal((await req('patch',ad('schedules',f.schedule.id),'admin',{decision:'REJECTED'})).status,409);
 const next=await req('post',sp('schedules'),'supplier',hours);assert.equal(next.status,201);assert.equal(next.body.data.revision,2);
 assert.equal((await req('patch',ad('schedules',next.body.data.id),'admin',{decision:'REJECTED'})).status,200);
});
test('SLA exact offer/unit, invalid range, independent approval and overlapping period rejected',async()=>{
 const body={listingId:f.listing.id,rateId:f.rate.id,maxQuantity:'3',dispatchMinMinutes:10,dispatchMaxMinutes:20,transitMinMinutes:15,transitMaxMinutes:30,validFrom:new Date(Date.now()-1000).toISOString(),validUntil:new Date(Date.now()+86400000).toISOString()};
 assert.equal((await req('post',sp('slas'),'supplier',{...body,rateId:k()})).status,404);
 assert.equal((await req('post',sp('slas'),'supplier',{...body,dispatchMaxMinutes:1})).status,400);
 const r=await req('post',sp('slas'),'supplier',body);assert.equal(r.status,201,JSON.stringify(r.body));const sla=r.body.data;assert.equal(sla.packSize,'2');assert.equal(sla.saleUnitCode,f.listing.unitCode);
 assert.equal((await req('patch',ad('slas',sla.id),'dual',{decision:'APPROVED'})).status,403);
 const a=await req('patch',ad('slas',sla.id),'admin',{decision:'APPROVED'});assert.equal(a.status,200,JSON.stringify(a.body));
 const n=await req('post',sp('slas'),'supplier',body);assert.equal(n.status,201);
 assert.equal((await req('patch',ad('slas',n.body.data.id),'admin',{decision:'APPROVED'})).status,409);
 assert.equal((await req('patch',ad('slas',n.body.data.id),'admin',{decision:'REJECTED'})).status,200);
 assert.equal(await db.auditEvent.count({where:{entityId:sla.id}}),2);
});

test('stale SLA draft cannot be approved but can be rejected with original commercial terms intact',async()=>{
 const body={listingId:f.listing.id,rateId:f.rate.id,maxQuantity:'3',dispatchMinMinutes:10,dispatchMaxMinutes:20,transitMinMinutes:15,transitMaxMinutes:30,validFrom:new Date(Date.now()-1000).toISOString(),validUntil:new Date(Date.now()+86400000).toISOString()};
 const response=await req('post',sp('slas'),'supplier',body);assert.equal(response.status,201,JSON.stringify(response.body));const draft=response.body.data;
 await db.supplierListing.update({where:{id:f.listing.id},data:{packSize:'4'}});
 try {
  assert.equal((await req('patch',ad('slas',draft.id),'admin',{decision:'APPROVED'})).status,409);
  const denied=await req('patch',ad('slas',draft.id),'dual',{decision:'REJECTED'});assert.equal(denied.status,403);
  const result=await req('patch',ad('slas',draft.id),'admin',{decision:'REJECTED'});assert.equal(result.status,200,JSON.stringify(result.body));assert.equal(result.body.data.reviewStatus,'REJECTED');assert.equal(result.body.data.packSize,draft.packSize);assert.equal(result.body.data.saleUnitCode,draft.saleUnitCode);assert.equal(result.body.data.maxQuantity,draft.maxQuantity);
  const pending=await req('get',ad('slas'),'admin');assert.equal(pending.status,200);assert.equal(pending.body.data.items.some(x=>x.id===draft.id),false);
  assert.equal((await req('patch',ad('slas',draft.id),'admin',{decision:'APPROVED'})).status,409);
  assert.equal(await db.auditEvent.count({where:{entityId:draft.id}}),2);
 } finally {await db.supplierListing.update({where:{id:f.listing.id},data:{packSize:'2'}});}
});

test('approved future schedule does not block an urgent earlier closure; future record remains intact',async()=>{
 const future=new Date(Date.now()+86400000).toISOString();
 const first=await req('post',sp('schedules'),'supplier',hours);
 assert.equal(first.status,201,JSON.stringify(first.body));
 const approved=await req('patch',ad('schedules',first.body.data.id),'admin',{decision:'APPROVED',effectiveFrom:future});assert.equal(approved.status,200,JSON.stringify(approved.body));
 const today=new Date(Date.now()+330*60000).toISOString().slice(0,10);
 const draft=await req('post',sp('schedules'),'supplier',{weeklyHours:Array.from({length:7},()=>[[0,1440]]),exceptions:{[today]:[]}});
 assert.equal(draft.status,201,JSON.stringify(draft.body));
 const closure=await req('patch',ad('schedules',draft.body.data.id),'admin',{decision:'APPROVED'});assert.equal(closure.status,200,JSON.stringify(closure.body));
 const rows=await db.supplierOperatingSchedule.findMany({where:{id:{in:[first.body.data.id,draft.body.data.id]}}});
 const {evaluateOperatingHours}=require('../dist/operating-hours');
 assert.equal(evaluateOperatingHours(rows,new Date()).status,'CLOSED');
 assert.equal(rows.find(x=>x.id===first.body.data.id).effectiveFrom.toISOString(),future);
});

test('admin availability pages expose names, status history and exact delivery terms only to operations',async()=>{
 const root='/api/v2/admin/availability-review/';
 const pending=await req('get',root+'schedules?status=APPROVED','admin');assert.equal(pending.status,200);assert(pending.body.data.items.some(x=>x.supplierId===f.s.id&&x.supplier.displayName==='Supplier'&&x.reviewStatus==='APPROVED'));
 const slas=await req('get',root+'slas?status=APPROVED','admin');assert.equal(slas.status,200);const row=slas.body.data.items.find(x=>x.listingId===f.listing.id);assert(row);assert.equal(row.listing.sku,f.listing.sku);assert.equal(row.rate.area.name,'Area');assert.equal(row.maxQuantity,'3');
 assert.equal((await req('get',root+'schedules?status=BAD','admin')).status,400);assert.equal((await req('get',root+'schedules?cursor=bad','admin')).status,400);assert.equal((await req('get',root+'slas','supplier')).status,403);
});

test('availability timeout retry reuses the exact revision and rejects changed payload',async()=>{
 const key=k(),path=sp('schedules');
 const first=await req('post',path,'supplier',hours).set('Idempotency-Key',key);assert.equal(first.status,201,JSON.stringify(first.body));
 const again=await req('post',path,'supplier',hours).set('Idempotency-Key',key);assert.equal(again.status,201,JSON.stringify(again.body));assert.equal(again.body.data.id,first.body.data.id);
 const changed=await req('post',path,'supplier',{...hours,exceptions:{}}).set('Idempotency-Key',key);assert.equal(changed.status,409);
 const reviewed=await req('patch',ad('schedules',first.body.data.id),'admin',{decision:'REJECTED'});assert.equal(reviewed.status,200);
 const replay=await req('post',path,'supplier',hours).set('Idempotency-Key',key);assert.equal(replay.status,201);assert.equal(replay.body.data.id,first.body.data.id);assert.equal(replay.body.data.reviewStatus,'REJECTED');
});
