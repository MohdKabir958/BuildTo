#!/usr/bin/env node
'use strict';
/**
 * Live staging API contract smoke.
 *
 * Read-only GET checks against a deployed staging API. Proves the
 * deploy is the expected commit (/version) and that critical public
 * + authenticated routes answer with the documented envelope shapes
 * (data + requestId, paged items/nextCursor/hasMore/truncated).
 *
 * Usage:
 *   STAGING_API_URL=https://<staging-host> \
 *   EXPECTED_COMMIT=<full-or-short-sha> \
 *   [SMOKE_CUSTOMER_TOKEN=...] [SMOKE_ADMIN_TOKEN=...] \
 *   [SMOKE_SUPPLIER_TOKEN=... SMOKE_SUPPLIER_ID=<uuid>] \
 *   node v21/scripts/staging-smoke.cjs
 *
 * Tokens are sent only as Authorization headers and never logged.
 * Exit code is non-zero if any check fails; a stale deploy (commit
 * mismatch or unknown commit when EXPECTED_COMMIT is set) fails.
 *
 * PR route-registration mode (no network, no staging URL needed):
 *   node v21/scripts/staging-smoke.cjs --route-registration
 * A pull request cannot be live on staging yet, so PR runs prove every
 * smoke route (public, authenticated and dependent) is registered as a
 * GET route in this commit's v21/openapi.json -- the spec the OpenAPI
 * parity tests tie to the Express app. Delivery runs (workflow_dispatch)
 * must use live mode with EXPECTED_COMMIT=<exact github.sha>; route
 * registration alone never proves a deploy and never delivers an APK.
 */
