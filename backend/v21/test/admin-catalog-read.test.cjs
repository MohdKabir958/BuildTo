'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {ApiError}=require('../dist/errors.js');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
async function user(label){return db.user.create({data:{
 clerkUserId:'user_'+randomUUID().replaceAll('-',''),email:label+'-'+randomUUID()+'@example.test',displayName:label,status:'ACTIVE'
}});}
const app=tokens=>createV21App({db,allowedOrigins:['https://admin.buildto.example'],proxyHops:0,
 limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid session');
  return {subject:tokens[token],sessionId:'sess_'+token};
 }}});
const get=(api,path,token)=>api.get(path).set('Authorization','Bearer '+token);
test('A07: admin reads inactive categories/brands/products, while unauthorized users cannot enumerate them',async()=>{
 const catalog=await user('catalog'),outsider=await user('outsider');
 await db.adminMembership.create({data:{userId:catalog.id,role:'CATALOG',active:true}});
 const api=request(app({catalog:catalog.clerkUserId,outsider:outsider.clerkUserId}));
 const slug='test-'+randomUUID().slice(0,8);
 const category=await db.category.create({data:{slug,name:'Inactive construction materials',active:false}});
 const brand=await db.brand.create({data:{slug:slug+'-brand',name:'Test Brand'}});
 const product=await db.product.create({data:{code:'MAT-'+randomUUID().slice(0,8),name:'Hidden cement',categoryId:category.id,brandId:brand.id,active:false}});
 assert.equal((await get(api,'/api/v2/catalog/categories','outsider')).status,200);
 const cat=await get(api,'/api/v2/admin/catalog/categories?limit=50','catalog');
 assert.equal(cat.status,200,JSON.stringify(cat.body));
 assert(cat.body.data.items.some(x=>x.id===category.id&&x.active===false));
 const brands=await get(api,'/api/v2/admin/catalog/brands?limit=50','catalog');
 assert.equal(brands.status,200);
 assert(brands.body.data.items.some(x=>x.id===brand.id));
 const products=await get(api,'/api/v2/admin/catalog/products?limit=50','catalog');
 assert.equal(products.status,200);
 assert(products.body.data.items.some(x=>x.id===product.id&&x.active===false));
 assert.equal((await get(api,'/api/v2/admin/catalog/categories','outsider')).status,403);
 assert.equal((await get(api,'/api/v2/admin/catalog/products','outsider')).status,403);
 assert.equal((await get(api,'/api/v2/admin/catalog/categories?limit=200','catalog')).status,400);
 assert.equal((await get(api,'/api/v2/admin/catalog/products?cursor=invalid','catalog')).status,400);
});

