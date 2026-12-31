'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {ApiError}=require('../dist/errors.js');

require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const id=()=>randomUUID();
const subject=()=> 'user_'+id().replaceAll('-','');
const slug=()=> 'ci-'+id();
const key=()=> 'catalog_'+id().replaceAll('-','');
const tokens={};
const application=createV21App({
 db,allowedOrigins:['https://staging.buildto.example'],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},
 identityVerifier:{verify:async token=>{
   if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid token.');
   return {subject:tokens[token],sessionId:'sess_testcode123456'};
 }}
});
const http=request(application);
const H=token=>({'Authorization':'Bearer '+token});
const send=(method,url,token,data,headers={})=>{
 let req=http[method](url);
 if(token)req=req.set('Authorization','Bearer '+token);
 for(const [k,v] of Object.entries(headers))req=req.set(k,v);
 return data===undefined?req:req.send(data);
};
const store={};
test('setup signed-user-equivalent fixture and create admin-owned category/brand/product',async()=>{
 const admin=await db.user.create({data:{clerkUserId:subject(),displayName:'Catalog Admin'}});
 const seller=await db.user.create({data:{clerkUserId:subject(),displayName:'Seller Manager'}});
 const outsider=await db.user.create({data:{clerkUserId:subject(),displayName:'Other Seller'}});
 const auditor=await db.user.create({data:{clerkUserId:subject(),displayName:'Auditor'}});
 await db.adminMembership.createMany({data:[
  {userId:admin.id,role:'CATALOG',active:true},{userId:auditor.id,role:'AUDITOR',active:true}
 ]});
 const supplier=await db.supplier.create({data:{
  slug:slug(),legalName:'Catalog Supplier Ltd',displayName:'Catalog Supplier',approval:'APPROVED'
 }});
 const otherSupplier=await db.supplier.create({data:{
  slug:slug(),legalName:'Other Supplier Ltd',displayName:'Other Supplier',approval:'APPROVED'
 }});
 await db.supplierMember.createMany({data:[
  {userId:seller.id,supplierId:supplier.id,active:true,role:'CATALOG'},
  {userId:outsider.id,supplierId:otherSupplier.id,active:true,role:'CATALOG'}
 ]});
 for(const [t,u] of Object.entries({admin,seller,outsider,auditor}))tokens[t]=u.clerkUserId;
 Object.assign(store,{admin,seller,outsider,auditor,supplier,otherSupplier});
 const category=await send('post','/api/v2/admin/catalog/categories','admin',{slug:slug(),name:'New Testing Materials'});
 assert.equal(category.status,201);assert.equal(category.body.data.active,false);
 store.categoryId=category.body.data.id;
 const brand=await send('post','/api/v2/admin/catalog/brands','admin',{slug:slug(),name:'Test Brand'});
 assert.equal(brand.status,201);store.brandId=brand.body.data.id;
 let product=await send('post','/api/v2/admin/catalog/products','admin',{
  code:'CT-'+id().slice(0,8).toUpperCase(),name:'Cement Test 53 Grade',
  categoryId:store.categoryId,brandId:store.brandId,
  specification:{grade:'53',fireResistant:false},
 });
 assert.equal(product.status,422);
 const activated=await send('patch','/api/v2/admin/catalog/categories/'+store.categoryId,'admin',{active:true});
 assert.equal(activated.status,200);
 product=await send('post','/api/v2/admin/catalog/products','admin',{
  code:'CT-'+id().slice(0,8).toUpperCase(),name:'Cement Test 53 Grade',
  categoryId:store.categoryId,brandId:store.brandId,hsnCode:'2523',
  specification:{grade:'53',fireResistant:false},
 });
 assert.equal(product.status,201);assert.equal(product.body.data.active,false);
 store.productId=product.body.data.id;
 const before=await http.get('/api/v2/catalog/products?categoryId='+store.categoryId);
 assert.equal(before.status,200);assert.equal(before.body.data.items.length,0);
 const publication=await send('patch','/api/v2/admin/catalog/products/'+store.productId,'admin',{active:true});
 assert.equal(publication.status,200);assert.equal(publication.body.data.active,true);
 const after=await http.get('/api/v2/catalog/products?categoryId='+store.categoryId);
 assert.equal(after.status,200);
 assert(after.body.data.items.some(p=>p.id===store.productId));
 assert.equal((await http.get('/api/v2/catalog/categories')).status,200);
 assert.equal((await http.get('/api/v2/catalog/brands')).status,200);
 assert.equal((await http.get('/api/v2/catalog/units')).status,200);
 const forbidden=await send('post','/api/v2/admin/catalog/brands','auditor',{slug:slug(),name:'Unapproved'});
 assert.equal(forbidden.status,403);
});
test('pricing rejects floats, missing keys, unsupported fields, cross supplier and role bypasses',async()=>{
 const supplierId=store.supplier.id;
 const base={
  productId:store.productId,sku:'CT-'+id().slice(0,8).toUpperCase(),
  unitCode:'BAG',packSize:'1.000',minOrderQty:'1.000',stepQty:'1.000',
  maxOrderQty:'500.000',unitPrice:'315.2500',mrpPaise:'39900',
  taxRateBps:1800,taxInclusive:true
 };
 const url='/api/v2/suppliers/'+supplierId+'/listings';
 assert.equal((await send('post',url,'seller',base)).status,428);
 assert.equal((await send('post',url,'seller',{...base,unitPrice:315.25},{'Idempotency-Key':key()})).status,400);
 assert.equal((await send('post',url,'seller',{...base,admin:true},{'Idempotency-Key':key()})).status,400);
 assert.equal((await send('post',url,'outsider',base,{'Idempotency-Key':key()})).status,404);
 const idempotency=key();
 const created=await send('post',url,'seller',base,{'Idempotency-Key':idempotency});
 assert.equal(created.status,201,JSON.stringify(created.body));
 assert.equal(created.body.data.status,'PENDING');
 assert.equal(created.body.data.active,false);
 assert.equal(created.body.data.publishedAt,null);
 assert.equal(created.body.data.unitPrice,'315.25');
 assert.equal(created.body.data.mrpPaise,'39900');
 store.listingId=created.body.data.id;
 const replay=await send('post',url,'seller',base,{'Idempotency-Key':idempotency});
 assert.equal(replay.status,200);assert.equal(replay.body.replayed,true);
 assert.equal(replay.body.data.id,created.body.data.id);
 const changed=await send('post',url,'seller',{...base,unitPrice:'290.0000'},{'Idempotency-Key':idempotency});
 assert.equal(changed.status,409);
 const privateOther=await send('patch','/api/v2/suppliers/'+store.otherSupplier.id+'/listings/'+store.listingId,'seller',{
   expectedVersion:0,unitPrice:'1.0000'
 });
 assert.equal(privateOther.status,404);
 const outsiderEdit=await send('patch','/api/v2/suppliers/'+store.supplier.id+'/listings/'+store.listingId,'outsider',{
   expectedVersion:0,unitPrice:'1.0000'
 });
 assert.equal(outsiderEdit.status,404);
 const publicUrl='/api/v2/catalog/listings?productId='+store.productId;
 assert.equal((await http.get(publicUrl)).body.data.items.length,0);
 assert((await send('get','/api/v2/admin/catalog/listings/pending','admin')).body.data.items.some(x=>x.id===store.listingId));
 const approved=await send('post','/api/v2/admin/catalog/listings/'+store.listingId+'/review','admin',{decision:'APPROVE',expectedVersion:created.body.data.version});
 assert.equal(approved.status,200,JSON.stringify(approved.body));store.approvedVersion=approved.body.data.version;
 const listingPublic=await http.get(publicUrl);
 assert.equal(listingPublic.status,200);assert.equal(listingPublic.body.data.items.length,1);
});
test('supplier proposal accepts admin category definitions and protects master identity',async()=>{
 const category=await db.category.create({data:{slug:slug(),name:'Typed proposal category',active:true}});
 await db.categoryAttributeDefinition.create({data:{categoryId:category.id,key:'grade',label:'Grade',valueType:'CHOICE',choices:['43','53'],required:true}});
 const categories=await http.get('/api/v2/catalog/categories');
 assert.equal(categories.status,200);
 assert(categories.body.data.items.find(c=>c.id===category.id).attributeDefinitions.some(d=>d.key==='grade'&&d.required));
 const url='/api/v2/suppliers/'+store.supplier.id+'/listings';
 const base={productName:'Typed Cement Proposal',categoryId:category.id,unitCode:'BAG',unitPrice:'300.00',description:'A sample material description.'};
 const missing=await send('post',url,'seller',base,{'Idempotency-Key':key()});
 assert.equal(missing.status,422);assert.equal(missing.body.error.code,'REQUIRED_SPECIFICATION');
 const invalid=await send('post',url,'seller',{...base,specification:{grade:'99'}},{'Idempotency-Key':key()});
 assert.equal(invalid.status,422);assert.equal(invalid.body.error.code,'INVALID_TYPED_SPECIFICATION');
 const valid=await send('post',url,'seller',{...base,specification:{grade:'53'}},{'Idempotency-Key':key()});
 assert.equal(valid.status,201,JSON.stringify(valid.body));
 const product=await db.product.findUnique({where:{id:valid.body.data.productId}});
 assert.equal(product.active,false);assert.equal(product.description,base.description);assert.deepEqual(product.specification,{grade:'53'});
 const mutation=await send('post',url,'seller',{productId:store.productId,sku:'IMM-'+id().toUpperCase(),unitCode:'BAG',unitPrice:'300',description:'Overwrite'},{'Idempotency-Key':key()});
 assert.equal(mutation.status,400);assert.equal(mutation.body.error.code,'IMMUTABLE_PRODUCT_DETAILS');
});

