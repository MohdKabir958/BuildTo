'use strict';
// Staging seed/smoke guards (no DB, no network): the seed must refuse
// every non-staging target, and the smoke must fail a stale deploy.
const test=require('node:test');
const assert=require('node:assert/strict');
const seed=require('../scripts/staging-seed.cjs');
const smoke=require('../scripts/staging-smoke.cjs');

const stagingEnv=(over={})=>({
 BUILDTO_V21_ENV:'staging',
 BUILDTO_STAGING_SEED_CONFIRM:seed.CONFIRM,
 BUILDTO_V21_DATABASE_TARGET:'default-test',
 DATABASE_URL:'postgresql://u:p@ep-wispy-shadow-b552l4i6.c-7.us-east-2.aws.neon.tech/neondb?sslmode=require',
 ...over});

test('seed accepts only the approved staging targets',()=>{
 assert.equal(seed.assertStagingSeedTarget(stagingEnv()).target,'default-test');
 assert.equal(seed.assertStagingSeedTarget(stagingEnv({
  BUILDTO_V21_DATABASE_TARGET:'legacy-staging',
  DATABASE_URL:'postgresql://u:p@ep-sparkling-sun-b5imzmjj.c-7.us-east-2.aws.neon.tech/neondb?sslmode=verify-full',
 })).target,'legacy-staging');
 for(const over of [
  {BUILDTO_V21_ENV:'local'},{BUILDTO_V21_ENV:'production'},{BUILDTO_V21_ENV:undefined},
  {BUILDTO_STAGING_SEED_CONFIRM:undefined},{BUILDTO_STAGING_SEED_CONFIRM:'yes'},
  {DATABASE_URL:'postgresql://u:p@db.example.com/neondb?sslmode=require'},
  {DATABASE_URL:'postgresql://u:p@localhost/neondb?sslmode=require'},
  {BUILDTO_V21_DATABASE_TARGET:'legacy-staging'}, // host/target mismatch
  {DATABASE_URL:'postgresql://u:p@ep-wispy-shadow-b552l4i6.c-7.us-east-2.aws.neon.tech/other?sslmode=require'},
  {DATABASE_URL:'postgresql://u:p@ep-wispy-shadow-b552l4i6.c-7.us-east-2.aws.neon.tech/neondb'},
  {DATABASE_URL:'postgresql://u:p@ep-wispy-shadow-b552l4i6.c-7.us-east-2.aws.neon.tech/neondb?sslmode=disable'},
  {NODE_TLS_REJECT_UNAUTHORIZED:'0'},
 ])assert.throws(()=>seed.assertStagingSeedTarget(stagingEnv(over)),/SEED_REFUSED/);
});

test('seed data is internally consistent and idempotent-keyed',()=>{
 const unitCodes=new Set(seed.UNITS.map(u=>u.code));
 assert.equal(unitCodes.size,seed.UNITS.length);
 const categorySlugs=new Set(seed.CATEGORIES.map(c=>c.slug));
 const brandSlugs=new Set(seed.BRANDS.map(b=>b.slug));
 assert.equal(new Set(seed.PRODUCTS.map(p=>p.code)).size,seed.PRODUCTS.length);
 assert.equal(new Set(seed.PRODUCTS.map(p=>p.imageId)).size,seed.PRODUCTS.length);
 for(const category of seed.CATEGORIES)
  for(const unit of category.units)assert.ok(unitCodes.has(unit),unit);
 for(const product of seed.PRODUCTS){
  assert.ok(categorySlugs.has(product.categorySlug),product.code);
  assert.ok(brandSlugs.has(product.brandSlug),product.code);
  const category=seed.CATEGORIES.find(c=>c.slug===product.categorySlug);
  assert.ok(category.units.length>0,product.code+' category has allowed units');
 }
 assert.deepEqual(seed.AREA.postalCodes,['211012']);
 assert.equal(seed.commissionBps({}),0);
 assert.equal(seed.commissionBps({BUILDTO_STAGING_COMMISSION_BPS:'250'}),250);
 assert.throws(()=>seed.commissionBps({BUILDTO_STAGING_COMMISSION_BPS:'9999'}),/SEED_REFUSED/);
});

