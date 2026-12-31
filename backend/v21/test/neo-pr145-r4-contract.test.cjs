'use strict';
// Neo PR145 r4 backend contract (no DB): exact id+version CAS,
// canonical dedupe before cap/cursor, shared readiness/geo predicates,
// bounded myListings/canApprove, migration + staging proof.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const spec=require('../openapi.json');
const schemas=spec.components.schemas;
const src=(name)=>fs.readFileSync(path.join(__dirname,'../src',name),'utf8');
const listings=src('catalog-listings.ts');
const read=src('catalog-read.ts');
const visibility=src('catalog-visibility.ts');
const migration=fs.readFileSync(path.join(__dirname,
 '../../prisma/v21/migrations/20261230_splyzo_batch9_master_catalog_invariants/migration.sql'),'utf8');
const docs=fs.readFileSync(path.join(__dirname,
 '../../../docs/ops/BATCH9-MASTER-CATALOG.md'),'utf8');

test('wire: exact CAS claim and bounded myListings are contractual',()=>{
 assert.ok('expectedListingId' in schemas.MasterToggleInput.properties);
 assert.match(schemas.MasterToggleInput.properties.expectedListingId.description,
  /collision/);
 for(const schema of ['MasterProductItem','MasterToggleData']){
  assert.ok('myListingsTruncated' in schemas[schema].properties,schema);
  assert.ok(schemas[schema].required.includes('myListingsTruncated'),schema);
 }
 assert.ok('allowedUnitCodesTruncated' in
  schemas.MasterProductItem.properties);
 const blockers=schemas.MasterReadiness.properties.blockers.items.enum;
 for(const code of ['INVALID_PACK_SIZE','INVALID_STEP_QTY',
  'INVALID_QUANTITY_RANGE','INVALID_TAX_RATE'])
  assert.ok(blockers.includes(code),code);
 const fixture=require('./fixtures/master-catalog-contract.json');
 assert.ok(fixture.toggleOffRequest.expectedListingId);
 assert.equal(fixture.pickerItem.myListingsTruncated,false);
});

test('CAS: bare source/target collision and OFF primary claim fail closed',()=>{
 assert.match(listings,/expectedListingId/);
 assert.match(listings,/matchesTarget&&matchesSource/);
 assert.match(listings,/Bare-version collision/);
 assert.match(listings,/claim against a row that does not exist/);
 assert.match(listings,/Staged tiers never activate on toggle/);
});

test('dedupe: canonical SQL before cap/cursor, true offerCount',()=>{
 assert.match(read,/DISTINCT ON \(l\."supplierId",l\."productId"\)/);
 assert.match(read,/canonicalCount/);
 assert.match(read,/supplierCount:canonicalCount/);
 assert.doesNotMatch(read,/seenSuppliers/);
 assert.doesNotMatch(read,/seenOffers/);
 assert.match(listings,/DISTINCT ON \(l\."productId"\)/);
 assert.match(visibility,/oldest \(createdAt,id\) \*discovered-eligible\*/);
});

test('create/edit/tier/review: one offer per product in every state',()=>{
 assert.match(listings,/LISTING_ALREADY_APPROVED/);
 assert.match(listings,/LISTING_DRAFT_EXISTS/);
 assert.match(listings,/assertListingTerms\(row,tiers\)/);
 assert.match(listings,/assertListingTerms\(row,row\.priceTiers\)/);
});

test('readiness: one shared terms + geo/postal predicate everywhere',()=>{
 assert.match(listings,/export function listingTermsBlockers/);
 assert.match(visibility,/export function serviceAreaCoherentSql/);
 assert.match(visibility,/export function serviceAreaMatchesAddressSql/);
 for(const file of ['home-eligibility.ts','featured.ts',
  'nearby-suppliers.ts','checkout-pricing.ts','delivery-customers.ts',
  'offer-availability.ts','catalog-listings.ts'])
  assert.match(src(file),/serviceArea(Coherent|MatchesAddress)Sql/,file);
 // No surface re-implements the geo tier CASE.
 for(const file of ['home-eligibility.ts','featured.ts',
  'nearby-suppliers.ts','checkout-pricing.ts','delivery-customers.ts',
  'offer-availability.ts'])
  assert.doesNotMatch(src(file),/ST_Covers|ST_DWithin/,file);
});

test('bounds: myListings, selected subtree, canApprove category/gallery',()=>{
 assert.match(listings,/MAX_MY_LISTINGS=50/);
 assert.match(listings,/categorySubtreeIds/);
 assert.match(visibility,/MAX_CATEGORY_SUBTREE/);
 const photos=src('catalog-photos.ts');
 assert.match(photos,/categoryCovers/);
 assert.match(photos,/proposedGalleryFull/);
 assert.match(photos,/galleryEntriesTruncated/);
 assert.match(listings,/Batched, bounded canApprove inputs/);
 const items=schemas.AdminPhotosPage.properties.items.items;
 for(const key of ['categoryCovers','galleryEntriesTruncated',
  'categoryCoversTruncated'])
  assert.ok(key in items.properties,key);
});

test('migration + staging proof: pack/tax/quantity tiers',()=>{
 for(const marker of ['INVALID_QUANTITY_TERMS','INVALID_TAX_RATE',
  '"packSize"<=0','"taxRateBps" NOT BETWEEN 0 AND 10000',
  '"effectiveFrom">NOW()'])
  assert.ok(migration.includes(marker),marker);
 // Invalid terms are forced off before duplicate collapse/index.
 // Project each tier column once: a duplicated projection makes the
 // outer x."effectiveFrom" reference ambiguous (SQLSTATE 42702) and
 // aborts deploy-empty before any API test can run.
 assert.doesNotMatch(migration,/t\."effectiveFrom",t\."effectiveFrom"/);
 assert.equal((migration.match(/SELECT t\."minQty",t\."pricePerUnit",t\."effectiveFrom",/g)||[]).length,3);
 assert.ok(migration.indexOf('-- d. Invalid publish terms')<
  migration.indexOf('-- c. Collapse duplicate'));
 assert.ok(migration.indexOf('-- c. Collapse duplicate')<
  migration.indexOf('CREATE UNIQUE INDEX'));
 for(const marker of ['invalid publish terms migration forces off',
  'duplicate PENDING/APPROVED','galleries past 12-photo cap',
  'neo-pr145-backend-r4.test.cjs'])
  assert.ok(docs.includes(marker),marker);
});