test('supplier names a warehouse product but master and offer require admin publication',async()=>{
 const url='/api/v2/suppliers/'+store.supplier.id+'/listings';
 const created=await send('post',url,'seller',{
  productName:'Warehouse Cement 53',unitCode:'BAG',unitPrice:'250.0000',
  taxRateBps:1800,taxInclusive:true,
 },{'Idempotency-Key':key()});
 assert.equal(created.status,201,JSON.stringify(created.body));
 assert.equal(created.body.data.status,'PENDING');
 assert.equal(created.body.data.active,false);
 assert.equal(created.body.data.productName,'Warehouse Cement 53');
 const productId=created.body.data.productId,listingId=created.body.data.id;
 const urlReview='/api/v2/admin/catalog/listings/'+listingId+'/review';
 assert.equal((await http.get('/api/v2/catalog/products/'+productId)).status,404);
 assert.equal((await send('post',urlReview,'admin',{decision:'APPROVE',expectedVersion:0})).status,422);
 assert.equal((await send('patch','/api/v2/admin/catalog/products/'+productId,'admin',{active:true})).status,200);
 assert.equal((await http.get('/api/v2/catalog/listings?productId='+productId)).body.data.items.length,0);
 const approved=await send('post',urlReview,'admin',{decision:'APPROVE',expectedVersion:0});assert.equal(approved.status,200,JSON.stringify(approved.body));
 const visible=await http.get('/api/v2/catalog/products?search=Warehouse%20Cement');
 assert.equal(visible.status,200);
 assert(visible.body.data.items.some(item=>item.name==='Warehouse Cement 53'));
});
test('supplier photo stays private until independent catalog approval, then is served',async()=>{
 const jpeg=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64'); // real 1x1 JPEG: uploads are decoded/re-encoded, magic bytes alone no longer pass
 const uploaded=await http.post('/api/v2/suppliers/'+store.supplier.id+'/product-photos')
  .set(H('seller')).set('Content-Type','image/jpeg').send(jpeg);
 assert.equal(uploaded.status,201,JSON.stringify(uploaded.body));
 const imageUrl=uploaded.body.data.imageUrl;
 const created=await send('post','/api/v2/suppliers/'+store.supplier.id+'/listings','seller',{
  productName:'Photo Cement',unitCode:'BAG',unitPrice:'10.0000',
  taxRateBps:1800,taxInclusive:true,imageUrl,
 },{'Idempotency-Key':key()});
 assert.equal(created.status,201,JSON.stringify(created.body));
 assert.equal(created.body.data.imageUrl,null);
 assert.equal(uploaded.body.data.reviewStatus,'DRAFT');
 assert.equal((await http.get(imageUrl)).status,404);
 assert.equal((await send('get',uploaded.body.data.previewUrl,'seller')).status,200);
 assert.equal((await send('patch','/api/v2/admin/catalog/products/'+created.body.data.productId,'admin',{active:true})).status,200);
 const approval=await send('post','/api/v2/admin/catalog/photos/'+uploaded.body.data.id+'/review','admin',{decision:'APPROVED'});
 assert.equal(approval.status,200,JSON.stringify(approval.body));
 const file=await http.get(imageUrl);
 assert.equal(file.status,200);
 assert.equal(file.headers['content-type'],'image/jpeg');
 const found=await http.get('/api/v2/catalog/products?search=Photo%20Cement');
 assert(found.body.data.items.some(item=>item.name==='Photo Cement'&&item.imageUrl===imageUrl));
 const gif=Buffer.from('R0lGODlhAQABAIAAAExpcQAAACH5BAUAAAAALAAAAAABAAEAAAICRAEAOw==','base64');
 const gifUpload=await http.post('/api/v2/suppliers/'+store.supplier.id+'/product-photos')
  .set(H('seller')).set('Content-Type','image/gif').send(gif);
 assert.equal(gifUpload.status,201,JSON.stringify(gifUpload.body));
 const heic=Buffer.alloc(16);
 heic.writeUInt32BE(16,0);heic.write('ftyp',4);heic.write('heic',8);
 const heicUpload=await http.post('/api/v2/suppliers/'+store.supplier.id+'/product-photos')
  .set(H('seller')).set('Content-Type','image/heic').send(heic);
 assert.equal(heicUpload.status,415,JSON.stringify(heicUpload.body)); // undecodable HEIC fails closed, never stored raw with EXIF
 const junk=await http.post('/api/v2/suppliers/'+store.supplier.id+'/product-photos')
  .set(H('seller')).set('Content-Type','image/gif').send(Buffer.from('not-a-photo'));
 assert.equal(junk.status,415);
 const huge=Buffer.alloc(8*1024*1024+1,0);
 huge[0]=0xff;huge[1]=0xd8;huge[2]=0xff;
 const tooBig=await http.post('/api/v2/suppliers/'+store.supplier.id+'/product-photos')
  .set(H('seller')).set('Content-Type','image/jpeg').send(huge);
 assert.equal(tooBig.status,413);
});
test('verified supplier listings stay public through tier changes',async()=>{
 const url='/api/v2/suppliers/'+store.supplier.id+'/listings/'+store.listingId;
 let price=await send('put',url+'/price-tiers','seller',{
  expectedVersion:store.approvedVersion,
  tiers:[{minQty:'5.000',pricePerUnit:'300.0000'},{minQty:'10.000',pricePerUnit:'290.0000'}]
 });
 assert.equal(price.status,200,JSON.stringify(price.body));
 assert.equal(price.body.data.version,store.approvedVersion+1);
 assert.equal(price.body.data.status,'APPROVED');
 assert.equal(price.body.data.priceTiers.length,2);
 const submit=await send('post',url+'/submit','seller',{expectedVersion:store.approvedVersion+1});
 assert.equal(submit.status,409);
 const pending=await send('get','/api/v2/admin/catalog/listings/pending','admin');
 assert.equal(pending.status,200);
 assert.equal(pending.body.data.items.some(x=>x.id===store.listingId),false);
 const publicItems=await http.get('/api/v2/catalog/listings?productId='+store.productId);
 assert.equal(publicItems.status,200);
 const item=publicItems.body.data.items.find(x=>x.id===store.listingId);
 assert(item);assert.deepEqual(item.priceTiers,[]);
 assert.equal(item.mrpPaise,null);
 assert.equal(item.unitPrice,null);assert.equal(item.canAdd,false);
 const audited=await db.auditEvent.count({where:{entityType:'SupplierListing',entityId:store.listingId}});
 assert(audited>=2);
});
test('optimistic version conflict keeps an edited price public',async()=>{
 const url='/api/v2/suppliers/'+store.supplier.id+'/listings/'+store.listingId;
 const stale=await send('patch',url,'seller',{expectedVersion:0,unitPrice:'310.0000'});
 assert.equal(stale.status,409);assert.equal(stale.body.error.code,'LISTING_VERSION_CONFLICT');
 const change=await send('patch',url,'seller',{expectedVersion:store.approvedVersion+1,unitPrice:'305.0000'});
 assert.equal(change.status,200,JSON.stringify(change.body));
 assert.equal(change.body.data.status,'APPROVED');assert.equal(change.body.data.active,true);
 assert.equal(change.body.data.version,store.approvedVersion+2);
 const visible=await http.get('/api/v2/catalog/listings?productId='+store.productId);
 assert.equal(visible.body.data.items.length,1);
 assert.equal(visible.body.data.items[0].unitPrice,null);assert.equal(visible.body.data.items[0].canAdd,false);
 const invalid=await send('post',url+'/submit','seller',{expectedVersion:store.approvedVersion+2});
 assert.equal(invalid.status,409);
});
test('a selling price below existing quantity prices is rejected until those prices are lowered',async()=>{
 const url='/api/v2/suppliers/'+store.supplier.id+'/listings/'+store.listingId;
 const current=await db.supplierListing.findUniqueOrThrow({where:{id:store.listingId}});
 const blocked=await send('patch',url,'seller',{
   expectedVersion:current.version,unitPrice:'280.0000'
 });
 assert.equal(blocked.status,422);
 assert.equal(blocked.body.error.code,'INVALID_PRICE_TIERS');
 const revised=await send('put',url+'/price-tiers','seller',{
   expectedVersion:current.version,
   tiers:[{minQty:'5.000',pricePerUnit:'270.0000'},{minQty:'10.000',pricePerUnit:'260.0000'}]
 });
 assert.equal(revised.status,200,JSON.stringify(revised.body));
 assert.equal(revised.body.data.status,'APPROVED');
 assert.equal(revised.body.data.version,current.version+1);
 const oldEdit=await send('patch',url,'seller',{
   expectedVersion:current.version,unitPrice:'280.0000'
 });
 assert.equal(oldEdit.status,409);
 const changed=await send('patch',url,'seller',{
   expectedVersion:revised.body.data.version,unitPrice:'280.0000'
 });
 assert.equal(changed.status,200,JSON.stringify(changed.body));
 assert.equal(changed.body.data.status,'APPROVED');
 const visible=await http.get('/api/v2/catalog/listings?productId='+store.productId);
 const listing=visible.body.data.items.find(x=>x.id===store.listingId);
 assert(listing);
 assert.equal(listing.unitPrice,null);
 assert.deepEqual(listing.priceTiers,[]);
});