test('T01/T02 category setup: authorized graph, images, typed rules, archive and denied role',async()=>{
 const catalog=await user('category-manager'),denied=await user('finance-denied');
 await db.adminMembership.createMany({data:[{userId:catalog.id,role:'CATALOG',active:true},{userId:denied.id,role:'FINANCE',active:true}]});
 const api=request(app({catalog:catalog.clerkUserId,denied:denied.clerkUserId}));
 const root='/api/v2/admin/catalog/categories',tag=randomUUID().slice(0,8),send=(method,path,body,who='catalog')=>api[method](path).set('Authorization','Bearer '+who).send(body);
 const create=async(name,slug,parentId=null)=>{const r=await send('post',root,{name,slug,parentId});assert.equal(r.status,201,JSON.stringify(r.body));return r.body.data;};
 const a=await create('Test root '+tag,'root-'+tag),b=await create('Second root '+tag,'second-'+tag);
 assert.equal((await send('post',root,{name:' TEST ROOT '+tag+' ',slug:'duplicate-'+tag})).body.error.code,'DUPLICATE_CATEGORY');
 assert.equal((await send('post',root,{name:'Child',slug:'child-'+tag,parentId:a.id})).body.error.code,'PARENT_CATEGORY_UNAVAILABLE');
 assert.equal((await send('patch',root+'/'+a.id,{active:true})).status,200);
 assert.equal((await send('patch',root+'/'+b.id,{active:true})).status,200);
 const child=await create('Leaf '+tag,'leaf-'+tag,a.id);
 assert.equal((await send('patch',root+'/'+child.id,{active:true,popularOrder:2,displayOrder:5})).status,200);
 assert.equal((await send('patch',root+'/'+a.id,{parentId:child.id})).body.error.code,'CATEGORY_CYCLE');
 assert.equal((await send('patch',root+'/'+child.id,{popularOrder:-1})).status,400);
 const product=await db.product.create({data:{code:'T01-'+tag,name:'Historical product',categoryId:child.id,active:true}});
 assert.equal((await send('patch',root+'/'+child.id,{active:false})).body.error.code,'CATEGORY_IN_USE');
 assert.equal((await send('patch',root+'/'+child.id,{parentId:b.id})).status,200);
 const p=root+'/'+child.id;
 const unit=await db.unitOfMeasure.create({data:{code:'UT'+tag.toUpperCase(),name:'Test unit',dimension:'COUNT',active:true}});
 assert.equal((await send('put',p+'/units',{unitCodes:['NOT_A_UNIT']})).status,422);
 assert.equal((await send('put',p+'/units',{unitCodes:[unit.code]})).status,200);
 const definition={label:'Grade',valueType:'CHOICE',unitLabel:null,choices:['A','B'],required:true,active:true,displayOrder:1};
 assert.equal((await send('put',p+'/specifications/grade',{...definition,choices:['A','a']})).status,400);
 assert.equal((await send('put',p+'/specifications/grade',definition)).status,200);
 const metadata=await send('put',p+'/specifications/grade',{...definition,categoryId:child.id});assert.equal(metadata.status,400);assert.equal(metadata.body.error.code,'UNKNOWN_FIELD');
 assert.equal((await send('put',p+'/specifications/grade',{...definition,choices:['A','C']})).status,409);
 const edited={...definition,label:'Material grade'};assert.equal((await send('put',p+'/specifications/grade',edited)).status,200);
 assert.equal((await send('put',p+'/specifications/strength',{...definition,label:'Strength',valueType:'DECIMAL',unitLabel:'MPa',choices:null})).status,200);
 assert.equal((await send('put',p+'/specifications/strength',{...definition,label:'Strength',valueType:'DECIMAL',unitLabel:'Pa',choices:null})).status,409);
 assert.equal((await send('put',p+'/specifications/grade',{...definition,valueType:'TEXT',choices:null})).status,409);
 assert.equal((await send('put',p+'/specifications/grade',{...edited,active:false})).status,200);
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=','base64'); // real decodable 1x1 PNG: uploads are decoded/re-encoded, magic bytes alone no longer pass
 assert.equal((await api.post(p+'/image').set('Authorization','Bearer denied').set('Content-Type','image/png').send(png)).status,403);
 assert.equal((await api.post(p+'/image').set('Authorization','Bearer catalog').set('Content-Type','image/png').send(Buffer.from('not png'))).status,415);
 const upload=await api.post(p+'/image').set('Authorization','Bearer catalog').set('Content-Type','image/png').send(png);assert.equal(upload.status,201,JSON.stringify(upload.body));
 const imageId=upload.body.data.imageId;
 const pub=await api.get('/api/v2/catalog/images/'+imageId);assert.equal(pub.status,200);
 const loaded=await get(api,p,'catalog');assert.equal(loaded.status,200);assert.equal(loaded.body.data.parentId,b.id);assert.equal(loaded.body.data.popularOrder,2);assert.equal(loaded.body.data.imageId,imageId);assert.equal(loaded.body.data.allowedUnits[0].active,true);assert.equal(loaded.body.data.attributeDefinitions.find(x=>x.key==='grade').active,false);assert.equal(loaded.body.data.attributeDefinitions.find(x=>x.key==='grade').label,'Material grade');assert.deepEqual(loaded.body.data.attributeDefinitions.find(x=>x.key==='grade').choices,['A','B']);
 const preview=(await get(api,p+'/image','catalog')).body.data.dataUrl;
 assert(preview.startsWith('data:image/png;base64,')); // re-encoded server-side (EXIF stripped), not raw upload bytes
 assert.deepEqual([...Buffer.from(preview.split(',')[1],'base64').subarray(0,8)],[137,80,78,71,13,10,26,10]);
 for(const [method,url,body] of [['get',p,undefined],['patch',p,{name:'Denied'}],['put',p+'/units',{unitCodes:[]}],['put',p+'/specifications/grade',definition]])assert.equal((await send(method,url,body,'denied')).status,403);
 assert.equal((await get(api,p+'/image','denied')).status,403);
 assert.equal((await send('put',p+'/units',{unitCodes:[]})).status,200);
 assert.equal((await send('patch',p,{imageId:null})).status,200);
 assert(await db.catalogImage.findUnique({where:{id:imageId}}));
 await db.product.update({where:{id:product.id},data:{active:false}});
 assert.equal((await send('patch',p,{active:false})).status,200);
 assert.equal((await db.product.findUniqueOrThrow({where:{id:product.id}})).categoryId,child.id);
 assert.equal((await db.categoryAllowedUnit.findUniqueOrThrow({where:{categoryId_unitCode:{categoryId:child.id,unitCode:unit.code}}})).active,false);
 assert.equal((await db.categoryAttributeDefinition.findUniqueOrThrow({where:{categoryId_key:{categoryId:child.id,key:'grade'}}})).active,false);
 assert(await db.auditEvent.count({where:{entityId:child.id,entityType:'Category'}})>5);
});