function baseUrl(env,argv){
 const raw=argv.find(a=>a.startsWith('--url='))?.slice(6)||env.STAGING_API_URL||'';
 let url;
 try{url=new URL(raw);}catch{throw new Error('SMOKE_REFUSED: set STAGING_API_URL to the staging API origin.');}
 const local=['localhost','127.0.0.1','[::1]'].includes(url.hostname);
 if(url.protocol!=='https:'&&!local)
  throw new Error('SMOKE_REFUSED: staging API URL must be https (http only for localhost).');
 if(url.username||url.password)throw new Error('SMOKE_REFUSED: URL must not contain credentials.');
 return url.origin;
}
const isObject=v=>Boolean(v)&&typeof v==='object'&&!Array.isArray(v);
function envelope(body){
 if(!isObject(body)||!('data' in body)||typeof body.requestId!=='string'||!body.requestId)
  throw new Error('missing data/requestId envelope');
 return body.data;
}
function page(data){
 if(!isObject(data)||!Array.isArray(data.items))
  throw new Error('paged data.items is not an array');
 if(!('nextCursor' in data))throw new Error('paged data missing nextCursor');
 if('hasMore' in data&&typeof data.hasMore!=='boolean')
  throw new Error('hasMore is not boolean');
 if('truncated' in data&&typeof data.truncated!=='boolean')
  throw new Error('truncated is not boolean');
 if(data.hasMore!==undefined&&data.truncated!==undefined&&
    data.hasMore!==data.truncated)
  throw new Error('hasMore/truncated disagree');
 return data;
}
function buildChecks(env){
 const checks=[];
 const add=(name,path,validate,token)=>checks.push({name,path,validate,token});
 add('health','/health',b=>{
  if(b.status!=='ok'||b.service!=='buildto-v21-api')throw new Error('health shape');});
 add('version','/version',b=>{
  if(b.status!=='ok')throw new Error('version shape');
  const expected=(env.EXPECTED_COMMIT||'').trim().toLowerCase();
  if(expected){
   if(!/^[0-9a-f]{7,64}$/.test(expected))
    throw new Error('EXPECTED_COMMIT is not a hex SHA');
   if(!b.commit)throw new Error('deployed commit unknown (old deploy without /version commit?)');
   if(!b.commit.startsWith(expected)&&!expected.startsWith(b.commit))
    throw new Error('deployed commit '+b.commitShort+' != expected '+expected.slice(0,12));
  }});
 add('ready','/ready',b=>{if(b.ready!==true)throw new Error('not ready');});
 add('system','/api/v2/system',b=>{
  const d=envelope(b);
  if(d.apiVersion!=='v2'||!Array.isArray(d.capabilities)||
     !d.capabilities.includes('catalog.master-catalog-toggle'))
   throw new Error('system capabilities missing master catalog');});
 // Public catalog + delivery: the seeded master catalog must be visible.
 for(const [name,path] of [
  ['catalog categories','/api/v2/catalog/categories?page=true'],
  ['catalog category-tree','/api/v2/catalog/category-tree'],
  ['catalog brands','/api/v2/catalog/brands?page=true'],
  ['catalog units','/api/v2/catalog/units?page=true'],
  ['catalog products','/api/v2/catalog/products?page=true'],
  ['catalog suppliers','/api/v2/catalog/suppliers'],
  ['delivery cities','/api/v2/delivery/cities?page=true'],
 ])add(name,path,b=>{
   const d=page(envelope(b));
   // Seeded staging must actually show the master catalog journey:
   // an empty categories/products/cities page is a failed delivery
   // gate (seed not run / sellable gate hiding everything), not a pass.
   if(['catalog categories','catalog products','delivery cities'].includes(name)
      &&d.items.length===0)throw new Error(name+' is empty (staging seed/sellable gate?)');
  });
 add('support contact','/api/v2/support/contact',b=>{
  const d=envelope(b);
  if(typeof d.configured!=='boolean')throw new Error('support contact shape');});
 if(env.SMOKE_CUSTOMER_TOKEN){
  const t=env.SMOKE_CUSTOMER_TOKEN;
  add('customer me','/api/v2/me',b=>{
   const d=envelope(b);if(!d.id)throw new Error('me shape');},t);
  add('customer cart','/api/v2/cart',b=>{
   const d=envelope(b);
   if(!Array.isArray(d.items)||typeof d.version!=='number')
    throw new Error('cart shape');},t);
  add('customer wishlist','/api/v2/me/wishlist?page=true',b=>page(envelope(b)),t);
  add('customer orders','/api/v2/orders?page=true',b=>page(envelope(b)),t);
  add('customer addresses','/api/v2/me/addresses?page=true',b=>page(envelope(b)),t);
  add('customer suggestions','/api/v2/me/product-suggestions',b=>page(envelope(b)),t);
  add('customer notifications','/api/v2/me/notifications?page=true',b=>page(envelope(b)),t);
 }
 if(env.SMOKE_ADMIN_TOKEN){
  const t=env.SMOKE_ADMIN_TOKEN;
  add('admin access','/api/v2/admin/access',b=>envelope(b),t);
  add('admin catalog categories','/api/v2/admin/catalog/categories?page=true',b=>page(envelope(b)),t);
  add('admin catalog products','/api/v2/admin/catalog/products?page=true',b=>page(envelope(b)),t);
  add('admin catalog listings','/api/v2/admin/catalog/listings',b=>page(envelope(b)),t);
  add('admin sourcing','/api/v2/admin/catalog/sourcing',b=>page(envelope(b)),t);
  add('admin audit','/api/v2/admin/audit',b=>{
   const d=page(envelope(b));
   if(typeof d.hasMore!=='boolean'||typeof d.truncated!=='boolean')
    throw new Error('audit caps missing');},t);
  add('admin overview','/api/v2/admin/overview',b=>envelope(b),t);
 }
 if(env.SMOKE_SUPPLIER_TOKEN&&env.SMOKE_SUPPLIER_ID){
  const t=env.SMOKE_SUPPLIER_TOKEN,id=encodeURIComponent(env.SMOKE_SUPPLIER_ID);
  add('supplier access','/api/v2/suppliers/'+id+'/access',b=>envelope(b),t);
  add('supplier master products','/api/v2/suppliers/'+id+'/master-products?page=true',b=>page(envelope(b)),t);
  add('supplier listings','/api/v2/suppliers/'+id+'/listings?page=true',b=>page(envelope(b)),t);
 }
 return checks;
}
// Dependent live routes (ids discovered from live data in runSmoke);
// registration mode checks their templates without guessing ids.
const DEPENDENT_ROUTES=[
 ['delivery areas','/api/v2/delivery/areas'],
 ['catalog product detail','/api/v2/catalog/products/{productId}'],
 ['catalog product offers','/api/v2/catalog/products/{productId}/offers'],
 ['catalog listings','/api/v2/catalog/listings'],
];
function routeTemplate(path){
 return path.split('?')[0].split('/').map(seg=>
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(seg)
   ?'{param}':seg).join('/');
}
function templateMatches(template,registered){
 const a=template.split('/'),b=registered.split('/');
 return a.length===b.length&&a.every((seg,i)=>
  seg===b[i]||seg==='{param}'&&/^\{[^}]+\}$/.test(b[i])
  ||/^\{[^}]+\}$/.test(seg)&&/^\{[^}]+\}$/.test(b[i]));
}
function routeRegistrationChecks(openapi){
 if(!isObject(openapi)||!isObject(openapi.paths))
  throw new Error('SMOKE_REFUSED: openapi.json has no paths object.');
 const registered=Object.entries(openapi.paths)
  .filter(([,ops])=>isObject(ops)&&isObject(ops.get)).map(([path])=>path);
 // Placeholder tokens/id so authenticated routes are always covered,
 // even though PR mode sends nothing anywhere.
 const checks=buildChecks({SMOKE_CUSTOMER_TOKEN:'route-registration',
  SMOKE_ADMIN_TOKEN:'route-registration',
  SMOKE_SUPPLIER_TOKEN:'route-registration',
  SMOKE_SUPPLIER_ID:'11111111-1111-4111-8111-111111111111'});
 const wanted=[...checks.map(c=>[c.name,c.path]),...DEPENDENT_ROUTES];
 const seen=new Set();const results=[];
 for(const [name,path] of wanted){
  const template=routeTemplate(path);
  if(seen.has(template))continue;seen.add(template);
  const hit=registered.find(r=>templateMatches(template,r));
  results.push(hit?{name:'route '+template,ok:true}
   :{name:'route '+template,ok:false,
     error:'GET route not registered in openapi.json ('+name+')'});
 }
 return results;
}
function runRouteRegistration(argv=[]){
 const fs=require('node:fs'),path=require('node:path');
 const arg=argv.find(a=>a.startsWith('--openapi='));
 const file=arg?arg.slice(10)
  :path.join(__dirname,'..','openapi.json');
 let openapi;
 try{openapi=JSON.parse(fs.readFileSync(file,'utf8'));}
 catch{throw new Error('SMOKE_REFUSED: cannot read openapi.json at '+file);}
 return routeRegistrationChecks(openapi);
}
async function runSmoke(env,argv=[],fetchImpl=globalThis.fetch){
 const origin=baseUrl(env,argv);
 const checks=buildChecks(env);
 const results=[];const bodies={};
 for(const check of checks){
  try{
   const response=await fetchImpl(origin+check.path,{
    method:'GET',
    headers:{accept:'application/json',
     ...(check.token?{authorization:'Bearer '+check.token}:{})},
    signal:AbortSignal.timeout(15000),
   });
   const text=await response.text();
   let body;
   try{body=JSON.parse(text);}catch{throw new Error('non-JSON response');}
   if(response.status!==200)
    throw new Error('HTTP '+response.status+' '+(body?.error?.code||''));
   check.validate(body);bodies[check.name]=body;
   results.push({name:check.name,ok:true});
  }catch(error){
   results.push({name:check.name,ok:false,
    error:error instanceof Error?error.message:'failed'});
  }
 }
 // Dependent critical routes, discovered from live data (never guessed
 // ids): areas for the first city, offers for the first product.
 const dependent=[];
 const cityId=bodies['delivery cities']?.data?.items?.[0]?.id;
 if(cityId)dependent.push({name:'delivery areas',
  path:'/api/v2/delivery/areas?page=true&cityId='+encodeURIComponent(cityId),
  validate:b=>page(envelope(b))});
 const productId=bodies['catalog products']?.data?.items?.[0]?.id;
 if(productId){
  dependent.push({name:'catalog product detail',
   path:'/api/v2/catalog/products/'+encodeURIComponent(productId),
   validate:b=>envelope(b)});
  dependent.push({name:'catalog product offers',
   path:'/api/v2/catalog/products/'+encodeURIComponent(productId)+'/offers',
   validate:b=>page(envelope(b))});
  dependent.push({name:'catalog listings',
   path:'/api/v2/catalog/listings?page=true&productId='+encodeURIComponent(productId),
   validate:b=>page(envelope(b))});
 }
 for(const check of dependent){
  try{
   const response=await fetchImpl(origin+check.path,{method:'GET',
    headers:{accept:'application/json'},signal:AbortSignal.timeout(15000)});
   const body=JSON.parse(await response.text());
   if(response.status!==200)
    throw new Error('HTTP '+response.status+' '+(body?.error?.code||''));
   check.validate(body);results.push({name:check.name,ok:true});
  }catch(error){
   results.push({name:check.name,ok:false,
    error:error instanceof Error?error.message:'failed'});
  }
 }
 return results;
}
async function main(){
 const argv=process.argv.slice(2);
 const registration=argv.includes('--route-registration')
  ||process.env.SMOKE_MODE==='route-registration';
 const results=registration?runRouteRegistration(argv)
  :await runSmoke(process.env,argv);
 for(const r of results)
  process.stdout.write((r.ok?'PASS ':'FAIL ')+r.name+(r.ok?'':' -- '+r.error)+'\n');
 const failed=results.filter(r=>!r.ok).length;
 process.stdout.write(failed
  ?'FAIL: '+failed+'/'+results.length+' staging smoke checks failed.\n'
  :'PASS: all '+results.length+' staging smoke checks passed'
   +(registration?' (route-registration mode; live deploy NOT proven)':'')+'.\n');
 if(failed)process.exitCode=1;
}
if(require.main===module){
 main().catch(error=>{
  process.stderr.write((error instanceof Error?error.message:'SMOKE_FAILED')+'\n');
  process.exitCode=1;
 });
}
module.exports={baseUrl,buildChecks,runSmoke,routeRegistrationChecks,runRouteRegistration};
