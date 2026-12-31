'use strict';
// Batch 7 backend unit tests (no database): pagination defaults/bounds,
// COD child DTO fields, snapshot states, optionCount unfiltered,
// offers cap boundary, audit-role literals, OpenAPI limit bounds.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const {parseLimit,assertPageFlag}=require('../dist/pagination.js');
const {codChildFields}=require('../dist/cod-child.js');
const {resolveSettingsSnapshot}=require('../dist/marketplace-settings.js');
const {publicProducts,areaProductCards}=require('../dist/catalog-read.js');
const {addressProductOffers}=require('../dist/address-catalog.js');
const {Prisma}=require('../../generated/buildto-v21');
const id='00000000-0000-4000-8000-000000000001';
const id2='00000000-0000-4000-8000-000000000002';

test('pagination limit boundaries: 0/51/101/abc fail closed, page=true is a no-op',()=>{
 for(const bad of ['0','51','101','abc','1.5','-1','',' 5','5 '])
  assert.throws(()=>parseLimit(bad,25,50,'Test'),/INVALID_LIMIT|page size/,bad);
 assert.equal(parseLimit('50',25,50,'Test'),50);
 assert.equal(parseLimit('51',25,100,'Test'),51);
 assert.equal(parseLimit(undefined,25,50,'Test'),25);
 assertPageFlag(undefined);assertPageFlag('true');
 assert.throws(()=>assertPageFlag('false'));
 assert.throws(()=>assertPageFlag('1'));
});

test('OpenAPI limit params carry real bounds and parseLimit enforces them',()=>{
 const spec=require('../openapi.json');
 let checked=0;
 for(const [route,verbs] of Object.entries(spec.paths))
  for(const [method,op] of Object.entries(verbs))
   for(const p of op.parameters||[]){
    if(p.name!=='limit')continue;
    checked++;
    assert.equal(p.schema.type,'integer',route);
    assert.equal(p.schema.minimum,1,route+' '+method);
    assert.ok([50,100].includes(p.schema.maximum),route+' max '+p.schema.maximum);
    assert.throws(()=>parseLimit(String(p.schema.maximum+1),25,p.schema.maximum,'Spec'));
    assert.throws(()=>parseLimit('0',25,p.schema.maximum,'Spec'));
    assert.throws(()=>parseLimit('abc',25,p.schema.maximum,'Spec'));
    assert.equal(parseLimit(String(p.schema.maximum),25,p.schema.maximum,'Spec'),p.schema.maximum);
   }
 assert.ok(checked>=8,'expected pagination limit params, got '+checked);
 // Cursor routes for the Batch 7 lists exist in the spec.
 for(const route of ['/api/v2/orders','/api/v2/suppliers/{supplierId}/orders',
  '/api/v2/support/cases','/api/v2/admin/support/cases',
  '/api/v2/orders/{orderId}/refunds','/api/v2/admin/finance/refunds',
  '/api/v2/me/catalog/products/{productId}/similar',
  '/api/v2/me/catalog/products/{productId}/options'])
  assert.ok(spec.paths[route]?.get,route);
});

test('COD child fields: due/obligation/status, dead child void, voided attempt not COD',()=>{
 const cod=[{provider:'MANUAL',paymentMethod:'COD',status:'PENDING'}];
 assert.deepEqual(codChildFields({status:'CONFIRMED',totalPaise:25000n,codRecordedPaise:0n,codVerifiedPaise:0n},cod),
  {codObligationAmountPaise:'25000',codCollectionDuePaise:'25000',codStatus:'DUE'});
 assert.equal(codChildFields({status:'DELIVERED',totalPaise:25000n,codRecordedPaise:25000n,codVerifiedPaise:0n},cod).codStatus,'RECORDED_UNVERIFIED');
 assert.equal(codChildFields({status:'DELIVERED',totalPaise:25000n,codRecordedPaise:25000n,codVerifiedPaise:25000n},cod).codStatus,'VERIFIED');
 const dead=codChildFields({status:'REJECTED',totalPaise:25000n,codRecordedPaise:0n,codVerifiedPaise:0n},cod);
 assert.deepEqual(dead,{codObligationAmountPaise:'25000',codCollectionDuePaise:'0',codStatus:'VOID'});
 assert.equal(codChildFields({status:'CONFIRMED',totalPaise:25000n},
  [{provider:'MANUAL',paymentMethod:'COD',status:'CANCELLED'}]).codStatus,'NOT_COD');
 assert.equal(codChildFields({status:'CONFIRMED',totalPaise:25000n},[]).codCollectionDuePaise,null);
});

test('settings snapshot states: absent vs invalid vs valid',()=>{
 assert.equal(resolveSettingsSnapshot({city:'X'}).kind,'absent');
 assert.equal(resolveSettingsSnapshot(null).kind,'invalid'); // non-object snapshot is corruption, fail closed
 assert.equal(resolveSettingsSnapshot({marketplaceSettings:{bogus:1}}).kind,'invalid');
 assert.equal(resolveSettingsSnapshot({marketplaceSettings:'junk'}).kind,'invalid');
 const valid=resolveSettingsSnapshot({marketplaceSettings:{version:2,codEnabled:true,
  codLimitPaise:null,supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:120}});
 assert.equal(valid.kind,'valid');assert.equal(valid.snapshot.version,2);
});

