'use strict';
// Batch 9 master catalog lock: a supplier listing may only reference an
// existing admin master product. productName/categoryId/imageUrl/
// description/specification are rejected 422 by the runtime parser and are
// absent from the OpenAPI input schema; SKU is optional (server-generated).
const test=require('node:test');
const assert=require('node:assert/strict');
const spec=require('../openapi.json');
const route=spec.paths['/api/v2/suppliers/{supplierId}/listings'].post;
const schema=route.requestBody.content['application/json'].schema;
const {listingFields}=require('../dist/catalog-validation.js');
const id='11111111-1111-4111-8111-111111111111';
const valid={productId:id,unitCode:'BAG',unitPrice:'300.0000'};

test('listing create contract is one closed master-only shape',()=>{
 assert.equal(spec.openapi,'3.0.3');
 assert.equal(schema.$ref,'#/components/schemas/ListingCreate');
 const create=spec.components.schemas.ListingCreate;
 assert.equal(create.additionalProperties,false);
 assert.deepEqual([...create.required].sort(),['productId','unitCode','unitPrice']);
 for(const forbidden of ['productName','categoryId','imageUrl','description','specification'])
  assert.ok(!(forbidden in create.properties),forbidden);
 assert.ok(!spec.components.schemas.NewProductListingProposal);
});

test('runtime parser accepts master reference with or without SKU',()=>{
 assert.equal(listingFields(valid).productId,id);
 assert.equal(listingFields(valid).sku,undefined); // generated server-side
 assert.equal(listingFields({...valid,sku:'CEMENT-53'}).sku,'CEMENT-53');
 assert.doesNotThrow(()=>listingFields({...valid,maxOrderQty:null,mrpPaise:null,
  packSize:'1',minOrderQty:'1',stepQty:'1',taxRateBps:1800,taxInclusive:true}));
});

test('runtime parser rejects supplier product/category/photo/master edits with 422',()=>{
 const attempts=[
  {unitCode:'BAG',unitPrice:'300',productName:'Cement 53'},
  {...valid,productName:'Cement 53'},
  {...valid,categoryId:id},
  {...valid,imageUrl:'/api/v2/catalog/images/'+id},
  {...valid,description:'Overwrite master'},
  {...valid,specification:{grade:'53'}},
  {unitCode:'BAG',unitPrice:'300'}, // no productId at all
 ];
 for(const value of attempts)
  assert.throws(()=>listingFields(value),
   e=>e.status===422,JSON.stringify(value));
});

test('runtime parser still rejects invalid exact commercial fields',()=>{
 for(const value of [{...valid,unitPrice:'0'},{...valid,unitPrice:'01'},
   {...valid,unitPrice:300},{...valid,sku:'lowercase'},
   {...valid,packSize:'0'},{...valid,minOrderQty:'2',maxOrderQty:'1'},
   {...valid,mrpPaise:'9223372036854775808'},{...valid,taxRateBps:10001},
   {...valid,admin:true}])
  assert.throws(()=>listingFields(value),undefined,JSON.stringify(value));
});

test('update parser rejects image/product/category changes with 422',()=>{
 const patch={expectedVersion:0,unitPrice:'310.0000'};
 assert.doesNotThrow(()=>listingFields(patch,true));
 for(const value of [{...patch,imageUrl:'/api/v2/catalog/images/'+id},
   {...patch,productId:id},{...patch,productName:'Other'},
   {...patch,categoryId:id},{...patch,description:'Other'},
   {...patch,specification:{grade:'43'}}])
  assert.throws(()=>listingFields(value,true),
   e=>e.status===422,JSON.stringify(value));
});