test('T04/T05 master families, typed specifications, distinct options, listing lock and archive',async()=>{
 const catalog=await user('master-catalog'),denied=await user('master-finance');
 await db.adminMembership.createMany({data:[{userId:catalog.id,role:'CATALOG',active:true},{userId:denied.id,role:'FINANCE',active:true}]});
 const api=request(app({catalog:catalog.clerkUserId,denied:denied.clerkUserId})),root='/api/v2/admin/catalog/',tag=randomUUID().slice(0,8).toUpperCase();
 const send=(m,path,body,who='catalog')=>api[m](root+path).set('Authorization','Bearer '+who).send(body);
 const category=await db.category.create({data:{slug:'master-'+tag.toLowerCase(),name:'Master cement',active:true}});
 const other=await db.category.create({data:{slug:'other-'+tag.toLowerCase(),name:'Other cement',active:true}});
 for(const d of [{key:'grade',label:'Grade',valueType:'CHOICE',choices:['43','53']},{key:'strength',label:'Strength',valueType:'DECIMAL'},{key:'layers',label:'Layers',valueType:'INTEGER'},{key:'certified',label:'Certified',valueType:'BOOLEAN'},{key:'material',label:'Material',valueType:'TEXT'}])await db.categoryAttributeDefinition.create({data:{...d,categoryId:category.id,required:true}});
 const familyBody={name:'Cement options',code:'F-'+tag,categoryId:category.id};
 const f=await send('post','families',familyBody);assert.equal(f.status,201,JSON.stringify(f.body));const family=f.body.data;
 assert.equal(family.active,false);assert.equal((await send('patch','families/'+family.id,{active:true})).status,200);
 const base={name:'Cement 25 kg',code:'P25-'+tag,categoryId:category.id,familyId:family.id,optionKey:'25-kg',optionLabel:'25 kg',netWeightKg:'25',description:'Usage instructions',specification:{grade:'53',strength:53.5,layers:2,certified:false,material:'Cement'}};
 for(const [spec,code] of [[{},'REQUIRED_SPECIFICATION'],[{...base.specification,grade:'99'},'INVALID_TYPED_SPECIFICATION'],[{...base.specification,strength:'53.5'},'INVALID_TYPED_SPECIFICATION'],[{...base.specification,layers:1.5},'INVALID_TYPED_SPECIFICATION'],[{...base.specification,certified:'false'},'INVALID_TYPED_SPECIFICATION'],[{...base.specification,material:2},'INVALID_TYPED_SPECIFICATION'],[{...base.specification,extra:'x'},'UNKNOWN_SPECIFICATION']]){
  const r=await send('post','products',{...base,specification:spec});assert.equal(r.status,422,JSON.stringify(r.body));assert.equal(r.body.error.code,code);
 }
 assert.equal((await send('post','products',{...base,categoryId:other.id})).body.error.code,'FAMILY_MISMATCH');
 const p=await send('post','products',base);assert.equal(p.status,201,JSON.stringify(p.body));const p25=p.body.data;
 const q=await send('post','products',{...base,code:'P50-'+tag,name:'Cement 50 kg',optionKey:'50-kg',optionLabel:'50 kg',netWeightKg:'50'});assert.equal(q.status,201,JSON.stringify(q.body));const p50=q.body.data;
 assert.notEqual(p25.id,p50.id);assert.equal(p25.netWeightKg,'25');assert.equal(p50.netWeightKg,'50');
 assert.equal((await send('post','products',{...base,code:'DUP-'+tag})).body.error.code,'DUPLICATE_OPTION');
 assert.equal((await send('patch','products/'+p25.id,{netWeightKg:'25.5'})).status,200);
 assert.equal((await send('patch','products/'+p25.id,{netWeightKg:'25'})).status,200);
 // Publish gate (Batch 9): no approved gallery photo, no publish.
 const blocked=await send('patch','products/'+p25.id,{active:true});
 assert.equal(blocked.status,422,JSON.stringify(blocked.body));
 assert.equal(blocked.body.error.code,'PRODUCT_PHOTO_REQUIRED');
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=','base64');
 for(const p of [p25,p50]){
  const gallery=await api.post(root+'products/'+p.id+'/gallery')
   .set('Authorization','Bearer catalog').set('Content-Type','image/png').send(png);
  assert.equal(gallery.status,201,JSON.stringify(gallery.body));
  assert.equal((await send('patch','products/'+p.id,{active:true})).status,200);
 }
 assert.equal((await send('patch','families/'+family.id,{active:false})).body.error.code,'FAMILY_IN_USE');
 const supplier=await db.supplier.create({data:{slug:'master-'+tag.toLowerCase(),legalName:'Master supplier',displayName:'Master supplier',approval:'APPROVED'}});
 const unit=await db.unitOfMeasure.create({data:{code:'MS'+tag,name:'Bag',dimension:'COUNT',active:true}});
 const listing=await db.supplierListing.create({data:{supplierId:supplier.id,productId:p50.id,sku:'SKU-'+tag,unitCode:unit.code,unitPrice:'350'}});
 for(const field of [{netWeightKg:'25'},{optionKey:'25-kg'},{optionLabel:'25 kg'},{specification:{...base.specification,grade:'43'}}]){
  const r=await send('patch','products/'+p50.id,field);assert.equal(r.status,409,JSON.stringify(r.body));
 }
 const edit=await send('patch','products/'+p50.id,{description:'Updated usage instructions'});assert.equal(edit.status,200);
 const loaded=await get(api,root+'products/'+p50.id,'catalog');assert.equal(loaded.body.data.physicalIdentityLocked,true);assert.equal(loaded.body.data.description,'Updated usage instructions');assert.deepEqual(loaded.body.data.specification,base.specification);
 assert.equal((await send('patch','products/'+p25.id,{specification:{grade:'53'}})).body.error.code,'REQUIRED_SPECIFICATION');
 // Existing listed products may edit metadata even when category rules evolve.
 const gradeWhere={categoryId_key:{categoryId:category.id,key:'grade'}};
 async function legacyDescription(description,errorCode){
  const update=await send('patch','products/'+p50.id,{description});assert.equal(update.status,200,JSON.stringify(update.body));
  const read=await get(api,root+'products/'+p50.id,'catalog');assert.equal(read.status,200);assert.equal(read.body.data.description,description);assert.deepEqual(read.body.data.specification,base.specification);assert.equal(read.body.data.physicalIdentityLocked,true);
  const specEdit=await send('patch','products/'+p50.id,{specification:base.specification});assert.equal(specEdit.status,422,JSON.stringify(specEdit.body));assert.equal(specEdit.body.error.code,errorCode);
  const publish=await send('patch','products/'+p50.id,{active:true});assert.equal(publish.status,422,JSON.stringify(publish.body));assert.equal(publish.body.error.code,errorCode);
 }
 await db.categoryAttributeDefinition.update({where:gradeWhere,data:{choices:['43']}});
 await legacyDescription('Legacy invalid grade description','INVALID_TYPED_SPECIFICATION');
 await db.categoryAttributeDefinition.update({where:gradeWhere,data:{choices:['43','53']}});
 await db.categoryAttributeDefinition.create({data:{categoryId:category.id,key:'newrequired',label:'New required spec',valueType:'TEXT',required:true}});
 await legacyDescription('Legacy missing required description','REQUIRED_SPECIFICATION');
 for(const [m,path,body] of [['get','families',undefined],['post','families',familyBody],['patch','families/'+family.id,{active:false}],['get','products/'+p50.id,undefined],['patch','products/'+p50.id,{description:'Denied'}],['post','products',base]])assert.equal((await send(m,path,body,'denied')).status,403);
 for(const p of [p25,p50])assert.equal((await send('patch','products/'+p.id,{active:false})).status,200);
 assert.equal((await send('patch','families/'+family.id,{active:false})).status,200);
 assert.equal((await db.supplierListing.findUniqueOrThrow({where:{id:listing.id}})).productId,p50.id);
 assert.equal((await db.product.findUniqueOrThrow({where:{id:p50.id}})).familyId,family.id);
 assert.equal((await send('patch','products/'+p50.id,{active:true})).body.error.code,'FAMILY_INACTIVE');
});