test('suspending supplier or listing makes it disappear from public catalog',async()=>{
 const row=await db.supplierListing.findUniqueOrThrow({where:{id:store.listingId}});
 const reject=await send('post','/api/v2/admin/catalog/listings/'+store.listingId+'/review','admin',{
  decision:'REJECT',expectedVersion:row.version
 });
 assert.equal(reject.status,409);
 await db.supplier.update({where:{id:store.supplier.id},data:{approval:'SUSPENDED',suspendedAt:new Date()}});
 let visible=await http.get('/api/v2/catalog/listings?productId='+store.productId);
 assert.equal(visible.body.data.items.length,0);
 const blocked=await send('patch','/api/v2/suppliers/'+store.supplier.id+'/listings/'+store.listingId,'seller',{
  expectedVersion:row.version,unitPrice:'299.0000'
 });
 assert.equal(blocked.status,404);
 await db.supplier.update({where:{id:store.supplier.id},data:{approval:'APPROVED',suspendedAt:null}});
 const suspend=await send('post','/api/v2/admin/catalog/listings/'+store.listingId+'/review','admin',{
  decision:'SUSPEND',expectedVersion:row.version
 });
 assert.equal(suspend.status,200);
 visible=await http.get('/api/v2/catalog/listings?productId='+store.productId);
 assert.equal(visible.body.data.items.length,0);
});
test('product conversion accepts exact non-floating multiplier and rejects identical units',async()=>{
 const url='/api/v2/admin/catalog/products/'+store.productId+'/conversions';
 const bad=await send('post',url,'admin',{fromUnit:'BAG',toUnit:'BAG',multiplier:'50.000000000'});
 assert.equal(bad.status,400);
 const good=await send('post',url,'admin',{fromUnit:'BAG',toUnit:'KG',multiplier:'50.000000000'});
 assert.equal(good.status,201,JSON.stringify(good.body));
 assert.equal(good.body.data.multiplier,'50');
});
test('category cannot deactivate while active products remain',async()=>{
 const url='/api/v2/admin/catalog/categories/'+store.categoryId;
 const disabled=await send('patch',url,'admin',{active:false});
 assert.equal(disabled.status,409);
 const change=await send('patch','/api/v2/admin/catalog/products/'+store.productId,'admin',{active:false});
 assert.equal(change.status,200);
 const done=await send('patch',url,'admin',{active:false});
 assert.equal(done.status,200);
});

