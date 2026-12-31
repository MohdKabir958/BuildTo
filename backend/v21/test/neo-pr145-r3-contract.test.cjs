'use strict';
// Neo PR145 r3 contract guards (no DB): migration ordering/tier/full-
// legacy SQL, per-unit wire + readiness blockers in OpenAPI, and the
// backend CAS/lock/geo guards the DB suite exercises behaviourally.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const spec=require('../openapi.json');
const schemas=spec.components.schemas;
const sql=fs.readFileSync(path.join(__dirname,
 '../../prisma/v21/migrations/20261230_splyzo_batch9_master_catalog_invariants/migration.sql'),'utf8');
const listings=fs.readFileSync(path.join(__dirname,
 '../src/catalog-listings.ts'),'utf8');

test('migration: invalid terms before collapse before unique index',()=>{
 const d=sql.indexOf('-- d. Invalid publish terms');
 const c=sql.indexOf('-- c. Collapse duplicate');
 const index=sql.indexOf(
  'CREATE UNIQUE INDEX IF NOT EXISTS "SupplierListing_one_visible_offer_per_product"');
 assert.ok(d>0&&c>d&&index>c,
  'collapse must run after invalid rows are forced off');
 // Collapse ranking prefers valid terms over oldest.
 const collapse=sql.slice(c,index);
 assert.ok(collapse.includes('ROW_NUMBER() OVER'));
 assert.ok(collapse.indexOf('GST_UNVERIFIED')<
  collapse.indexOf('l."createdAt",l.id'),
  'validity ranks before age in collapse');
});

test('migration: tiers and full legacy rows forced off with audit/outbox',()=>{
 const d=sql.slice(sql.indexOf('-- d. Invalid publish terms'),
  sql.indexOf('-- c. Collapse duplicate'));
 for(const needle of [
  "'INVALID_PRICE_TIERS'",'SupplierPriceTier','tier_count>12',
  "'LEGACY_PARTIAL_PUBLISH'",'l."publishedAt">NOW()',
  "(l.status='APPROVED' OR l.active OR l.\"publishedAt\" IS NOT NULL)",
  'MASTER_FORCED_OFF','"AuditEvent"','"OutboxEvent"',
  "'GST_UNVERIFIED'","'INVALID_PRICE'","'CATEGORY_UNIT_REMOVED'",
  "'LEGACY_NO_PHOTO'","'PRODUCT_DEACTIVATED'","'SUPPLIER_SUSPENDED'",
 ])assert.ok(d.includes(needle),'migration d block missing '+needle);
});

test('wire: per-unit myListings and readiness blockers are contractual',()=>{
 assert.ok('myListings' in schemas.MasterProductItem.properties);
 assert.ok('readiness' in schemas.MasterProductItem.properties);
 assert.ok('myListings' in schemas.MasterToggleData.properties);
 assert.ok('readiness' in schemas.MasterListingState.properties);
 const blockers=schemas.MasterReadiness.properties.blockers.items.enum;
 for(const blocker of ['NO_APPROVED_PHOTO','PRODUCT_INACTIVE',
  'CATEGORY_INACTIVE','FAMILY_INACTIVE','UNIT_INACTIVE',
  'UNIT_NOT_ALLOWED','MRP_BELOW_PRICE','INVALID_PRICE_TIERS',
  'ADMIN_LOCKED','LISTING_PENDING_REVIEW','GST_UNVERIFIED'])
  assert.ok(blockers.includes(blocker),'blocker enum missing '+blocker);
 assert.match(
  schemas.MasterToggleInput.properties.expectedVersion.description,
  /409/);
 // Exact-row CAS: id+version together, mismatch is a 409.
 assert.ok('expectedListingId' in schemas.MasterToggleInput.properties);
 assert.match(
  schemas.MasterToggleInput.properties.expectedListingId.description,
  /409/);
 assert.ok(listings.includes('expectedListingId===existing.id'));
 assert.ok(listings.includes('expectedListingId===source.id'));
});

test('backend guards: CAS null, sibling lock, geo coherence',()=>{
 assert.ok(listings.includes('total===0')&&
  listings.includes('expectedVersion===undefined'),
  'null version with existing rows must 409');
 assert.ok(listings.includes('matchesTarget'));
 assert.ok(listings.includes('matchesSource'));
 assert.ok(listings.includes('expectedListingId'));
 assert.ok(listings.includes('myListings'));
 // update + replace-tiers both assert the product-level admin lock.
 assert.ok((listings.match(/await assertSiblingLock\(tx,row\)/g)||[]).length>=2);
 assert.ok(listings.includes('assertListingTerms(row,row.priceTiers)'));
 // Geo readiness mirrors checkout via the one shared predicate.
 const visibility=require('fs').readFileSync(
  require('path').join(__dirname,'../src/catalog-visibility.ts'),'utf8');
 assert.ok(listings.includes('serviceAreaCoherentSql'));
 for(const needle of ['geoBoundary','ST_IsValid','geoCenter',
  "pin ~ '^[1-9][0-9]{5}$'",'ST_Y','ST_X'])
  assert.ok(visibility.includes(needle),'geo readiness missing '+needle);
 for(const blocker of ['NO_APPROVED_PHOTO','CATEGORY_INACTIVE',
  'UNIT_NOT_ALLOWED','MRP_BELOW_PRICE','INVALID_PRICE_TIERS','ADMIN_LOCKED'])
  assert.ok(listings.includes("'"+blocker+"'"),
   'catalog blocker missing '+blocker);
});