test('Admin gallery preserves order, privacy, ownership and stale-write protection',async()=>{
 const catalog=await user('gallery-catalog'),finance=await user('gallery-finance');
 await db.adminMembership.createMany({data:[{userId:catalog.id,role:'CATALOG',active:true},{userId:finance.id,role:'FINANCE',active:true}]});
 const api=request(app({catalog:catalog.clerkUserId,finance:finance.clerkUserId})),tag=randomUUID().slice(0,8);
 const category=await db.category.create({data:{slug:'gallery-'+tag,name:'Gallery materials',active:true}});
 const product=await db.product.create({data:{code:'GALLERY-'+tag.toUpperCase(),name:'Gallery cement',categoryId:category.id,active:true}});
 const other=await db.product.create({data:{code:'OTHER-GALLERY-'+tag.toUpperCase(),name:'Other gallery cement',categoryId:category.id,active:true}});
 const path='/api/v2/admin/catalog/products/'+product.id+'/gallery';
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=','base64'); // real decodable 1x1 PNG: uploads are decoded/re-encoded, magic bytes alone no longer pass
 const upload=(p=path,who='catalog')=>api.post(p).set('Authorization','Bearer '+who).set('Content-Type','image/png').send(png);
 const save=(expectedImageIds,imageIds,who='catalog')=>api.put(path).set('Authorization','Bearer '+who).send({expectedImageIds,imageIds});
 assert.equal((await get(api,path,'finance')).status,403);assert.equal((await upload(path,'finance')).status,403);
 const a=await upload();assert.equal(a.status,201,JSON.stringify(a.body));const first=a.body.data.items[0].imageId;
 const b=await upload();assert.equal(b.status,201);const second=b.body.data.items[1].imageId;
 const third=await upload();assert.equal(third.status,201);const last=third.body.data.items[2].imageId;
 const otherUpload=await upload('/api/v2/admin/catalog/products/'+other.id+'/gallery');assert.equal(otherUpload.status,201);const foreign=otherUpload.body.data.items[0].imageId;
 const before=[first,second,last],after=[last,first,second];
 assert.equal((await save(before,[first,first])).status,400);assert.equal((await save(before,[foreign])).status,422);assert.equal((await save(before,after,'finance')).status,403);
 assert.equal((await save(before,after)).status,200);assert.equal((await save(before,[first])).status,409);
 assert.deepEqual((await get(api,path,'catalog')).body.data.items.map(x=>x.imageId),after);
 assert.equal((await db.product.findUniqueOrThrow({where:{id:product.id}})).imageUrl,'/api/v2/catalog/images/'+last);
 assert.equal((await get(api,'/api/v2/admin/catalog/photos/'+first+'/preview','finance')).status,403);
 assert.equal((await get(api,'/api/v2/admin/catalog/photos/'+first+'/preview','catalog')).status,200);
 assert.equal((await save(after,[last,second])).status,200);assert.equal((await db.catalogImage.findUniqueOrThrow({where:{id:first}})).reviewStatus,'APPROVED');
 assert.equal((await api.get('/api/v2/catalog/images/'+first)).status,404);
 for(let i=0;i<10;i++)assert.equal((await upload()).status,201);
 assert.equal((await upload()).body.error.code,'GALLERY_FULL');
 const current=(await get(api,path,'catalog')).body.data.items.map(x=>x.imageId);
 assert.equal(current.length,12);assert.equal((await save(current,[])).status,200);
 assert.equal((await db.product.findUniqueOrThrow({where:{id:product.id}})).imageUrl,null);
 assert.equal((await api.get('/api/v2/catalog/images/'+foreign)).status,200);
 // One approved photo can be shared by multiple products (historical backfill).
 const sharedUpload=await upload();assert.equal(sharedUpload.status,201);const shared=sharedUpload.body.data.items[0].imageId;
 await db.productGalleryImage.create({data:{productId:other.id,imageId:shared,position:1}});
 await db.category.update({where:{id:category.id},data:{imageId:shared}});
 const publicPath='/api/v2/catalog/images/'+shared,reviewPath='/api/v2/admin/catalog/photos/'+shared+'/review';
 assert.equal((await api.get(publicPath)).status,200);
 const revoke=(who='catalog',expectedReviewStatus='APPROVED')=>api.post(reviewPath).set('Authorization','Bearer '+who).send({decision:'REJECTED',expectedReviewStatus});
 assert.equal((await revoke('finance')).status,403);assert.equal((await revoke('catalog','DRAFT')).status,409);
 assert.equal((await save([shared],[])).status,200);assert.equal((await api.get(publicPath)).status,200);
 assert.equal((await revoke()).status,200);assert.equal((await api.get(publicPath)).status,404);
 assert.equal(await db.productGalleryImage.count({where:{imageId:shared}}),0);
 assert.equal((await db.category.findUniqueOrThrow({where:{id:category.id}})).imageId,null);
 assert.equal((await db.catalogImage.findUniqueOrThrow({where:{id:shared}})).reviewStatus,'REJECTED');
 assert.equal((await get(api,'/api/v2/admin/catalog/photos/'+shared+'/preview','catalog')).status,200);
 assert.equal((await revoke()).status,409);
 assert.equal((await api.post(reviewPath).set('Authorization','Bearer catalog').send({decision:'APPROVED'})).status,409);
 assert.equal((await api.get('/api/v2/catalog/images/'+foreign)).status,200);
 const audit=await db.auditEvent.findMany({where:{entityId:shared,action:'CATALOG_PHOTO_REJECTED'}});assert.equal(audit.length,1);assert.equal(audit[0].afterState.approvalRevoked,true);assert.deepEqual(audit[0].afterState.clearedCategoryIds,[category.id]);
});