test('optionCount unfiltered by search-one-sibling and supplier filter',async()=>{
 const row={id,code:'CEM',name:'Cement 50',gallery:[],images:[],familyId:id2,
  netWeightKg:null,_count:{listings:1},category:{id,name:'C',slug:'c'},brand:null,
  listings:[{id,supplierId:id,unitCode:'BAG',packSize:'1',minOrderQty:'1',maxOrderQty:null,
   stepQty:'1',version:1,unitPrice:'100',taxRateBps:0,taxInclusive:true,
   balances:[{onHandQty:'5',reservedQty:'0',warehouse:{supplierId:id}}],priceTiers:[]}]};
 let familySql='';
 // Sellable page ids, canonical dedupe and family option count are raw
 // SQL now; dispatch by SQL shape. Listing rows load through the
 // supplierListing delegate.
 const tx={product:{findMany:async()=>[row]},
  supplierListing:{findMany:async()=>[{...row.listings[0],productId:id}]},
  $queryRaw:async(sql)=>{const text=(Array.isArray(sql)?sql:(sql.strings||[String(sql)])).join('?');
   if(text.includes('COUNT(DISTINCT p.id)')){familySql=text;return [{familyId:id2,n:2}];}
   if(text.includes('WITH RECURSIVE visible'))return [{id}];
   if(text.includes('SELECT p.id FROM "Product" p'))return [{id}];
   return [{id,productId:id,total:1}];}};
 const db={...tx,$transaction:async work=>work(tx)};
 // Search matches only this sibling; supplier filter names one supplier.
 const data=await publicProducts(db,{search:'Cement 50',supplierId:id,categoryId:id});
 assert.equal(data.items[0].optionCount,2,'search/supplier filter must not collapse options');
 assert.match(familySql,/COUNT\(DISTINCT p\.id\)/);
 assert.ok(!familySql.includes('l."supplierId"='),
  'option count must not be supplier-scoped');
});

test('address catalog SQL counts family options unfiltered; tier policy in eligible SQL',()=>{
 const src=fs.readFileSync(path.join(__dirname,'../src/address-catalog.ts'),'utf8');
 assert.match(src,/family_offers/);
 assert.match(src,/FROM family_products p\s+JOIN family_offers/);
 assert.ok(!/FROM visible_products p\s+JOIN eligible_offers e ON e\."productId"=p\.id\s+WHERE p\."familyId"=page\."familyId"/.test(src),
  'optionCount must not count from search/category/supplier-filtered visible_products');
 for(const file of ['address-catalog.ts','featured.ts','best-selling.ts','nearby-suppliers.ts']){
  const text=fs.readFileSync(path.join(__dirname,'../src',file),'utf8');
  assert.match(text,/priceableListingSql/,file+' must exclude unpriceable tiers');
  assert.match(text,/offerMeta|nearby/,file);
 }
 for(const file of ['featured.ts','best-selling.ts']){
  const text=fs.readFileSync(path.join(__dirname,'../src',file),'utf8');
  for(const field of ['supplierName','deliveryFeePaise','minimumPaise','freeAbovePaise'])
   assert.ok(text.includes(field),file+' offerMeta missing '+field);
 }
});

test('area card offers carry priceTiers and truncation flag',async()=>{
 const tier={minQty:new Prisma.Decimal(10),pricePerUnit:new Prisma.Decimal(90),
  effectiveFrom:new Date(),effectiveUntil:null};
 const row={id,code:'CEM',name:'Cement',gallery:[],images:[],familyId:null,
  netWeightKg:null,_count:{listings:1},category:{id,name:'C',slug:'c'},brand:null,
  listings:[{id,supplierId:id,unitCode:'BAG',packSize:'1',minOrderQty:'1',maxOrderQty:null,
   stepQty:'1',version:1,unitPrice:'100',taxRateBps:0,taxInclusive:true,
   balances:[{onHandQty:'50',reservedQty:'0',warehouse:{supplierId:id}}],priceTiers:[tier]}]};
 const tx={product:{findMany:async()=>[row]}};
 const cards=await areaProductCards(tx,[{productId:id,offerIds:[id],offerCount:1,
  supplierCount:1,optionCount:1,offerMeta:[{listingId:id,supplierName:'Local',
  deliveryFeePaise:'5000',minimumPaise:'0',freeAbovePaise:null}]}],new Date());
 assert.equal(cards[0].eligibleOffers[0].priceTiers.length,1);
 assert.equal(cards[0].eligibleOffers[0].priceTiers[0].pricePerUnit,'90');
 assert.equal(cards[0].eligibleOffers[0].priceTiersTruncated,false);
 assert.equal(cards[0].eligibleOffers[0].supplierName,'Local');
});