test('smoke covers critical routes and rejects unsafe URLs',()=>{
 const paths=smoke.buildChecks({}).map(c=>c.path);
 for(const required of ['/health','/version','/ready','/api/v2/system',
  '/api/v2/catalog/categories?page=true','/api/v2/catalog/products?page=true',
  '/api/v2/delivery/cities?page=true'])
  assert.ok(paths.includes(required),required);
 const authed=smoke.buildChecks({SMOKE_CUSTOMER_TOKEN:'x',SMOKE_ADMIN_TOKEN:'y',
  SMOKE_SUPPLIER_TOKEN:'z',SMOKE_SUPPLIER_ID:'11111111-1111-4111-8111-111111111111'})
  .map(c=>c.path);
 for(const required of ['/api/v2/cart','/api/v2/me/wishlist?page=true',
  '/api/v2/admin/audit','/api/v2/admin/catalog/sourcing',
  '/api/v2/suppliers/11111111-1111-4111-8111-111111111111/master-products?page=true'])
  assert.ok(authed.includes(required),required);
 assert.throws(()=>smoke.baseUrl({STAGING_API_URL:'http://staging.example.com'},[]),/SMOKE_REFUSED/);
 assert.throws(()=>smoke.baseUrl({STAGING_API_URL:'https://u:p@staging.example.com'},[]),/SMOKE_REFUSED/);
 assert.equal(smoke.baseUrl({STAGING_API_URL:'https://staging.example.com/'},[]),
  'https://staging.example.com');
});

test('smoke fails a stale deploy and never echoes tokens',async()=>{
 const page={data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'r1'};
 const fetchImpl=async(url)=>{
  const body=url.endsWith('/health')?{status:'ok',service:'buildto-v21-api',requestId:'r1'}
   :url.endsWith('/version')?{status:'ok',service:'buildto-v21-api',
     commit:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',commitShort:'aaaaaaaaaaaa',
     environment:'staging',requestId:'r1'}
   :url.endsWith('/ready')?{ready:true,requestId:'r1'}
   :url.endsWith('/api/v2/system')?{data:{apiVersion:'v2',
     capabilities:['catalog.master-catalog-toggle']},requestId:'r1'}
   :url.includes('/support/contact')?{data:{configured:true},requestId:'r1'}
   :page;
  return {status:200,text:async()=>JSON.stringify(body)};
 };
 const ok=await smoke.runSmoke({STAGING_API_URL:'https://staging.example.com',
  EXPECTED_COMMIT:'aaaaaaaaaaaa',SMOKE_CUSTOMER_TOKEN:'secret-token'},[],fetchImpl);
 // Customer routes get the generic page body, so only shape-true
 // checks pass; the version check itself must pass for the match.
 assert.equal(ok.find(r=>r.name==='version').ok,true);
 assert.ok(!JSON.stringify(ok).includes('secret-token'));
 const stale=await smoke.runSmoke({STAGING_API_URL:'https://staging.example.com',
  EXPECTED_COMMIT:'bbbbbbbbbbbb'},[],fetchImpl);
 const version=stale.find(r=>r.name==='version');
 assert.equal(version.ok,false);
 assert.match(version.error,/deployed commit/);
});

test('route-registration mode covers every smoke route without network',()=>{
 const fs=require('node:fs'),path=require('node:path');
 const openapi=JSON.parse(fs.readFileSync(
  path.join(__dirname,'..','openapi.json'),'utf8'));
 const results=smoke.routeRegistrationChecks(openapi);
 assert.ok(results.length>=30);
 assert.deepEqual(results.filter(r=>!r.ok),[]);
 // Removing one registered GET route must fail that exact check.
 const broken=JSON.parse(JSON.stringify(openapi));
 delete broken.paths['/api/v2/catalog/products'].get;
 const failed=smoke.routeRegistrationChecks(broken).filter(r=>!r.ok);
 assert.equal(failed.length,1);
 assert.match(failed[0].name,/catalog\/products$/);
 assert.throws(()=>smoke.routeRegistrationChecks({}),/SMOKE_REFUSED/);
 assert.ok(smoke.runRouteRegistration([]).every(r=>r.ok));
});

test('live smoke fails an empty seeded catalog journey',async()=>{
 const empty={data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'r1'};
 const fetchImpl=async(url)=>{
  const body=url.endsWith('/health')?{status:'ok',service:'buildto-v21-api',requestId:'r1'}
   :url.endsWith('/version')?{status:'ok',service:'buildto-v21-api',
     commit:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',commitShort:'aaaaaaaaaaaa',requestId:'r1'}
   :url.endsWith('/ready')?{ready:true,requestId:'r1'}
   :url.endsWith('/api/v2/system')?{data:{apiVersion:'v2',
     capabilities:['catalog.master-catalog-toggle']},requestId:'r1'}
   :url.includes('/support/contact')?{data:{configured:true},requestId:'r1'}
   :empty;
  return {status:200,text:async()=>JSON.stringify(body)};
 };
 const results=await smoke.runSmoke({STAGING_API_URL:'https://staging.example.com',
  EXPECTED_COMMIT:'aaaaaaaaaaaa'},[],fetchImpl);
 for(const name of ['catalog categories','catalog products','delivery cities']){
  const check=results.find(r=>r.name===name);
  assert.equal(check.ok,false,name);
  assert.match(check.error,/is empty/);
 }
});
