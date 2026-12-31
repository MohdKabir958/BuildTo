'use strict';
// Neo PR145 B1/B2 wire contract (no DB): the shared fixture must match the
// OpenAPI schemas and the vendor app's flat picker parse expectations.
const test=require('node:test');
const assert=require('node:assert/strict');
const fixture=require('./fixtures/master-catalog-contract.json');
const spec=require('../openapi.json');
const schemas=spec.components.schemas;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

test('picker item is flat vendor-parseable with nested mirrors',()=>{
 const item=fixture.pickerItem;
 assert.match(item.id,uuid);
 assert.match(item.categoryId,uuid);
 assert.equal(item.category.id,item.categoryId);
 assert.equal(item.categoryName,item.category.name);
 assert.equal(item.brandId,null);
 assert.equal(item.brandName,null);
 assert.equal(item.brand,null);
 assert.equal(item.imageUrl,item.coverImageUrl);
 assert.ok(item.imageUrl.startsWith('/api/v2/catalog/images/'));
 assert.equal(item.hasPhoto,true);
 assert.equal(item.hasPhoto,item.hasApprovedPhoto);
 assert.deepEqual(Object.keys(item).sort(),
  Object.keys(schemas.MasterProductItem.properties).sort());
 assert.deepEqual([...schemas.MasterProductItem.required].sort(),
  Object.keys(item).sort());
});

test('first ON expectedVersion null and OFF id-null shapes are contractual',()=>{
 assert.equal(fixture.toggleOnRequestFirstTime.expectedVersion,null);
 assert.equal(schemas.MasterToggleInput.properties.expectedVersion.nullable,true);
 assert.equal(schemas.MasterToggleInput.properties.unitCode.nullable,true);
 const off=fixture.toggleOffNeverListedResponse;
 assert.equal(off.id,null);
 assert.equal(off.myListing,null);
 assert.equal(off.on,false);
 assert.equal(schemas.MasterToggleData.properties.id.nullable,true);
 assert.equal(schemas.MasterToggleData.properties.myListing.nullable,true);
 assert.ok('readiness' in schemas.MasterToggleData.properties);
 assert.ok('supplierReadiness' in schemas.MasterProductsPage.properties);
});

test('missing-product request carries brandText note, never category choice',()=>{
 const req=fixture.missingProductRequest;
 assert.ok(req.materialName.length>=2);
 assert.equal(req.brandText,'Any brand, 25 kg');
 assert.ok(!('categoryId' in req));
 assert.ok('note' in schemas.SupplierMissingProductInput.properties);
 assert.ok('originSupplierId' in schemas.CustomerSuggestion.properties);
 assert.equal(schemas.CustomerSuggestion.properties.originType.enum.join(','),
  'CUSTOMER,SUPPLIER,UNKNOWN');
});

test('gallery rows flag provenance; legacy media PUT documents 410 only',()=>{
 const items=schemas.AdminProductGalleryData.properties.items.items;
 for(const key of ['source','legacySupplierPhoto'])
  assert.ok(key in items.properties,key);
 assert.deepEqual(items.properties.source.enum,
  ['LEGACY_SUPPLIER','ADMIN','UNKNOWN']);
 const put=spec.paths['/api/v2/admin/catalog/products/{productId}/images/{mediaId}'].put;
 assert.ok(!('200' in put.responses),'no APPROVED success claim');
 assert.ok('410' in put.responses);
 assert.ok('hasApprovedPhoto' in schemas.CartItem.properties);
});

test('legacy photo queue exposes provenance and allowed decisions',()=>{
 const items=schemas.AdminPhotosPage.properties.items.items;
 for(const key of ['source','attached','canApprove','canReject','uploadedByUserId'])
  assert.ok(key in items.properties,key);
 assert.deepEqual(items.properties.source.enum,
  ['LEGACY_SUPPLIER','LEGACY_ADMIN','LEGACY_UNKNOWN']);
});
