'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app');
const {InMemoryTestLimiter}=require('../dist/rateLimit');
const {ApiError}=require('../dist/errors');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();test.after(()=>db.$disconnect());
const k=()=>randomUUID(),tokens={},state={};
const api=request(createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{
 if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid test token.');
 return {subject:tokens[token],sessionId:'sess_sourcingtest'};
}}}));
const c='/api/v2/me/product-suggestions',a='/api/v2/admin/catalog/sourcing',s=id=>'/api/v2/suppliers/'+id+'/sourcing';
const auth=(r,actor)=>actor?r.set('Authorization','Bearer '+actor):r;
const post=(actor,key,payload)=>auth(api.post(c),actor).set('Idempotency-Key',key).send(payload);
const get=(actor,path)=>auth(api.get(path),actor);
const patch=(actor,id,payload)=>auth(api.patch(a+'/'+id),actor).send(payload);
const notices=async actor=>(await get(actor,'/api/v2/me/notifications')).body.data.items.filter(x=>x.payload?.sourcingRequestId===state.id);
test('sourcing API fixtures: isolated customers, catalog reviewers and independent suppliers',async()=>{
 for(const role of ['customer','other','admin','reviewer','viewer','sellerA','sellerB','rate']){
 const user=await db.user.create({data:{clerkUserId:'user_'+k().replaceAll('-',''),displayName:role}});
 tokens[role]=user.clerkUserId;state[role]=user;
 }
 for(const role of ['admin','reviewer'])await db.adminMembership.create({data:{userId:state[role].id,role:'CATALOG',active:true}});
 await db.adminMembership.create({data:{userId:state.viewer.id,role:'AUDITOR',active:true}});
 for(const role of ['sellerA','sellerB']){
 const supplier=await db.supplier.create({data:{slug:k(),legalName:role,displayName:role,approval:'APPROVED'}});
 await db.supplierMember.create({data:{userId:state[role].id,supplierId:supplier.id,role:'CATALOG',active:true}});state[role+'Supplier']=supplier;
 }
 state.category=await db.category.create({data:{slug:k(),name:'Sourcing category',active:true}});
 state.family=await db.productFamily.create({data:{code:k(),name:'AAC',categoryId:state.category.id,active:true}});
 state.product=await db.product.create({data:{code:k(),name:'Approved AAC block',categoryId:state.category.id,familyId:state.family.id,optionKey:'six',optionLabel:'6 inch',active:true}});
 await approveProductPhoto(db,state.product.id); // SOURCED requires approved gallery photo
 state.payload={categoryId:state.category.id,searchContext:'AAC search',materialName:'AAC block',brandText:'Example',sizeText:'6 inch',quantityText:'100 pieces',notes:'PRIVATE CUSTOMER NOTE'};
});
test('authenticated submission preserves context and retry is idempotent, including after key expiry',async()=>{
 assert.equal((await post(null,k(),state.payload)).status,401);
 assert.equal((await auth(api.post(c),'customer').send(state.payload)).status,428);
 assert.equal((await post('customer',k(),{...state.payload,customerId:state.other.id})).status,400);
 state.key=k();
 const made=await post('customer',state.key,state.payload);assert.equal(made.status,201,JSON.stringify(made.body));state.id=made.body.data.id;
 assert.equal(made.body.data.status,'NEW');assert.equal(made.body.data.categoryId,state.category.id);assert.equal(made.body.data.searchContext,'AAC search');assert.equal(made.body.data.notes,'PRIVATE CUSTOMER NOTE');assert.match(made.body.data.publicNumber,/^SRC-/);
 const retry=await post('customer',state.key,state.payload);assert.equal(retry.status,200);assert.equal(retry.body.data.id,state.id);
 assert.equal((await post('customer',state.key,{...state.payload,materialName:'Other'})).status,409);
 await db.idempotencyRecord.updateMany({where:{actorId:state.customer.id,scope:'product-sourcing',requestKey:state.key},data:{expiresAt:new Date(0)}});
 const durable=await post('customer',state.key,state.payload);assert.equal(durable.status,200);assert.equal(durable.body.data.id,state.id);
 assert.equal(await db.productSourcingRequest.count({where:{customerId:state.customer.id,requestKey:state.key}}),1);
 assert.equal((await notices('customer')).length,1);
});
test('customer scope, admin queue and unauthorized supplier visibility',async()=>{
 assert.equal((await get('other',c+'/'+state.id)).status,404);
 assert.equal((await get('other',c+'?cursor='+state.id)).status,404);
 assert(!(await get('other',c)).body.data.items.some(x=>x.id===state.id));
 assert.equal((await get('customer',a)).status,403);assert.equal((await get('viewer',a)).status,403);
 const queue=await get('admin',a+'?status=NEW');assert.equal(queue.status,200);assert(queue.body.data.items.some(x=>x.id===state.id));
 assert.equal((await get('sellerA',s(state.sellerASupplier.id)+'/'+state.id)).status,404);
 assert.equal((await patch('customer',state.id,{expectedVersion:0,status:'UNDER_REVIEW'})).status,403);
});
test('admin review and assignment only exposes safe scoped material fields to assigned supplier',async()=>{
 assert.equal((await patch('admin',state.id,{expectedVersion:0,status:'SOURCED',sourcedProductId:state.product.id})).status,409);
 assert.equal((await patch('admin',state.id,{expectedVersion:0,status:'UNDER_REVIEW',assignedAdminId:state.customer.id})).status,403);
 const reviewed=await patch('admin',state.id,{expectedVersion:0,status:'UNDER_REVIEW',assignedAdminId:state.reviewer.id,assignedSupplierId:state.sellerASupplier.id});assert.equal(reviewed.status,200,JSON.stringify(reviewed.body));assert.equal(reviewed.body.data.version,1);
 const own=await get('sellerA',s(state.sellerASupplier.id)+'/'+state.id);assert.equal(own.status,200);assert.equal(own.body.data.materialName,'AAC block');
 for(const field of ['notes','customerId','searchContext','assignedAdminId','duplicateOfId','requestHash','requestKey','history','resolutionNote'])assert.equal(own.body.data[field],undefined);
 assert(!JSON.stringify(own.body).includes('PRIVATE CUSTOMER NOTE'));
 assert.equal((await get('sellerB',s(state.sellerBSupplier.id)+'/'+state.id)).status,404);assert.equal((await get('sellerB',s(state.sellerASupplier.id)+'/'+state.id)).status,404);
 assert.equal((await get('sellerA',s(state.sellerASupplier.id))).body.data.items.some(x=>x.id===state.id),true);
 assert.equal((await patch('admin',state.id,{expectedVersion:0,status:'UNDER_REVIEW'})).status,409);
 const n=await notices('customer');assert.equal(n.length,2);assert.equal(n[0].payload.status,'UNDER_REVIEW');assert.equal((await notices('other')).length,0);
});
test('admin reassigns supplier with version guard; former assignee loses access; status notice not duplicated',async()=>{
 const changed=await patch('admin',state.id,{expectedVersion:1,status:'UNDER_REVIEW',assignedSupplierId:state.sellerBSupplier.id});assert.equal(changed.status,200,JSON.stringify(changed.body));assert.equal(changed.body.data.version,2);
 assert.equal((await get('sellerA',s(state.sellerASupplier.id)+'/'+state.id)).status,404);
 assert.equal((await get('sellerB',s(state.sellerBSupplier.id)+'/'+state.id)).status,200);
 assert.equal((await notices('customer')).length,2);
 await db.supplier.update({where:{id:state.sellerBSupplier.id},data:{suspendedAt:new Date()}});
 assert.equal((await get('sellerB',s(state.sellerBSupplier.id)+'/'+state.id)).status,404);
 await db.supplier.update({where:{id:state.sellerBSupplier.id},data:{suspendedAt:null}});
});
test('sourced resolution links an active product, preserves history, revokes supplier queue and notifies once',async()=>{
 await db.product.update({where:{id:state.product.id},data:{active:false}});
 assert.equal((await patch('admin',state.id,{expectedVersion:2,status:'SOURCED',sourcedProductId:state.product.id})).status,422);
 await db.product.update({where:{id:state.product.id},data:{active:true}});
 await db.productFamily.update({where:{id:state.family.id},data:{active:false}});
 assert.equal((await patch('admin',state.id,{expectedVersion:2,status:'SOURCED',sourcedProductId:state.product.id})).status,422);
 await db.productFamily.update({where:{id:state.family.id},data:{active:true}});
 const done=await patch('admin',state.id,{expectedVersion:2,status:'SOURCED',sourcedProductId:state.product.id});assert.equal(done.status,200,JSON.stringify(done.body));
 assert.deepEqual(done.body.data.history.map(h=>h.status),['NEW','UNDER_REVIEW','UNDER_REVIEW','SOURCED']);
 assert.equal((await patch('admin',state.id,{expectedVersion:2,status:'SOURCED',sourcedProductId:state.product.id})).status,409);
 assert.equal((await get('sellerB',s(state.sellerBSupplier.id)+'/'+state.id)).status,404);
 const own=await get('customer',c+'/'+state.id);assert.equal(own.status,200);assert.equal(own.body.data.sourcedProductId,state.product.id);
 assert.deepEqual(own.body.data.history.map(h=>h.status),['NEW','UNDER_REVIEW','SOURCED']);
 for(const field of ['customerId','assignedAdminId','assignedSupplierId','duplicateOfId','requestHash','requestKey','lastActorId'])assert.equal(own.body.data[field],undefined);
 const n=await notices('customer');assert.equal(n.length,3);assert.equal(n[0].payload.status,'SOURCED');assert.equal((await notices('other')).length,0);
 assert.equal(await db.product.count({where:{categoryId:state.category.id}}),1);
 await db.productFamily.update({where:{id:state.family.id},data:{active:false}});
 assert.equal((await get('customer',c+'/'+state.id)).body.data.sourcedProductId,null);
 assert.equal((await get('customer',c)).body.data.items.find(x=>x.id===state.id).sourcedProductId,null);
 await db.productFamily.update({where:{id:state.family.id},data:{active:true}});
});
test('duplicate linking never reveals another customer request; decline requires note',async()=>{
 const made=await post('other',k(),state.payload);assert.equal(made.status,201);
 const id=made.body.data.id;assert.equal((await patch('admin',id,{expectedVersion:0,status:'UNDER_REVIEW'})).status,200);
 assert.equal((await patch('admin',id,{expectedVersion:1,status:'DECLINED'})).status,400);
 const done=await patch('admin',id,{expectedVersion:1,status:'DUPLICATE',duplicateOfId:state.id,resolutionNote:'Internal review'});assert.equal(done.status,200,JSON.stringify(done.body));
 const own=await get('other',c+'/'+id);assert.equal(own.status,200);assert.equal(own.body.data.status,'DUPLICATE');assert.equal(own.body.data.duplicateOfId,undefined);
 assert(!JSON.stringify(own.body).includes(state.id));assert.equal((await get('other',c+'/'+state.id)).status,404);
 const inbox=(await get('other','/api/v2/me/notifications')).body.data.items.filter(n=>n.payload?.sourcingRequestId===id);
 assert.equal(inbox.length,3);assert(!JSON.stringify(inbox).includes(state.id));
});
test('submission rate limiting is per authenticated customer and invalid category cannot be submitted',async()=>{
 const hidden=await db.category.create({data:{slug:k(),name:'Hidden category',active:false}});
 assert.equal((await post('rate',k(),{...state.payload,categoryId:hidden.id})).status,422);
 for(let i=0;i<9;i++)assert.equal((await post('rate',k(),state.payload)).status,201);
 assert.equal((await post('rate',k(),state.payload)).status,429);
 assert.equal((await post('other',k(),state.payload)).status,201);
});

test('admin queue cursor remains usable when anchor changes status',async()=>{
 const made=await post('other',k(),{materialName:'Cursor anchor material'});assert.equal(made.status,201);
 const id=made.body.data.id;
 assert.equal((await patch('reviewer',id,{expectedVersion:0,status:'UNDER_REVIEW'})).status,200);
 const next=await get('admin',a+'?status=NEW&cursor='+id);assert.equal(next.status,200,JSON.stringify(next.body));
 assert(!next.body.data.items.some(x=>x.id===id));
 assert.equal((await get('viewer',a+'?status=NEW&cursor='+id)).status,403);
});
