'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),{randomUUID}=require('node:crypto'),request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21'),{createV21App}=require('../dist/app'),{InMemoryTestLimiter}=require('../dist/rateLimit');
const {approveProductPhoto}=require('./integration-db.cjs');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();test.after(()=>db.$disconnect());const k=()=>randomUUID();
const api=request(createV21App({db,allowedOrigins:[],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{}}));
const f={};
const path='/api/v2/catalog';
async function listing(s,p,unit,price,pack='1',publishedAt=new Date(Date.now()-1000)){
 return db.supplierListing.create({data:{supplierId:s.id,productId:p.id,sku:k(),unitCode:unit.code,unitPrice:price,packSize:pack,status:'APPROVED',active:true,publishedAt}});
}
async function stock(s,l,qty){
 const w=await db.warehouse.create({data:{supplierId:s.id,code:k(),name:'Warehouse',active:true}});
 return db.inventoryBalance.create({data:{listingId:l.id,warehouseId:w.id,onHandQty:qty}});
}
test('catalog fixture has active ancestry, physical options, independent seller offers and real stock',async()=>{
 f.root=await db.category.create({data:{slug:k(),name:'Parent',active:true}});
 f.leaf=await db.category.create({data:{slug:k(),name:'Leaf',parentId:f.root.id,active:true}});
 f.other=await db.category.create({data:{slug:k(),name:'Other',active:true}});
 f.hiddenRoot=await db.category.create({data:{slug:k(),name:'Hidden parent',active:false}});
 f.hiddenLeaf=await db.category.create({data:{slug:k(),name:'Hidden child',active:true,parentId:f.hiddenRoot.id}});
 f.brand=await db.brand.create({data:{slug:k(),name:'Fixture brand'}});
 f.family=await db.productFamily.create({data:{code:k(),name:'AAC blocks',categoryId:f.leaf.id,brandId:f.brand.id,active:true}});
 const product=(name,optionKey,weight)=>db.product.create({data:{code:k(),name,categoryId:f.leaf.id,brandId:f.brand.id,familyId:f.family.id,optionKey,optionLabel:name,netWeightKg:weight,active:true}});
 f.a=await product('AAC 4 inch','4-inch','10');f.b=await product('AAC 6 inch','6-inch','15');
 f.hidden=await db.product.create({data:{code:k(),name:'Hidden product',categoryId:f.hiddenLeaf.id,active:true}});
 f.similar=await db.product.create({data:{code:k(),name:'Similar material',categoryId:f.leaf.id,active:true}});
 f.s1=await db.supplier.create({data:{slug:k(),legalName:'Seller A',displayName:'Seller A',approval:'APPROVED'}});
 f.s2=await db.supplier.create({data:{slug:k(),legalName:'Seller B',displayName:'Seller B',approval:'APPROVED'}});
 f.unit=await db.unitOfMeasure.create({data:{code:'CI'+k().slice(0,8),name:'Piece',dimension:'COUNT',active:true}});
 f.cheap=await listing(f.s1,f.a,f.unit,'10');await stock(f.s1,f.cheap,'0');
 f.good=await listing(f.s2,f.a,f.unit,'50');await stock(f.s2,f.good,'20');
 f.s3=await db.supplier.create({data:{slug:k(),legalName:'Seller C',displayName:'Seller C',approval:'APPROVED'}});
 f.future=await listing(f.s3,f.a,f.unit,'1','1',new Date(Date.now()+86400000));await stock(f.s3,f.future,'20');
 f.bOffer=await listing(f.s1,f.b,f.unit,'70');await stock(f.s1,f.bOffer,'20');
 f.simOffer=await listing(f.s2,f.similar,f.unit,'20');await stock(f.s2,f.simOffer,'20');
 f.hiddenOffer=await listing(f.s1,f.hidden,f.unit,'5');await stock(f.s1,f.hiddenOffer,'20');
 f.image=await db.catalogImage.create({data:{mimeType:'image/png',bytes:Buffer.from([137,80,78,71]),reviewStatus:'APPROVED',decodeVerifiedAt:new Date()}});
 await db.category.update({where:{id:f.leaf.id},data:{imageId:f.image.id,popularOrder:1}});
 await db.category.update({where:{id:f.hiddenLeaf.id},data:{imageId:f.image.id}});
 await db.productGalleryImage.create({data:{productId:f.a.id,imageId:f.image.id,position:0}});
 f.privateImage=await db.catalogImage.create({data:{mimeType:'image/png',bytes:Buffer.from([137,80,78,71]),reviewStatus:'APPROVED',decodeVerifiedAt:new Date()}});
 await db.productGalleryImage.create({data:{productId:f.hidden.id,imageId:f.privateImage.id,position:0}});
 for(const p of [f.b,f.similar])await approveProductPhoto(db,p.id);
 await db.categoryAttributeDefinition.create({data:{categoryId:f.leaf.id,key:'grade',label:'Grade',valueType:'TEXT',required:true}});
});
test('parent includes descendants, approved category image is served and hidden ancestry is excluded',async()=>{
 const r=await api.get(path+'/products?categoryId='+f.root.id);assert.equal(r.status,200,JSON.stringify(r.body));
 assert(r.body.data.items.some(x=>x.id===f.a.id));assert(r.body.data.items.some(x=>x.id===f.b.id));assert(!r.body.data.items.some(x=>x.id===f.hidden.id));
 assert.equal((await api.get(path+'/products?categoryId='+f.hiddenRoot.id)).body.data.items.length,0);
 assert.equal((await api.get(path+'/products/'+f.hidden.id)).status,404);
 assert.equal((await api.get(path+'/listings?productId='+f.hidden.id)).body.data.items.length,0);
 assert.equal((await api.get(path+'/images/'+f.privateImage.id)).status,404);
 const categories=await api.get(path+'/categories');assert.equal(categories.status,200);
 assert(categories.body.data.items.some(x=>x.id===f.leaf.id&&x.imageUrl===path+'/images/'+f.image.id));
 assert(!categories.body.data.items.some(x=>x.id===f.hiddenLeaf.id));
 assert.equal((await api.get(path+'/images/'+f.image.id)).status,200);
});
test('product detail counts physical options separately from sellers and never advertises stockless or future price',async()=>{
 const result=await api.get(path+'/products/'+f.a.id);assert.equal(result.status,200,JSON.stringify(result.body));
 const p=result.body.data;assert.equal(p.familyId,f.family.id);assert.equal(p.optionCount,2);assert.equal(p.supplierCount,2);assert.equal(p.offerCount,2);
 assert.equal(p.netWeightKg,'10');assert.equal(p.fromPrice,null);assert.equal(p.fromListingId,null);assert.equal(p.priceStatus,'ADDRESS_REQUIRED');assert.equal(p.canAdd,false);assert.equal(p.stockStatus,'SUFFICIENT');assert.equal(p.availabilityScope,'STOCK_ONLY');
 assert.equal(p.attributeDefinitions[0].label,'Grade');
 const options=await api.get(path+'/products/'+f.a.id+'/options');assert.equal(options.status,200);assert.deepEqual(new Set(options.body.data.items.map(x=>x.id)),new Set([f.a.id,f.b.id]));
 const offers=await api.get(path+'/products/'+f.a.id+'/offers');assert.equal(offers.status,200);assert.deepEqual(new Set(offers.body.data.items.map(x=>x.id)),new Set([f.cheap.id,f.good.id]));
 assert.equal(offers.body.data.items.find(x=>x.id===f.cheap.id).stockStatus,'OUT_OF_STOCK');
 const similar=await api.get(path+'/products/'+f.a.id+'/similar');assert.equal(similar.status,200);assert(similar.body.data.items.some(x=>x.id===f.similar.id));assert(!similar.body.data.items.some(x=>x.id===f.b.id));
 const brand=await api.get(path+'/products?brandId='+f.brand.id);assert.equal(brand.status,200);assert(brand.body.data.items.every(x=>x.brand.id===f.brand.id));
});
test('S03 search by physical weight, combined name, visible code and Unicode',async()=>{
 for(const [term,expected,excluded] of [['10 kg',f.a.id,f.b.id],['AAC 15kg',f.b.id,f.a.id],[f.a.code,f.a.id,f.b.id]]){
  const response=await api.get(path+'/products').query({categoryId:f.root.id,search:term});
  assert.equal(response.status,200,JSON.stringify(response.body));
  assert(response.body.data.items.some(x=>x.id===expected));
  assert(!response.body.data.items.some(x=>x.id===excluded));
 }
 const response=await api.get(path+'/products').query({categoryId:f.root.id,search:'సిమెంట్'});
 assert.equal(response.status,200,JSON.stringify(response.body));
 assert.deepEqual(response.body.data.items,[]);
});
test('incompatible pack bases require explicit offer choice instead of an artificial minimum',async()=>{
 const s4=await db.supplier.create({data:{slug:k(),legalName:'Seller D',displayName:'Seller D',approval:'APPROVED'}});
 const another=await listing(s4,f.a,f.unit,'30','2');await stock(s4,another,'20');
 const r=await api.get(path+'/products/'+f.a.id);assert.equal(r.status,200);assert.equal(r.body.data.fromPrice,null);assert.equal(r.body.data.fromListingId,null);assert.equal(r.body.data.priceStatus,'ADDRESS_REQUIRED');assert.equal(r.body.data.canAdd,false);assert.equal(r.body.data.optionCount,2);
 await db.productFamily.update({where:{id:f.family.id},data:{active:false}});
 assert.equal((await api.get(path+'/products/'+f.a.id)).status,404);
 assert.equal((await api.get(path+'/products/'+f.a.id+'/offers')).body.data.items.length,0);
});