test('offers cap boundary: 51 eligible offers -> 50 + cursor + remainder 1',async()=>{
 const uuid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
 const offerRow=n=>({listingId:uuid(n),supplierId:uuid(n+1000),supplierName:'S'+n,deliveryFeePaise:'5000',
  minimumPaise:'0',freeAbovePaise:null,areaId:id});
 const listingRow=n=>({id:uuid(n),productId:id,supplierId:uuid(n+1000),
  supplier:{displayName:'S'+n},sku:'SKU'+n,unitCode:'BAG',
  packSize:new Prisma.Decimal(1),minOrderQty:new Prisma.Decimal(1),
  stepQty:new Prisma.Decimal(1),maxOrderQty:null,unitPrice:new Prisma.Decimal(100),
  mrpPaise:null,taxRateBps:0,taxInclusive:true,status:'APPROVED',active:true,
  version:1,publishedAt:new Date(),priceTiers:[],balances:[]});
 let offersCall=0;
 const tx={
  address:{findFirst:async()=>({id})},
  product:{findFirst:async()=>({id})},
  supplierListing:{findMany:async input=>input.where.id.in.map(x=>listingRow(Number(x.slice(-12))))},
  $queryRaw:async()=>{
   // First raw query is activeCategoryIds, then the offers query.
   offersCall++;
   if(offersCall===1)return [{id}];
   if(offersCall===2)return Array.from({length:51},(_,i)=>offerRow(i+1));
   return [offerRow(51)];
  }};
 const db={...tx,$transaction:async work=>work(tx)};
 const page1=await addressProductOffers(db,id,id,id);
 assert.equal(page1.items.length,50);
 assert.ok(page1.nextCursor,'51st offer must produce a cursor');
 assert.equal(page1.items[0].supplierName,'S1');
 const page2=await addressProductOffers(db,id,id,id,page1.nextCursor);
 assert.equal(page2.items.length,1,'remainder is exactly the 51st offer');
 assert.equal(page2.items[0].listingId,uuid(51));
 assert.equal(page2.nextCursor,null);
 // Cursor bound to address+product: replay under another product fails.
 await assert.rejects(addressProductOffers(db,id,id2,id,page1.nextCursor),
  err=>err.code==='INVALID_CURSOR'||err.status===400);
});

test('no hardcoded functional audit roles remain (actual access.role only)',()=>{
 const srcDir=path.join(__dirname,'../src');
 const banned=/actorRole:'(ADMIN_CATALOG|ADMIN_FINANCE|ADMIN_SUPPORT|ADMIN_PROMOTION|ADMIN_OPERATIONS|ADMIN_OWNER|ADMIN_DELIVERY|SUPPLIER_CATALOG|SUPPLIER_DELIVERY|SUPPLIER_FULFILLMENT|SUPPLIER_INVENTORY|SUPPLIER_FINANCE|DELIVERY_CONFIG|FINANCE)'/;
 for(const file of fs.readdirSync(srcDir).filter(f=>f.endsWith('.ts'))){
  const text=fs.readFileSync(path.join(srcDir,file),'utf8');
  assert.ok(!banned.test(text),file+' still hardcodes a functional audit role');
 }
});

test('support/refund/supplier-order lists default to {items,nextCursor}',async()=>{
 const {customerCases}=require('../dist/support-service.js');
 const db={supportCase:{findMany:async()=>[]}};
 assert.deepEqual(await customerCases(db,id),{items:[],nextCursor:null,hasMore:false,truncated:false});
 await assert.rejects(customerCases(db,id,undefined,undefined,undefined,'101'));
 await assert.rejects(customerCases(db,id,undefined,undefined,undefined,'abc'));
 await assert.rejects(customerCases(db,id,undefined,'false'));
 const {customerRefunds}=require('../dist/refund-service.js');
 const rdb={purchaseOrder:{findFirst:async()=>({id})},
  refundRequest:{findMany:async()=>[]}};
 assert.deepEqual(await customerRefunds(rdb,id,id),{items:[],nextCursor:null});
 await assert.rejects(customerRefunds(rdb,id,id,{limit:'0'}));
 const {supplierOrders}=require('../dist/fulfillment-service.js');
 const sdb={supplierMember:{findUnique:async()=>({role:'OWNER',active:true,revokedAt:null,
    supplier:{approval:'APPROVED',suspendedAt:null}})},
  supplierOrder:{findMany:async()=>[]},
  appSetting:{findUnique:async()=>null}};
 assert.deepEqual(await supplierOrders(sdb,id,id),{items:[],nextCursor:null});
 // Cursor without page=true accepted (anchor lookup), page=true no-op.
 sdb.supplierOrder.findFirst=async()=>({id,createdAt:new Date()});
 assert.deepEqual(await supplierOrders(sdb,id,id,{cursor:id}),{items:[],nextCursor:null});
 assert.deepEqual(await supplierOrders(sdb,id,id,{page:'true',cursor:id,limit:'51'}),
  {items:[],nextCursor:null});
 await assert.rejects(supplierOrders(sdb,id,id,{limit:'101'}));
});
