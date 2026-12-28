const test=require('node:test');
const assert=require('node:assert/strict');
const {publicProducts,publicListings,publicSuppliers}=require('../dist/catalog-read');
const id='00000000-0000-4000-8000-000000000001';
function mock(tx){return {...tx,$queryRaw:async()=>[{id}],$transaction:async work=>work({...tx,$queryRaw:async()=>[{id}]})};}
test('no-address product cards hide price and ADD without internal listing rows',async()=>{
 let query;const db=mock({product:{findMany:async input=>{query=input;return [{id,name:'Cement',gallery:[],images:[],familyId:null,netWeightKg:null,_count:{listings:1},listings:[{id,supplierId:id,unitPrice:'390.50',unitCode:'BAG',packSize:'1',minOrderQty:'1',taxRateBps:1800,taxInclusive:true,balances:[{onHandQty:'5',reservedQty:'0',warehouse:{supplierId:id}}],priceTiers:[]}]}];}}});
 const data=await publicProducts(db,{supplierId:id});
 assert.equal(data.items[0].fromPrice,null);assert.equal(data.items[0].fromUnit,null);assert.equal(data.items[0].priceStatus,'ADDRESS_REQUIRED');assert.equal(data.items[0].canAdd,false);assert.equal(data.items[0].requiresAddress,true);
 assert.equal(data.items[0].imageUrl,null);assert.deepEqual(data.items[0].images,[]);assert.equal(data.items[0].gallery,undefined);assert.equal(query.select.gallery.where.image.reviewStatus,'APPROVED');assert.equal(query.select.images.where.catalogReviewStatus,'APPROVED');assert.equal(data.items[0].listings,undefined);assert.equal(query.where.listings.some.supplierId,id);assert.equal(query.select.listings.where.supplierId,id);assert.equal(query.select.listings.where.supplier.approval,'APPROVED');
});
test('public storefront directory is bounded and selects no private supplier fields',async()=>{
 let query;const db=mock({supplier:{findMany:async input=>{query=input;return Array.from({length:21},(_,i)=>({id:String(i),displayName:'Supplier '+i}));}}});
 const data=await publicSuppliers(db);
 assert.equal(data.items.length,20);assert.equal(data.nextCursor,'19');assert.deepEqual(query.select,{id:true,displayName:true});assert.equal(query.where.approval,'APPROVED');assert.equal(query.where.suspendedAt,null);assert.equal(query.where.listings.some.status,'APPROVED');
 await assert.rejects(publicSuppliers(db,'invalid'));
});
test('supplier offers expose display name and preserve approved-only publication filters',async()=>{
 let query;const db=mock({supplierListing:{findMany:async input=>{query=input;return [{id,productId:id,supplierId:id,supplier:{displayName:'Local Materials'},sku:'CEM',unitCode:'BAG',packSize:'1',minOrderQty:'10',stepQty:'5',maxOrderQty:null,unitPrice:'390.00',mrpPaise:null,taxRateBps:1800,taxInclusive:true,status:'APPROVED',active:true,version:1,publishedAt:new Date(),priceTiers:[],balances:[]}];}}});
 const offers=await publicListings(db,id);assert.equal(offers[0].supplierName,'Local Materials');assert.equal(offers[0].unitPrice,null);assert.equal(offers[0].canAdd,false);assert.deepEqual(offers[0].priceTiers,[]);assert.equal(offers[0].supplier,undefined);assert.equal(query.where.supplier.suspendedAt,null);assert.deepEqual(query.select.supplier,{select:{displayName:true}});
});
