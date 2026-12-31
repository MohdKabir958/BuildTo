'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const request=require('supertest');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter,SingleInstanceRateLimiter}=require('../dist/rateLimit.js');
const {paiseString,parsePaise,decimalString,utcTimestamp,publicMoneyDTO,stableRequestHash}=require('../dist/contracts.js');
const {readConfig}=require('../dist/config.js');
const {ApiError}=require('../dist/errors.js');
function appWith({db={$queryRaw:async()=>[{one:1}]},limiter=new InMemoryTestLimiter(),origins=['https://staging.buildto.test']}={}) {
 return createV21App({db,limiter,allowedOrigins:origins,proxyHops:0,log:()=>{}});
}
test('only safe public foundation routes are exposed',async()=>{
 const app=appWith();
 const health=await request(app).get('/health');
 assert.equal(health.status,200);
 assert.equal(health.body.service,'buildto-v21-api');
 assert.equal(health.body.requestId,health.headers['x-request-id']);
 const version=await request(app).get('/version');
 assert.equal(version.status,200);
 assert.equal(version.body.service,'buildto-v21-api');
 assert.ok(version.body.commit===null||/^[0-9a-f]{7,64}$/.test(version.body.commit));
 assert.equal(version.body.commitShort,version.body.commit?version.body.commit.slice(0,12):null);
 // Render (staging host) injects RENDER_GIT_COMMIT automatically; the
 // exact-commit delivery smoke gate depends on /version reporting it.
 const saved={};for(const k of ['BUILDTO_GIT_COMMIT_SHA','RENDER_GIT_COMMIT','RAILWAY_GIT_COMMIT_SHA','GIT_COMMIT_SHA','SOURCE_COMMIT','COMMIT_SHA']){saved[k]=process.env[k];delete process.env[k];}
 try{
  process.env.RENDER_GIT_COMMIT='ABCDEF0123456789ABCDEF0123456789ABCDEF01';
  const rendered=await request(app).get('/version');
  assert.equal(rendered.body.commit,'abcdef0123456789abcdef0123456789abcdef01');
  assert.equal(rendered.body.commitShort,'abcdef012345');
 }finally{for(const [k,v] of Object.entries(saved)){if(v===undefined)delete process.env[k];else process.env[k]=v;}}
 const ready=await request(app).get('/ready');
 assert.equal(ready.status,200);
 assert.equal(ready.body.ready,true);
 const sys=await request(app).get('/api/v2/system');
 assert.equal(sys.status,200);
 assert.deepEqual(sys.body.data.capabilities,['projects.customer','sites.customer','content.published','delivery.rfq-freight','devices.metadata','catalog.discovery','catalog.exact-product-detail','catalog.supplier','catalog.review','delivery.areas','delivery.flat-fees','inventory.warehouses','inventory.adjustments','inventory.transfers','rfq.requests','rfq.quotes','promotions.admin','cart.customer','checkout.pricing','orders.customer','wishlist.customer','notifications.inbox','notifications.supplier','cod.customer','cod.supplier','cod.finance-review','invoices.supplier','fulfillment.supplier','shipments.tracking','returns.customer','support.cases','support.contact','reviews.moderated','finance.reconciliation','finance.commission-policy','finance.settlement-proposals','finance.cod-commissions','returns.credit-notes','finance.refund-requests','finance.refund-evidence','finance.payout-beneficiaries','finance.payout-reconciliation']);
 assert.equal(sys.body.data.moneyFormat,'decimal-string-paise');
 assert.equal((await request(app).post('/api/v2/orders').send({})).status,404);
 assert.equal((await request(app).get('/api/v2/suppliers')).status,404);
});
test('category setup capability is advertised only when protected catalog routes are registered',async()=>{
 const app=createV21App({db:{$queryRaw:async()=>[{one:1}]},limiter:new InMemoryTestLimiter(),allowedOrigins:[],proxyHops:0,log:()=>{},identityVerifier:{verify:async()=>{throw new ApiError(401,'INVALID_SESSION','Invalid session.');}}});
 const sys=await request(app).get('/api/v2/system');assert.equal(sys.status,200);assert(sys.body.data.capabilities.includes('catalog.category-setup'));assert(sys.body.data.capabilities.includes('catalog.product-setup'));assert(sys.body.data.capabilities.includes('catalog.gallery-admin'));
 assert(!(await request(appWith()).get('/api/v2/system')).body.data.capabilities.includes('catalog.category-setup'));
});
test('readiness database failures are redacted',async()=>{
 const app=appWith({db:{$queryRaw:async()=>{throw new Error('postgresql://user:password@host');}}});
 const response=await request(app).get('/ready');
 assert.equal(response.status,503);
 assert.equal(response.body.error.code,'DATABASE_UNAVAILABLE');
 assert(!JSON.stringify(response.body).includes('password'));
});
test('request IDs are validated and propagated',async()=>{
 const app=appWith();
 const good=await request(app).get('/health').set('x-request-id','request_ID_123456789');
 assert.equal(good.headers['x-request-id'],'request_ID_123456789');
 const bad=await request(app).get('/health').set('x-request-id','short');
 assert.notEqual(bad.headers['x-request-id'],'short');
 assert.equal(bad.body.requestId,bad.headers['x-request-id']);
});
test('CORS is exact-match, OPTIONS safe and default response secure',async()=>{
 const app=appWith();
 const ok=await request(app).get('/api/v2/system').set('Origin','https://staging.buildto.test');
 assert.equal(ok.status,200);
 assert.equal(ok.headers['access-control-allow-origin'],'https://staging.buildto.test');
 assert.equal(ok.headers['x-content-type-options'],'nosniff');
 assert.equal(ok.headers['x-frame-options'],'DENY');
 const bad=await request(app).get('/api/v2/system').set('Origin','https://attacker.example');
 assert.equal(bad.status,403);
 assert.equal(bad.body.error.code,'ORIGIN_NOT_ALLOWED');
 assert(!bad.headers['access-control-allow-origin']);
 assert.equal((await request(app).options('/api/v2/system').set('Origin','https://staging.buildto.test')).status,204);
});
test('in-process limiter enforces limits without external services',async()=>{
 let now=0;
 const limiter=new SingleInstanceRateLimiter(20,()=>now);
 assert.deepEqual(await limiter.check('office-ip',2,60),{remaining:1});
 assert.deepEqual(await limiter.check('office-ip',2,60),{remaining:0});
 await assert.rejects(limiter.check('office-ip',2,60),e=>e.status===429);
 now=61000;
 assert.deepEqual(await limiter.check('office-ip',2,60),{remaining:1});
});
test('rate limiter bounds memory and fails closed when full',async()=>{
 const limiter=new SingleInstanceRateLimiter(10,()=>0);
 for(let i=0;i<10;i++)await limiter.check('subject:'+i,20,60);
 await assert.rejects(limiter.check('eleventh',20,60),e=>e.status===503);
});
test('signed Clerk webhooks have a separate request budget',async()=>{
 const calls=[];
 const app=createV21App({
  db:{$queryRaw:async()=>[{one:1}]},limiter:{check:async(subject,max)=>{calls.push({subject,max});return {remaining:1};}},
  allowedOrigins:[],proxyHops:0,log:()=>{},clerkWebhookSecret:'whsec_fake',
 });
 await request(app).get('/api/v2/system');
 await request(app).post('/api/v2/webhooks/clerk').set('Content-Type','application/json').send('{}');
 assert.equal(calls[0].max,300);
 assert.equal(calls[1].max,240);
 assert.notEqual(calls[0].subject,calls[1].subject);
});
test('app maps expected limiter failure to 429',async()=>{
 const app=appWith({limiter:{check:async()=>{throw new ApiError(429,'RATE_LIMITED','Too many requests.');}}});
 const response=await request(app).get('/api/v2/system');
 assert.equal(response.status,429);
 assert.equal(response.body.error.code,'RATE_LIMITED');
});
test('paise, decimal and date DTOs preserve precision',()=>{
 assert.equal(paiseString(9007199254740995n),'9007199254740995');
 assert.equal(decimalString('12.000001'),'12.000001');
 assert.equal(parsePaise('9223372036854775807'),9223372036854775807n);
 assert.deepEqual(publicMoneyDTO({totalPaise:2345n,currency:'INR'}),{totalPaise:'2345',currency:'INR'});
 assert.throws(()=>parsePaise(1234),/PAISE_MUST/);
 assert.throws(()=>parsePaise('9223372036854775808'),/EXCEEDS/);
 assert.throws(()=>decimalString('0.1e5'),/INVALID/);
 assert.equal(utcTimestamp(new Date('2026-11-03T14:30:00.000Z')),'2026-11-03T14:30:00.000Z');
});
test('canonical request fingerprints do not depend on JSON object property ordering',()=>{
 const a=stableRequestHash({b:[1,'x'],a:{p:true,q:3}});
 const b=stableRequestHash({a:{q:3,p:true},b:[1,'x']});
 assert.equal(a,b);
 assert.notEqual(a,stableRequestHash({b:[2,'x'],a:{p:true,q:3}}));
});
test('config refuses production, unrelated Neon databases and wildcard CORS',()=>{
 assert.throws(()=>readConfig({BUILDTO_V21_ENV:'production',DATABASE_URL:'postgresql://x@host/db'}),/NOT_ALLOWED/);
 assert.throws(()=>readConfig({BUILDTO_V21_ENV:'staging',DATABASE_URL:'postgresql://x@wrong.example/neondb',BUILDTO_V21_CORS_ORIGINS:'https://test'}),/TARGET_DENIED/);
 assert.throws(()=>readConfig({BUILDTO_V21_ENV:'local',DATABASE_URL:'postgresql://x@neon.example/neondb'}),/TARGET_DENIED/);
 assert.throws(()=>readConfig({BUILDTO_V21_ENV:'local',DATABASE_URL:'postgresql://x@127.0.0.1:5432/local',BUILDTO_V21_CORS_ORIGINS:'*'}),/CORS_ORIGIN_INVALID/);
 const c=readConfig({BUILDTO_V21_ENV:'local',DATABASE_URL:'postgresql://x@127.0.0.1:5432/buildto_v21_test',PORT:'5101'});
 assert.equal(c.proxyHops,0);
});
test('documented OpenAPI covers every implemented literal/variable route',()=>{
 const spec=require('../openapi.json');
 assert.equal(spec.openapi,'3.0.3');
 // Route inventory diff (Batch 7) replacing the old hardcoded path list:
 // parse app.<method>(...) registrations from src, resolving const string
 // prefixes (const a='/api/...'; app.get(a+'/x')). Every parsed route and
 // method must exist in the spec. Loop-built routes (shipment stages,
 // sourcing/sites/availability kinds) are not parseable this way and are
 // covered by their own route tests; spec-only paths are reported, not
 // silently allowed to grow.
 const fs=require('node:fs'),path=require('node:path');
 const srcDir=path.join(__dirname,'../src');
 const routes=new Map();
 for(const file of fs.readdirSync(srcDir).filter(f=>f.endsWith('.ts'))){
  const text=fs.readFileSync(path.join(srcDir,file),'utf8');
  const vars={};
  for(const m of text.matchAll(/const (\w+)='(\/[^']*)'/g))vars[m[1]]=m[2];
  for(const m of text.matchAll(/app\.(get|post|put|patch|delete)\(([^,]+),/g)){
   const expr=m[2].trim();let route=null;
   const lit=expr.match(/^'([^']+)'$/);
   const varExpr=expr.match(/^(\w+)(?:\+'([^']*)')?$/);
   if(lit)route=lit[1];
   else if(varExpr&&vars[varExpr[1]])route=vars[varExpr[1]]+(varExpr[2]||'');
   if(!route)continue;
   route=route.replace(/:(\w+)/g,'{$1}');
   // Equivalent Express image routes ({imageId} product photo and
   // {mediaId} media store) share one documented operation: OpenAPI
   // forbids equivalent templated paths.
   if(route==='/api/v2/catalog/images/{imageId}')
    route='/api/v2/catalog/images/{mediaId}';
   if(!routes.has(route))routes.set(route,new Set());
   routes.get(route).add(m[1]);
  }
 }
 assert.ok(routes.size>=200,'route inventory parsed only '+routes.size);
 const missing=[];
 for(const [route,methods] of routes){
  if(!spec.paths[route]){missing.push(route+' (path)');continue;}
  for(const method of methods)
   if(!spec.paths[route][method])missing.push(method.toUpperCase()+' '+route);
 }
 assert.deepEqual(missing,[],'routes missing from OpenAPI: '+missing.join(', '));
 const specOnly=Object.keys(spec.paths).filter(x=>!routes.has(x));
 assert.ok(specOnly.length<=12,'spec paths with no parsed route grew: '+specOnly.join(', '));
});

