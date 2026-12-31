'use strict';
// Neo PR145 re-review contract guards that do not need a database:
// the master-catalog migration must force off (not merely read-hide)
// every invalid publish class before the one-visible-offer index, and
// customer photo proof is the admin gallery only.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {listingDTO,publicProducts}=require('../dist/catalog-read.js');
const id='00000000-0000-4000-8000-000000000001';

test('migration forces off inactive supplier/product/unit, GST and price rows',()=>{
 const sql=fs.readFileSync(path.join(__dirname,
  '../../prisma/v21/migrations/20261230_splyzo_batch9_master_catalog_invariants/migration.sql'),'utf8');
 const block=sql.slice(sql.indexOf('-- d. Invalid publish terms'));
 assert.ok(block.length>0,'invalid-terms forced-off block present');
 for(const needle of [
  "s.approval<>'APPROVED'",'s."suspendedAt" IS NOT NULL',
  'NOT p.active','visible_categories','"ProductFamily"',
  '"UnitOfMeasure"','"CategoryAllowedUnit"',
  "s.\"gstRegistration\"='REGULAR'",'s."verifiedAt" IS NOT NULL','s.gstin ~',
  'l."unitPrice"<=0','l."mrpPaise"',
  "'SUPPLIER_SUSPENDED'","'PRODUCT_DEACTIVATED'","'CATEGORY_UNIT_REMOVED'",
  "'GST_UNVERIFIED'","'INVALID_PRICE'",
  'MASTER_FORCED_OFF','"AuditEvent"','"OutboxEvent"',
 ])assert.ok(block.includes(needle),'migration block missing '+needle);
 assert.ok(block.indexOf('MASTER_FORCED_OFF')<
  block.indexOf('CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"'),
  'forced-off runs before the one-visible-offer index');
});

test('listingDTO never presents legacy product.imageUrl as master photo',()=>{
 const base={id,productId:id,supplierId:id,sku:'SKU',unitCode:'BAG',
  packSize:'1',minOrderQty:'1',stepQty:'1',maxOrderQty:null,unitPrice:'300',
  mrpPaise:null,taxRateBps:1800,taxInclusive:true,status:'APPROVED',
  active:true,version:1,publishedAt:new Date(),priceTiers:[]};
 assert.equal(listingDTO({...base,
  product:{name:'Cement',imageUrl:'/api/v2/catalog/images/legacy'}}).imageUrl,null);
 assert.equal(listingDTO({...base,
  product:{name:'Cement',imageUrl:'/api/v2/catalog/images/legacy',gallery:[]}}).imageUrl,null);
 assert.equal(listingDTO({...base,
  product:{name:'Cement',imageUrl:'/api/v2/catalog/images/legacy',
   gallery:[{imageId:id}]}}).imageUrl,'/api/v2/catalog/images/'+id);
});

test('customer card images are admin gallery only, legacy media excluded',async()=>{
 const galleryId='00000000-0000-4000-8000-000000000002';
 const legacyId='00000000-0000-4000-8000-000000000003';
 let query;
 const row={id,code:'CEM',name:'Cement',description:null,hsnCode:null,
  specification:null,familyId:null,optionKey:null,optionLabel:null,
  netWeightKg:null,gallery:[{imageId:galleryId,position:1}],
  images:[{id:legacyId,position:0}],
  category:{id,name:'Concrete',slug:'concrete'},brand:null,
  _count:{listings:0},listings:[]};
 // Canonical dedupe hydration reads listing rows through the
 // supplierListing delegate; this card has no offers, so both the
 // canonical query (productId/total shape) and hydration are empty.
 const db={$queryRaw:async()=>[{id,productId:id,total:0}],
  $transaction:async work=>work({$queryRaw:async()=>[{id,productId:id,total:0}],
   supplierListing:{findMany:async()=>[]},
   product:{findMany:async input=>{query=input;return [row];}}})};
 const data=await publicProducts(db,{});
 assert.deepEqual(data.items[0].images,[{id:galleryId,position:1}]);
 assert.equal(data.items[0].imageUrl,'/api/v2/catalog/images/'+galleryId);
 assert.equal(query.select.images,undefined,
  'legacy CATALOG_IMAGE relation is not even selected for customer cards');
});