test('Admin supplier offer moderation supports status pages and version-checked lifecycle',async()=>{
 const catalog=await user('offer-review'),finance=await user('offer-finance');
 await db.adminMembership.createMany({data:[{userId:catalog.id,role:'CATALOG',active:true},{userId:finance.id,role:'FINANCE',active:true}]});
 const api=request(app({catalog:catalog.clerkUserId,finance:finance.clerkUserId})),tag=randomUUID().slice(0,8);
 const category=await db.category.create({data:{slug:'offers-'+tag,name:'Offer materials',active:true}});
 const product=await db.product.create({data:{code:'OFFERS-'+tag.toUpperCase(),name:'Offer cement',categoryId:category.id,active:true}});
 const supplier=await db.supplier.create({data:{slug:'offer-'+tag,legalName:'Offer supplier',displayName:'Offer supplier',approval:'APPROVED'}});
 const row=await db.supplierListing.create({data:{supplierId:supplier.id,productId:product.id,sku:'MOD-'+tag,unitCode:'BAG',unitPrice:'350.1250',status:'PENDING',active:false}});
 await approveProductPhoto(db,product.id);
 const root='/api/v2/admin/catalog/listings',review=(decision,expectedVersion,who='catalog')=>api.post(root+'/'+row.id+'/review').set('Authorization','Bearer '+who).send({decision,expectedVersion});
 const list=async status=>{const r=await get(api,root+'?status='+status,'catalog');assert.equal(r.status,200);return r.body.data.items;};
 assert.equal((await get(api,root,'finance')).status,403);assert.equal((await get(api,root+'?status=INVALID','catalog')).status,400);
 assert.equal((await get(api,root+'?cursor=bad','catalog')).status,400);
 const pending=(await list('PENDING')).find(x=>x.id===row.id);assert(pending);assert.equal(pending.unitPrice,'350.125');assert.equal(pending.supplierName,'Offer supplier');assert.equal(pending.productCode,product.code);assert.equal(pending.canApprove,true);assert.equal(pending.canReject,true);assert.equal(pending.canSuspend,false);
 await db.supplierMember.create({data:{supplierId:supplier.id,userId:catalog.id,role:'CATALOG',active:true}});
 const linked=(await list('PENDING')).find(x=>x.id===row.id);assert.equal(linked.canApprove,false);assert.equal(linked.canReject,false);assert.equal((await review('REJECT',row.version)).status,403);
 await db.supplierMember.delete({where:{supplierId_userId:{supplierId:supplier.id,userId:catalog.id}}});
 await db.supplier.update({where:{id:supplier.id},data:{suspendedAt:new Date()}});
 const blocked=(await list('PENDING')).find(x=>x.id===row.id);assert.equal(blocked.canApprove,false);assert.equal(blocked.canReject,true);assert.match(blocked.approvalBlockReason,/Supplier/);
 await db.supplier.update({where:{id:supplier.id},data:{suspendedAt:null}});
 assert.equal((await review('APPROVE',row.version,'finance')).status,403);
 assert.equal((await review('SUSPEND',row.version)).status,409);
 assert.equal((await review('APPROVE',row.version)).status,200);
 assert.equal((await review('SUSPEND',row.version)).status,409);
 const approved=(await list('APPROVED')).find(x=>x.id===row.id);assert(approved?.active);assert.equal(approved.canSuspend,true);
 await db.supplierMember.create({data:{supplierId:supplier.id,userId:catalog.id,role:'CATALOG',active:false}});
 const linkedApproved=(await list('APPROVED')).find(x=>x.id===row.id);assert.equal(linkedApproved.canSuspend,false);assert.equal((await review('SUSPEND',approved.version)).status,403);
 await db.supplierMember.delete({where:{supplierId_userId:{supplierId:supplier.id,userId:catalog.id}}});
 assert.equal((await review('SUSPEND',approved.version)).status,200);
 const suspended=(await list('SUSPENDED')).find(x=>x.id===row.id);assert(suspended&&!suspended.active);
 assert.equal((await api.get('/api/v2/catalog/listings?productId='+product.id)).body.data.items.some(x=>x.id===row.id),false);
 assert.equal((await review('APPROVE',suspended.version)).status,200);
 const restored=(await list('APPROVED')).find(x=>x.id===row.id);assert(restored?.active);
 assert.equal((await review('SUSPEND',restored.version)).status,200);
 const again=(await list('SUSPENDED')).find(x=>x.id===row.id);assert.equal((await review('REJECT',again.version)).status,200);
 assert((await list('REJECTED')).some(x=>x.id===row.id&&!x.active));
});
