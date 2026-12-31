const test=require('node:test');
const assert=require('node:assert/strict');
const {publicProducts,publicListings,publicSuppliers}=require('../dist/catalog-read');
const id='00000000-0000-4000-8000-000000000001';
// Canonical dedupe raw rows carry id/productId/total (extra fields are
// ignored by the category-tree query sharing this mock).
function mock(tx){const raw=async(sql)=>{const text=(Array.isArray(sql)?sql:(sql.strings||[String(sql)])).join('?');
 if(text.includes('FROM "Supplier" s'))return Array.from({length:21},(_,i)=>({id:String(i),displayName:'Supplier '+i}));
 if(text.includes('WITH RECURSIVE visible'))return [{id}];
 if(text.includes('SELECT p.id FROM "Product" p'))return [{id}];
 return [{id,productId:id,total:1}];};
 return {...tx,$queryRaw:raw,$transaction:async work=>work({...tx,$queryRaw:raw})};}
test('no-address product cards hide price and ADD without internal listing rows',async()=>{
 let query;const listing={id,productId:id,supplierId:id,unitPrice:'390.50',unitCode:'BAG',packSize:'1',minOrderQty:'1',stepQty:'1',maxOrderQty:null,version:1,taxRateBps:1800,taxInclusive:true,balances:[{onHandQty:'5',reservedQty:'0',warehouse:{supplierId:id}}],priceTiers:[]};const db=mock({product:{findMany:async input=>{query=input;return [{id,name:'Cement',gallery:[],images:[],familyId:null,netWeightKg:null,_count:{listings:1},listings:[listing]}];}},supplierListing:{findMany:async()=>[listing]}});
 const data=await publicProducts(db,{supplierId:id});
 assert.equal(data.items[0].fromPrice,null);assert.equal(data.items[0].fromUnit,null);assert.equal(data.items[0].priceStatus,'ADDRESS_REQUIRED');assert.equal(data.items[0].canAdd,false);assert.equal(data.items[0].requiresAddress,true);
 assert.equal(data.items[0].imageUrl,null);assert.deepEqual(data.items[0].images,[]);assert.equal(data.items[0].gallery,undefined);assert.equal(query.select.gallery.where.image.reviewStatus,'APPROVED');assert.deepEqual(query.select.gallery.where.image.decodeVerifiedAt,{not:null});assert.equal(query.select.images,undefined,'legacy CATALOG_IMAGE media is not customer photo proof');assert.equal(data.items[0].listings,undefined);assert.deepEqual(query.where,{id:{in:[id]}});assert.equal(query.select.listings.where.supplierId,id);assert.equal(query.select.listings.where.supplier.approval,'APPROVED');
});
test('public storefront directory is bounded and selects no private supplier fields',async()=>{
 const db=mock({});
 const data=await publicSuppliers(db);
 assert.equal(data.items.length,20);assert.equal(data.nextCursor,'19');
 assert.deepEqual(Object.keys(data.items[0]).sort(),['displayName','id']);
 await assert.rejects(publicSuppliers(db,'invalid'));
});
test('supplier offers expose display name and preserve approved-only publication filters',async()=>{
 let query,rawSql;const db=mock({supplierListing:{findMany:async input=>{query=input;return [{id,productId:id,supplierId:id,supplier:{displayName:'Local Materials'},sku:'CEM',unitCode:'BAG',packSize:'1',minOrderQty:'10',stepQty:'5',maxOrderQty:null,unitPrice:'390.00',mrpPaise:null,taxRateBps:1800,taxInclusive:true,status:'APPROVED',active:true,version:1,publishedAt:new Date(),priceTiers:[],balances:[]}];}}});
 const transact=db.$transaction;
 db.$transaction=work=>transact(async tx=>{const raw=tx.$queryRaw;
  tx.$queryRaw=async(q,...rest)=>{const text=(Array.isArray(q)?q:(q.strings||[String(q)])).join('?');if(text.includes('DISTINCT ON'))rawSql=text;return raw(q,...rest);};
  return work(tx);});
 const offers=await publicListings(db,id);assert.equal(offers.items[0].supplierName,'Local Materials');assert.equal(offers.items[0].unitPrice,null);assert.equal(offers.items[0].canAdd,false);assert.deepEqual(offers.items[0].priceTiers,[]);assert.equal(offers.items[0].supplier,undefined);assert.equal(offers.nextCursor,null);
 // Canonical SQL (not the hydration query) owns approved-only filters:
 // approved, unsuspended supplier and a published, active listing.
 assert.match(rawSql,/s\.approval='APPROVED' AND s\."suspendedAt" IS NULL/);
 assert.match(rawSql,/l\.status='APPROVED' AND l\.active/);
 assert.match(rawSql,/l\."publishedAt" IS NOT NULL/);
 assert.deepEqual(query.where,{id:{in:[id]}});
 assert.deepEqual(query.select.supplier,{select:{displayName:true}});
});
const {areaProductCards}=require('../dist/catalog-read');
test('public search escapes LIKE wildcards instead of matching everything',async()=>{
 let query;const db=mock({product:{findMany:async input=>{query=input;return [];}}});
 await publicProducts(db,{search:'100%_\\'});
 const contains=query.where.AND[0].OR.map(x=>Object.values(x)[0].contains??Object.values(x)[0].name?.contains);
 assert.ok(contains.every(x=>x==='100\\%\\_\\\\'),JSON.stringify(contains));
});
test('address card ADD respects eligible family optionCount and carries free-above',async()=>{
 const row={id,code:'CEM',name:'Cement',description:null,hsnCode:null,specification:null,
  familyId:id,optionKey:'50',optionLabel:'50 kg',netWeightKg:'50',gallery:[],images:[],
  category:{id,name:'Concrete',slug:'concrete'},brand:null,_count:{listings:1},
  listings:[{id,supplierId:id,unitCode:'BAG',packSize:'1',minOrderQty:'1',maxOrderQty:null,
   stepQty:'1',version:1,unitPrice:'100',taxRateBps:0,taxInclusive:true,
   balances:[{onHandQty:'5',reservedQty:'0',warehouse:{supplierId:id}}],priceTiers:[]}]};
 const tx={product:{findMany:async()=>[row]}};
 const selection=optionCount=>[{productId:id,offerIds:[id],offerCount:1,supplierCount:1,
  optionCount,offerMeta:[{listingId:id,supplierName:'Local',deliveryFeePaise:'5500',
   minimumPaise:'50000',freeAbovePaise:'100000'}]}];
 const family=await areaProductCards(tx,selection(2),new Date());
 assert.equal(family[0].optionCount,2);
 assert.equal(family[0].canAdd,false,'family choice must not be bypassed by ADD');
 assert.equal(family[0].requiresOfferSelection,true);
 assert.equal(family[0].eligibleOffers[0].freeAbovePaise,'100000');
 assert.equal(family[0].eligibleOffers[0].minimumPaise,'50000');
 const single=await areaProductCards(tx,selection(1),new Date());
 assert.equal(single[0].canAdd,true);
});