test('rejected and pending offers cannot self-publish through supplier edits, tier replacement or submit',async()=>{
 const category=await db.category.create({data:{slug:slug(),name:'Moderation fixture',active:true}});
 const product=await db.product.create({data:{code:'MOD-'+id().toUpperCase(),name:'Moderation product',categoryId:category.id,active:true}});
 const offer=await db.supplierListing.create({data:{supplierId:store.supplier.id,productId:product.id,sku:'MOD-'+id().toUpperCase(),unitCode:'BAG',unitPrice:'100',status:'PENDING',active:false}});
 const url='/api/v2/suppliers/'+store.supplier.id+'/listings/'+offer.id;
 const review='/api/v2/admin/catalog/listings/'+offer.id+'/review';
 const publicUrl='/api/v2/catalog/listings?productId='+product.id;
 const reject=await send('post',review,'admin',{decision:'REJECT',expectedVersion:offer.version});
 assert.equal(reject.status,200,JSON.stringify(reject.body));assert.equal(reject.body.data.status,'REJECTED');
 const edit=await send('patch',url,'seller',{expectedVersion:reject.body.data.version,unitPrice:'90'});
 assert.equal(edit.status,200,JSON.stringify(edit.body));assert.equal(edit.body.data.status,'REJECTED');assert.equal(edit.body.data.active,false);
 const tier=await send('put',url+'/price-tiers','seller',{expectedVersion:edit.body.data.version,tiers:[{minQty:'5',pricePerUnit:'80'}]});
 assert.equal(tier.status,200,JSON.stringify(tier.body));assert.equal(tier.body.data.status,'REJECTED');assert.equal(tier.body.data.active,false);
 assert.equal(await db.supplierPriceTier.count({where:{listingId:offer.id,active:true}}),0);
 assert.equal((await http.get(publicUrl)).body.data.items.length,0);
 const submitted=await send('post',url+'/submit','seller',{expectedVersion:tier.body.data.version});
 assert.equal(submitted.status,200,JSON.stringify(submitted.body));assert.equal(submitted.body.data.status,'PENDING');assert.equal(submitted.body.data.active,false);
 const pendingEdit=await send('patch',url,'seller',{expectedVersion:submitted.body.data.version,unitPrice:'95'});
 assert.equal(pendingEdit.status,200,JSON.stringify(pendingEdit.body));assert.equal(pendingEdit.body.data.status,'PENDING');
 assert.equal((await http.get(publicUrl)).body.data.items.length,0);
 assert.equal((await send('post',url+'/submit','seller',{expectedVersion:pendingEdit.body.data.version})).status,409);
 const dual=await db.user.create({data:{clerkUserId:subject(),displayName:'Dual role reviewer'}});
 tokens.dual=dual.clerkUserId;
 await db.adminMembership.create({data:{userId:dual.id,role:'CATALOG',active:true}});
 await db.supplierMember.create({data:{userId:dual.id,supplierId:store.supplier.id,role:'OWNER',active:true}});
 assert.equal((await send('post',review,'dual',{decision:'APPROVE',expectedVersion:pendingEdit.body.data.version})).status,403);
 const approved=await send('post',review,'admin',{decision:'APPROVE',expectedVersion:pendingEdit.body.data.version});
 assert.equal(approved.status,200,JSON.stringify(approved.body));assert.equal(approved.body.data.status,'APPROVED');
 assert.equal((await http.get(publicUrl)).body.data.items.length,1);
 assert.equal(await db.supplierPriceTier.count({where:{listingId:offer.id,active:true}}),1);
});