test('rate limits use a shared budget even when a caller changes the supplier ID in the URL',async()=>{
 const subjects=[];
 const app=createV21App({
   db:{$queryRaw:async()=>[{one:1}]},
   limiter:{check:async subject=>{subjects.push(subject);return {remaining:49};}},
   log:()=>{},allowedOrigins:[],proxyHops:0,
   identityVerifier:{verify:async()=>{throw new ApiError(401,'INVALID_SESSION','Invalid session.');}}
 });
 const uuid1='11111111-1111-4111-8111-111111111111';
 const uuid2='22222222-2222-4222-8222-222222222222';
 await request(app).get('/api/v2/suppliers/'+uuid1+'/access').set('Authorization','Bearer invalid');
 await request(app).get('/api/v2/suppliers/'+uuid2+'/access').set('Authorization','Bearer invalid');
 assert.equal(subjects.length,2);
 assert.equal(subjects[0],subjects[1]);
});

test('serialization conflicts are safe 409s rather than unknown 500s',()=>{
 const {normalizeError}=require('../dist/errors.js');
 const err=normalizeError({code:'P2034',message:'private query metadata'});
 assert.equal(err.status,409);
 assert.equal(err.code,'CONCURRENT_MODIFICATION');
 assert(!err.message.includes('private'));
});

test('staging boots its configuration without Redis credentials while keeping Clerk mandatory',()=>{
 const config=readConfig({
  BUILDTO_V21_ENV:'staging',
  DATABASE_URL:'postgresql://app:placeholder@ep-sparkling-sun-b5imzmjj.c-7.us-east-2.aws.neon.tech/neondb?sslmode=require',
  BUILDTO_V21_CORS_ORIGINS:'https://staging.buildto.test',
  CLERK_ISSUER:'https://example.clerk.accounts.dev',
  CLERK_SECRET_KEY:'sk_test_config-only',
  CLERK_WEBHOOK_SIGNING_SECRET:'whsec_placeholder',
  CLERK_AUTHORIZED_PARTIES:'https://staging.buildto.test',
 });
 assert.equal(config.environment,'staging');
 assert.equal(config.corsOrigins.length,1);
 assert(!('redisRestUrl' in config));
 assert(!('redisRestToken' in config));
});