test('configured category units are enforced for existing products and proposals',async()=>{
 const url='/api/v2/suppliers/'+store.supplier.id+'/listings';
 const category=await db.category.create({data:{slug:slug(),name:'Allowed unit test category',active:true}});
 const product=await db.product.create({data:{code:'UNIT-'+id().toUpperCase(),name:'Published unit test material',categoryId:category.id,active:true}});
 const visible=await http.get('/api/v2/catalog/products?categoryId='+category.id);assert.equal(visible.status,200);assert(visible.body.data.items.some(p=>p.id===product.id));
 const base={unitCode:'BAG',packSize:'1',minOrderQty:'1',stepQty:'1',unitPrice:'100',taxRateBps:0,taxInclusive:true};
 await db.unitOfMeasure.upsert({where:{code:'KG'},create:{code:'KG',name:'Kilogram',dimension:'MASS',scale:3,active:true},update:{active:true}});
 await db.categoryAllowedUnit.create({data:{categoryId:category.id,unitCode:'KG',active:true}});
 try {
 const existing=await send('post',url,'seller',{...base,productId:product.id,sku:'UNIT-'+id().toUpperCase()},{'Idempotency-Key':key()});
 assert.equal(existing.status,422,JSON.stringify(existing.body));assert.equal(existing.body.error.code,'CATEGORY_UNIT_NOT_ALLOWED');
 const proposal=await send('post',url,'seller',{...base,categoryId:category.id,productName:'Unit test material'},{'Idempotency-Key':key()});
 assert.equal(proposal.status,422,JSON.stringify(proposal.body));assert.equal(proposal.body.error.code,'CATEGORY_UNIT_NOT_ALLOWED');
 const valid=await send('post',url,'seller',{...base,unitCode:'KG',productId:product.id,sku:'UNIT-'+id().toUpperCase()},{'Idempotency-Key':key()});assert.equal(valid.status,201,JSON.stringify(valid.body));
 }finally{await db.categoryAllowedUnit.deleteMany({where:{categoryId:category.id,unitCode:'KG'}});}
});
