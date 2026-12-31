'use strict';
// OpenAPI parity gate (Neo PR144): the spec must not drift from the
// handlers, per route. Every documented body (nested objects and
// oneOf variants included, empty and binary classified, never
// skipped) equals a field list reachable from its own route's
// handler graph, and a route whose registration reads req.body must
// document a body. Response data objects, nested included, equal a
// return/select/literal object reachable from their own route or an
// exact pinned shape where the handler builds it by spread/snapshot.
// Enums equal a Prisma/handler-derived set AND the exact set pinned
// at their location, so swapping two enums fails; input enums also
// equal their own route's validation set where one exists, with the
// no-validation remainder pinned exactly. Nullable and optional
// (required) sets are pinned exactly per object. Status codes,
// security, permissions, envelope, path/query/header params derive
// from route registrations; duplicate registrations are classified
// rather than skipped. Gates are pure functions with negative
// mutation tests proving they fail instead of falling back.
const test=require('node:test');
const assert=require('node:assert/strict');
const spec=require('../openapi.json');
const fs=require('node:fs');
const pathMod=require('node:path');
const SRC=pathMod.join(__dirname,'..','src');
const METHODS=['get','post','put','patch','delete'];
const ops=[];
for(const [path,methods] of Object.entries(spec.paths))
 for(const method of METHODS)
  if(methods[method])ops.push({method,path,op:methods[method]});
const schemas=spec.components.schemas;
const sorted=a=>[...a].sort();

// DTO key sets derived from handler return objects. The mapping names
// only which function builds which schema; keys (and conditional-spread
// optionality) come from the source, so a DTO gaining/losing a field
// fails here until the spec follows. This replaces the old 17-entry
// copied fixture, which could drift together with the spec.
function braceEnd(src,open){
 let depth=0,inq=null,esc=false;
 for(let j=open;j<src.length;j++){
  const ch=src[j];
  if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;else if(ch===inq)inq=null;}
  else if(ch==="'"||ch==='"'||ch==='`')inq=ch;
  else if(ch==='{')depth++;
  else if(ch==='}'){depth--;if(depth===0)return j;}
 }
 return src.length-1;
}
function objectKeysAt(src,open){
 const keys=[],conditional=[];
 let depth=0,expectKey=true,inq=null,esc=false;
 for(let j=open;j<src.length;j++){
  const ch=src[j];
  if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;else if(ch===inq)inq=null;continue;}
  if(ch==='/'&&src[j+1]==='/'){while(j<src.length&&src[j]!=='\n')j++;continue;}
  if(ch==="'"||ch==='"'||ch==='`'){inq=ch;continue;}
  if(ch==='{'||ch==='['||ch==='('){depth++;continue;}
  if(ch==='}'||ch===']'||ch===')'){depth--;if(depth===0)break;continue;}
  if(depth!==1)continue;
  if(ch===','){expectKey=true;continue;}
  if(!expectKey)continue;
  if(src.startsWith('...',j)){
   const rest=src.slice(j+3,j+80);
   const cond=rest.match(/^\([^?]*\?\{/);
   if(cond){
    const innerOpen=j+3+cond[0].length-1;
    conditional.push(...objectKeysAt(src,innerOpen).keys);
   }else{
    const ident=rest.match(/^(?:await\s*)?([A-Za-z_$][\w$]*)/);
    assert.ok(ident,`unparseable spread at ${src.slice(j,j+40)}`);
    conditional.push('...'+ident[1]);
   }
   expectKey=false;continue;
  }
  const key=src.slice(j).match(/^([A-Za-z_$][\w$]*)\s*[:,}]/);
  if(key){keys.push(key[1]);expectKey=false;}
 }
 return {keys,conditional};
}
function selectKeys(file,constName){
 const src=fs.readFileSync(pathMod.join(SRC,file),'utf8');
 const at=src.search(new RegExp('const '+constName+'\\s*=\\s*\\{'));
 assert.ok(at>=0,`select const ${constName} not in ${file}`);
 return objectKeysAt(src,src.indexOf('{',at)).keys;
}
function derivedDtoKeys([schema,file,func,opts={}]){
 const src=fs.readFileSync(pathMod.join(SRC,file),'utf8');
 const decl=src.search(new RegExp(
  '(?:export\\s+)?(?:async\\s+)?function\\s+'+func+'\\s*\\('));
 assert.ok(decl>=0,`DTO function ${func} not in ${file}`);
 const bodyOpen=src.indexOf('{',src.indexOf(')',decl));
 const body=src.slice(bodyOpen,braceEnd(src,bodyOpen)+1);
 let open;
 if(opts.anchor){
  const at=body.indexOf(opts.anchor);
  assert.ok(at>=0,`${func} anchor ${opts.anchor} not found`);
  open=body.indexOf('{',at);
 }else{
  const ret=body.search(/return\s*\{/);
  assert.ok(ret>=0,`${func} has no return object`);
  open=body.indexOf('{',ret);
 }
 const {keys,conditional}=objectKeysAt(body,open);
 const spread=conditional.filter(k=>k.startsWith('...'));
 const condKeys=conditional.filter(k=>!k.startsWith('...'));
 for(const s of spread)
  assert.ok(opts.spreadSelect,
   `${schema}: spread ${s} in ${func} needs a named select const`);
 const all=[...keys,...(opts.excludeConditional?[]:condKeys),
  ...(opts.spreadSelect?selectKeys(file,opts.spreadSelect):[]),
  ...(opts.extra||[])];
 const required=all;
 return {all:[...new Set(all)],required:[...new Set(required)]};
}
// [schema, file, function, opts]
const DTO_SOURCES=[
 ['PublicSupplierReview','review-service.ts','dto',{excludeConditional:true}],
 ['ModeratedReview','review-service.ts','dto'],
 ['PayoutBeneficiary','payout-beneficiary-service.ts','dto'],
 ['PayoutTransferStatus','payout-service.ts','dto'],
 ['FlatDeliveryRate','delivery-admin.ts','configureFlatDeliveryFee',
  {anchor:'return {id:'}],
 ['FreightRate','freight.ts','configureFreightRate',
  {anchor:'return {id:row.id,vehicleClass'}],
 ['SupplierCoverageRate','delivery-admin.ts','listSupplierCoverage',
  {anchor:'map(r=>({'}],
 ['DailyDealItem','daily-deals.ts','dailyDealFeed',
  {anchor:'return {id:d.id,dailyDealId'}],
 ['DailyDealEligibleOffer','daily-deals.ts','dailyDealFeed',
  {anchor:'eligibleOffers:[{'}],
 ['OfferMeta','daily-deals.ts','dailyDealFeed',{anchor:'offerMeta:[{'}],
 ['DailyDealAdmin','daily-deals.ts','dto'],
 ['DailyDealAdminListItem','daily-deals.ts','dto',
  {extra:['listingLabel','areaLabel']}],
 ['CodReceipt','cod-service.ts','receiptDTO'],
 ['RazorpayPayment','payment-service.ts','dto'],
 ['VerifiedRefundRequest','refund-service.ts','refundDTO'],
 ['FullReturnCreditNote','credit-note-service.ts','creditDTO'],
 ['CustomerReturn','returns-service.ts','dto'],
 ['FinanceSettlement','finance-service.ts','settlementDTO'],
 ['FulfillmentShipment','fulfillment-service.ts','dto'],
 ['SupplierQuote','rfq-service.ts','quoteDTO',{extra:['revisionRequested']}],
 ['TaxInvoice','invoice-service.ts','dto'],
 ['CreatePromotionData','promotion-service.ts','promoDTO'],
 ['AddMyAddressData','delivery-customers.ts','output'],
 ['CreateCategoryData','category-setup.ts','categorySetupDTO',
  {spreadSelect:'categorySetupSelect'}],
 ['CreateProductData','product-setup.ts','productSetupDTO',
  {spreadSelect:'productSetupSelect'}],
 ['MasterListingState','catalog-listings.ts','masterListingState'],
 ['MasterReadiness','catalog-listings.ts','listingReadiness'],
];

test('every operation has a unique operationId',()=>{
 const seen=new Map();
 for(const {method,path,op} of ops){
  assert.ok(typeof op.operationId==='string'&&op.operationId.length>0,
   `${method} ${path} missing operationId`);
  assert.ok(!seen.has(op.operationId),
   `duplicate operationId ${op.operationId}: ${seen.get(op.operationId)} and ${method} ${path}`);
  seen.set(op.operationId,`${method} ${path}`);
 }
});

test('no bare 2xx response: every success carries a schema, never just OK',()=>{
 for(const {method,path,op} of ops)
  for(const [code,resp] of Object.entries(op.responses||{})){
   if(!code.startsWith('2'))continue;
   assert.notEqual(resp.description,'OK',`${method} ${path} ${code} bare OK description`);
   const content=resp.content||{};
   const media=Object.values(content);
   assert.ok(media.length>0&&media.every(m=>m.schema&&Object.keys(m.schema).length>0),
    `${method} ${path} ${code} has no response schema`);
  }
});

test('DTO schemas match handler-derived key sets exactly',()=>{
 assert.ok(DTO_SOURCES.length>=25,
  `DTO derivation shrank to ${DTO_SOURCES.length} schemas`);
 for(const entry of DTO_SOURCES){
  const [name]=entry;
  const schema=schemas[name];
  assert.ok(schema,`missing schema ${name}`);
  const derived=derivedDtoKeys(entry);
  assert.deepEqual(sorted(Object.keys(schema.properties||{})),
   sorted(derived.all),`${name} properties drifted from DTO`);
  assert.deepEqual(sorted(schema.required||[]),sorted(derived.required),
   `${name} required must list every always-present DTO field`);
  assert.equal(schema.additionalProperties,false,
   `${name} must forbid extra fields`);
 }
});

test('input schemas: required vs optional matches handler validation',()=>{
 // delivery-admin.ts: base/handling required, freeAbove optional nullable.
 const flat=schemas.FlatDeliveryRateInput;
 assert.deepEqual(sorted(flat.required),['baseFeePaise','handlingFeePaise']);
 assert.deepEqual(sorted(Object.keys(flat.properties)),
  ['baseFeePaise','freeAbovePaise','handlingFeePaise']);
 assert.equal(flat.properties.freeAbovePaise.nullable,true);
 // freight.ts: base/handling/vehicleClass required, tariffs/capacities optional.
 const freight=schemas.FreightRateInput;
 assert.deepEqual(sorted(freight.required),['baseFeePaise','handlingFeePaise','vehicleClass']);
 assert.deepEqual(sorted(Object.keys(freight.properties)),
  ['baseFeePaise','handlingFeePaise','perCubicMetreKmPaise','perKmPaise','perTonneKmPaise',
   'vehicleClass','volumeCapacityM3','weightCapacityKg']);
 // daily-deals.ts createDailyDeal(): listing/price/qty/window required.
 const deal=spec.paths['/api/v2/admin/home/deals'].post.requestBody
  .content['application/json'].schema;
 assert.deepEqual(sorted(deal.required),
  ['dealPrice','endsAt','listingId','maxOrderQty','startsAt']);
 assert.deepEqual(sorted(Object.keys(deal.properties)),
  ['areaId','dealPrice','endsAt','globalQtyLimit','listingId','maxOrderQty',
   'perCustomerQtyLimit','startsAt']);
});

test('named endpoints wire the typed schemas, not a generic page/envelope',()=>{
 const data=(method,path,code='200')=>spec.paths[path][method].responses[code]
  .content['application/json'].schema.properties.data;
 const itemRef=(method,path)=>data(method,path).properties.items.items.$ref;
 assert.equal(itemRef('get','/api/v2/suppliers/{supplierId}/reviews'),
  '#/components/schemas/PublicSupplierReview');
 assert.equal(itemRef('get','/api/v2/admin/reviews'),'#/components/schemas/ModeratedReview');
 assert.equal(itemRef('get','/api/v2/suppliers/{supplierId}/finance/payouts'),
  '#/components/schemas/PayoutTransferStatus');
 assert.equal(itemRef('get','/api/v2/suppliers/{supplierId}/finance/beneficiaries'),
  '#/components/schemas/PayoutBeneficiary');
 assert.equal(itemRef('get','/api/v2/me/home/deals'),'#/components/schemas/DailyDealItem');
 assert.deepEqual(sorted(data('get','/api/v2/me/home/deals').required),
  ['addressId','areaId','hasMore','items','nextCursor','truncated']);
 assert.equal(data('put','/api/v2/suppliers/{supplierId}/delivery/areas/{areaId}/flat-rate').$ref,
  '#/components/schemas/FlatDeliveryRate');
 // Flat-rate handler always returns 200; a documented 201 would be a lie.
 assert.ok(!spec.paths['/api/v2/suppliers/{supplierId}/delivery/areas/{areaId}/flat-rate']
  .put.responses['201']);
 assert.equal(data('put','/api/v2/suppliers/{supplierId}/delivery/areas/{areaId}/freight-rate').$ref,
  '#/components/schemas/FreightRate');
 const coverageRates=data('get','/api/v2/suppliers/{supplierId}/delivery')
  .properties.items.items.properties.rates.items.$ref;
 assert.equal(coverageRates,'#/components/schemas/SupplierCoverageRate');
 // Payout intent handler unwraps: data is the payout itself and replayed
 // sits on the envelope (payout-routes.ts). Reconcile wraps in data.
 const intent=data('post','/api/v2/admin/finance/settlements/{settlementId}/payout-intent','201');
 assert.equal(intent.$ref,'#/components/schemas/PayoutTransferStatus');
 const intentEnv=spec.paths['/api/v2/admin/finance/settlements/{settlementId}/payout-intent']
  .post.responses['201'].content['application/json'].schema;
 assert.deepEqual(sorted(intentEnv.required),['data','replayed','requestId']);
 const beneficiary=data('post','/api/v2/admin/finance/suppliers/{supplierId}/beneficiaries','201');
 assert.equal(beneficiary.$ref,'#/components/schemas/PayoutBeneficiary');
 const reconcile=data('post','/api/v2/admin/finance/payouts/{payoutId}/reconcile');
 assert.deepEqual(sorted(reconcile.required),['payout','providerStatus','replayed']);
});

test('spec is structurally sound: refs resolve, no 3.1 type arrays, required subset of properties',()=>{
 const walk=(node,where)=>{
  if(Array.isArray(node))return node.forEach((v,i)=>walk(v,`${where}[${i}]`));
  if(!node||typeof node!=='object')return;
  assert.ok(!Array.isArray(node.type),`${where} uses a type array (invalid in OpenAPI 3.0)`);
  if(typeof node.$ref==='string'&&node.$ref.startsWith('#/components/schemas/'))
   assert.ok(schemas[node.$ref.split('/').pop()],`${where} dangling ref ${node.$ref}`);
  if(Array.isArray(node.required)&&node.properties)
   for(const key of node.required)
    assert.ok(key in node.properties,`${where} required ${key} not in properties`);
  // Success envelope: data and requestId are both always sent.
  if(node.properties&&node.properties.data&&node.properties.requestId){
   assert.ok((node.required||[]).includes('data'),`${where} envelope data not required`);
   assert.ok((node.required||[]).includes('requestId'),`${where} envelope requestId not required`);
  }
  for(const [k,v] of Object.entries(node))walk(v,`${where}/${k}`);
 };
 walk(spec,'spec');
});

// --- Ratchet (Neo PR144 round 2): counts may only improve. If a change
// types more responses, lower GENERIC_CEILING / raise TYPED_FLOOR in the
// same commit; never raise the ceiling to make a regression pass. ---
const resolveSchema=s=>{
 while(s&&typeof s==='object'&&s.$ref)
  s=schemas[s.$ref.split('/').pop()];
 return s;
};
function dataSchema(op,code){
 const resp=op.responses[code];
 const med=(resp.content||{})['application/json'];
 if(!med)return undefined;
 const root=resolveSchema(med.schema);
 return root&&root.properties?root.properties.data:undefined;
}
function isGenericData(d){
 if(d===undefined)return false;
 if(d.$ref)return d.$ref.endsWith('/CursorPage');
 if(d.oneOf||d.anyOf||d.allOf)return false;
 return !d.properties&&d.type!=='array';
}
test('ratchet: no generic data responses, typed count only improves',()=>{
 const GENERIC_CEILING=0; // was 221/332 before round-2 typing
 const TYPED_FLOOR=285; // 286 minus 1: legacy catalog-media PUT is now 410-only (no success response to type)
 let generic=0,typed=0;
 for(const {method,path,op} of ops)
  for(const code of Object.keys(op.responses||{})){
   if(!code.startsWith('2'))continue;
   const d=dataSchema(op,code);
   if(d===undefined)continue;
   if(isGenericData(d)){generic++;
    assert.fail(`${method} ${path} ${code} generic data schema`);}
   else typed++;
  }
 assert.ok(generic<=GENERIC_CEILING,`generic ${generic} > ${GENERIC_CEILING}`);
 assert.ok(typed>=TYPED_FLOOR,`typed ${typed} < floor ${TYPED_FLOOR}`);
});
test('ratchet: CursorPage generic page is never referenced directly',()=>{
 for(const {method,path,op} of ops)
  for(const code of Object.keys(op.responses||{})){
   const d=dataSchema(op,code);
   assert.ok(!(d&&d.$ref&&d.$ref.endsWith('/CursorPage')),
    `${method} ${path} ${code} uses generic CursorPage items:{}`);
  }
});
test('status parity: non-POST never documents 201',()=>{
 // Exact per-route 2xx sets are derived from handler source below
 // ('derived status codes'); this keeps the cheap invariant local.
 for(const {method,path,op} of ops){
  const codes=Object.keys(op.responses||{}).filter(c=>c.startsWith('2'));
  if(method!=='post')
   assert.ok(!codes.includes('201'),
    `${method} ${path} documents 201 but handler never creates`);
 }
});
test('GET/PATCH parity: same resource, same typed data schema',()=>{
 const ref=(method,path)=>dataSchema(spec.paths[path][method],'200').$ref;
 const ref201=(method,path)=>dataSchema(spec.paths[path][method],'201').$ref;
 // POST create and PATCH update return the identical DTO schema.
 assert.equal(ref201('post','/api/v2/admin/catalog/categories'),
  ref('patch','/api/v2/admin/catalog/categories/{categoryId}'));
 assert.equal(ref201('post','/api/v2/admin/catalog/products'),
  ref('patch','/api/v2/admin/catalog/products/{productId}'));
 assert.equal(ref201('post','/api/v2/admin/catalog/products'),
  ref('get','/api/v2/admin/catalog/products/{productId}'));
 assert.equal(ref201('post','/api/v2/me/addresses'),
  ref('patch','/api/v2/me/addresses/{addressId}'));
 assert.equal(ref201('post','/api/v2/admin/promotions'),
  ref('patch','/api/v2/admin/promotions/{promotionId}'));
 assert.equal(ref201('post','/api/v2/admin/catalog/families'),
  ref('patch','/api/v2/admin/catalog/families/{familyId}'));
});

// --- Round 3 (Neo PR144): nested-zero, route, envelope, security and
// permission parity extracted from the handler source, not fixtures. ---
test('nested zero: no empty/untyped/generic schema anywhere in the spec',()=>{
 const bad=[];
 const check=(node,where)=>{
  if(!node||typeof node!=='object')return;
  if(node.$ref){
   assert.ok(schemas[node.$ref.split('/').pop()],`${where} dangling ${node.$ref}`);
   return;
  }
  if(Object.keys(node).length===0)bad.push(`${where} empty {}`);
  else if(!node.type&&!node.oneOf&&!node.anyOf&&!node.allOf&&!node.enum)
   bad.push(`${where} untyped ${JSON.stringify(node).slice(0,80)}`);
  if(node.type==='object'&&!node.properties&&!('additionalProperties' in node))
   bad.push(`${where} object without properties`);
  if(node.type==='array'&&!node.items)bad.push(`${where} array without items`);
  for(const [k,v] of Object.entries(node.properties||{}))check(v,`${where}.${k}`);
  if(node.items)check(node.items,`${where}[]`);
  if(node.additionalProperties&&typeof node.additionalProperties==='object')
   check(node.additionalProperties,`${where}.*`);
  for(const k of ['oneOf','anyOf','allOf'])
   (node[k]||[]).forEach((v,i)=>check(v,`${where}.${k}[${i}]`));
 };
 for(const [name,sch] of Object.entries(schemas))check(sch,name);
 for(const {method,path,op} of ops){
  for(const p of op.parameters||[])if(p.schema)check(p.schema,`${method} ${path} ?${p.name}`);
  const body=op.requestBody?.content?.['application/json']?.schema;
  if(body)check(body,`${method} ${path} body`);
  for(const [code,resp] of Object.entries(op.responses||{}))
   for(const media of Object.values(resp.content||{}))
    if(media.schema)check(media.schema,`${method} ${path} ${code}`);
 }
 assert.deepEqual(bad,[],`generic schemas remain:\n${bad.join('\n')}`);
 for(const name of Object.keys(schemas))
  assert.ok(!/^(IsUuid|CreateHash|Missing|Serializable|RequireAdminPermission|RequireSupplierPermission|SlugData|CursorPage|.*Envelope$)/.test(name)
   ||['SystemEnvelope','AdminTeamMemberEnvelope','AdminTeamListEnvelope'].includes(name),
   `misleading/generic schema name ${name}`);
});

function balanced(src,i){
 let depth=0,inq=null,esc=false;
 for(let j=i;j<src.length;j++){
  const ch=src[j];
  if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;else if(ch===inq)inq=null;}
  else if(ch==="'"||ch==='"'||ch==='`')inq=ch;
  else if(ch==='(')depth++;
  else if(ch===')'){depth--;if(depth===0)return j+1;}
 }
 return src.length;
}
function splitArgs(s){
 const args=[];let depth=0,inq=null,esc=false,start=0;
 for(let i=0;i<s.length;i++){
  const ch=s[i];
  if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;else if(ch===inq)inq=null;}
  else if(ch==="'"||ch==='"'||ch==='`')inq=ch;
  else if('([{'.includes(ch))depth++;
  else if(')]}'.includes(ch))depth--;
  else if(ch===','&&depth===0){args.push(s.slice(start,i).trim());start=i+1;}
 }
 args.push(s.slice(start).trim());
 return args;
}
function extractRoutes(){
 const routes=[];
 for(const file of fs.readdirSync(SRC).filter(f=>f.endsWith('.ts')).sort()){
  const src=fs.readFileSync(pathMod.join(SRC,file),'utf8');
  const assigns=[];
  for(const m of src.matchAll(/\b([A-Za-z_$][\w$]*)\s*=\s*('(?:\/[^']*)'(?:\s*\+\s*(?:'[^']*'|[A-Za-z_$][\w$]*))*)\s*[,;]/g))
   assigns.push([m.index,m[1],m[2]]);
  const varsAt=pos=>{
   const vars={};
   for(const [p,name,expr] of assigns){
    if(p>=pos)break;
    let val='',ok=true;
    for(const tok of expr.matchAll(/'([^']*)'|([A-Za-z_$][\w$]*)/g)){
     if(tok[2]){if(tok[2] in vars)val+=vars[tok[2]];else ok=false;}
     else val+=tok[1];
    }
    if(ok&&val.startsWith('/'))vars[name]=val;
   }
   return vars;
  };
  for(const m of src.matchAll(/\bapp\.(get|post|put|patch|delete)\(/g)){
   const open=m.index+m[0].length-1,end=balanced(src,open);
   const call=src.slice(m.index,end);
   const args=splitArgs(src.slice(open+1,end-1));
   const vars=varsAt(m.index);
   const resolve=(expr,extra={})=>{
    let out='';
    for(const p of expr.split('+').map(x=>x.trim())){
     if(p.startsWith("'")&&p.endsWith("'"))out+=p.slice(1,-1);
     else if(p in extra)out+=extra[p];
     else if(p in vars)out+=vars[p];
     else return null;
    }
    return out;
   };
   let entries=[];
   const single=resolve(args[0]);
   if(single)entries=[single];
   else if(args[0].includes('stage'))
    entries=['pack','dispatch','out-for-delivery'].map(stage=>resolve(args[0],{stage}));
   else assert.fail(`unresolved route path ${file}: ${args[0]}`);
   for(const p of entries)routes.push({method:m[1],
    path:p.replace(/:([A-Za-z0-9_]+)/g,'{$1}'),file,call,args});
  }
 }
 return routes;
}
function classify(r){
 const auth=r.args.slice(1).some(a=>a==='auth')||r.call.includes('requireIdentity');
 const handler=r.args[r.args.length-1];
 let replayed=false;
 const hm=handler.match(/^(go|result|handlers|created|route|handle|wrap|safe|action|op)\(/);
 if(!hm){
  const sm=r.call.match(/res\.status\(([^)]*)\)\.json\(\{(.*)\}\)/s);
  const jm=r.call.match(/res\.json\(\{(.*)\}\)/s);
  const env=sm?sm[2]:(jm?jm[1]:'');
  replayed=/\breplayed\s*[:,}]/.test(env);
 }
 return {auth,replayed};
}
function functionIndex(){
 const files={},funcs={},imports={},aliases={},reexports={};
 for(const file of fs.readdirSync(SRC).filter(f=>f.endsWith('.ts'))){
  const src=fs.readFileSync(pathMod.join(SRC,file),'utf8');
  files[file]=src;funcs[file]=Object.create(null);imports[file]=Object.create(null);
  aliases[file]=Object.create(null);reexports[file]=Object.create(null);
  const braceBody=from=>{
   // Skip return-type braces: ):Promise<{role:AdminRole}> { ... }
   let b=-1,angle=0;
   for(let k=from;k<src.length;k++){
    const ch=src[k];
    if(ch==='<')angle++;
    else if(ch==='>')angle=Math.max(0,angle-1);
    else if(ch==='{'&&angle===0){b=k;break;}
    else if(ch===';'&&angle===0)break;
   }
   if(b<0)return '';
   let depth=0,inq=null,esc=false,end=src.length;
   for(let j=b;j<src.length;j++){
    const ch=src[j];
    if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;else if(ch===inq)inq=null;}
    else if(ch==="'"||ch==='"'||ch==='`')inq=ch;
    else if(ch==='{')depth++;
    else if(ch==='}'){depth--;if(depth===0){end=j+1;break;}}
   }
   // Brace counting can overrun on regex/template braces inside a
   // body (sanitizeCatalogPhoto swallowed the rest of its file and
   // invented a CATALOG_WRITE permission). A top-level declaration
   // at column 0 always ends the previous function.
   const next=src.slice(b+1).search(
    /\n(?:export\s+)?(?:async\s+)?(?:function|const|class|interface|type)\s/);
   if(next>=0)end=Math.min(end,b+1+next);
   return src.slice(b,end);
  };
  for(const m of src.matchAll(/(?:export\s+)?(?:async\s+)?function\s+([A-Za-z_$][\w$]*)\s*(?:<[^>]*>)?\s*\(/g)){
   let depth=0,j=m.index+m[0].length-1;
   for(;j<src.length;j++){
    if(src[j]==='(')depth++;
    else if(src[j]===')'){depth--;if(depth===0)break;}
   }
   funcs[file][m[1]]=src.slice(m.index,j+1)+braceBody(j);
  }
  // Const arrows in all body shapes: block, object literal, and
  // expression (addressSimilarProducts = (...)=>addressRelated(...)),
  // with optional generics (const page=<T extends {id:string}>(...)).
  // Expression bodies are stored as a return so object/call
  // extraction sees the same shape as a block body.
  for(const m of src.matchAll(/(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*(?:async\s*)?(?:<[^>]*>)?\s*\(/g)){
   let depth=0,j=m.index+m[0].length-1;
   for(;j<src.length;j++){
    if(src[j]==='(')depth++;
    else if(src[j]===')'){depth--;if(depth===0)break;}
   }
   const arrow=src.indexOf('=>',j);
   if(arrow<0||arrow-j>200)continue;
   let k=arrow+2;while(/\s/.test(src[k]))k++;
   if(src[k]==='{'){funcs[file][m[1]]=braceBody(k);continue;}
   let d=0,inq=null,esc=false,end=k;
   for(;end<src.length;end++){
    const ch=src[end];
    if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;
     else if(ch===inq)inq=null;}
    else if(ch==="'"||ch==='"'||ch==='`')inq=ch;
    else if('([{'.includes(ch))d++;
    else if(')]}'.includes(ch))d--;
    else if(ch===';'&&d===0)break;
   }
   funcs[file][m[1]]='return '+src.slice(k,end)+';';
  }
  for(const m of src.matchAll(/import\s*\{([^}]+)\}\s*from\s*'\.\/([\w-]+)'/g))
   for(let part of m[1].split(',')){
    part=part.trim().replace(/^type\s+/,'');if(!part)continue;
    const [orig,alias]=part.includes(' as ')?part.split(' as ').map(x=>x.trim()):[part,part];
    imports[file][alias]=[m[2]+'.ts',orig];
   }
  // Const aliases (export const rejectUnpaidSupplierOrder=
  // rejectSupplierOrder) and re-exports (delivery-validation re-exports
  // record from catalog-validation) must resolve to the real function,
  // or routes using them look underived.
  for(const m of src.matchAll(/(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*=\s*([A-Za-z_$][\w$]*)\s*;/g))
   aliases[file][m[1]]=m[2];
  for(const m of src.matchAll(/export\s*\{([^}]+)\}(?:\s*from\s*'\.\/([\w-]+)')?\s*;/g))
   for(let part of m[1].split(',')){
    part=part.trim().replace(/^type\s+/,'');if(!part)continue;
    const [orig,alias]=part.includes(' as ')?part.split(' as ').map(x=>x.trim()):[part,part];
    reexports[file][alias]=m[2]?[m[2]+'.ts',orig]
     :(imports[file][orig]||[file,orig]);
   }
 }
 return {files,funcs,imports,aliases,reexports};
}
// Resolve a callee name in a file to [file,function] following local
// definitions, const aliases, imports and re-exports. Null when the
// callee is not a project function (Prisma, Express, builtins).
function resolveCallee(idx,file,name){
 let tf=file,orig=name;
 for(let hop=0;hop<8;hop++){
  if(idx.funcs[tf]?.[orig]!==undefined)return [tf,orig];
  if(idx.aliases[tf]?.[orig]){orig=idx.aliases[tf][orig];continue;}
  if(idx.imports[tf]?.[orig]){[tf,orig]=idx.imports[tf][orig];continue;}
  if(idx.reexports[tf]?.[orig]){[tf,orig]=idx.reexports[tf][orig];continue;}
  return null;
 }
 return null;
}
// Duplicate registrations are classified, never skipped (Neo: media
// skip). Exactly one exists: POST /media has an auth+body-limit
// pre-handler in app.ts ahead of the terminal handler in media.ts.
// GET catalog/images/{imageId} is a single catalog-routes.ts handler
// (gallery-only; the old media.ts next() fallback was removed with
// the supplier product-photo routes), normalised to the spec's
// {mediaId} name below. Any other duplicate method+path fails here
// instead of being silently deduplicated.
function terminalRoutes(routes){
 const norm=p=>p==='/api/v2/catalog/images/{imageId}'
  ?'/api/v2/catalog/images/{mediaId}':p;
 const groups=new Map();
 for(const r of routes){
  const key=`${r.method} ${norm(r.path)}`;
  if(!groups.has(key))groups.set(key,[]);
  groups.get(key).push({...r,path:norm(r.path),rawPath:r.path});
 }
 const terminal=[],duplicates=[];
 for(const [key,group] of groups){
  if(group.length===1){terminal.push(group[0]);continue;}
  duplicates.push(key);
  if(key==='post /api/v2/media'){
   const pre=group.filter(r=>r.file==='app.ts');
   const term=group.filter(r=>r.file==='media.ts');
   assert.equal(pre.length,1,'media pre-handler must be the app.ts one');
   assert.equal(term.length,1,'media terminal handler must be media.ts');
   assert.ok(pre[0].call.includes('express.json'),
    'media pre-handler must install the large-body parser');
   assert.ok(!/res\.(status|json|send)\(/.test(pre[0].call),
    'media pre-handler must not send a terminal response');
   terminal.push(term[0]);
  }else assert.fail(`unclassified duplicate route ${key}: `+
   group.map(r=>r.file).join(', '));
 }
 assert.deepEqual(duplicates.sort(),['post /api/v2/media'],
  'duplicate route set drifted; classify the new registration');
 // The single catalog-images handler is the gallery read in
 // catalog-routes.ts; a second registration would have failed above.
 const images=terminal.filter(r=>
  r.method==='get'&&r.path==='/api/v2/catalog/images/{mediaId}');
 assert.equal(images.length,1,'catalog images must have one handler');
 assert.equal(images[0].file,'catalog-routes.ts');
 assert.equal(images[0].rawPath,'/api/v2/catalog/images/{imageId}');
 // Registration order is part of the contract: the media pre-handler
 // runs before the global 64kb parser.
 const app=fs.readFileSync(pathMod.join(SRC,'app.ts'),'utf8');
 assert.ok(app.indexOf("app.post('/api/v2/media'")<
  app.indexOf("app.use(express.json({limit:'64kb'"),
  'media pre-handler must precede the global body parser');
 return terminal;
}
const PERM_RE=/require(?:Admin|Supplier)Permission\([^)]*?'([A-Z_]+)'/g;
function bodyPerms(idx,file,name,depth=0,seen=new Set()){
 const key=file+':'+name;
 if(seen.has(key)||depth>4)return {perms:new Set(),variable:false};
 seen.add(key);
 const body=idx.funcs[file]?.[name];
 if(body===undefined)return {perms:new Set(),variable:false};
 const perms=new Set([...body.matchAll(PERM_RE)].map(m=>m[1]));
 let variable=false;
 for(const m of body.matchAll(/require(?:Admin|Supplier)Permission\(([^)]*)\)/g))
  if(!/'[A-Z_]+'\s*$/.test(m[1].trim()))variable=true;
 for(const callee of new Set([...body.matchAll(/\b([A-Za-z_$][\w$]*)\s*\(/g)].map(m=>m[1]))){
  let sub=null;
  if(idx.funcs[file]?.[callee]!==undefined&&callee!==name)
   sub=bodyPerms(idx,file,callee,depth+1,seen);
  else if(idx.imports[file]?.[callee]&&depth<2){
   const [tf,orig]=idx.imports[file][callee];
   sub=bodyPerms(idx,tf,orig,depth+1,seen);
  }
  if(sub){sub.perms.forEach(p=>perms.add(p));variable=variable||sub.variable;}
 }
 return {perms,variable};
}
const KNOWN_PERMS=new Set(['SUPPLIER_READ','CATALOG_WRITE','INVENTORY_WRITE',
 'ORDERS_FULFILL','FINANCE_READ','INVOICE_ISSUE','MEMBERS_MANAGE','DELIVERY_MANAGE',
 'RFQ_QUOTE','ADMIN_READ','SUPPLIER_APPROVE','CATALOG_APPROVE','FINANCE_MANAGE',
 'SUPPORT_MANAGE','TEAM_MANAGE','AUDIT_READ','SERVICE_AREA_MANAGE',
 'PROMOTION_MANAGE','RETURN_POLICY_MANAGE']);
// Conditional/shared service functions: permission depends on which route
// (admin vs supplier/customer) calls it. Verified in availability-review.ts
// manager()/admin(), catalog-photos.ts reviewer(), cod-service.ts
// listSupplierCod(), fulfillment-service.ts supplierOrders()/reject.
const PERM_OVERRIDE={
 'get /api/v2/suppliers/{supplierId}/availability/{kind}':['DELIVERY_MANAGE'],
 'get /api/v2/admin/availability/{kind}':['SERVICE_AREA_MANAGE'],
 'patch /api/v2/admin/availability/{kind}/{id}':['SERVICE_AREA_MANAGE'],
 'post /api/v2/admin/catalog/photos/{imageId}/review':['CATALOG_APPROVE'],
 // reviewListing() is admin CATALOG_APPROVE only; derivation also
 // reaches supplier CATALOG_WRITE through shared catalog helpers.
 'post /api/v2/admin/catalog/listings/{listingId}/review':['CATALOG_APPROVE'],
 // Master picker/toggle: memberAccess(action) variable permission.
 'get /api/v2/suppliers/{supplierId}/master-products':['SUPPLIER_READ'],
 'put /api/v2/suppliers/{supplierId}/master-products/{productId}/toggle':['CATALOG_WRITE'],
 // Shared submitSourcing: customer route needs no supplier permission,
 // supplier route needs CATALOG_WRITE (originSupplierId branch).
 'post /api/v2/me/product-suggestions':[],
 'post /api/v2/suppliers/{supplierId}/sourcing':['CATALOG_WRITE'],
 'get /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/cod':['FINANCE_READ'],
 'get /api/v2/suppliers/{supplierId}/orders':['SUPPLIER_READ'],
 'post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/reject':['ORDERS_FULFILL'],
};
test('route/envelope/security/permission parity with handler source',()=>{
 const idx=functionIndex();
 const routes=terminalRoutes(extractRoutes());
 const specKeys=new Set(ops.map(({method,path})=>`${method} ${path}`));
 const seen=new Set();
 for(const r of routes){
  const path=r.path;
  const key=`${r.method} ${path}`;
  seen.add(key);
  const op=spec.paths[path]?.[r.method];
  assert.ok(op,`route not in spec: ${key} (${r.file})`);
  const {auth,replayed}=classify(r);
  assert.deepEqual(op.security,auth?[{'clerkBearer':[]}]:[],
   `${key} security drift (handler auth=${auth})`);
  const want=[...path.matchAll(/\{(\w+)\}/g)].map(m=>m[1]).sort();
  const have=(op.parameters||[]).filter(p=>p.in==='path').map(p=>p.name).sort();
  assert.deepEqual(have,want,`${key} path parameters drift`);
  for(const [code,resp] of Object.entries(op.responses||{})){
   if(!code.startsWith('2'))continue;
   const sch=resp.content?.['application/json']?.schema;
   if(!sch?.properties?.data)continue;
   assert.equal(sch.additionalProperties,false,`${key} ${code} envelope must be closed`);
   assert.equal('replayed' in sch.properties,replayed,
    `${key} ${code} envelope replayed ${replayed?'missing':'phantom'}`);
   if(replayed)assert.ok(sch.required.includes('replayed'),
    `${key} ${code} replayed must be required`);
  }
  let expected=PERM_OVERRIDE[key];
  if(!expected){
   const perms=new Set([...r.call.matchAll(PERM_RE)].map(m=>m[1]));
   let variable=false;
   for(const callee of new Set([...r.call.matchAll(/\b([A-Za-z_$][\w$]*)\s*\(/g)].map(m=>m[1]))){
    let sub=null;
    if(idx.imports[r.file]?.[callee]){
     const [tf,orig]=idx.imports[r.file][callee];
     sub=bodyPerms(idx,tf,orig);
    }else if(idx.funcs[r.file]?.[callee]!==undefined)
     sub=bodyPerms(idx,r.file,callee);
    if(sub){sub.perms.forEach(p=>perms.add(p));variable=variable||sub.variable;}
   }
   if(variable)
    for(const lit of r.call.matchAll(/'([A-Z][A-Z_]{3,})'/g))
     if(KNOWN_PERMS.has(lit[1]))perms.add(lit[1]);
   expected=[...perms].sort();
  }
  assert.deepEqual([...(op['x-required-permissions']||[])].sort(),[...expected].sort(),
   `${key} x-required-permissions drift`);
 }
 for(const key of specKeys)
  assert.ok(seen.has(key),`spec operation has no handler route: ${key}`);
});

test('membership, cart, device, support and notification shapes are typed',()=>{
 const membership=schemas.ListOwnMembershipsData;
 assert.equal(membership.properties.adminRole.nullable,true);
 assert.equal(membership.properties.suppliersNextCursor.nullable,true);
 assert.equal(membership.properties.suppliers.items.$ref,
  '#/components/schemas/Membership');
 assert.deepEqual(sorted(Object.keys(schemas.Membership.properties)),
  ['role','supplierId']);
 const cartData=spec.paths['/api/v2/cart'].get.responses['200']
  .content['application/json'].schema.properties.data;
 assert.equal(cartData.$ref,'#/components/schemas/CartData');
 assert.equal(schemas.CartData.properties.items.items.$ref,
  '#/components/schemas/CartItem');
 assert.equal(schemas.CartItem.properties.available.type,'boolean');
 assert.deepEqual(schemas.DeviceRegistration.properties.app.enum,['customer','supplier']);
 assert.deepEqual(schemas.DeviceRegistration.properties.platform.enum,['android','ios','web']);
 assert.deepEqual(sorted(Object.keys(schemas.SupportCaseSummary.properties)),
  ['createdAt','id','orderId','priority','publicNumber','resolvedAt','status','subject']);
 assert.ok(schemas.SupportCaseDetail.required.includes('messages'));
 assert.ok(schemas.SupportCaseDetail.required.includes('shipmentReview'));
 assert.deepEqual(sorted(Object.keys(schemas.SupportCasePage.properties)),
  ['hasMore','items','nextCursor','truncated']);
 const createEnv=spec.paths['/api/v2/support/cases'].post.responses['201']
  .content['application/json'].schema;
 assert.deepEqual(sorted(createEnv.required),['data','replayed','requestId']);
 const notif=spec.paths['/api/v2/me/notifications'].get;
 assert.deepEqual(sorted(Object.keys(
  notif.responses['200'].content['application/json'].schema.properties.data.properties)),
  ['hasMore','items','nextCursor','truncated','unreadCount']);
 const qnames=notif.parameters.filter(p=>p.in==='query').map(p=>p.name);
 assert.ok(qnames.includes('cursor')&&qnames.includes('limit'),
  'notifications cursor/limit parameters documented');
});

// --- Round 5 (Neo PR144): derive ALL, no sampled DTO/input/status
// fixtures, and negative tests proving each gate fails closed. ---
function validateClosedAndEmpty(specDoc){
 // additionalProperties:true (or a missing key, which means true in
 // OpenAPI) anywhere would let undocumented fields pass as contract.
 // Empty properties are an exact pinned set (genuine maps / empty-JSON
 // actions), not a ceiling with slack: the old <=26 allowed two new
 // empty schemas to slip in, and a description alone justified any.
 const EMPTY_EXACT=[
  'spec/paths//api/v2/webhooks/clerk/post/requestBody/content/application/json/schema/properties/data',
  'spec/paths//api/v2/rfqs/{rfqId}/open/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/rfqs/{rfqId}/cancel/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/rfqs/{rfqId}/invitations/{supplierId}/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/rfqs/{rfqId}/quotes/{quoteId}/award/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/orders/{orderId}/cancel/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/orders/{orderId}/payments/{paymentId}/cancel/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/orders/{orderId}/payments/{paymentId}/resume/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/webhooks/razorpay/post/requestBody/content/application/json/schema/properties/payload',
  'spec/paths//api/v2/orders/{orderId}/cod/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/invoices/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/accept/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/suppliers/{supplierId}/shipments/{shipmentId}/pack/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/suppliers/{supplierId}/shipments/{shipmentId}/dispatch/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/suppliers/{supplierId}/shipments/{shipmentId}/out-for-delivery/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/returns/{returnId}/cancel/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/admin/finance/cod-commissions/{supplierOrderId}/recognize/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/suppliers/{supplierId}/returns/{returnId}/credit-note/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/admin/finance/refunds/requests/{returnId}/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/admin/finance/refunds/{refundId}/approve/post/requestBody/content/application/json/schema',
  'spec/paths//api/v2/admin/finance/beneficiaries/{accountId}/approve/post/requestBody/content/application/json/schema',
  'spec/components/schemas/JsonValue/oneOf[4]',
  'spec/components/schemas/Specification',
  'spec/components/schemas/ScheduleExceptions',
  'spec/components/schemas/NotificationItem/properties/payload',
 ];
 let objects=0;const empty=[];
 const walk=(node,where)=>{
  if(!node||typeof node!=='object')return;
  if(Array.isArray(node))return node.forEach((v,i)=>walk(v,`${where}[${i}]`));
  if(node.type==='object'&&!node.$ref){
   objects++;
   assert.ok('additionalProperties' in node,
    `${where} object schema has no additionalProperties (means true)`);
   assert.notEqual(node.additionalProperties,true,
    `${where} additionalProperties:true is an open DTO`);
   if(!node.properties||Object.keys(node.properties).length===0){
    empty.push(where);
    assert.ok(typeof node.description==='string'&&node.description.length>10,
     `${where} empty properties without a map/empty-body description`);
    assert.ok(node.additionalProperties===false||
     (node.additionalProperties&&typeof node.additionalProperties==='object'),
     `${where} empty properties must be a closed empty body or typed map`);
   }
  }
  for(const [k,v] of Object.entries(node))walk(v,`${where}/${k}`);
 };
 walk(specDoc,'spec');
 assert.ok(objects>700,`expected every DTO checked, saw ${objects}`);
 assert.deepEqual(empty.sort(),[...EMPTY_EXACT].sort(),
  'empty-property schema set drifted; type the fields or pin the map');
 return {objects,empty:empty.length};
}
test('every object schema is closed and empty properties are exact',()=>{
 validateClosedAndEmpty(spec);
});

function handlerSources(){
 return fs.readdirSync(SRC).filter(f=>f.endsWith('.ts')).sort()
  .map(f=>fs.readFileSync(pathMod.join(SRC,f),'utf8'));
}
// Validation literal sets keyed by variable name, derived from
// ['A','B'].includes(x) and x!=='A'&&x!=='B' chains in handlers.
function validationSets(){
 const sets={};
 const add=(name,values)=>{
  const key=sorted(values).join('|');
  sets[name]=sets[name]||new Map();sets[name].set(key,sorted(values));};
 for(const src of handlerSources()){
  for(const m of src.matchAll(
   /\[((?:'[A-Z][A-Z0-9_]*'\s*,?\s*)+)\]\.includes\((?:String\()?([A-Za-z_$][\w$.]*)\)?\)/g))
   add(m[2].split('.').pop(),
    [...m[1].matchAll(/'([A-Z][A-Z0-9_]*)'/g)].map(x=>x[1]));
  for(const m of src.matchAll(
   /([A-Za-z_$][\w$.]*)!=='[A-Z][A-Z0-9_]*'(?:\s*&&\s*\1!=='[A-Z][A-Z0-9_]*')+/g))
   add(m[1].split('.').pop(),
    [...m[0].matchAll(/!=='([A-Z][A-Z0-9_]*)'/g)].map(x=>x[1]));
 }
 return sets;
}
function validateStatusEnums(specDoc){
 // Broad status-like names: the old suffix list missed decision,
 // disposition, scope, action, event and nextStep entirely, so a
 // supplier-review decision and every availabilityScope shipped
 // without enums, and presence-only checking let a missing
 // RECOVER_RECEIPT value pass. Values for decision/scope are derived
 // from handler validation sets; availabilityScope/nextStep from
 // handler assignment/message literals.
 const ALLOW=new Set([
  'type@/paths//api/v2/webhooks/clerk/post/requestBody/content/application/json/schema',
  'event@/paths//api/v2/webhooks/razorpay/post/requestBody/content/application/json/schema',
  'businessType@/components/schemas/AdminSupplierDetailData',
  'state@/components/schemas/BillingAddress',
  'state@/paths//api/v2/me/supplier-applications/{supplierId}/post/requestBody/content/application/json/schema/properties/billingAddress',
  'action@/components/schemas/AdminAuditPage/properties/items/items',
  'entityType@/components/schemas/AdminAuditPage/properties/items/items',
  'actorRole@/components/schemas/AdminAuditPage/properties/items/items',
 ]);
 const OPEN_WEBHOOK=new Set([...ALLOW].filter(k=>/^(type|event)@/.test(k)));
 const sets=validationSets();
 const srcAll=handlerSources().join('\n');
 const availability=[...new Set(
  [...srcAll.matchAll(/availabilityScope:'([A-Z_]+)'/g)].map(m=>m[1]))];
 const msgFn=srcAll.slice(srcAll.indexOf('function publicDispositionMessage'));
 const nextSteps=[...msgFn.slice(0,msgFn.indexOf('\n}'))
  .matchAll(/'([^']{20,})'/g)].map(m=>m[1]);
 const seen=new Set();
 const walk=(node,where)=>{
  if(!node||typeof node!=='object')return;
  if(Array.isArray(node))return node.forEach((v,i)=>walk(v,`${where}[${i}]`));
  if(Array.isArray(node.enum)){
   assert.ok(node.enum.length>0,`${where} empty enum`);
   assert.equal(new Set(node.enum).size,node.enum.length,
    `${where} duplicate enum values`);
   assert.ok(node.enum.every(v=>v===null||['string','boolean','number']
     .includes(typeof v)),`${where} invalid enum value`);
  }
  for(const [field,prop] of Object.entries(node.properties||{})){
   if(!prop||prop.type!=='string')continue;
   if(prop.enum){
    if(field==='decision'||field==='scope'){
     const derived=[...(sets[field]?.values()||[])];
     assert.ok(derived.some(d=>d.join('|')===sorted(prop.enum).join('|')),
      `${where}.${field} enum ${prop.enum} matches no handler `+
      `validation set (${derived.map(d=>d.join(',')).join(' / ')})`);
    }
    if(field==='availabilityScope')
     assert.deepEqual(sorted(prop.enum),sorted(availability),
      `${where}.availabilityScope enum drifted from handler literals`);
    if(field==='nextStep')
     assert.deepEqual(sorted(prop.enum),sorted(nextSteps),
      `${where}.nextStep enum drifted from publicDispositionMessage`);
    continue;
   }
   if(/(status|state|kind|type|role|priority|mode|method|provider|approval|decision|disposition|scope|action|event|nextStep|channel|level|tier|visibility|phase|stage|outcome|verdict|severity)$/i
    .test(field)){
    const key=`${field}@${where}`;
    seen.add(key);
    assert.ok(ALLOW.has(key),
     `${where}.${field} is a status-like string without an enum`);
    if(OPEN_WEBHOOK.has(key))
     assert.ok(typeof prop.description==='string'&&
      prop.description.includes('accepted and ignored'),
      `${key} open webhook field must document accepted-and-ignored`);
    else
     assert.ok(prop.maxLength>0,`${key} allowlisted but unbounded`);
   }
  }
  for(const [k,v] of Object.entries(node))walk(v,`${where}/${k}`);
 };
 walk(specDoc,'');
 assert.deepEqual([...seen].sort(),[...ALLOW].sort(),
  'status-like allowlist drifted; derive the enum or justify the entry');
 for(const [path,methods] of Object.entries(specDoc.paths))
  for(const [method,op] of Object.entries(methods)){
   if(!op||typeof op!=='object')continue;
   for(const par of op.parameters||[]){
    if(['status','kind','reviewStatus','decision'].includes(par.name))
     assert.ok(par.schema?.enum?.length,
      `${method} ${path} ?${par.name} parameter has no enum`);
    if(['entityType','action'].includes(par.name))
     assert.ok(par.schema?.pattern&&par.schema?.maxLength>0,
      `${method} ${path} ?${par.name} parameter is unbounded`);
   }
  }
}
test('every status-like string field carries its derived enum',()=>{
 validateStatusEnums(spec);
});

// Input property sets derived PER ROUTE from the handler call graph
// (Neo: route-agnostic matching let one route's body pass against
// another route's field list). For each operation we walk the callees
// reachable from its route registration (imports, aliases and
// re-exports resolved) and collect the field lists those functions
// actually enforce: validator-helper calls (record/only/body/...,
// identified by their unknown-key rejection, not by name), inline
// Object.keys(...) checks, webhook envelope casts, and the
// immutable-field subset a partial update derives from its full list.
// The documented body must equal one list reachable from ITS route.
let _idx=null;
const sharedIndex=()=>_idx??(_idx=functionIndex());
function routeGraph(idx,r,maxDepth=6){
 const bodies=[{file:r.file,name:'<route>',text:r.call,depth:0}];
 const seen=new Set();let frontier=[{file:r.file,text:r.call}];
 for(let d=0;d<maxDepth;d++){
  const next=[];
  for(const {file,text} of frontier)
   for(const callee of new Set([
    ...[...text.matchAll(/\b([A-Za-z_$][\w$]*)\s*\(/g)].map(m=>m[1]),
    // Callback-passed DTOs: rows.map(refundDTO), list.map(dto).
    ...[...text.matchAll(/\.(?:map|filter|forEach)\(\s*([A-Za-z_$][\w$]*)\s*[,)]/g)]
     .map(m=>m[1])])){
    const resolved=resolveCallee(idx,file,callee);
    if(!resolved)continue;
    const [tf,orig]=resolved,key=tf+':'+orig;
    if(seen.has(key))continue;seen.add(key);
    bodies.push({file:tf,name:orig,text:idx.funcs[tf][orig],depth:d+1});
    next.push({file:tf,text:idx.funcs[tf][orig]});
   }
  frontier=next;if(!frontier.length)break;
 }
 return bodies;
}
function constArraysIn(text){
 const out=Object.create(null);
 for(const m of text.matchAll(
  /(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*\[([^\]]*)\]/g)){
  const fields=[...m[2].matchAll(/'([^']*)'/g)].map(x=>x[1]);
  const spreads=[...m[2].matchAll(/\.\.\.([A-Za-z_$][\w$]*)/g)].map(x=>x[1]);
  if(fields.length||spreads.length)out[m[1]]={fields,spreads};
 }
 return out;
}
const _fileConsts=new Map();
function resolveConstArray(idx,file,name,seen=new Set()){
 if(seen.has(file+':'+name))return null;seen.add(file+':'+name);
 if(!_fileConsts.has(file))
  _fileConsts.set(file,constArraysIn(idx.files[file]||''));
 let entry=_fileConsts.get(file)[name],entryFile=file;
 if(!entry&&idx.imports[file]?.[name]){
  const [tf,orig]=idx.imports[file][name];
  if(!_fileConsts.has(tf))_fileConsts.set(tf,constArraysIn(idx.files[tf]||''));
  entry=_fileConsts.get(tf)[orig];entryFile=tf;
 }
 if(!entry)return null;
 const out=[...entry.fields];
 for(const sp of entry.spreads){
  const sub=resolveConstArray(idx,entryFile,sp,seen);
  if(!sub)return null;out.push(...sub);
 }
 return out;
}
// Parse a field-list expression: literal array (with const spreads),
// a const identifier, or a ternary of those. Null when the expression
// is computed some other way (caller reports it, never guesses).
function parseFieldListExpr(idx,file,bodyText,expr){
 expr=expr.trim().replace(/\s+as const$/,'');
 if(!expr.startsWith('[')){
  const tern=expr.match(/^[^?]+\?(.+):(.+)$/s);
  if(tern){
   const a=parseFieldListExpr(idx,file,bodyText,tern[1]);
   const b=parseFieldListExpr(idx,file,bodyText,tern[2]);
   return a&&b?[...a,...b]:null;
  }
 }
 if(expr.startsWith('[')&&expr.endsWith(']')){
  const inner=expr.slice(1,-1),out=
   [...inner.matchAll(/'([^']*)'/g)].map(x=>x[1]);
  for(const sp of inner.matchAll(/\.\.\.([A-Za-z_$][\w$]*)/g)){
   const local=constArraysIn(bodyText)[sp[1]];
   const sub=local?local.fields:resolveConstArray(idx,file,sp[1]);
   if(!sub)return null;out.push(...sub);
  }
  const rest=inner.replace(/'[^']*'/g,'')
   .replace(/\.\.\.[A-Za-z_$][\w$]*/g,'').replace(/[\s,]/g,'');
  return rest?null:[out];
 }
 if(/^[A-Za-z_$][\w$]*$/.test(expr)){
  const local=constArraysIn(bodyText)[expr];
  if(local)return [local.fields];
  const sub=resolveConstArray(idx,file,expr);
  return sub?[sub]:null;
 }
 return null;
}
let _helpers=null;
function validatorHelpers(idx){
 if(_helpers)return _helpers;
 _helpers={};
 for(const [file,funcs] of Object.entries(idx.funcs)){
  _helpers[file]=new Set();
  for(const [name,body] of Object.entries(funcs))
   if(/Object\.keys\([^)]*\)\.some\(\s*([A-Za-z_$][\w$]*)=>!\s*[A-Za-z_$][\w$]*\.includes\(\1\)/
    .test(body))_helpers[file].add(name);
 }
 return _helpers;
}
function fieldListsIn(idx,file,text){
 const lists=[],unparsed=[];
 const helpers=validatorHelpers(idx);
 const names=new Set(helpers[file]||[]);
 for(const alias of Object.keys(idx.imports[file]||{})){
  const resolved=resolveCallee(idx,file,alias);
  if(resolved&&helpers[resolved[0]]?.has(resolved[1]))names.add(alias);
 }
 for(const name of names)
  for(const m of text.matchAll(new RegExp('\\b'+name+'\\(','g'))){
   const open=m.index+m[0].length-1,end=balanced(text,open);
   const args=splitArgs(text.slice(open+1,end-1));
   if(args.length<2)continue;
   // A typed/defaulted argument is the helper's own definition
   // site (record(fields:readonly string[]), validate(stored=false),
   // fields(x:Record<string,unknown>,...)), and a boolean/number
   // second argument is a same-named non-validator call
   // (validate(true)); neither is a field-list call that could be
   // silently skipped. Ternary field lists (cond?[...]:[...]) are
   // real calls and do not match these shapes.
   if(/^(true|false|\d+)$/.test(args[1].trim())||
      args.some(a=>/^[A-Za-z_$][\w$]*\s*:\s*(readonly\s+)?([A-Z]|string\[\])/
        .test(a.trim())||
       /^[A-Za-z_$][\w$]*\s*=\s*(true|false|\d+)$/.test(a.trim())||
       a.trim()==='unknown>'))continue;
   const parsed=parseFieldListExpr(idx,file,text,args[1]);
   if(parsed)lists.push(...parsed);
   else unparsed.push(`${name}(${args[1].slice(0,40)})`);
  }
 // Inline unknown-key checks, in their three shapes.
 for(const m of text.matchAll(/Object\.keys\([^)]*\)\.some\(/g)){
  const open=m.index+m[0].length-1,end=balanced(text,open);
  const inner=text.slice(open+1,end-1);
  const km=inner.match(/^\s*([A-Za-z_$][\w$]*)\s*=>/);
  if(!km)continue;
  const k=km[1],expr=inner.slice(km[0].length);
  const lit=expr.match(new RegExp('!\\[([^\\]]*)\\]\\.includes\\('+k+'\\)'));
  if(lit){lists.push([...lit[1].matchAll(/'([^']*)'/g)].map(x=>x[1]));continue;}
  const neq=[...expr.matchAll(new RegExp(k+"!=='([^']*)'",'g'))].map(x=>x[1]);
  const constRef=expr.match(
   new RegExp('!([A-Za-z_$][\\w$]*)\\.includes\\('+k+'\\)'));
  if(constRef&&neq.length){
   const base=parseFieldListExpr(idx,file,text,constRef[1]);
   if(base)lists.push([...base[0],...neq]);
   else unparsed.push(`inline ${expr.slice(0,40)}`);
  }else if(neq.length&&expr.trim().startsWith(k+"!=='"))lists.push(neq);
 }
 // Webhook envelopes: the cast type / accessed top-level fields are
 // the documented shape; the payload itself stays an open map.
 for(const m of text.matchAll(/as\s*\{((?:[A-Za-z_$][\w$]*\?:unknown;?)+)\}/g))
  lists.push([...m[1].matchAll(/([A-Za-z_$][\w$]*)\?:unknown/g)].map(x=>x[1]));
 for(const m of text.matchAll(
  /const\s+([A-Za-z_$][\w$]*)\s*=[^;]*as Record<string,any>/g)){
  const fields=[...new Set([...text.matchAll(
   new RegExp('\\b'+m[1]+'\\.([A-Za-z_$][\\w$]*)','g'))].map(x=>x[1]))];
  if(fields.length)lists.push(fields);
 }
 // Fields a reachable handler explicitly throws on are not part of
 // the documented body, even when the shared record() list names
 // them so they can be refused with a precise error: master-only
 // fields (MASTER_ONLY_FIELDS.some(...) throw 422 in listingFields,
 // PHOTO_FIELDS in sourcing parse), immutable identity in partial
 // mode (productId, sku/unitCode), and expectedVersion on create.
 // Each group below is one throw statement in the source; a
 // conditional refusal (decision==='DISPUTE' && reason!==undefined)
 // does not match, because its condition is not solely the field
 // presence chain. Combinations are generated in
 // reachableFieldLists because create and partial branches reject
 // different subsets of the same shared list.
 const rejectedGroups=[];
 for(const m of text.matchAll(
  /([A-Za-z_$][\w$]*)\.some\(\s*([A-Za-z_$][\w$]*)=>[\s\S]{0,80}?\[\2\]!==undefined\)\)\s*throw\b/g)){
  const fields=resolveConstArray(idx,file,m[1]);
  if(fields)rejectedGroups.push(fields);
  else unparsed.push(`rejected ${m[1]}`);
 }
 for(const m of text.matchAll(
  /(?:else\s+)?if\(\s*((?:[A-Za-z_$][\w$]*\.[A-Za-z_$][\w$]*!==undefined)(?:\s*\|\|\s*[A-Za-z_$][\w$]*\.[A-Za-z_$][\w$]*!==undefined)*)\s*\)\s*throw\b/g))
  rejectedGroups.push(
   [...m[1].matchAll(/\.([A-Za-z_$][\w$]*)!==undefined/g)].map(x=>x[1]));
 return {lists,unparsed,rejectedGroups};
}
function reachableFieldLists(idx,r){
 const lists=[],unparsed=[],groups=[];
 const seenGroups=new Set();
 for(const body of routeGraph(idx,r)){
  const found=fieldListsIn(idx,body.file,body.text);
  lists.push(...found.lists);unparsed.push(...found.unparsed);
  for(const group of found.rejectedGroups||[]){
   const key=sorted(group).join('|');
   if(!seenGroups.has(key)){seenGroups.add(key);groups.push(group);}
  }
 }
 // Documented body = a reachable record() list minus any
 // combination of explicitly-rejected groups fully inside it.
 const out=[...lists];
 for(const list of lists){
  const inside=groups.filter(g=>g.length&&
   g.every(f=>list.includes(f)));
  for(let mask=1;mask<(1<<inside.length);mask++){
   const drop=new Set(inside.filter((_,i)=>mask&(1<<i)).flat());
   out.push(list.filter(f=>!drop.has(f)));
  }
 }
 return {lists:out,unparsed};
}
// OneOf input variants whose shape is a branch exclusion, not a
// validator list, are pinned exactly here and must still be subsets
// of the reachable list. The master-catalog lock removed the only
// such variants (listing create is the flat ListingCreate schema;
// supplier product creation no longer exists), so the pin is exact
// empty: a future oneOf variant is derived against its route's
// field lists like every other body, never skipped.
const INPUT_VARIANT_PIN={
};
// Routes whose registration passes the whole request to a handler
// that reads r.body itself (projects.ts editProject/editSite), so
// req.body does not appear in the registration text.
const BODY_VIA_REQUEST_HANDLER={
 'patch /api/v2/me/projects/{projectId}':'editProject',
 'post /api/v2/me/sites':'editSite',
 'patch /api/v2/me/sites/{siteId}':'editSite',
};
function photoMediaTypes(){
 // Canonical raw-photo media types derive from the handler's own
 // declared-type table, not from the spec being checked.
 const src=fs.readFileSync(pathMod.join(SRC,'catalog-photos.ts'),'utf8');
 const table=src.match(/DECLARED_PHOTO_TYPES[^=]*=\{([^}]*)\}/);
 assert.ok(table,'DECLARED_PHOTO_TYPES not found in catalog-photos.ts');
 return [...new Set([...table[1].matchAll(/:\s*'(image\/[^']+)'/g)]
  .map(m=>m[1]))].sort();
}
function validateInputBodies(specDoc){
 const idx=sharedIndex();
 const routes=new Map(terminalRoutes(extractRoutes())
  .map(r=>[`${r.method} ${r.path}`,r]));
 let checked=0,objects=0,nested=0,empty=0,binary=0,variants=0;
 const failures=[];
 for(const [path,methods] of Object.entries(specDoc.paths))
  for(const [method,op] of Object.entries(methods)){
   if(!op||typeof op!=='object')continue;
   const key=`${method} ${path}`;
   const route=routes.get(key);
   assert.ok(route,`spec operation has no handler route: ${key}`);
   const callReadsBody=/req\.body/.test(route.call);
   const rb=op.requestBody;
   // No skip in either direction: a handler reading a body must
   // document one, and a documented body must be read (empty-body
   // actions and the request-handler routes above excepted).
   if(callReadsBody&&!rb)
    failures.push(`${key} handler reads req.body but spec `+
     'documents no requestBody');
   if(!rb)continue;
   assert.equal(rb.required,true,
    `${key} requestBody.required must be true (handlers reject a missing body)`);
   const media=sorted(Object.keys(rb.content||{}));
   if(/express\.raw\(/.test(route.call)&&
      route.call.includes('productPhotoContentType')){
    binary++;
    assert.deepEqual(media,photoMediaTypes(),
     `${key} raw photo media types drifted from DECLARED_PHOTO_TYPES`);
    for(const m of media)
     assert.deepEqual(rb.content[m].schema,
      {type:'string',format:'binary'},
      `${key} ${m} body must be binary`);
    continue;
   }
   assert.deepEqual(media,['application/json'],
    `${key} body media types ${media} are not derived from the handler`);
   const sch=rb.content['application/json'].schema;
   const resolved=sch.$ref
    ?specDoc.components.schemas[sch.$ref.split('/').pop()]:sch;
   const isEmpty=resolved.type==='object'&&
    !Object.keys(resolved.properties||{}).length;
   if(!callReadsBody&&!isEmpty){
    const via=BODY_VIA_REQUEST_HANDLER[key];
    if(!via||!route.call.includes(via))
     failures.push(`${key} documents a body its registration `+
      'never reads (no req.body, not an empty-body action)');
   }
   checked++;
   const {lists,unparsed}=reachableFieldLists(idx,route);
   // An unparsed validator call is a skipped field list: fail
   // instead of letting another list coincidentally match.
   if(unparsed.length)
    failures.push(`${key} unparsed validator field list(s): `+
     [...new Set(unparsed)].join('; '));
   const listKeys=new Set(lists.map(l=>sorted(l).join('|')));
   let routeObjects=0;
   const walk=(node,where,depth,stack)=>{
    if(!node||typeof node!=='object')return;
    if(node.$ref){
     const name=node.$ref.split('/').pop();
     if(stack.has(name))return; // recursive map (JsonValue)
     const ns=new Set(stack);ns.add(name);
     return walk(specDoc.components.schemas[name],
      `${where}<${name}>`,depth,ns);
    }
    if(node.type==='object'){
     const props=sorted(Object.keys(node.properties||{}));
     if(!props.length){empty++;routeObjects++;return;}
     objects++;routeObjects++;if(depth>0)nested++;
     const pin=INPUT_VARIANT_PIN[`${key} ${where}`];
     if(pin){
      variants++;
      if(props.join('|')!==pin.join('|'))
       failures.push(`${key} ${where} variant [${props}] != `+
        `exact branch pin [${pin}]`);
      if(!lists.some(l=>props.every(p=>l.includes(p))))
       failures.push(`${key} ${where} variant [${props}] is not `+
        'a subset of any handler field list reachable from its route');
     }else if(!listKeys.has(props.join('|')))
      failures.push(`${key} ${where} [${props}] matches no handler `+
       `field list reachable from its route (${route.file}; `+
       `${lists.length} lists)`);
    }
    for(const [k,v] of Object.entries(node.properties||{}))
     walk(v,`${where}.${k}`,depth+1,stack);
    if(node.items)walk(node.items,`${where}[]`,depth+1,stack);
    for(const k of ['oneOf','anyOf','allOf'])
     (node[k]||[]).forEach((v,i)=>
      walk(v,`${where}.${k}[${i}]`,depth+1,stack));
    if(node.additionalProperties&&
       typeof node.additionalProperties==='object')
     walk(node.additionalProperties,`${where}.*`,depth+1,stack);
   };
   walk(sch,'body',0,new Set());
   if(!routeObjects)
    failures.push(`${key} body contains no object schema to derive`);
  }
 assert.deepEqual(failures,[],
  'input bodies drifted from their own route handlers');
 assert.ok(checked>=122,`input derivation shrank: ${checked} bodies`);
 return {checked,objects,nested,empty,binary,variants};
}
test('every input body property set derives from handler field lists',()=>{
 validateInputBodies(spec);
});

test('empty-body actions that take fields document them',()=>{
 const body=path=>spec.paths[path].post.requestBody
  .content['application/json'].schema;
 // fulfillment-service.ts issueCustomerHandoverOtp: record(body,['replace'])
 assert.deepEqual(Object.keys(body(
  '/api/v2/orders/{orderId}/shipments/{shipmentId}/otp').properties),
  ['replace']);
 // returns-service.ts supplierReceiveReturn: lines[] is required.
 const recv=body('/api/v2/suppliers/{supplierId}/returns/{returnId}/receive');
 assert.deepEqual(recv.required,['lines']);
 assert.deepEqual(sorted(Object.keys(
  recv.properties.lines.items.properties)),
  ['condition','orderItemId','receivedQuantity']);
});

function wrapperStatus(file,name,srcOverride){
 const src=srcOverride??fs.readFileSync(pathMod.join(SRC,file),'utf8');
 const at=src.search(new RegExp(`const ${name}\\s*=`));
 assert.ok(at>=0,`wrapper ${name} not defined in ${file}`);
 let seg=src.slice(at,at+900);
 const cut=seg.search(/\n(app\.|export |const [A-Za-z_$][\w$]*\s*=)/);
 if(cut>0)seg=seg.slice(0,cut);
 // Fail closed: every res.status(...) argument must be a literal or
 // a ternary of literals (created/replayed). A variable status used
 // to fall through to the res.json 200 fallback and document a lie.
 const statusArgs=[...seg.matchAll(/res\.status\(([^)]*)\)/g)]
  .map(m=>m[1]);
 for(const arg of statusArgs)
  assert.ok(/\b\d{3}\b/.test(arg),
   `wrapper ${name} in ${file} sends non-literal status (${arg}); `+
   'derive it explicitly instead of falling back to 200');
 if(/res\.status\(created\?201:200\)/.test(seg)){
  const def=/created\s*=\s*(true|false)/.test(seg)&&
   seg.match(/created\s*=\s*(true|false)/)[1]==='true';
  return {createdFlag:true,defaultCreated:def};
 }
 const codes=new Set();
 for(const arg of statusArgs)
  for(const n of arg.matchAll(/\b(2\d\d)\b/g))codes.add(n[1]);
 if(codes.size)return {codes:[...codes].sort()};
 if(/res\.json\(|res\.type\([^)]*\)\.send\(|res\.send\(/.test(seg))
  return {codes:['200']};
 assert.fail(`cannot derive status from wrapper ${name} in ${file}: ${seg.slice(0,200)}`);
}
function derivedCodes(r){
 const handler=r.args[r.args.length-1].trim();
 const call=handler.match(/^([A-Za-z_$][\w$]*)\(/);
 if(call&&!['async'].includes(call[1])){
  const w=wrapperStatus(r.file,call[1],r.srcOverride);
  if(w.codes)return w.codes;
  const inner=handler.slice(handler.indexOf('(')+1,-1);
  const args=splitArgs(inner);
  if(args.length<2)return [w.defaultCreated?'201':'200'];
  const last=args[args.length-1];
  // A non-boolean created argument used to fall back to the wrapper
  // default silently; that documents 200 for a possible 201.
  assert.ok(last==='true'||last==='false',
   `${r.method} ${r.path} passes non-boolean created (${last}) to `+
   `${call[1]}; status cannot be derived, refusing the 200 fallback`);
  return [last==='true'?'201':'200'];
 }
 // Inline handler: every res.status(...) must carry 2xx literals
 // (replayed/initializing ternaries included). A variable status or
 // a delegation with no literal fails closed, never 200-by-default.
 const codes=new Set();
 for(const m of r.call.matchAll(/res\.status\(([^)]*)\)/g)){
  const literals=[...m[1].matchAll(/\b(2\d\d)\b/g)];
  assert.ok(/\b\d{3}\b/.test(m[1]),
   `${r.method} ${r.path} sends non-literal status (${m[1]}); `+
   'derive it explicitly instead of falling back to 200');
  for(const n of literals)codes.add(n[1]);
 }
 if(codes.size)return [...codes].sort();
 if(/res\.json\(|res\.send\(|res\.type\([^)]*\)\.send\(/.test(r.call))
  return ['200'];
 // Throw-only gone routes (legacy catalog-media PUT): no success
 // branch exists, so the truthful derived 2xx set is empty. The spec
 // must document the 410 instead of inventing a 200.
 if(/throw new ApiError\(410,/.test(r.call))return [];
 assert.fail(`cannot derive status codes for ${r.method} ${r.path} (${r.file})`);
}
test('derived status codes: spec 2xx set equals handler branches, all routes',()=>{
 const routes=terminalRoutes(extractRoutes());
 let checked=0;
 for(const r of routes){
  const path=r.path;
  const op=spec.paths[path]?.[r.method];
  assert.ok(op,`route not in spec: ${r.method} ${path}`);
  const documented=Object.keys(op.responses||{})
   .filter(c=>c.startsWith('2')).sort();
  assert.deepEqual(documented,derivedCodes(r),
   `${r.method} ${path} documented ${documented} but handler sends `+
   `${derivedCodes(r)} (${r.file})`);
  checked++;
 }
 assert.ok(checked>250,`expected all routes derived, checked ${checked}`);
});

test('negative: gates fail on mutated spec/handler, never fall back',()=>{
 const clone=()=>structuredClone(spec);
 // Enum presence: deleting a decision enum must fail.
 let mutated=clone();
 delete mutated.paths['/api/v2/admin/suppliers/{supplierId}/review']
  .post.requestBody.content['application/json'].schema
  .properties.decision.enum;
 assert.throws(()=>validateStatusEnums(mutated),/without an enum/);
 // Enum values: dropping RECOVER_RECEIPT or inventing a value fails
 // against the handler-derived validation set.
 mutated=clone();
 const decision=mutated.paths['/api/v2/admin/returns/{returnId}/review']
  .post.requestBody.content['application/json'].schema
  .properties.decision;
 decision.enum=decision.enum.filter(v=>v!=='RECOVER_RECEIPT');
 assert.throws(()=>validateStatusEnums(mutated),
  /matches no handler validation set/);
 mutated=clone();
 mutated.components.schemas.CatalogCard.properties
  .availabilityScope.enum=['STOCK_ONLY'];
 assert.throws(()=>validateStatusEnums(mutated),
  /availabilityScope enum drifted/);
 // Empty/open objects: a new empty schema or additionalProperties
 // true must fail the exact ratchet.
 mutated=clone();
 mutated.components.schemas.NewEmpty={type:'object',
  additionalProperties:false,
  description:'Empty JSON object: no fields.'};
 assert.throws(()=>validateClosedAndEmpty(mutated),
  /empty-property schema set drifted/);
 mutated=clone();
 mutated.components.schemas.CatalogCard.additionalProperties=true;
 assert.throws(()=>validateClosedAndEmpty(mutated),/open DTO/);
 // Input bodies: dropping or inventing a handler field must fail.
 mutated=clone();
 delete mutated.paths['/api/v2/admin/finance/cod/{receiptId}/review']
  .post.requestBody.content['application/json'].schema
  .properties.reason;
 assert.throws(()=>validateInputBodies(mutated),
  /input bodies drifted/);
 mutated=clone();
 mutated.paths['/api/v2/admin/finance/cod/{receiptId}/review']
  .post.requestBody.content['application/json'].schema
  .properties.invented={type:'string'};
 assert.throws(()=>validateInputBodies(mutated),
  /input bodies drifted/);
 // Status derivation: variable status and non-boolean created flag
 // fail closed instead of documenting the 200 fallback.
 assert.throws(()=>derivedCodes({method:'post',path:'/x',file:'x.ts',
  args:['async (req,res)=>{res.status(code).json({});}'],
  call:"app.post('/x',async (req,res)=>{res.status(code).json({});})"}),
  /non-literal status/);
 assert.throws(()=>wrapperStatus('x.ts','go',
  'const go=(fn)=>async(req,res)=>{res.status(code).json({});};'),
  /non-literal status/);
 assert.throws(()=>derivedCodes({method:'post',path:'/x',file:'x.ts',
  srcOverride:'const go=(fn,created=false)=>async(req,res)=>'+
   '{res.status(created?201:200).json({});};',
  args:['go(async()=>({}),result.created)'],
  call:"app.post('/x',go(async()=>({}),result.created))"}),
  /non-boolean created/);
});

// Required exactness (Neo: the round-6 pin covered only named
// schemas, so inline required sets could drift freely). Response
// top-level required is derived from handler objects above; every
// remaining object (inputs, nested DTOs) is pinned EXACTLY here —
// all 76 optional sets, named, inline and nested. This is a pin,
// not a derivation claim: handler validation styles vary too much
// to derive input requiredness reliably, so any flip must be a
// deliberate edit to this table in the same commit.
const OPTIONAL_EXACT={
  "/api/v2/admin/availability/{kind}/{id}/patch body":["effectiveFrom"],
  "/api/v2/admin/catalog/categories/post body":["displayOrder", "parentId"],
  "/api/v2/admin/catalog/categories/{categoryId}/patch body":["active", "displayOrder", "imageId", "name", "parentId", "popularOrder"],
  "/api/v2/admin/catalog/categories/{categoryId}/specifications/{key}/put body":["active", "choices", "displayOrder", "required", "unitLabel"],
  "/api/v2/admin/catalog/families/post body":["brandId"],
  "/api/v2/admin/catalog/families/{familyId}/patch body":["active", "name"],
  "/api/v2/admin/catalog/photos/{imageId}/review/post body":["expectedReviewStatus"],
  "/api/v2/admin/catalog/products/post body":["brandId", "description", "familyId", "hsnCode", "netWeightKg", "optionKey", "optionLabel", "specification"],
  "/api/v2/admin/catalog/products/{productId}/gallery/put body":["expectedImageIds"],
  "/api/v2/admin/catalog/products/{productId}/patch body":["active", "description", "hsnCode", "name", "netWeightKg", "optionKey", "optionLabel", "specification"],
  "/api/v2/admin/catalog/sourcing/{id}/patch body":["assignedAdminId", "assignedSupplierId", "duplicateOfId", "resolutionNote", "sourcedProductId"],
  "/api/v2/admin/delivery/areas/post body":["centerLat", "centerLng", "radiusKm"],
  "/api/v2/admin/delivery/areas/{areaId}/patch body":["active", "centerLat", "centerLng", "name", "postalCodes", "radiusKm"],
  "/api/v2/admin/finance/cod/{receiptId}/review/post body":["externalReference", "reason", "resolutionReason"],
  "/api/v2/admin/finance/refunds/{refundId}/reconcile/post body":["replacementOf", "reviewNote"],
  "/api/v2/admin/home/deals/post body":["areaId", "globalQtyLimit", "perCustomerQtyLimit"],
  "/api/v2/admin/home/deals/{id}/patch body":["decision", "expectedUpdatedAt"],
  "/api/v2/admin/home/featured/post body":["areaId", "displayOrder", "endsAt", "productId", "startsAt"],
  "/api/v2/admin/home/featured/{id}/patch body":["active", "areaId", "displayOrder", "endsAt", "expectedUpdatedAt", "productId", "startsAt"],
  "/api/v2/admin/return-policies/post body":["categoryId", "conditions", "exchangeAllowed", "exclusions", "listingId", "platformVersionId", "returnsAllowed", "scope", "supportInstructions", "title", "windowDays"],
  "/api/v2/admin/return-policies/{id}/patch body":["decision", "effectiveFrom"],
  "/api/v2/admin/suppliers/{supplierId}/documents/{documentId}/review/post body":["reason"],
  "/api/v2/admin/suppliers/{supplierId}/review/post body":["reason", "supplierFeedback"],
  "/api/v2/admin/support/cases/{caseId}/messages/post body":["internal"],
  "/api/v2/admin/support/cases/{caseId}/patch body":["note"],
  "/api/v2/checkouts/{quoteId}/place/post body":["deliveryConfirmationIds"],
  "/api/v2/me/addresses/{addressId}/patch body":["cityId", "gpsAccuracyM", "gpsCapturedAt", "gpsConsent", "isDefault", "label", "latitude", "line1", "line2", "locality", "longitude", "phoneE164", "postalCode", "recipientName"],
  "/api/v2/me/product-suggestions/post body":["brandText", "categoryId", "note", "notes", "quantityText", "searchContext", "sizeText"],
  "/api/v2/me/projects/post body":["reference"],
  "/api/v2/me/projects/{projectId}/patch body":["name", "reference", "status"],
  "/api/v2/me/sites/post body":["accessNotes", "active", "contactName", "contactPhone", "projectId"],
  "/api/v2/me/sites/{siteId}/patch body":["accessNotes", "active", "addressId", "contactName", "contactPhone", "name", "projectId"],
  "/api/v2/me/supplier-applications/{supplierId}/post body":["billingAddress", "contactPhone", "displayName", "gstRegistration", "gstin", "legalName"],
  "/api/v2/me/supplier-applications/{supplierId}/post body/properties/billingAddress":["line2"],
  "/api/v2/orders/{orderId}/returns/post body":["claimKind", "evidenceMediaIds"],
  "/api/v2/orders/{orderId}/reviews/post body":["comment"],
  "/api/v2/orders/{orderId}/shipments/{shipmentId}/otp/post body":["replace"],
  "/api/v2/supplier-applications/post body":["gstin"],
  "/api/v2/suppliers/{supplierId}/delivery/areas/{areaId}/put body":["minimumPaise"],
  "/api/v2/suppliers/{supplierId}/availability/{kind}/post body/oneOf[0]":["exceptions"],
  "/api/v2/suppliers/{supplierId}/inventory/warehouses/{warehouseId}/patch body":["active", "address", "name"],
  "/api/v2/suppliers/{supplierId}/listings/{listingId}/patch body":["maxOrderQty", "minOrderQty", "mrpPaise", "packSize", "stepQty", "taxInclusive", "taxRateBps", "unitPrice"],
  "/api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/cod/post body":["note"],
  "/api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/shipments/post body":["carrierName", "carrierPhoneE164", "scheduledFrom", "scheduledTo", "trackingReference", "vehicleLabel"],
  "/api/v2/suppliers/{supplierId}/shipments/{shipmentId}/handover/post body":["lines", "mediaId", "otp", "receivedBy"],
  "/api/v2/suppliers/{supplierId}/shipments/{shipmentId}/handover/post body/properties/lines/items":["rejectionReason"],
  "/api/v2/support/cases/post body":["orderId"],
  "/api/v2/webhooks/clerk/post body":["data"],
  "/api/v2/webhooks/razorpay/post body":["payload"],
  "AddressInput":["gpsAccuracyM", "gpsCapturedAt", "gpsConsent", "isDefault", "latitude", "line2", "longitude"],
  "AddressSnapshot":["siteAccessNotes"],
  "BillingAddress":["line2"],
  "CheckSupplierDeliveryData":["areaId", "freeAbovePaise", "message", "minimumOrderPaise", "reason", "standardDeliveryFeePaise"],
  "CheckoutInput":["dailyDealIds", "promotionCode", "siteId"],
  "DisposeRejectedShipmentData":["replacementShipmentId"],
  "ListingCreate":["maxOrderQty", "minOrderQty", "mrpPaise", "packSize", "sku", "stepQty", "taxInclusive", "taxRateBps"],
  "MasterToggleInput":["expectedListingId", "expectedVersion", "maxOrderQty", "minOrderQty", "mrpPaise", "packSize", "stepQty", "taxInclusive", "taxRateBps", "unitCode", "unitPrice"],
  "FlatDeliveryRateInput":["freeAbovePaise"],
  "FreightRateInput":["perCubicMetreKmPaise", "perKmPaise", "perTonneKmPaise", "volumeCapacityM3", "weightCapacityKg"],
  "FulfillmentShipment/properties/events/items/properties/rejectedLines/items":["orderItemId", "reason", "rejectedQty"],
  "FulfillmentShipment/properties/failureReview":["replacementShipmentId"],
  "HandoverReplayData":["failureReview"],
  "HandoverReplayData/properties/failureReview":["replacementShipmentId"],
  "HandoverResultData":["failureReview"],
  "HandoverResultData/properties/failureReview":["replacementShipmentId"],
  "PromotionInput":["amountPaise", "capPaise", "globalLimit", "minCartPaise", "perUserLimit", "percentageBps"],
  "RequestStockedRevisionData":["id", "quoteId", "revisionRequested", "rfqId", "status"],
  "RfqCreateInput":["notes", "projectId", "responseDueAt"],
  "RfqCreateInput/properties/items/items":["productId", "specification"],
  "RfqCreateInput/properties/siteSnapshot":["siteNotes"],
  "ShipmentReview":["caseId", "caseNumber", "custody", "disposition", "nextStep", "note", "replacement", "replacementShipmentId"],
  "ShipmentReview/properties/replacement/properties/items/items":["segregatedQty", "sellableQty"],
  "SupplierMissingProductInput":["brandText", "categoryId", "note", "notes", "quantityText", "searchContext", "sizeText"],
  "SupplierQuoteInput":["deliveryPaise", "deliveryTerms", "freight", "validUntil"],
  "SupplierQuoteInput/properties/lines/items":["listingId"],
  "WarehouseCreate":["address"],
};
function validateRequiredExact(specDoc){
 const seen={};
 const walk=(node,where)=>{
  if(!node||typeof node!=='object')return;
  if(Array.isArray(node))return node.forEach((v,i)=>walk(v,`${where}[${i}]`));
  if(node.type==='object'&&node.properties&&
   Object.keys(node.properties).length){
   const props=Object.keys(node.properties);
   assert.ok((node.required||[]).every(r=>props.includes(r)),
    `${where} required not in properties`);
   const optional=sorted(props.filter(p=>!(node.required||[]).includes(p)));
   if(optional.length)seen[where]=optional;
  }
  for(const [k,v] of Object.entries(node))walk(v,`${where}/${k}`);
 };
 walk(specDoc,'spec');
 const short=Object.fromEntries(Object.entries(seen).map(([k,v])=>[
  k.replace('spec/paths/','').replace('spec/components/schemas/','')
   .replace('/requestBody/content/application/json/schema',' body')
   .replace('/content/application/json/schema',''),v]));
 assert.deepEqual(short,OPTIONAL_EXACT,
  'optional-field set drifted; update the exact pin deliberately');
 return {pinned:Object.keys(short).length};
}
test('required: every object optional set is exact pinned',()=>{
 const {pinned}=validateRequiredExact(spec);
 assert.equal(pinned,76);
 assert.ok(DTO_SOURCES.length>=25);
});
// Enum exactness (Neo: presence checking let a missing/extra value
// pass as long as each value existed somewhere). Every documented
// enum must EQUAL a set derived from Prisma, a handler validation
// list, a type union, or the literals a handler assigns/returns for
// that field. Input enums additionally must equal the validation set
// reachable from their own route (decision enums cannot swap routes).
let _enumSets=null;
function derivedEnumSets(){
 if(_enumSets)return _enumSets;
 const sets=new Set(),keyOf=v=>JSON.stringify([...v].map(String).sort());
 const add=v=>{if(v.length)sets.add(keyOf(v));};
 const prisma=fs.readFileSync(pathMod.join(__dirname,'..','..',
  'prisma','v21','schema.prisma'),'utf8');
 for(const m of prisma.matchAll(/^enum\s+\w+\s*\{([^}]*)\}/gm))
  add(m[1].trim().split(/\s+/).filter(x=>x&&!x.startsWith('//')));
 const idx=sharedIndex(),corpus=Object.values(idx.files).join('\n');
 for(const m of corpus.matchAll(/\[((?:'[^']*'\s*,?\s*)+)\]/g))
  add([...m[1].matchAll(/'([^']*)'/g)].map(x=>x[1]));
 for(const m of corpus.matchAll(
  /([A-Za-z_$][\w$.]*)!=='([^']*)'(?:\s*&&\s*\1!=='[^']*')+/g))
  add([...m[0].matchAll(/!=='([^']*)'/g)].map(x=>x[1]));
 for(const m of corpus.matchAll(/'([^']*)'(?:\s*\|\s*'[^']*')+/g))
  add([...m[0].matchAll(/'([^']*)'/g)].map(x=>x[1]));
 // Assignment literals: field:cond?'A':'B' (multiline), const x=...,
 // x='A'. Comparison operands and includes() arrays are excluded:
 // they are inputs to the decision, not values the field can take.
 const cleanExpr=expr=>expr
  .replace(/\[[^\]]*\]\.includes\([^)]*\)/g,'')
  .replace(/[=!]==?\s*'[^']*'/g,'')
  .replace(/'[^']*'\s*[=!]==?/g,'');
 const captureExpr=(text,from)=>{
  let depth=0,inq=null,esc=false;
  for(let j=from;j<Math.min(text.length,from+900);j++){
   const ch=text[j];
   if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;
    else if(ch===inq)inq=null;continue;}
   if(ch==="'"||ch==='"'||ch==='`'){inq=ch;continue;}
   if('([{'.includes(ch))depth++;
   else if(')]}'.includes(ch)){if(depth===0)return text.slice(from,j);depth--;}
   else if((ch===','||ch===';')&&depth===0)return text.slice(from,j);
  }
  return text.slice(from,from+900);
 };
 const literalsOf=expr=>[...cleanExpr(expr).matchAll(/'([^']*)'/g)]
  .map(x=>x[1]);
 const byField=Object.create(null),byVar=Object.create(null);
 const note=(map,name,values)=>{
  if(!values.length)return;add(values);
  (map[name]=map[name]||new Set());
  values.forEach(v=>map[name].add(v));
 };
 for(const m of corpus.matchAll(/\b([A-Za-z_$][\w$]*)\s*:\s*/g))
  note(byField,m[1],literalsOf(captureExpr(corpus,m.index+m[0].length)));
 for(const m of corpus.matchAll(
  /(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*(?::[^=;]+)?=\s*/g))
  note(byVar,m[1],literalsOf(captureExpr(corpus,m.index+m[0].length)));
 for(const m of corpus.matchAll(/\b([A-Za-z_$][\w$]*)\s*=\s*'/g))
  note(byVar,m[1],literalsOf(captureExpr(corpus,m.index+m[0].length-1)));
 for(const values of [...Object.values(byField),...Object.values(byVar)])
  add([...values]);
 // Per-function variable unions (mime in uploadMedia, primaryStatus).
 for(const funcs of Object.values(idx.funcs))
  for(const body of Object.values(funcs)){
   const local=Object.create(null);
   for(const m of body.matchAll(
    /(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*(?::[^=;]+)?=\s*/g))
    note(local,m[1],literalsOf(captureExpr(body,m.index+m[0].length)));
   for(const m of body.matchAll(/\b([A-Za-z_$][\w$]*)\s*=\s*'/g))
    note(local,m[1],literalsOf(captureExpr(body,m.index+m[0].length-1)));
   for(const m of body.matchAll(/\b([A-Za-z_$][\w$]*)\s*[=!]==?\s*'([^']*)'/g))
    note(local,m[1],[m[2]]);
   for(const values of Object.values(local))add([...values]);
   // Per-function field unions, merging a variable fallback:
   // priceStatus:best?'COMPARABLE...':stock in summarize(), and
   // status:'SERVICEABLE'|... in coverage() for serviceability.
   const localFields=Object.create(null);
   for(const m of body.matchAll(/\b([A-Za-z_$][\w$]*)\s*:\s*/g)){
    const expr=captureExpr(body,m.index+m[0].length);
    note(localFields,m[1],literalsOf(expr));
    for(const ident of expr.matchAll(/\b([A-Za-z_$][\w$]*)\b/g))
     // Only a standalone value occurrence merges the variable's
     // literals (cond?'A':stock). A receiver/call occurrence
     // (rows.some(...)?'UNVERIFIED':'NOT_SERVICEABLE', where rows
     // is the SQL result whose text mentions 'sa'/'addr' helper
     // arguments) is not a value the field can take.
     if(local[ident[1]]&&
      !/^\s*[.(]/.test(expr.slice(ident.index+ident[1].length))&&
      !/\.\s*$/.test(expr.slice(0,ident.index))){
      // stock==='SUFFICIENT'?'CHOOSE_OFFER':stock — the compared
      // value is mapped away, not a possible field value.
      const mapped=new Set([...expr.matchAll(new RegExp(
       ident[1]+"\\s*===\\s*'([^']*)'",'g'))].map(x=>x[1]));
      note(localFields,m[1],
       [...local[ident[1]]].filter(v=>!mapped.has(v)));
     }
   }
   for(const values of Object.values(localFields))add([...values]);
   // Return-branch literals: publicDispositionMessage(), stockStatus().
   const literals=new Set();
   for(const m of body.matchAll(/return\s+([^;]{0,800});/g))
    for(const lit of cleanExpr(m[1]).matchAll(/'([^']*)'/g))
     literals.add(lit[1]);
   if(literals.size>1)add([...literals]);
  }
 // Comparison literal unions per field (expectedReviewStatus).
 const compared=Object.create(null);
 for(const m of corpus.matchAll(
  /\b([A-Za-z_$][\w$]*)\s*[=!]==?\s*'([^']*)'/g))
  note(compared,m[1],[m[2]]);
 for(const values of Object.values(compared))add([...values]);
 // Call-site literal argument sets per function+position:
 // journal(tx,ref,'SETTLEMENT_ACCRUAL_MEMORANDUM',entries).
 const callArgs=Object.create(null);
 for(const m of corpus.matchAll(/\b([A-Za-z_$][\w$]*)\(/g)){
  const open=m.index+m[0].length-1,end=balanced(corpus,open);
  if(end-open>600)continue;
  splitArgs(corpus.slice(open+1,end-1)).forEach((arg,i)=>{
   const lit=arg.trim().match(/^'([^']*)'$/);
   if(lit)note(callArgs,m[1]+'#'+i,[lit[1]]);
  });
 }
 for(const values of Object.values(callArgs))add([...values]);
 // Validation set minus an explicitly rejected literal
 // (claimKind LEGACY_REVIEW is validated then refused for input).
 for(const m of corpus.matchAll(
  /\[((?:'[^']*'\s*,?\s*)+)\]\.includes\(([^)]*)\)/g)){
  const values=[...m[1].matchAll(/'([^']*)'/g)].map(x=>x[1]);
  for(const v of values)
   if(corpus.includes("==='"+v+"'"))add(values.filter(x=>x!==v));
 }
 for(const m of corpus.matchAll(/\b([A-Za-z_$][\w$]*)\s*:\s*(true|false|\d+)\b/g))
  add([m[2]]);
 // Push-built arrays: every literal pushed to the same variable is
 // a value the returned array can carry. Master readiness blockers
 // compose listingTermsBlockers + catalogBlockers +
 // listingReadiness by spread/extraBlockers, so the union of
 // blockers.push('...') literals is the exact derived set; the
 // only other push-built enum in the corpus is reasons.
 const pushed=Object.create(null);
 for(const m of corpus.matchAll(/\b([A-Za-z_$][\w$]*)\.push\('([^']*)'\)/g))
  note(pushed,m[1],[m[2]]);
 for(const values of Object.values(pushed))add([...values]);
 _enumSets=sets;return sets;
}
// Input enums whose handler validates by a shape this gate cannot
// read as a literal set (type union, const table in another module,
// format check). They are pinned exactly by ENUM_EXACT below; this
// list is exact so a new input enum without route validation fails
// here instead of being silently skipped.
const INPUT_ENUM_NO_ROUTE_VALIDATION=[
 // Conditional on the decision field (APPROVED only with REJECTED),
 // so no single literal validation set exists in the handler.
 'post /api/v2/admin/catalog/photos/{imageId}/review body.expectedReviewStatus',
];
function validateEnums(specDoc){
 const sets=derivedEnumSets();
 const keyOf=v=>JSON.stringify([...v].map(String).sort());
 let checked=0;const failures=[];
 // Every enum node anywhere (property, array items, parameter,
 // additionalProperties, oneOf variant), not only object properties:
 // an items/parameter enum replaced with another existing set used
 // to pass because the walk never visited it.
 const walk=(node,where)=>{
  if(!node||typeof node!=='object')return;
  if(Array.isArray(node))return node.forEach((v,i)=>walk(v,`${where}[${i}]`));
  if(Array.isArray(node.enum)){
   checked++;
   const values=node.enum.filter(v=>v!==null);
   if(!sets.has(keyOf(values)))
    failures.push(`${where} enum [${values}] equals no `+
     'Prisma/handler-derived set');
  }
  for(const [k,v] of Object.entries(node))walk(v,`${where}/${k}`);
 };
 walk(specDoc,'spec');
 // Per-route input enums, nested included: the enum must equal the
 // validation set reachable from its own route, or be on the exact
 // no-route-validation list above (never a silent continue).
 const idx=sharedIndex();
 const routes=new Map(terminalRoutes(extractRoutes())
  .map(r=>[`${r.method} ${r.path}`,r]));
 const noValidation=[];
 let inputEnums=0;
 for(const [path,methods] of Object.entries(specDoc.paths))
  for(const [method,op] of Object.entries(methods)){
   const sch=op?.requestBody?.content?.['application/json']?.schema;
   if(!sch)continue;
   const route=routes.get(`${method} ${path}`);
   assert.ok(route,`spec body has no handler route: ${method} ${path}`);
   const bodies=routeGraph(idx,route);
   const enumFields=[];
   const collect=(node,where,field,stack)=>{
    if(!node||typeof node!=='object')return;
    if(node.$ref){
     const name=node.$ref.split('/').pop();
     if(stack.has(name))return;
     const ns=new Set(stack);ns.add(name);
     return collect(specDoc.components.schemas[name],
      `${where}<${name}>`,field,ns);
    }
    if(Array.isArray(node.enum)&&field)
     enumFields.push({field,prop:node,where});
    for(const [k,v] of Object.entries(node.properties||{}))
     collect(v,`${where}.${k}`,k,stack);
    if(node.items)collect(node.items,`${where}[]`,field,stack);
    for(const k of ['oneOf','anyOf','allOf'])
     (node[k]||[]).forEach((v,i)=>
      collect(v,`${where}.${k}[${i}]`,field,stack));
    if(node.additionalProperties&&
       typeof node.additionalProperties==='object')
     collect(node.additionalProperties,`${where}.*`,field,stack);
   };
   collect(sch,'body',null,new Set());
   for(const {field,prop,where} of enumFields){
    inputEnums++;
    const validation=[];
    // Local aliases of the field (const type=o.valueType,
    // const decision=input.disposition, mime=String(o.mimeType)):
    // validation mentioning the alias validates the field.
    const aliases=new Set([field]);
    for(const body of bodies)
     for(const m of body.text.matchAll(new RegExp(
      '(?:const|let|var|,)\\s*([A-Za-z_$][\\w$]*)\\s*=\\s*'+
      '(?:String\\()?[^;,]*\\.'+field+'\\b','g')))
      aliases.add(m[1]);
    const mentionsField=text=>[...aliases].some(a=>
     new RegExp('\\b'+a+'\\b').test(text));
    for(const body of bodies){
     for(const m of body.text.matchAll(
      /\[((?:'[^']*'\s*,?\s*)+)\]\.includes\(([^)]*)\)/g))
      if(mentionsField(m[2])){
       const values=[...m[1].matchAll(/'([^']*)'/g)].map(x=>x[1]);
       validation.push(values);
       // Branch union: ['image/png','image/jpeg'].includes(mime)
       // plus mime==='application/pdf' in the same function is one
       // validation set split across branches.
       const extra=[...body.text.matchAll(new RegExp(
        '(?:'+[...aliases].join('|')+")\\s*===\\s*'([^']*)'",'g'))]
        .map(x=>x[1]).filter(v=>!values.includes(v));
       if(extra.length)validation.push([...values,...extra]);
      }
     for(const m of body.text.matchAll(new RegExp(
      '([A-Za-z_$][\\w$.]*\\.'+field+'|'+[...aliases].join('|')+
      ")!=='[^']*'(?:\\s*&&\\s*\\1!=='[^']*')+",'g')))
      validation.push([...m[0].matchAll(/!=='([^']*)'/g)].map(x=>x[1]));
     // Const-array validation: ROLES.includes(x.role)
     for(const m of body.text.matchAll(
      /\b([A-Z][A-Z0-9_]*)\.includes\(([^)]*)\)/g))
      if(mentionsField(m[2])){
       const values=resolveConstArray(idx,body.file,m[1]);
       if(values)validation.push(values);
      }
     // Const-array validation via a lowercase const table:
     // statuses.includes(x) where the field is the validated value.
     for(const m of body.text.matchAll(
      /\b([a-z][A-Za-z0-9_]*)\.includes\(([^)]*)\)/g))
      if(mentionsField(m[2])){
       const values=resolveConstArray(idx,body.file,m[1]);
       if(values)validation.push(values);
      }
    }
    // Validator-function validation: statusValue(o.status) /
    // role(data.role), where the callee checks its parameter
    // against a const/literal set in its own body.
    for(const callee of bodies){
     if(callee.name==='<route>')continue;
     const called=bodies.some(b=>b!==callee&&
      [...b.text.matchAll(new RegExp(
       '\\b'+callee.name+'\\(([^)]*)\\)','g'))]
       .some(m=>mentionsField(m[1])));
     if(!called)continue;
     for(const m of callee.text.matchAll(
      /\[((?:'[^']*'\s*,?\s*)+)\]\.includes\(([^)]*)\)/g))
      validation.push([...m[1].matchAll(/'([^']*)'/g)].map(x=>x[1]));
     for(const m of callee.text.matchAll(
      /\b([A-Za-z_$][\w$]*)(?:\s+as\s+[^)]*)?\.?\s*\.includes\(([^)]*)\)|\(([A-Za-z_$][\w$]*)\s+as\s+[^)]*\)\.includes\(([^)]*)\)/g)){
      const values=resolveConstArray(idx,callee.file,m[1]||m[3]);
      if(values)validation.push(values);
     }
     for(const m of callee.text.matchAll(
      /([A-Za-z_$][\w$]*)!=='[^']*'(?:\s*&&\s*\1!=='[^']*')+/g))
      validation.push([...m[0].matchAll(/!=='([^']*)'/g)].map(x=>x[1]));
    }
    if(!validation.length){
     noValidation.push(`${method} ${path} ${where}`);
     continue;
    }
    const want=sorted(prop.enum.filter(v=>v!==null)).join('|');
    const ok=validation.some(values=>{
     if(sorted(values).join('|')===want)return true;
     // Validation set minus a literal the handler then explicitly
     // rejects for input (claimKind LEGACY_REVIEW).
     const extra=values.filter(v=>!prop.enum.includes(v));
     return extra.length===1&&bodies.some(b=>
      b.text.includes(field+"==='"+extra[0]+"'"));
    });
    if(!ok)failures.push(`${method} ${path} input ${where} enum `+
     `[${prop.enum}] != validation set reachable from its route `+
     `(${validation.map(v=>v.join(',')).join(' / ')})`);
   }
  }
 assert.deepEqual(noValidation.sort(),
  [...INPUT_ENUM_NO_ROUTE_VALIDATION].sort(),
  'input enums without route validation drifted; derive the '+
  'validation set or pin the entry deliberately');
 assert.deepEqual(failures,[],'enums drifted from derived sets');
 assert.ok(checked>=345,`enum derivation shrank: ${checked}`);
 return {checked,inputEnums,noValidation:noValidation.length};
}
test('enum: every enum equals a derived set, inputs per route',()=>{
 validateEnums(spec);
});
test('input exact counts and media route derived, not skipped',()=>{
 // Every documented JSON body (122) is derived recursively from its
 // own route: 118 objects (16 nested, no oneOf variants left after
 // the master-catalog lock), 27 empty/map objects and 2 raw-photo
 // binary bodies, no skips.
 const input=validateInputBodies(spec);
 assert.deepEqual(input,{checked:122,objects:118,nested:16,
  empty:27,binary:2,variants:0});
 // POST /media: the app.ts registration is a classified pre-handler
 // (terminalRoutes), and the terminal media.ts handler goes through
 // the same route/status/input derivation as every other route.
 const mediaRoute=terminalRoutes(extractRoutes())
  .find(r=>r.method==='post'&&r.path==='/api/v2/media');
 assert.equal(mediaRoute.file,'media.ts');
 assert.deepEqual(derivedCodes(mediaRoute),['201']);
 const op=spec.paths['/api/v2/media'].post;
 assert.deepEqual(Object.keys(op.responses).filter(c=>c.startsWith('2')),['201']);
 const body=op.requestBody.content['application/json'].schema;
 assert.deepEqual(sorted(Object.keys(body.properties)),
  ['base64','mimeType','purpose']);
 assert.deepEqual(sorted(body.required),['base64','mimeType','purpose']);
 assert.deepEqual(sorted(body.properties.purpose.enum),
  ['CATALOG_IMAGE','EVIDENCE']);
});

// Round 7 (Neo PR144): per-route exact response DTOs, inline included.
// DTO_SOURCES above derives 25 named schemas from their builder
// functions; this derives EVERY 2xx data object (inline or named)
// from return/select objects reachable from its own route, so an
// inline DTO gaining/losing a field, or two routes swapping DTOs,
// fails. Required must equal the matched object's always-present keys
// (conditional spreads are the only optional fields).
const _fileObjectConsts=new Map();
function objectConstKeys(idx,file,name){
 if(!_fileObjectConsts.has(file)){
  const src=idx.files[file]||'',map=Object.create(null);
  for(const m of src.matchAll(
   /(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*\{/g)){
   const open=m.index+m[0].length-1;
   try{const parsed=objectKeysAt(src,open);
    map[m[1]]={keys:parsed.keys,
     spreads:parsed.conditional.filter(k=>k.startsWith('...'))
      .map(k=>k.slice(3))};}catch{/* not an object */}
  }
  _fileObjectConsts.set(file,map);
 }
 const entry=_fileObjectConsts.get(file)[name];
 if(!entry){
  if(idx.imports[file]?.[name]){
   const [tf,orig]=idx.imports[file][name];
   return objectConstKeys(idx,tf,orig);
  }
  return null;
 }
 const keys=[...entry.keys];
 for(const sp of entry.spreads){
  const sub=objectConstKeys(idx,file,sp);
  if(sub)keys.push(...sub);else keys.push('...'+sp);
 }
 return keys;
}
function objectSetsIn(idx,file,text,depth=0){
 // Variable -> key set for spreads: const x={...}, const x=...select:{...},
 // const x=...select:CONST, destructuring rest const {a,...rest}=row.
 const varKeys=Object.create(null);
 const keysOfObject=open=>{
  const parsed=objectKeysAt(text,open),keys=[...parsed.keys];
  for(const cond of parsed.conditional){
   if(!cond.startsWith('...')){keys.push(cond);continue;}
   const name=cond.slice(3);
   const sub=varKeys[name]||objectConstKeys(idx,file,name);
   if(sub)keys.push(...sub);else keys.push(cond);
  }
  return keys;
 };
 for(const m of text.matchAll(
  /(?:const|let)\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*\{/g))
  varKeys[m[1]]=keysOfObject(m.index+m[0].length-1);
 for(const m of text.matchAll(
  /(?:const|let)\s+([A-Za-z_$][\w$]*)\s*=[^;]*?\bselect\s*:\s*(\{|[A-Za-z_$][\w$]*)/g)){
  if(m[2]==='{')varKeys[m[1]]=keysOfObject(m.index+m[0].length-1);
  else{const keys=objectConstKeys(idx,file,m[2]);
   if(keys)varKeys[m[1]]=keys;}
 }
 // Destructuring rest: const {a,b,...rest}=row where row's shape is a
 // select/return object in this body.
 for(const m of text.matchAll(
  /const\s*\{([^}]*)\}\s*=\s*([A-Za-z_$][\w$]*)/g)){
  const rest=m[1].match(/\.\.\.([A-Za-z_$][\w$]*)/);
  if(!rest)continue;
  const dropped=m[1].split(',').map(x=>x.trim().split(':')[0])
   .filter(x=>x&&!x.startsWith('...'));
  const typeofSelect=[...text.matchAll(/typeof\s+([A-Za-z_$][\w$]*)/g)]
   .flatMap(x=>{
    const constKeys=objectConstKeys(idx,file,x[1]);
    if(constKeys)return [constKeys];
    const resolved=resolveCallee(idx,file,x[1]);
    if(!resolved)return [];
    return objectSetsIn(idx,resolved[0],
     idx.funcs[resolved[0]][resolved[1]],depth+1)
     .filter(s=>s.kind==='return').map(s=>s.keys);
   });
  if(!typeofSelect.length&&depth<2)
   for(const [name,body] of Object.entries(idx.funcs[file]||{}))
    if(/[Ss]elect$/.test(name))
     typeofSelect.push(...objectSetsIn(idx,file,body,depth+1)
      .filter(s=>s.kind==='return').map(s=>s.keys));
  const base=varKeys[m[2]]?[varKeys[m[2]]]
   :typeofSelect.filter(k=>dropped.every(d=>k.includes(d)));
  for(const keys of base)
   varKeys[rest[1]]=keys.filter(k=>!dropped.includes(k));
 }
 const sets=[];
 const addAt=(open,kind='object')=>{
  let parsed;try{parsed=objectKeysAt(text,open);}catch{return;}
  const keys=[...parsed.keys],required=[...parsed.keys];
  const unresolved=[];
  for(const cond of parsed.conditional){
   if(!cond.startsWith('...')){keys.push(cond);continue;}
   const name=cond.slice(3);
   const spreadKeys=varKeys[name]||objectConstKeys(idx,file,name);
   if(spreadKeys){keys.push(...spreadKeys);required.push(...spreadKeys);}
   else unresolved.push(name);
  }
  const end=braceEnd(text,open),inner=text.slice(open,end+1);
  // Only spreads at this object's top level expand it; a nested
  // ...codChildFields(s) inside a mapped item is that item's shape.
  const callSpreads=[];
  {
   let d=0,inq=null,esc=false;
   for(let j=0;j<inner.length;j++){
    const ch=inner[j];
    if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;
     else if(ch===inq)inq=null;continue;}
    if(ch==="'"||ch==='"'||ch==='`'){inq=ch;continue;}
    if('([{'.includes(ch)){d++;continue;}
    if(')]}'.includes(ch)){d--;continue;}
    if(d===1&&inner.startsWith('...',j)){
     const m=inner.slice(j+3).match(
      /^(?:await\s*)?([A-Za-z_$][\w$]*)\s*\(([^()]*)\)/);
     if(m)callSpreads.push({name:m[1],
      args:m[2].split(',').map(a=>a.trim())});
    }
   }
  }
  for(let i=unresolved.length-1;i>=0;i--)
   if(callSpreads.some(c=>c.name===unresolved[i]))
    unresolved.splice(i,1);
  sets.push({keys:[...keys,...unresolved.map(n=>'...'+n)],required,kind});
  if(!unresolved.length&&!callSpreads.length)return;
  // Variants: spread of a call (...dto(row), ...await customerDTO())
  // or of a variable assigned from a call/select in this body
  // ({...page,hasMore} where page=await publicOfferPage(...)).
  let variants=[{keys,required}];
  const expand=(variant,subSets)=>{
   const out=[];
   for(const sub of subSets)
    out.push({keys:[...variant.keys,...sub.keys],
     required:[...variant.required,...sub.required]});
   return out;
  };
  for(const call of callSpreads){
   if(depth>=2)continue;
   const resolved=resolveCallee(idx,file,call.name);
   if(!resolved)continue;
   const calleeText=idx.funcs[resolved[0]][resolved[1]];
   let subSets=objectSetsIn(idx,resolved[0],calleeText,depth+1);
   // Parameter substitution: ...categorySetupDTO(c) spreads the
   // callee's {...c,createdAt} where c is the caller's rest object;
   // ...adminDTO(row) spreads {...safe,originType,...} where safe
   // is row minus the destructured originSupplier. Substituting
   // the caller's known argument keys for the parameter (or its
   // destructuring rest) is what makes those DTOs derivable at
   // all; without it they stay '...c'/'...safe' and only a stale
   // select shape could coincidentally match the spec.
   const params=(calleeText.match(/\(\s*([^()]*)\)\s*(?::[^{]+)?\{/)?.[1]||'')
    .split(',').map(s=>s.trim().split(':')[0].trim())
    .filter(s=>/^[A-Za-z_$][\w$]*$/.test(s));
   const substitutions=new Map();
   params.forEach((param,i)=>{
    const arg=call.args[i];
    if(!arg||!/^[A-Za-z_$][\w$]*$/.test(arg)||!varKeys[arg])return;
    substitutions.set('...'+param,varKeys[arg]);
    for(const dm of calleeText.matchAll(
     /const\s*\{([^}]*)\}\s*=\s*([A-Za-z_$][\w$]*)/g)){
     if(dm[2]!==param)continue;
     const rest=dm[1].match(/\.\.\.([A-Za-z_$][\w$]*)/);
     if(!rest)continue;
     const dropped=dm[1].split(',').map(x=>x.trim().split(':')[0])
      .filter(x=>x&&!x.startsWith('...'));
     substitutions.set('...'+rest[1],
      varKeys[arg].filter(k=>!dropped.includes(k)));
    }
   });
   if(substitutions.size){
    const subst=list=>list.flatMap(k=>
     substitutions.has(k)?substitutions.get(k):[k]);
    // An unconditional parameter/rest spread is always present,
    // so substituted keys join required as well as keys.
    subSets=subSets.map(s=>({kind:s.kind,keys:subst(s.keys),
     required:[...subst(s.required||s.keys),
      ...s.keys.flatMap(k=>substitutions.get(k)||[])]}));
   }
   variants=variants.flatMap(v=>expand(v,subSets));
  }
  for(const name of unresolved){
   // const name=await fn(...) / const name=fn(...)
   const assign=text.match(new RegExp(
    '(?:const|let)\\s+'+name+'\\s*=\\s*(?:await\\s*)?'+
    '([A-Za-z_$][\\w$]*)\\s*\\('));
   let subSets=[];
   if(assign&&depth<2){
    const resolved=resolveCallee(idx,file,assign[1]);
    if(resolved)subSets=objectSetsIn(idx,resolved[0],
     idx.funcs[resolved[0]][resolved[1]],depth+1);
   }
   if(!subSets.length){
    // Assigned inside a callback (const data=await serializable(...,
    // select:{...})): any select/return object in this body is a
    // candidate; exact equality with the spec still gates it.
    subSets=sets.filter(s=>s.keys.length);
   }
   if(subSets.length)variants=variants.flatMap(v=>expand(v,subSets));
   else variants=variants.map(v=>({keys:[...v.keys,'...'+name],
    required:v.required}));
  }
  sets.push(...variants.map(v=>({...v,kind})));
 };
 for(const m of text.matchAll(/return\s*\(?\{/g))addAt(m.index+m[0].length-1,'return');
 for(const m of text.matchAll(/=>\s*\(\{/g))addAt(m.index+m[0].length-1,'return');
 for(const m of text.matchAll(/\bselect\s*:\s*\{/g))addAt(m.index+m[0].length-1);
 for(const m of text.matchAll(/\bdata\s*:\s*\{/g))addAt(m.index+m[0].length-1);
 for(const m of text.matchAll(/(?:const|let)\s+[A-Za-z_$][\w$]*\s*(?::[^=]+)?=\s*\{/g))
  addAt(m.index+m[0].length-1);
 for(const m of text.matchAll(/\bresult\s*:\s*\{/g))
  addAt(m.index+m[0].length-1,'return');
 for(const m of text.matchAll(/res\.(?:status\([^)]*\)\.)?json\(\{/g))
  addAt(m.index+m[0].length-1);
 // select:CONST is a DTO shape on its own (return row / return tx...).
 for(const m of text.matchAll(/\bselect\s*:\s*([A-Za-z_$][\w$]*)/g)){
  const keys=objectConstKeys(idx,file,m[1]);
  if(keys)sets.push({keys:[...keys],required:[...keys]});
 }
 // Raw SQL row shape: tx.$queryRaw<{id:string;name:string}[]>`...`.
 for(const m of text.matchAll(/\$queryRaw<\{([^}]*)\}\[\]>/g)){
  const keys=[...m[1].matchAll(/([A-Za-z_$][\w$]*)\s*:/g)].map(x=>x[1]);
  if(keys.length)sets.push({keys,required:[...keys],kind:'return'});
 }
 // Prisma row returned whole: tx.<model>.create/update/find... with
 // no select returns the model's scalar fields.
 for(const m of text.matchAll(/\b(?:tx|db)\.([a-z][A-Za-z0-9]*)\./g)){
  const fields=prismaModelFields(m[1]);
  if(fields)sets.push({keys:[...fields],required:[...fields]});
 }
 return sets;
}
let _prismaModels=null;
function prismaModelFields(camel){
 if(!_prismaModels){
  const prisma=fs.readFileSync(pathMod.join(__dirname,'..','..',
   'prisma','v21','schema.prisma'),'utf8');
  const enums=new Set([...prisma.matchAll(/^enum\s+(\w+)/gm)]
   .map(m=>m[1]));
  const scalars=new Set(['String','Int','BigInt','Float','Decimal',
   'Boolean','DateTime','Json','Bytes',...enums]);
  _prismaModels={};
  for(const m of prisma.matchAll(/^model\s+(\w+)\s*\{/gm)){
   // Brace-counted: @default("{}") would end a [^}]* match early.
   let depth=0,inq=false,end=m.index+m[0].length-1;
   for(let j=end;j<prisma.length;j++){
    const ch=prisma[j];
    if(inq){if(ch==='"')inq=false;}
    else if(ch==='"')inq=true;
    else if(ch==='{')depth++;
    else if(ch==='}'){depth--;if(depth===0){end=j;break;}}
   }
   const fields=[];
   for(const line of prisma.slice(m.index+m[0].length,end).split('\n')){
    const f=line.trim().match(/^([A-Za-z][\w]*)\s+([A-Za-z][\w]*)(\[\]|\?)?/);
    if(f&&scalars.has(f[2]))fields.push(f[1]);
   }
   _prismaModels[m[1][0].toLowerCase()+m[1].slice(1)]=fields;
  }
 }
 return _prismaModels[camel]||null;
}
function validateResponseDtos(specDoc){
 const idx=sharedIndex();
 const routes=new Map(terminalRoutes(extractRoutes())
  .map(r=>[`${r.method} ${r.path}`,r]));
 let checked=0,inline=0;const failures=[],binary=[];
 for(const [path,methods] of Object.entries(specDoc.paths))
  for(const [method,op] of Object.entries(methods)){
   if(!op||typeof op!=='object'||!op.responses)continue;
   const route=routes.get(`${method} ${path}`);
   assert.ok(route,`spec operation has no handler route: ${method} ${path}`);
   let sets=null;
   for(const [code,resp] of Object.entries(op.responses)){
    if(!code.startsWith('2'))continue;
    const media=resp.content?.['application/json'];
    if(!media){binary.push(`${method} ${path} ${code}`);continue;}
    const root=media.schema.$ref
     ?specDoc.components.schemas[media.schema.$ref.split('/').pop()]
     :media.schema;
    const data=root.properties?.data;
    // Union data (availability schedule|SLA): every variant derives.
    const variants=(data?.oneOf||data?.anyOf)
     ?(data.oneOf||data.anyOf).map(v=>({schema:v,inline:false}))
     :[{schema:data||root,inline:Boolean(data&&!data.$ref)}];
    if(!sets){
     sets=[];
     const bodies=routeGraph(idx,route);
     const perBody=bodies.map(body=>
      objectSetsIn(idx,body.file,body.text));
     for(const list of perBody)sets.push(...list);
     // Branch unions: a handler returning {serviceable:false,reason}
     // or {serviceable:true,areaId,...} documents the union with the
     // intersection required; likewise a route ternary over two
     // handlers (RFQ open vs stocked revision).
     const unionOf=lists=>{
      const flat=lists.flat().filter(s=>s.kind==='return'&&
       !s.keys.includes('kind')&&
       s.keys.length&&s.keys.every(k=>!k.startsWith('...')));
      if(flat.length<2)return null;
      return {keys:[...new Set(flat.flatMap(s=>s.keys))],
       required:flat.map(s=>new Set(s.required))
        .reduce((a,b)=>new Set([...a].filter(k=>b.has(k))))};
     };
     for(const list of perBody){
      const u=unionOf([list]);if(u)sets.push({keys:u.keys,
       required:[...u.required]});
     }
     const direct=bodies.map((b,i)=>[b,perBody[i]])
      .filter(([b])=>b.depth===1).map(([,list])=>list);
     const routeUnion=unionOf(direct);
     if(routeUnion)sets.push({keys:routeUnion.keys,
      required:[...routeUnion.required]});
    }
    for(const variant of variants){
     const target=variant.schema.$ref
      ?specDoc.components.schemas[variant.schema.$ref.split('/').pop()]
      :variant.schema;
     if(target.type==='array'){
      // Array data: the item DTO derives like an object DTO.
      assert.ok(target.items,
       `${method} ${path} ${code} array data needs typed items`);
      variants.push({schema:target.items,
       inline:!target.items.$ref});
      continue;
     }
     const props=Object.keys(target.properties||{});
     assert.ok(props.length,
      `${method} ${path} ${code} data object has no properties`);
     checked++;if(variant.inline)inline++;
     const key=sorted(props).join('|');
     const matches=sets.filter(s=>
      sorted([...new Set(s.keys)]).join('|')===key);
     if(!matches.length){
      failures.push(`${method} ${path} ${code} data [${sorted(props)}] `+
       `matches no return/select object reachable from its route `+
       `(${route.file}; ${sets.length} objects)`);
      continue;
     }
     const required=sorted(target.required||[]).join('|');
     if(!matches.some(s=>
      sorted([...new Set(s.required)]).join('|')===required))
      failures.push(`${method} ${path} ${code} required `+
       `[${sorted(target.required||[])}] != always-present keys of `+
       `the matched handler object`);
    }
   }
  }
 assert.deepEqual(binary.sort(),[
  'get /api/v2/admin/catalog/photos/{imageId} 200',
  'get /api/v2/catalog/images/{mediaId} 200'],
  'only the two image routes may answer non-JSON');
 assert.deepEqual(failures,[],
  'response DTOs drifted from their own route handlers');
 assert.ok(checked>=270,`response derivation shrank: ${checked}`);
 assert.ok(inline>=51,`inline DTO derivation shrank: ${inline}`);
 return {checked,inline};
}
test('per-route response DTOs derive from handler return objects',()=>{
 validateResponseDtos(spec);
});

test('negative round 7: per-route gates fail on swaps and flips',()=>{
 const clone=()=>structuredClone(spec);
 // Input bodies swapped between routes: each body still matches a
 // handler field list somewhere, but not its own route's.
 let mutated=clone();
 const codBody=mutated.paths['/api/v2/admin/finance/cod/{receiptId}/review']
  .post.requestBody.content['application/json'].schema;
 const retBody=mutated.paths['/api/v2/admin/returns/{returnId}/review']
  .post.requestBody.content['application/json'].schema;
 [codBody.properties,retBody.properties]=
  [retBody.properties,codBody.properties];
 assert.throws(()=>validateInputBodies(mutated),/input bodies drifted/);
 // Decision enums swapped between routes.
 mutated=clone();
 const supDecision=mutated.paths['/api/v2/admin/suppliers/{supplierId}/review']
  .post.requestBody.content['application/json'].schema
  .properties.decision;
 const retDecision=mutated.paths['/api/v2/admin/returns/{returnId}/review']
  .post.requestBody.content['application/json'].schema
  .properties.decision;
 [supDecision.enum,retDecision.enum]=[retDecision.enum,supDecision.enum];
 assert.throws(()=>validateEnums(mutated),/enums drifted/);
 // Enum value added that exists elsewhere, and one removed.
 mutated=clone();
 mutated.components.schemas.CatalogCard.properties.stockStatus
  .enum.push('APPROVED');
 assert.throws(()=>validateEnums(mutated),/enums drifted/);
 mutated=clone();
 const nextStep=mutated.components.schemas.ShipmentReview
  .properties.nextStep;
 nextStep.enum=nextStep.enum.slice(1);
 assert.throws(()=>validateEnums(mutated),/enums drifted/);
 // Required flipped inline and in a named schema.
 mutated=clone();
 const mediaBody=mutated.paths['/api/v2/media'].post.requestBody
  .content['application/json'].schema;
 mediaBody.required=mediaBody.required.filter(r=>r!=='base64');
 assert.throws(()=>validateRequiredExact(mutated),
  /optional-field set drifted/);
 mutated=clone();
 mutated.components.schemas.FlatDeliveryRateInput.required
  .push('freeAbovePaise');
 assert.throws(()=>validateRequiredExact(mutated),
  /optional-field set drifted/);
 // Inline DTO field added, removed, and a named DTO swapped.
 mutated=clone();
 mutated.paths['/api/v2/me/sites'].get.responses['200']
  .content['application/json'].schema.properties.data
  .properties.invented={type:'string'};
 assert.throws(()=>validateResponseDtos(mutated),
  /response DTOs drifted/);
 mutated=clone();
 delete mutated.paths['/api/v2/me/sites'].get.responses['200']
  .content['application/json'].schema.properties.data
  .properties.hasMore;
 assert.throws(()=>validateResponseDtos(mutated),
  /response DTOs drifted/);
 mutated=clone();
 mutated.paths['/api/v2/me/addresses'].get.responses['200']
  .content['application/json'].schema.properties.data
  .$ref='#/components/schemas/CartData';
 assert.throws(()=>validateResponseDtos(mutated),
  /response DTOs drifted/);
 // Media body field renamed: per-route input derivation fails.
 mutated=clone();
 const renamed=mutated.paths['/api/v2/media'].post.requestBody
  .content['application/json'].schema;
 renamed.properties.file=renamed.properties.base64;
 delete renamed.properties.base64;
 assert.throws(()=>validateInputBodies(mutated),/input bodies drifted/);
});

// --- Round 8 (Neo PR144): exact location pins for enums/nullable,
// parameter parity, and nested response recursion. Derivation above
// proves a set/shape exists in the handler; the pins below prove it
// is assigned to THIS location, so swapping two enums, flipping
// nullable, or renaming a nested field fails even when the mutated
// value exists somewhere else. A handler change breaks derivation;
// a spec-only change breaks the pin. Both must be edited together,
// deliberately, in the same commit.
function specLocations(specDoc){
 const enums={},nullable={},objects={};
 const nullableNodes=[],nullableFalse=[],enumNullableMismatch=[];
 const enumValue=v=>v===null?'null':
  typeof v==='string'?v:`${typeof v}:${v}`;
 const visit=(node,where)=>{
  if(!node||typeof node!=='object')return;
  if(Array.isArray(node))
   return node.forEach((v,i)=>visit(v,`${where}[${i}]`));
  if(Array.isArray(node.enum)){
   assert.ok(!(where in enums),`duplicate enum location ${where}`);
   enums[where]=node.enum.map(enumValue).sort();
   if((node.enum.includes(null))!==(node.nullable===true))
    enumNullableMismatch.push(where);
   // The declared type must agree with the enum values themselves.
   const valueTypes=new Set(node.enum.filter(v=>v!==null)
    .map(v=>typeof v==='number'&&Number.isInteger(v)?'integer':typeof v));
   if(node.type&&valueTypes.size===1&&!valueTypes.has(node.type)&&
      !(node.type==='number'&&valueTypes.has('integer')))
    enumNullableMismatch.push(`${where} type ${node.type} != enum values`);
  }
  if(node.nullable===true)nullableNodes.push(where);
  if(node.nullable===false)nullableFalse.push(where);
  if(node.type==='object'&&node.properties){
   objects[where]=sorted(Object.keys(node.properties));
   const nulls=sorted(Object.entries(node.properties)
    .filter(([,v])=>v&&v.nullable===true).map(([k])=>k));
   if(nulls.length)nullable[where]=nulls;
  }
  for(const [k,v] of Object.entries(node)){
   if(k==='properties'&&v&&typeof v==='object'){
    for(const [pk,pv] of Object.entries(v))visit(pv,`${where}.${pk}`);
   }else if(k==='items')visit(v,`${where}[]`);
   else if(k==='additionalProperties'&&v&&typeof v==='object')
    visit(v,`${where}.*`);
   else if(['oneOf','anyOf','allOf'].includes(k)&&Array.isArray(v))
    v.forEach((x,i)=>visit(x,`${where}.${k}[${i}]`));
   else if(k==='parameters'&&Array.isArray(v))
    v.forEach(par=>{
     if(par.$ref)return; // component parameter visited once below
     visit(par.schema,
      `${where} ${par.in==='query'?'?':par.in+':'}${par.name}`);
    });
   else if(k==='requestBody')
    visit(v?.content?.['application/json']?.schema,`${where} body`);
   else if(k==='responses'&&v&&typeof v==='object'){
    for(const [code,resp] of Object.entries(v))
     visit(resp?.content?.['application/json']?.schema,
      `${where} ${code}`);
   }else if(k==='paths'&&v&&typeof v==='object'){
    for(const [path,methods] of Object.entries(v))
     for(const [method,op] of Object.entries(methods))
      visit(op,`${method} ${path}`);
   }else if(k==='components'&&v&&typeof v==='object'){
    for(const [name,sch] of Object.entries(v.schemas||{}))
     visit(sch,name);
    for(const [name,par] of Object.entries(v.parameters||{}))
     visit(par.schema,`param:${name}`);
   }
   // info/security/descriptions are not schema locations.
  }
 };
 visit(specDoc,'');
 return {enums,nullable,objects,nullableNodes,nullableFalse,
  enumNullableMismatch};
}
const ENUM_EXACT={
 "AcceptCustomerQuoteData.status":["AWARDED"],
 "AcceptSupplierOrderData.status":["CONFIRMED"],
 "AddressCatalogCard.availabilityScope":["DELIVERY_AREA", "STOCK_ONLY"],
 "AddressCatalogCard.eligibleOffers[].deliveryMode":["FLAT"],
 "AddressCatalogCard.eligibleOffers[].stockStatus":["SUFFICIENT"],
 "AddressCatalogCard.priceStatus":["ADDRESS_REQUIRED", "CHOOSE_OFFER", "COMPARABLE_MINIMUM_PRICE", "NO_OFFER", "OUT_OF_STOCK", "UNVERIFIED"],
 "AddressCatalogCard.stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "AddressCatalogCard.storeStatus":["CLOSED", "OPEN", "UNVERIFIED"],
 "AdjustStockData.kind":["ADJUSTMENT", "DAMAGE", "RECEIPT", "RESERVATION_RELEASE", "RETURN", "SALE", "TRANSFER_IN", "TRANSFER_OUT"],
 "AdminAccessData.role":["AUDITOR", "CATALOG", "FINANCE", "OPERATIONS", "OWNER", "SUPPORT"],
 "AdminCancelSupplierChildData.codStatus":["NOT_COD", "VOID"],
 "AdminCancelSupplierChildData.parentStatus":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "AdminCancelSupplierChildData.status":["CANCELLED", "CONFIRMED", "DELIVERED", "DISPATCHED", "PACKING", "PARTIALLY_DELIVERED", "PENDING_ACCEPTANCE", "READY", "REJECTED"],
 "AdminCodQueuePage.items[].status":["DISPUTED", "RECORDED", "REVERSED", "VERIFIED"],
 "AdminOrderDetailData.payments[].paymentMethod":["CARD", "COD", "NET_BANKING", "OTHER", "UPI"],
 "AdminOrderDetailData.payments[].provider":["MANUAL", "OTHER", "RAZORPAY"],
 "AdminOrderDetailData.payments[].status":["AUTHORIZED", "CANCELLED", "CAPTURED", "CREATED", "FAILED", "PENDING"],
 "AdminOrderDetailData.status":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "AdminOrderDetailData.supplierOrders[].codStatus":["DUE", "NOT_COD", "RECORDED_UNVERIFIED", "VERIFIED", "VOID"],
 "AdminOrderDetailData.supplierOrders[].shipments[].handoverMethod":["APPROVED_EXCEPTION", "OTP", "null"],
 "AdminOrderDetailData.supplierOrders[].shipments[].status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "AdminOrderDetailData.supplierOrders[].status":["CANCELLED", "CONFIRMED", "DELIVERED", "DISPATCHED", "PACKING", "PARTIALLY_DELIVERED", "PENDING_ACCEPTANCE", "READY", "REJECTED"],
 "AdminOrdersPage.items[].status":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "AdminOrdersPage.items[].supplierOrders[].status":["CANCELLED", "CONFIRMED", "DELIVERED", "DISPATCHED", "PACKING", "PARTIALLY_DELIVERED", "PENDING_ACCEPTANCE", "READY", "REJECTED"],
 "AdminPhotosPage.items[].reviewStatus":["APPROVED", "DRAFT", "REJECTED"],
 "AdminPhotosPage.items[].source":["LEGACY_ADMIN", "LEGACY_SUPPLIER", "LEGACY_UNKNOWN"],
 "AdminProductGalleryData.items[].image.reviewStatus":["APPROVED", "DRAFT", "REJECTED"],
 "AdminProductGalleryData.items[].source":["ADMIN", "LEGACY_SUPPLIER", "UNKNOWN"],
 "AdminSuggestionsPage.items[].originType":["CUSTOMER", "SUPPLIER", "UNKNOWN"],
 "AdminSuggestionsPage.items[].status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "AdminSupplierDetailData.approval":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "AdminSupplierDetailData.documents[].documentType":["BUSINESS_REGISTRATION", "GST_CERTIFICATE"],
 "AdminSupplierDetailData.documents[].mimeType":["application/pdf", "image/jpeg", "image/png"],
 "AdminSupplierDetailData.documents[].status":["EXPIRED", "PENDING", "REJECTED", "REVIEWED", "UPLOADED", "VERIFIED"],
 "AdminSupplierDetailData.gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED", "UNVERIFIED"],
 "AdminSupplierFinanceData.orders[].fundingType":["COD_SUPPLIER_HELD", "ONLINE_UNVERIFIED", "RAZORPAY_CAPTURE_VERIFIED"],
 "AdminSupplierQueuePage.items[].approval":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "AdminSupplierQueuePage.items[].gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED", "UNVERIFIED"],
 "AdminTeamGrantInput.role":["AUDITOR", "CATALOG", "FINANCE", "OPERATIONS", "OWNER", "SUPPORT"],
 "AdminTeamMember.role":["AUDITOR", "CATALOG", "FINANCE", "OPERATIONS", "OWNER", "SUPPORT"],
 "AdminTeamRoleInput.role":["AUDITOR", "CATALOG", "FINANCE", "OPERATIONS", "OWNER", "SUPPORT"],
 "AttachSupplierDocumentData.documentType":["BUSINESS_REGISTRATION", "GST_CERTIFICATE"],
 "AttachSupplierDocumentData.status":["EXPIRED", "PENDING", "REJECTED", "REVIEWED", "UPLOADED", "VERIFIED"],
 "AttributeDefinitionAdmin.valueType":["BOOLEAN", "CHOICE", "DECIMAL", "INTEGER", "TEXT"],
 "AttributeDefinitionPublic.valueType":["BOOLEAN", "CHOICE", "DECIMAL", "INTEGER", "TEXT"],
 "AvailabilitySchedule.reviewStatus":["APPROVED", "DRAFT", "REJECTED"],
 "AvailabilitySla.reviewStatus":["APPROVED", "DRAFT", "REJECTED"],
 "BestSellingItem.availabilityScope":["DELIVERY_AREA", "STOCK_ONLY"],
 "BestSellingItem.eligibleOffers[].deliveryMode":["FLAT"],
 "BestSellingItem.eligibleOffers[].stockStatus":["SUFFICIENT"],
 "BestSellingItem.priceStatus":["ADDRESS_REQUIRED", "CHOOSE_OFFER", "COMPARABLE_MINIMUM_PRICE", "NO_OFFER", "OUT_OF_STOCK", "UNVERIFIED"],
 "BestSellingItem.stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "BestSellingItem.storeStatus":["CLOSED", "OPEN", "UNVERIFIED"],
 "CancelCustomerOrderData.state":["CANCELLED"],
 "CancelCustomerRfqData.status":["CANCELLED"],
 "CancelPaymentSessionData.status":["CANCELLED"],
 "CancelReviewedReplacementData.status":["CANCELLED"],
 "CancelShipmentData.status":["CANCELLED"],
 "CatalogCard.availabilityScope":["DELIVERY_AREA", "STOCK_ONLY"],
 "CatalogCard.priceStatus":["ADDRESS_REQUIRED", "CHOOSE_OFFER", "COMPARABLE_MINIMUM_PRICE", "NO_OFFER", "OUT_OF_STOCK", "UNVERIFIED"],
 "CatalogCard.stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "CheckoutBreakdown.deliveryConfirmationRequired":["boolean:true"],
 "CheckoutBreakdown.promotionType":["FIXED_PAISE", "FREE_DELIVERY", "PERCENTAGE", "null"],
 "CodCommissionReceivable.status":["OPEN", "PARTIALLY_OFFSET", "SETTLED", "WRITTEN_OFF"],
 "CodReceipt.currency":["INR"],
 "CodReceipt.status":["DISPUTED", "RECORDED", "REVERSED", "VERIFIED"],
 "CodSelection.method":["COD"],
 "CodSelection.status":["COLLECTION_DUE"],
 "CommissionPolicy.basis":["NET_MATERIALS"],
 "CreateCustomerRfqData.status":["AWARDED", "CANCELLED", "CLOSED", "DRAFT", "EXPIRED", "OPEN"],
 "CreateListingData.status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "CreatePromotionData.type":["FIXED_PAISE", "FREE_DELIVERY", "PERCENTAGE"],
 "CustomerReturn.claimKind":["DAMAGED_OR_WRONG", "LEGACY_REVIEW", "STANDARD"],
 "CustomerReturn.financialStatus":["NOT_REFUNDED"],
 "CustomerReturn.status":["APPROVED", "CANCELLED", "IN_TRANSIT", "RECEIVED", "REJECTED", "REQUESTED", "RESOLVED", "UNDER_REVIEW"],
 "CustomerReturnsPage.items[].claimKind":["DAMAGED_OR_WRONG", "LEGACY_REVIEW", "STANDARD"],
 "CustomerReturnsPage.items[].financialStatus":["NOT_REFUNDED"],
 "CustomerReturnsPage.items[].status":["APPROVED", "CANCELLED", "IN_TRANSIT", "RECEIVED", "REJECTED", "REQUESTED", "RESOLVED", "UNDER_REVIEW"],
 "CustomerRfqData.status":["AWARDED", "CANCELLED", "CLOSED", "DRAFT", "EXPIRED", "OPEN"],
 "CustomerSuggestion.history[].status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "CustomerSuggestion.originType":["CUSTOMER", "SUPPLIER", "UNKNOWN"],
 "CustomerSuggestion.status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "CustomerSuggestionListItem.originType":["CUSTOMER", "SUPPLIER", "UNKNOWN"],
 "CustomerSuggestionListItem.status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "CustomerWishlistPage.items[].priceStatus":["ADDRESS_REQUIRED"],
 "DailyDealAdmin.reviewStatus":["APPROVED", "DRAFT", "REJECTED", "REVOKED"],
 "DailyDealAdminListItem.reviewStatus":["APPROVED", "DRAFT", "REJECTED", "REVOKED"],
 "DailyDealEligibleOffer.deliveryMode":["FLAT"],
 "DailyDealEligibleOffer.stockStatus":["SUFFICIENT"],
 "DailyDealItem.deliveryMode":["FLAT"],
 "DailyDealItem.serviceability":["SERVICEABLE"],
 "DailyDealItem.stockStatus":["SUFFICIENT"],
 "DailyDealItem.storeStatus":["OPEN"],
 "DailyDealItem.timezone":["Asia/Kolkata"],
 "DeviceRegistration.app":["customer", "supplier"],
 "DeviceRegistration.platform":["android", "ios", "web"],
 "DisposeRejectedShipmentData.disposition":["LEAVE_UNDELIVERED", "PENDING", "REPLACE"],
 "DisposeRejectedShipmentData.nextStep":["Awaiting Support review. Contact Support with the case reference.", "Replacement authorized. Check shipment tracking or contact Support for the current status.", "Reviewed outcome: rejected quantities remain undelivered. Contact Support for next steps."],
 "FeaturedItem.availabilityScope":["DELIVERY_AREA", "STOCK_ONLY"],
 "FeaturedItem.eligibleOffers[].deliveryMode":["FLAT"],
 "FeaturedItem.eligibleOffers[].stockStatus":["SUFFICIENT"],
 "FeaturedItem.priceStatus":["ADDRESS_REQUIRED", "CHOOSE_OFFER", "COMPARABLE_MINIMUM_PRICE", "NO_OFFER", "OUT_OF_STOCK", "UNVERIFIED"],
 "FeaturedItem.stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "FeaturedItem.storeStatus":["CLOSED", "OPEN", "UNVERIFIED"],
 "FinanceSettlement.payoutState":["DUPLICATE_PAYOUT_MANUAL_REVIEW", "NOT_DISBURSED", "PAYOUT_EXCEPTION_MANUAL_REVIEW", "PAYOUT_INTENT_NOT_SENT", "PROVIDER_PROCESSED_BANK_STATEMENT_NOT_API_VERIFIED", "PROVIDER_PROCESSING"],
 "FinanceSettlement.status":["APPROVED", "CANCELLED", "FAILED", "ON_HOLD", "OPEN", "PAID", "PROCESSING"],
 "FinanceSettlement.transfers[].status":["FAILED", "PENDING", "PROCESSING", "SUCCEEDED"],
 "FinanceSupplierChoicesPage.items[].approval":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "FreightRate.quoteRequired":["boolean:true"],
 "FreightSnapshot.distanceSource":["SUPPLIER_ATTESTED"],
 "FreightSnapshot.version":["number:1"],
 "FulfillmentShipment.events[].fromStatus":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED", "null"],
 "FulfillmentShipment.events[].toStatus":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "FulfillmentShipment.failureReview.disposition":["LEAVE_UNDELIVERED", "PENDING", "REPLACE"],
 "FulfillmentShipment.failureReview.nextStep":["Awaiting Support review. Contact Support with the case reference.", "Replacement authorized. Check shipment tracking or contact Support for the current status.", "Reviewed outcome: rejected quantities remain undelivered. Contact Support for next steps."],
 "FulfillmentShipment.handoverMethod":["APPROVED_EXCEPTION", "OTP", "null"],
 "FulfillmentShipment.status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "FullReturnCreditNote.kind":["CREDIT_NOTE"],
 "FullReturnCreditNote.status":["ISSUED"],
 "GetAdminSuggestionData.history[].status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "GetAdminSuggestionData.originType":["CUSTOMER", "SUPPLIER", "UNKNOWN"],
 "GetAdminSuggestionData.status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "GetCheckoutQuoteData.settingsSnapshotState":["ABSENT", "INVALID", "VALID"],
 "GetCheckoutQuoteData.status":["CONSUMED", "EXPIRED", "INVALIDATED", "OPEN"],
 "GetCustomerOrderData.paymentStatus":["AUTHORIZED", "CAPTURED", "CAPTURED_NEEDS_REVIEW", "COD_DUE", "COD_RECORDED_UNVERIFIED", "COD_VERIFIED", "NOT_CAPTURED", "NOT_STARTED", "PENDING"],
 "GetCustomerOrderData.settingsSnapshotState":["ABSENT", "INVALID", "VALID"],
 "GetCustomerOrderData.status":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "GetCustomerOrderData.suppliers[].reviewStatus":["HIDDEN", "PENDING", "PUBLISHED", "REJECTED", "null"],
 "GetCustomerOrderData.suppliers[].status":["CANCELLED", "CONFIRMED", "DELIVERED", "DISPATCHED", "PACKING", "PARTIALLY_DELIVERED", "PENDING_ACCEPTANCE", "READY", "REJECTED"],
 "GetSupplierSuggestionData.status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "HandoverReplayData.failureReview.disposition":["LEAVE_UNDELIVERED", "PENDING", "REPLACE"],
 "HandoverReplayData.failureReview.nextStep":["Awaiting Support review. Contact Support with the case reference.", "Replacement authorized. Check shipment tracking or contact Support for the current status.", "Reviewed outcome: rejected quantities remain undelivered. Contact Support for next steps."],
 "HandoverReplayData.status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "HandoverResultData.failureReview.disposition":["LEAVE_UNDELIVERED", "PENDING", "REPLACE"],
 "HandoverResultData.failureReview.nextStep":["Awaiting Support review. Contact Support with the case reference.", "Replacement authorized. Check shipment tracking or contact Support for the current status.", "Reviewed outcome: rejected quantities remain undelivered. Contact Support for next steps."],
 "HandoverResultData.handoverMethod":["APPROVED_EXCEPTION", "OTP"],
 "HandoverResultData.status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "HandoverResultData.supplierOrderStatus":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "Health.service":["buildto-v21-api"],
 "Health.status":["ok"],
 "InvitedSupplierRfqsPage.items[].status":["AWARDED", "CANCELLED", "CLOSED", "DRAFT", "EXPIRED", "OPEN"],
 "ListCustomerRfqsPage.items[].status":["AWARDED", "CANCELLED", "CLOSED", "DRAFT", "EXPIRED", "OPEN"],
 "ListMovementsPage.items[].kind":["ADJUSTMENT", "DAMAGE", "RECEIPT", "RESERVATION_RELEASE", "RETURN", "SALE", "TRANSFER_IN", "TRANSFER_OUT"],
 "ListOwnMembershipsData.adminRole":["AUDITOR", "CATALOG", "FINANCE", "OPERATIONS", "OWNER", "SUPPORT", "null"],
 "ListPromotionsPage.items[].type":["FIXED_PAISE", "FREE_DELIVERY", "PERCENTAGE"],
 "MasterListingState.adminLockStatus":["ARCHIVED", "PENDING", "REJECTED", "SUSPENDED", "null"],
 "MasterListingState.status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "MasterListingState.stockStatus":["OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "MasterReadiness.blockers[]":["ADMIN_LOCKED", "CATEGORY_INACTIVE", "COD_DISABLED", "FAMILY_INACTIVE", "GST_UNVERIFIED", "HOURS_UNVERIFIED", "INVALID_PACK_SIZE", "INVALID_PRICE", "INVALID_PRICE_TIERS", "INVALID_QUANTITY_RANGE", "INVALID_STEP_QTY", "INVALID_TAX_RATE", "LISTING_NOT_APPROVED", "LISTING_NOT_YET_PUBLISHED", "LISTING_OFF", "LISTING_PENDING_REVIEW", "LISTING_REJECTED_LOCKED", "MRP_BELOW_PRICE", "NO_APPROVED_PHOTO", "NO_DELIVERY_RATE", "NO_SERVICE_AREA", "OUT_OF_STOCK", "POLICY_UNVERIFIED", "PRODUCT_INACTIVE", "STOCK_UNVERIFIED", "STORE_CLOSED", "SUPPLIER_NOT_APPROVED", "UNIT_INACTIVE", "UNIT_NOT_ALLOWED"],
 "MasterReadiness.stockStatus":["OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "MasterReadiness.storeStatus":["CLOSED", "OPEN", "UNVERIFIED"],
 "MasterToggleData.status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "null"],
 "Membership.role":["CATALOG", "FINANCE", "FULFILLMENT", "INVENTORY", "MANAGER", "OWNER", "VIEWER"],
 "ModeratedReview.status":["HIDDEN", "PENDING", "PUBLISHED", "REJECTED"],
 "NotificationItem.kind":["INVENTORY", "ORDER", "PAYMENT", "PROMOTION", "SHIPMENT", "SUPPORT", "SYSTEM"],
 "OfferAvailabilityData.deliveryMode":["FLAT", "FREIGHT_QUOTE", "NONE"],
 "OfferAvailabilityData.serviceability":["NOT_SERVICEABLE", "SERVICEABLE", "UNVERIFIED"],
 "OfferAvailabilityData.status":["ETA_UNKNOWN", "NOT_SERVICEABLE", "OUT_OF_STOCK", "STORE_CLOSED", "UNVERIFIED"],
 "OfferAvailabilityData.stockStatus":["OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "OfferAvailabilityData.storeStatus":["CLOSED", "OPEN", "UNVERIFIED"],
 "OwnApprovedListingsPage.items[].status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "OwnSupplierApplicationDetailData.approval":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "OwnSupplierApplicationDetailData.documents[].documentType":["BUSINESS_REGISTRATION", "GST_CERTIFICATE"],
 "OwnSupplierApplicationDetailData.documents[].status":["EXPIRED", "PENDING", "REJECTED", "REVIEWED", "UPLOADED", "VERIFIED"],
 "OwnSupplierApplicationDetailData.gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED", "UNVERIFIED"],
 "OwnSupplierApplicationDetailData.requiredDocuments[]":["BUSINESS_REGISTRATION", "GST_CERTIFICATE"],
 "OwnSupplierApplicationsPage.items[].approval":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "OwnSupplierApplicationsPage.items[].gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED", "UNVERIFIED"],
 "PayoutTransferStatus.bankEvidenceType":["PROVIDER_ONLY"],
 "PayoutTransferStatus.currency":["INR"],
 "PayoutTransferStatus.payoutStatusMeaning":["AWAITING_EXTERNAL_ACTION", "PROVIDER_REVIEW_REQUIRED", "RAZORPAYX_PROCESSED"],
 "PayoutTransferStatus.settlementStatus":["APPROVED", "CANCELLED", "FAILED", "ON_HOLD", "OPEN", "PAID", "PROCESSING"],
 "PayoutTransferStatus.status":["FAILED", "PENDING", "PROCESSING", "SUCCEEDED"],
 "PendingListingsPage.items[].status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "PlaceCheckoutOrderData.paymentStatus":["AUTHORIZED", "CAPTURED", "CAPTURED_NEEDS_REVIEW", "COD_DUE", "COD_RECORDED_UNVERIFIED", "COD_VERIFIED", "NOT_CAPTURED", "NOT_STARTED", "PENDING"],
 "PlaceCheckoutOrderData.settingsSnapshotState":["ABSENT", "INVALID", "VALID"],
 "PlaceCheckoutOrderData.status":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "PlaceCheckoutOrderData.suppliers[].codStatus":["DUE", "NOT_COD", "RECORDED_UNVERIFIED", "VERIFIED", "VOID"],
 "PlaceCheckoutOrderData.suppliers[].reviewStatus":["HIDDEN", "PENDING", "PUBLISHED", "REJECTED", "null"],
 "PlaceCheckoutOrderData.suppliers[].status":["CANCELLED", "CONFIRMED", "DELIVERED", "DISPATCHED", "PACKING", "PARTIALLY_DELIVERED", "PENDING_ACCEPTANCE", "READY", "REJECTED"],
 "PreviewCheckoutData.settingsSnapshotState":["ABSENT", "INVALID", "VALID"],
 "PreviewCheckoutData.status":["CONSUMED", "EXPIRED", "INVALIDATED", "OPEN"],
 "ProjectData.status":["ACTIVE", "ARCHIVED", "COMPLETED", "ON_HOLD"],
 "ProjectDetailData.status":["ACTIVE", "ARCHIVED", "COMPLETED", "ON_HOLD"],
 "ProjectsPage.items[].status":["ACTIVE", "ARCHIVED", "COMPLETED", "ON_HOLD"],
 "PromotionInput.type":["FIXED_PAISE", "FREE_DELIVERY", "PERCENTAGE"],
 "PublicListingsData.items[].availabilityScope":["DELIVERY_AREA", "STOCK_ONLY"],
 "PublicListingsData.items[].priceStatus":["ADDRESS_REQUIRED", "CHOOSE_OFFER", "COMPARABLE_MINIMUM_PRICE", "NO_OFFER", "OUT_OF_STOCK", "UNVERIFIED"],
 "PublicListingsData.items[].status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "PublicListingsData.items[].stockStatus":["OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "PublicOffersPage.items[].availabilityScope":["DELIVERY_AREA", "STOCK_ONLY"],
 "PublicOffersPage.items[].priceStatus":["ADDRESS_REQUIRED", "CHOOSE_OFFER", "COMPARABLE_MINIMUM_PRICE", "NO_OFFER", "OUT_OF_STOCK", "UNVERIFIED"],
 "PublicOffersPage.items[].status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "PublicOffersPage.items[].stockStatus":["OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "PublicReturnPolicyData.status":["REVIEWED", "UNKNOWN"],
 "PublicSupplierReview.status":["HIDDEN", "PENDING", "PUBLISHED", "REJECTED"],
 "PublicUnitsPage.items[].dimension":["AREA", "COUNT", "LENGTH", "MASS", "VOLUME"],
 "RazorpayPayment.currency":["INR"],
 "RazorpayPayment.paymentMethod":["CARD", "COD", "NET_BANKING", "OTHER", "UPI"],
 "RazorpayPayment.provider":["RAZORPAY"],
 "RazorpayPayment.status":["AUTHORIZED", "CANCELLED", "CAPTURED", "CREATED", "FAILED", "PENDING"],
 "Ready.ready":["boolean:true"],
 "RefundCandidatesPage.items[].creditNote.kind":["BILL_OF_SUPPLY", "CREDIT_NOTE", "DEBIT_NOTE", "TAX_INVOICE"],
 "RefundCandidatesPage.items[].creditNote.status":["CREDITED", "ISSUED", "VOIDED"],
 "RefundCandidatesPage.items[].status":["RECEIVED"],
 "RegisterDeviceData.app":["customer", "supplier"],
 "RegisterDeviceData.platform":["android", "ios", "web"],
 "RequestStockedRevisionData.status":["OPEN"],
 "ReturnPolicyListItem.reviewStatus":["APPROVED", "DRAFT", "REJECTED", "REVOKED"],
 "ReturnPolicyListItem.scope":["CATEGORY", "LISTING", "PLATFORM"],
 "ReturnPolicySnapshot.scope":["CATEGORY", "LISTING", "PLATFORM"],
 "ReturnPolicyVersionData.reviewStatus":["APPROVED", "DRAFT", "REJECTED", "REVOKED"],
 "ReturnPolicyVersionData.scope":["CATEGORY", "LISTING", "PLATFORM"],
 "ReturnTerms.status":["REVIEWED", "UNKNOWN"],
 "ReviewCatalogPhotoData.reviewStatus":["APPROVED", "DRAFT", "REJECTED"],
 "ReviewListingData.status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "ReviewSuggestionData.history[].status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "ReviewSuggestionData.originType":["CUSTOMER", "SUPPLIER", "UNKNOWN"],
 "ReviewSuggestionData.status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "ReviewSupplierDocumentData.status":["EXPIRED", "PENDING", "REJECTED", "REVIEWED", "UPLOADED", "VERIFIED"],
 "ShipmentReview.disposition":["LEAVE_UNDELIVERED", "PENDING", "REPLACE"],
 "ShipmentReview.nextStep":["Awaiting Support review. Contact Support with the case reference.", "Replacement authorized. Check shipment tracking or contact Support for the current status.", "Reviewed outcome: rejected quantities remain undelivered. Contact Support for next steps."],
 "ShipmentReview.replacement.status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "StartPaymentData.paymentMethod":["CARD", "COD", "NET_BANKING", "OTHER", "UPI"],
 "StartPaymentData.provider":["MANUAL", "OTHER", "RAZORPAY"],
 "StartPaymentData.status":["AUTHORIZED", "CANCELLED", "CAPTURED", "CREATED", "FAILED", "PENDING"],
 "StockAdjustment.kind":["ADJUSTMENT", "DAMAGE", "RECEIPT"],
 "SubmitSupplierApplicationData.approval":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "SubmitSupplierApplicationData.gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED", "UNVERIFIED"],
 "SubmitSupplierQuoteData.status":["ACCEPTED", "DRAFT", "EXPIRED", "REJECTED", "REVISED", "SUBMITTED", "WITHDRAWN"],
 "SupplierAccessData.role":["CATALOG", "FINANCE", "FULFILLMENT", "INVENTORY", "MANAGER", "OWNER", "VIEWER"],
 "SupplierOrderSummary.codStatus":["DUE", "NOT_COD", "RECORDED_UNVERIFIED", "VERIFIED", "VOID"],
 "SupplierOrderSummary.settingsSnapshotState":["ABSENT", "INVALID", "VALID"],
 "SupplierOrderSummary.status":["CANCELLED", "CONFIRMED", "DELIVERED", "DISPATCHED", "PACKING", "PARTIALLY_DELIVERED", "PENDING_ACCEPTANCE", "READY", "REJECTED"],
 "SupplierQuote.status":["ACCEPTED", "DRAFT", "EXPIRED", "REJECTED", "REVISED", "SUBMITTED", "WITHDRAWN"],
 "SupplierSuggestionsPage.items[].status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "SupportCaseDetail.priority":["HIGH", "LOW", "NORMAL", "URGENT"],
 "SupportCaseDetail.status":["ASSIGNED", "CLOSED", "IN_PROGRESS", "OPEN", "RESOLVED", "WAITING_CUSTOMER"],
 "SupportCaseSummary.priority":["HIGH", "LOW", "NORMAL", "URGENT"],
 "SupportCaseSummary.status":["ASSIGNED", "CLOSED", "IN_PROGRESS", "OPEN", "RESOLVED", "WAITING_CUSTOMER"],
 "SystemEnvelope.data.apiVersion":["v2"],
 "SystemEnvelope.data.automaticPayoutExecution":["boolean:false"],
 "SystemEnvelope.data.automaticRefundExecution":["boolean:false"],
 "SystemEnvelope.data.bankStatementAPIReconciled":["boolean:false"],
 "SystemEnvelope.data.currency":["INR"],
 "SystemEnvelope.data.moneyFormat":["decimal-string-paise"],
 "SystemEnvelope.data.partialGstCreditSupported":["boolean:false"],
 "SystemEnvelope.data.productionReady":["boolean:false"],
 "SystemEnvelope.data.releaseStage":["unreleased-staging-candidate"],
 "TaxInvoice.kind":["BILL_OF_SUPPLY", "CREDIT_NOTE", "DEBIT_NOTE", "TAX_INVOICE"],
 "TaxInvoice.seller.gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED", "UNVERIFIED"],
 "TaxInvoice.status":["CREDITED", "ISSUED", "VOIDED"],
 "UploadMediaData.mimeType":["application/pdf", "image/png"],
 "VerifiedRefundRequest.currency":["INR"],
 "VerifiedRefundRequest.customerBankCredit":["NOT_VERIFIED"],
 "VerifiedRefundRequest.provider":["RAZORPAY"],
 "VerifiedRefundRequest.status":["APPROVED", "FAILED", "MANUAL_REVIEW", "PROCESSING", "REJECTED", "REQUESTED", "SUCCEEDED"],
 "WebhookAckApplied.accepted":["boolean:true"],
 "WebhookAckIgnored.accepted":["boolean:true"],
 "WebhookAckIgnored.ignored":["boolean:true"],
 "get /api/v2/admin/availability-review/{kind} ?status":["ALL", "APPROVED", "DRAFT", "REJECTED"],
 "get /api/v2/admin/availability-review/{kind} path:kind":["schedules", "slas"],
 "get /api/v2/admin/availability/{kind} ?page":["true"],
 "get /api/v2/admin/availability/{kind} path:kind":["schedules", "slas"],
 "get /api/v2/admin/catalog/listings 200.data.items[].status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "get /api/v2/admin/catalog/listings 200.data.items[].supplierApproval":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "get /api/v2/admin/catalog/listings ?status":["APPROVED", "ARCHIVED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED"],
 "get /api/v2/admin/catalog/sourcing ?status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "get /api/v2/admin/catalog/sourcing/choices/{kind} path:kind":["admins", "duplicates", "products", "suppliers"],
 "get /api/v2/admin/finance/cod ?status":["DISPUTED", "RECORDED", "REVERSED", "VERIFIED"],
 "get /api/v2/admin/finance/journals/{journalId} 200.data.eventType":["COD_COMMISSION_MEMORANDUM", "SETTLEMENT_ACCRUAL_MEMORANDUM"],
 "get /api/v2/admin/finance/payouts-reconciliation 200.data.bankStatementAPIReconciled":["boolean:false"],
 "get /api/v2/admin/finance/payouts-reconciliation 200.data.payoutExecutionEnabledByApi":["boolean:false"],
 "get /api/v2/admin/finance/payouts-reconciliation 200.data.payouts[].status":["FAILED", "PENDING", "PROCESSING", "SUCCEEDED"],
 "get /api/v2/admin/finance/refunds ?page":["true"],
 "get /api/v2/admin/home/choices/{kind} path:kind":["areas", "listings", "products"],
 "get /api/v2/admin/home/deals ?status":["APPROVED", "DRAFT", "REJECTED", "REVOKED"],
 "get /api/v2/admin/orders ?status":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "get /api/v2/admin/return-policies ?status":["APPROVED", "DRAFT", "REJECTED", "REVOKED"],
 "get /api/v2/admin/return-policies/choices/{kind} path:kind":["categories", "listings", "platform"],
 "get /api/v2/admin/reviews ?status":["HIDDEN", "PENDING", "PUBLISHED", "REJECTED"],
 "get /api/v2/admin/suppliers ?status":["APPROVED", "CHANGES_REQUESTED", "DRAFT", "PENDING", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "get /api/v2/admin/support/cases ?page":["true"],
 "get /api/v2/catalog/products/{productId} 200.data.attributeDefinitions[].valueType":["BOOLEAN", "CHOICE", "DECIMAL", "INTEGER", "TEXT"],
 "get /api/v2/catalog/products/{productId} 200.data.availabilityScope":["DELIVERY_AREA", "STOCK_ONLY"],
 "get /api/v2/catalog/products/{productId} 200.data.priceStatus":["ADDRESS_REQUIRED", "CHOOSE_OFFER", "COMPARABLE_MINIMUM_PRICE", "NO_OFFER", "OUT_OF_STOCK", "UNVERIFIED"],
 "get /api/v2/catalog/products/{productId} 200.data.stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "get /api/v2/me/catalog/nearby-suppliers 200.data.items[].deliveryMode":["FLAT", "FREIGHT_QUOTE", "NONE"],
 "get /api/v2/me/catalog/nearby-suppliers 200.data.items[].stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "get /api/v2/me/catalog/nearby-suppliers 200.data.items[].storeStatus":["CLOSED", "OPEN", "UNVERIFIED"],
 "get /api/v2/me/catalog/products/{productId}/offers 200.data.items[].deliveryMode":["FLAT", "FREIGHT_QUOTE", "NONE"],
 "get /api/v2/me/catalog/products/{productId}/offers 200.data.items[].stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "get /api/v2/me/catalog/suppliers 200.data.items[].deliveryMode":["FLAT", "FREIGHT_QUOTE", "NONE"],
 "get /api/v2/me/catalog/suppliers 200.data.items[].stockStatus":["NO_OFFER", "OUT_OF_STOCK", "SUFFICIENT", "UNVERIFIED"],
 "get /api/v2/me/catalog/suppliers 200.data.items[].storeStatus":["CLOSED", "OPEN", "UNVERIFIED"],
 "get /api/v2/me/product-suggestions ?status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "get /api/v2/me/product-suggestions/{id} 200.data.history[].status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "get /api/v2/me/product-suggestions/{id} 200.data.originType":["CUSTOMER", "SUPPLIER", "UNKNOWN"],
 "get /api/v2/me/product-suggestions/{id} 200.data.status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "get /api/v2/media/{mediaId} 200.data.mimeType":["application/pdf", "image/jpeg", "image/png"],
 "get /api/v2/media/{mediaId} ?format":["base64"],
 "get /api/v2/orders ?page":["true"],
 "get /api/v2/orders/{orderId}/refunds ?page":["true"],
 "get /api/v2/suppliers/{supplierId}/availability/{kind} ?page":["true"],
 "get /api/v2/suppliers/{supplierId}/availability/{kind} path:kind":["schedules", "slas"],
 "get /api/v2/suppliers/{supplierId}/master-products ?selectedOnly":["false", "true"],
 "get /api/v2/suppliers/{supplierId}/orders ?page":["true"],
 "get /api/v2/support/cases ?page":["true"],
 "param:PageFlag":["true"],
 "patch /api/v2/admin/availability/{kind}/{id} body.decision":["APPROVED", "REJECTED"],
 "patch /api/v2/admin/availability/{kind}/{id} path:kind":["schedules", "slas"],
 "patch /api/v2/admin/catalog/sourcing/{id} body.status":["DECLINED", "DUPLICATE", "NEW", "SOURCED", "UNDER_REVIEW"],
 "patch /api/v2/admin/home/deals/{id} body.decision":["APPROVED", "REJECTED", "REVOKED"],
 "patch /api/v2/admin/return-policies/{id} body.decision":["APPROVED", "REJECTED", "REVOKED"],
 "patch /api/v2/admin/support/cases/{caseId} body.status":["ASSIGNED", "CLOSED", "IN_PROGRESS", "RESOLVED", "WAITING_CUSTOMER"],
 "patch /api/v2/me/projects/{projectId} body.status":["ACTIVE", "ARCHIVED", "COMPLETED", "ON_HOLD"],
 "post /api/v2/admin/catalog/listings/{listingId}/review body.decision":["APPROVE", "REJECT", "SUSPEND"],
 "post /api/v2/admin/catalog/photos/{imageId}/review body.decision":["APPROVED", "REJECTED"],
 "post /api/v2/admin/catalog/photos/{imageId}/review body.expectedReviewStatus":["APPROVED", "DRAFT"],
 "post /api/v2/admin/finance/cod-commissions/{supplierOrderId}/recognize 200.data.status":["OPEN", "PARTIALLY_OFFSET", "SETTLED", "WRITTEN_OFF"],
 "post /api/v2/admin/finance/cod/{receiptId}/review body.decision":["DISPUTE", "VERIFY"],
 "post /api/v2/admin/finance/payouts/{payoutId}/bank-attest 200.data.bankEvidenceType":["HUMAN_ATTESTATION"],
 "post /api/v2/admin/finance/payouts/{payoutId}/reconcile 200.data.providerStatus":["cancelled", "failed", "pending", "processed", "processing", "queued", "rejected", "reversed"],
 "post /api/v2/admin/finance/refunds/{refundId}/reconcile 200.data.providerStatus":["failed", "pending", "processed"],
 "post /api/v2/admin/finance/settlements/{settlementId}/approve 200.data.bankEvidenceType":["HUMAN_ATTESTED"],
 "post /api/v2/admin/finance/settlements/{settlementId}/approve 200.data.payoutState":["NOT_DISBURSED"],
 "post /api/v2/admin/finance/settlements/{settlementId}/approve 200.data.status":["APPROVED"],
 "post /api/v2/admin/finance/settlements/{settlementId}/cancel 200.data.status":["CANCELLED"],
 "post /api/v2/admin/return-policies body.scope":["CATEGORY", "LISTING", "PLATFORM"],
 "post /api/v2/admin/returns/{returnId}/review 200.data.financialStatus":["NOT_REFUNDED"],
 "post /api/v2/admin/returns/{returnId}/review 200.data.status":["APPROVED", "CANCELLED", "IN_TRANSIT", "RECEIVED", "REJECTED", "REQUESTED", "RESOLVED", "UNDER_REVIEW"],
 "post /api/v2/admin/returns/{returnId}/review body.decision":["APPROVE", "RECOVER_RECEIPT", "REJECT", "REVIEW"],
 "post /api/v2/admin/reviews/{reviewId}/moderate body.decision":["HIDE", "PUBLISH", "REJECT"],
 "post /api/v2/admin/suppliers/{supplierId}/documents/{documentId}/review body.decision":["REJECTED", "VERIFIED"],
 "post /api/v2/admin/suppliers/{supplierId}/review body.decision":["APPROVED", "CHANGES_REQUESTED", "REJECTED", "SUSPENDED", "UNDER_REVIEW"],
 "post /api/v2/admin/support/cases/{caseId}/shipment-disposition body.disposition":["LEAVE_UNDELIVERED", "REPLACE"],
 "post /api/v2/me/devices body.app":["customer", "supplier"],
 "post /api/v2/me/devices body.platform":["android", "ios", "web"],
 "post /api/v2/me/supplier-applications/{supplierId} body.gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED"],
 "post /api/v2/media body.mimeType":["application/pdf", "image/jpeg", "image/png"],
 "post /api/v2/media body.purpose":["CATALOG_IMAGE", "EVIDENCE"],
 "post /api/v2/orders/{orderId}/payments body.paymentMethod":["CARD", "NET_BANKING", "UPI"],
 "post /api/v2/orders/{orderId}/returns body.claimKind":["DAMAGED_OR_WRONG", "STANDARD"],
 "post /api/v2/returns/{returnId}/cancel 200.data.status":["APPROVED", "CANCELLED", "IN_TRANSIT", "RECEIVED", "REJECTED", "REQUESTED", "RESOLVED", "UNDER_REVIEW"],
 "post /api/v2/supplier-applications body.gstRegistration":["COMPOSITION", "EXEMPT", "REGULAR", "UNREGISTERED"],
 "post /api/v2/supplier-applications/{supplierId}/documents body.documentType":["BUSINESS_REGISTRATION", "GST_CERTIFICATE"],
 "post /api/v2/suppliers/{supplierId}/availability/{kind} path:kind":["schedules", "slas"],
 "post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/reject 200.data.codStatus":["NOT_COD", "VOID"],
 "post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/reject 200.data.parentStatus":["CANCELLED", "CLOSED", "CONFIRMED", "FULFILLED", "PARTIALLY_CANCELLED", "PARTIALLY_FULFILLED", "PLACED"],
 "post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/reject 200.data.status":["REJECTED"],
 "post /api/v2/suppliers/{supplierId}/returns/{returnId}/receive 200.data.financialStatus":["NOT_REFUNDED"],
 "post /api/v2/suppliers/{supplierId}/returns/{returnId}/receive 200.data.status":["APPROVED", "CANCELLED", "IN_TRANSIT", "RECEIVED", "REJECTED", "REQUESTED", "RESOLVED", "UNDER_REVIEW"],
 "post /api/v2/suppliers/{supplierId}/shipments/{shipmentId}/dispatch 200.data.status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "post /api/v2/suppliers/{supplierId}/shipments/{shipmentId}/handover body.lines[].rejectionReason":["CUSTOMER_REFUSED", "DAMAGED", "OTHER", "SHORT_DELIVERY", "WRONG_MATERIAL"],
 "post /api/v2/suppliers/{supplierId}/shipments/{shipmentId}/handover body.method":["EXCEPTION", "OTP"],
 "post /api/v2/suppliers/{supplierId}/shipments/{shipmentId}/out-for-delivery 200.data.status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "post /api/v2/suppliers/{supplierId}/shipments/{shipmentId}/pack 200.data.status":["CANCELLED", "DELIVERED", "DISPATCHED", "FAILED", "OUT_FOR_DELIVERY", "PACKED", "PARTIALLY_DELIVERED", "PLANNED", "RETURNED"],
 "put /api/v2/admin/catalog/categories/{categoryId}/specifications/{key} body.valueType":["BOOLEAN", "CHOICE", "DECIMAL", "INTEGER", "TEXT"],
 "Version.environment":["local", "null", "staging"],
 "Version.service":["buildto-v21-api"],
 "Version.status":["ok"],
};
const NULLABLE_EXACT={
 "AddMyAddressData":["gpsAccuracyM", "gpsCapturedAt", "latitude", "longitude"],
 "AddressCatalogCard":["brand", "description", "eta", "familyId", "fromListingId", "fromMinimumQuantity", "fromPackSize", "fromPrice", "fromPriceTaxInclusive", "fromPriceTaxRateBps", "fromUnit", "hsnCode", "imageUrl", "netWeightKg", "optionKey", "optionLabel", "supplierCount"],
 "AddressCatalogCard.eligibleOffers[]":["deliveryFeePaise", "freeAbovePaise", "maxOrderQty", "minimumPaise", "supplierName", "unitPrice"],
 "AddressInput":["latitude", "line2", "longitude"],
 "AdjustStockData":["reason"],
 "AdminAreasPage":["nextCursor"],
 "AdminAreasPage.items[]":["centerLat", "centerLng", "radiusKm"],
 "AdminAuditPage":["nextCursor"],
 "AdminAuditPage.items[]":["actorRole", "actorUserId"],
 "AdminBrandsPage":["nextCursor"],
 "AdminCancelSupplierChildData":["codCollectionDuePaise", "codObligationAmountPaise", "refundAmountPaise", "refundRequestId"],
 "AdminCategoriesPage":["nextCursor"],
 "AdminCategoriesPage.items[]":["imageId", "parentId", "popularOrder"],
 "AdminCitiesPage":["nextCursor"],
 "AdminCodQueuePage":["nextCursor"],
 "AdminCodQueuePage.items[].dispute":["reason", "recordedAt", "reviewerId"],
 "AdminOrderDetailData.payments[]":["verifiedAt"],
 "AdminOrderDetailData.supplierOrders[]":["codCollectionDuePaise", "codObligationAmountPaise"],
 "AdminOrderDetailData.supplierOrders[].shipments[]":["deliveredAt", "handoverMethod"],
 "AdminOrdersPage":["nextCursor"],
 "AdminOverviewData":["financeEvidence"],
 "AdminPhotosPage":["nextCursor"],
 "AdminPhotosPage.items[]":["proposedProduct", "proposedProductId", "uploadedBySupplier", "uploadedBySupplierId", "uploadedByUserId"],
 "AdminProductGalleryData.items[].image":["uploadedBySupplier", "uploadedBySupplierId", "uploadedByUserId"],
 "AdminProductsPage":["nextCursor"],
 "AdminProductsPage.items[]":["brandId", "brandName", "hsnCode"],
 "AdminSuggestionsPage":["nextCursor"],
 "AdminSuggestionsPage.items[]":["assignedAdminId", "assignedSupplierId", "brandText", "categoryId", "customerName", "duplicateOfId", "notes", "originName", "originSupplierId", "originSupplierName", "quantityText", "resolutionNote", "searchContext", "sizeText", "sourcedProductId"],
 "AdminSupplierDetailData":["applicantCorrectionNote", "billingAddress", "contactEmail", "gstin"],
 "AdminSupplierDetailData.documents[]":["reviewNote"],
 "AdminSupplierFinanceData":["ordersNextCursor", "settlementsNextCursor"],
 "AdminSupplierQueuePage":["nextCursor"],
 "AdminSupplierQueuePage.items[]":["gstin"],
 "AdminTeamListEnvelope.data":["nextCursor"],
 "AdminTeamMember":["email", "revokedAt"],
 "AttributeDefinitionAdmin":["choices", "unitLabel"],
 "AttributeDefinitionPublic":["choices", "unitLabel"],
 "AvailabilitySchedule":["effectiveFrom", "reviewedAt", "reviewedByUserId"],
 "AvailabilitySla":["reviewedAt", "reviewedByUserId"],
 "BestSellingAddressChoicePage":["nextCursor"],
 "BestSellingFeedData":["areaId", "nextCursor"],
 "BestSellingItem":["brand", "description", "eta", "familyId", "fromListingId", "fromMinimumQuantity", "fromPackSize", "fromPrice", "fromPriceTaxInclusive", "fromPriceTaxRateBps", "fromUnit", "hsnCode", "imageUrl", "netWeightKg", "optionKey", "optionLabel", "supplierCount"],
 "BestSellingItem.eligibleOffers[]":["deliveryFeePaise", "freeAbovePaise", "maxOrderQty", "minimumPaise", "supplierName", "unitPrice"],
 "CartData":["updatedAt"],
 "CartItem":["maxOrderQty"],
 "CatalogCard":["brand", "description", "familyId", "fromListingId", "fromMinimumQuantity", "fromPackSize", "fromPrice", "fromPriceTaxInclusive", "fromPriceTaxRateBps", "fromUnit", "hsnCode", "imageUrl", "netWeightKg", "optionKey", "optionLabel", "supplierCount"],
 "CategoryDetailData":["imageId", "parentId", "popularOrder"],
 "CategoryImagePreviewData":["dataUrl"],
 "CategoryTreePage":["nextCursor"],
 "CategoryTreePage.items[]":["imageUrl", "parentId", "popularOrder"],
 "CheckSupplierDeliveryData":["freeAbovePaise"],
 "CheckoutBreakdown":["promotionCode", "promotionType", "siteId"],
 "CheckoutBreakdown.items[]":["brandName", "dailyDealId", "hsnCode"],
 "CheckoutBreakdown.suppliers[]":["freeAbovePaise"],
 "CheckoutInput":["promotionCode", "siteId"],
 "ChoicePage":["nextCursor"],
 "CodReceipt":["shipmentId", "verifiedAt"],
 "CommissionPolicy":["rateBps"],
 "ConfirmCheckoutDeliveryData":["revokedAt"],
 "CreateCategoryData":["imageId", "parentId", "popularOrder"],
 "CreateCustomerRfqData":["notes", "projectId", "responseDueAt"],
 "CreateFamilyData":["brandId"],
 "CreateFeaturedData":["areaId", "endsAt", "reviewedAt", "reviewedByUserId", "startsAt"],
 "CreateListingData":["imageUrl", "maxOrderQty", "mrpPaise", "productName", "publishedAt", "supplierName"],
 "CreateProductData":["brandId", "description", "familyId", "hsnCode", "netWeightKg", "optionKey", "optionLabel"],
 "CreatePromotionData":["amountPaise", "capPaise", "globalLimit", "minCartPaise", "perUserLimit", "percentageBps"],
 "CreateWarehouseData":["address"],
 "CustomerInvoicesPage":["nextCursor"],
 "CustomerQuotesData":["nextCursor"],
 "CustomerReturn":["resolutionNote"],
 "CustomerReturn.items[]":["receiptCondition", "receivedQuantity"],
 "CustomerReturnsPage":["nextCursor"],
 "CustomerReturnsPage.items[]":["resolutionNote"],
 "CustomerReturnsPage.items[].items[]":["receiptCondition", "receivedQuantity"],
 "CustomerRfqData":["notes", "projectId", "responseDueAt"],
 "CustomerSuggestion":["brandText", "categoryId", "customerName", "historyNextCursor", "notes", "originName", "originSupplierId", "originSupplierName", "quantityText", "searchContext", "sizeText", "sourcedProductId"],
 "CustomerSuggestionListItem":["brandText", "categoryId", "customerName", "notes", "originName", "originSupplierId", "originSupplierName", "quantityText", "searchContext", "sizeText", "sourcedProductId"],
 "CustomerSuggestionsData":["nextCursor"],
 "CustomerWishlistPage":["nextCursor"],
 "CustomerWishlistPage.items[]":["unitPrice"],
 "DailyDealAdmin":["areaId", "globalQtyLimit", "perCustomerQtyLimit", "reviewedAt", "reviewedByUserId", "revokedAt", "revokedByUserId"],
 "DailyDealAdminListItem":["areaId", "areaLabel", "globalQtyLimit", "perCustomerQtyLimit", "reviewedAt", "reviewedByUserId", "revokedAt", "revokedByUserId"],
 "DailyDealEligibleOffer":["freeAbovePaise"],
 "DailyDealItem":["brand", "customerRemaining", "eta", "familyId", "freeAbovePaise", "globalRemaining", "imageUrl", "netWeightKg", "optionKey", "optionLabel"],
 "DevicePage":["nextCursor"],
 "DisposeRejectedShipmentData":["replacementShipmentId"],
 "EditSiteData":["accessNotes"],
 "FamiliesPage":["nextCursor"],
 "FamiliesPage.items[]":["brandId"],
 "FeaturedItem":["brand", "description", "eta", "familyId", "fromListingId", "fromMinimumQuantity", "fromPackSize", "fromPrice", "fromPriceTaxInclusive", "fromPriceTaxRateBps", "fromUnit", "hsnCode", "imageUrl", "netWeightKg", "optionKey", "optionLabel", "supplierCount"],
 "FeaturedItem.eligibleOffers[]":["deliveryFeePaise", "freeAbovePaise", "maxOrderQty", "minimumPaise", "supplierName", "unitPrice"],
 "FinanceSettlement":["approvedById", "paidAt"],
 "FinanceSupplierChoicesPage":["nextCursor"],
 "FlatDeliveryRate":["freeAbovePaise"],
 "FlatDeliveryRateInput":["freeAbovePaise"],
 "FreightRateInput":["volumeCapacityM3", "weightCapacityKg"],
 "FreightSnapshot":["vehicleClass", "volumeCapacityM3", "volumeM3", "weightCapacityKg", "weightKg"],
 "FulfillmentShipment":["carrierName", "carrierPhoneE164", "deliveredAt", "dispatchedAt", "failureReview", "handoverMethod", "replacementForShipmentId", "scheduledFrom", "scheduledTo", "trackingReference", "vehicleLabel"],
 "FulfillmentShipment.events[]":["fromStatus"],
 "FulfillmentShipment.failureReview":["replacementShipmentId"],
 "FullReturnCreditNote":["returnRequestId", "sourceInvoiceId"],
 "GetAdminSuggestionData":["assignedAdminId", "assignedSupplierId", "brandText", "categoryId", "customerName", "duplicateOfId", "historyNextCursor", "notes", "originName", "originSupplierId", "originSupplierName", "quantityText", "resolutionNote", "searchContext", "sizeText", "sourcedProductId"],
 "GetAdminSuggestionData.history[]":["assignedAdminId", "assignedSupplierId", "duplicateOfId", "sourcedProductId"],
 "GetCheckoutQuoteData":["marketplaceSettings", "placedOrderId"],
 "GetCustomerOrderData":["marketplaceSettings"],
 "GetCustomerOrderData.suppliers[]":["deliveryConfirmationSnapshot", "deliveryWindow", "freightSnapshot", "reviewStatus", "supplierContact", "supplierName"],
 "GetCustomerOrderData.suppliers[].items[]":["returnPolicySnapshot"],
 "GetCustomerOrderData.suppliers[].supplierContact":["name", "phone"],
 "GetSupplierSuggestionData":["brandText", "categoryId", "quantityText", "sizeText"],
 "HandoverReplayData":["failureReview"],
 "HandoverReplayData.failureReview":["replacementShipmentId"],
 "HandoverResultData.failureReview":["replacementShipmentId"],
 "InvitedSupplierRfqsPage":["nextCursor"],
 "InvitedSupplierRfqsPage.items[]":["notes", "projectId", "responseDueAt"],
 "ListAreasPage":["nextCursor"],
 "ListAreasPage.items[]":["centerLat", "centerLng", "radiusKm"],
 "ListAvailabilityData":["nextPage"],
 "ListCitiesPage":["nextCursor"],
 "ListCustomerRfqsPage":["nextCursor"],
 "ListCustomerRfqsPage.items[]":["responseDueAt"],
 "ListFeaturedPage":["nextCursor"],
 "ListFeaturedPage.items[]":["areaId", "areaLabel", "endsAt", "reviewedAt", "reviewedByUserId", "startsAt"],
 "ListMovementsPage":["nextCursor"],
 "ListMovementsPage.items[]":["reason"],
 "ListMyAddressesPage":["nextCursor"],
 "ListMyAddressesPage.items[]":["gpsAccuracyM", "gpsCapturedAt", "latitude", "longitude"],
 "ListOwnMembershipsData":["adminRole", "suppliersNextCursor"],
 "ListPromotionsPage":["nextCursor"],
 "ListPromotionsPage.items[]":["amountPaise", "capPaise", "globalLimit", "minCartPaise", "perUserLimit", "percentageBps"],
 "ListStockPage":["nextCursor"],
 "ListWarehousesPage":["nextCursor"],
 "ListWarehousesPage.items[]":["address"],
 "ListingCreate":["maxOrderQty", "mrpPaise"],
 "MarketplaceSettings":["acceptDeadlineMinutes", "codEnabled", "codLimitPaise", "supportPhone", "supportWhatsapp"],
 "MarketplaceSettingsSnapshot":["codLimitPaise", "supportPhone", "supportWhatsapp"],
 "MasterListingState":["adminLockStatus", "availableQty", "maxOrderQty", "mrpPaise", "readiness"],
 "MasterProductItem":["brand", "brandId", "brandName", "brandSlug", "coverImageId", "coverImageUrl", "description", "familyId", "imageUrl", "myListing", "readiness"],
 "MasterProductsPage":["nextCursor"],
 "MasterReadiness":["availableQty", "nextOpening"],
 "MasterToggleData":["id", "imageUrl", "maxOrderQty", "minOrderQty", "mrpPaise", "myListing", "packSize", "productName", "publishedAt", "sku", "status", "stepQty", "supplierName", "taxInclusive", "taxRateBps", "unitCode", "unitPrice"],
 "MasterToggleInput":["expectedListingId", "expectedVersion", "maxOrderQty", "mrpPaise", "unitCode"],
 "ModeratedReview":["comment"],
 "NotificationItem":["deepLink", "payload", "readAt"],
 "OfferAvailabilityData":["areaId", "deliveryFeePaise", "eta", "etaReason", "freeAbovePaise", "minimumPaise", "nextOpening", "rateId"],
 "OfferMeta":["deliveryFeePaise", "freeAbovePaise", "minimumPaise", "supplierName"],
 "OwnApprovedListingsPage":["nextCursor"],
 "OwnApprovedListingsPage.items[]":["imageUrl", "maxOrderQty", "mrpPaise", "productName", "publishedAt", "supplierName"],
 "OwnSupplierApplicationDetailData":["billingAddress", "gstin", "supplierFeedback"],
 "OwnSupplierApplicationDetailData.documents[]":["reviewNote"],
 "OwnSupplierApplicationsPage":["nextCursor"],
 "OwnSupplierApplicationsPage.items[]":["gstin"],
 "PayoutBeneficiary":["accountHolder", "ifsc", "maskedBankAccount", "providerFundAccountId", "validationId", "verifiedAt"],
 "PayoutTransferStatus":["completedAt", "maskedBankAccount", "providerPayoutId"],
 "PendingListingsPage":["nextCursor"],
 "PendingListingsPage.items[]":["imageUrl", "maxOrderQty", "mrpPaise", "productName", "publishedAt", "supplierName"],
 "PlaceCheckoutOrderData":["marketplaceSettings"],
 "PlaceCheckoutOrderData.suppliers[]":["codCollectionDuePaise", "codObligationAmountPaise", "deliveryConfirmationSnapshot", "freightSnapshot", "reviewStatus", "supplierName"],
 "PlaceCheckoutOrderData.suppliers[].items[]":["returnPolicySnapshot"],
 "PlaceCheckoutOrderData.suppliers[].supplierContact":["name", "phone"],
 "PreviewCheckoutData":["marketplaceSettings"],
 "PriceTier":["effectiveUntil"],
 "ProjectSite":["accessNotes"],
 "ProjectsPage":["nextCursor"],
 "PromotionInput":["amountPaise", "capPaise", "globalLimit", "minCartPaise", "perUserLimit", "percentageBps"],
 "PublicBrandsPage":["nextCursor"],
 "PublicCategoriesPage":["nextCursor"],
 "PublicCategoriesPage.items[]":["imageUrl", "parentId", "popularOrder"],
 "PublicListingsData":["nextCursor"],
 "PublicListingsData.items[]":["imageUrl", "maxOrderQty", "mrpPaise", "productName", "publishedAt", "supplierName", "unitPrice"],
 "PublicOffersPage":["nextCursor"],
 "PublicOffersPage.items[]":["imageUrl", "maxOrderQty", "mrpPaise", "productName", "publishedAt", "supplierName", "unitPrice"],
 "PublicReturnPolicyData":["policy"],
 "PublicSupplierReview":["comment"],
 "PublicSuppliersPage":["nextCursor"],
 "PublicSupportContactData":["supportPhone", "supportWhatsapp"],
 "PublicUnitsPage":["nextCursor"],
 "QuoteLine":["listingId"],
 "RazorpayPayment":["providerOrderId"],
 "RefundCandidatesPage":["nextCursor"],
 "ReturnPolicyListItem":["category", "categoryId", "effectiveFrom", "listing", "listingId", "platformVersion", "platformVersionId", "reviewBlockReason", "reviewedAt", "reviewedByUserId", "revokedAt", "revokedByUserId", "windowDays"],
 "ReturnPolicySnapshot":["effectiveFrom", "platformVersionId", "windowDays"],
 "ReturnPolicyVersionData":["categoryId", "effectiveFrom", "listingId", "platformVersionId", "reviewedAt", "reviewedByUserId", "revokedAt", "revokedByUserId", "windowDays"],
 "ReturnTerms":["policy"],
 "ReviewListingData":["imageUrl", "maxOrderQty", "mrpPaise", "productName", "publishedAt", "supplierName"],
 "ReviewSuggestionData":["assignedAdminId", "assignedSupplierId", "brandText", "categoryId", "customerName", "duplicateOfId", "historyNextCursor", "notes", "originName", "originSupplierId", "originSupplierName", "quantityText", "resolutionNote", "searchContext", "sizeText", "sourcedProductId"],
 "ReviewSuggestionData.history[]":["assignedAdminId", "assignedSupplierId", "duplicateOfId", "sourcedProductId"],
 "ReviewSupplierDocumentData":["reviewNote"],
 "RfqCreateInput":["projectId"],
 "RfqItem":["productId"],
 "ShipmentReview":["replacement", "replacementShipmentId", "warehouseId"],
 "ShipmentReview.replacement":["warehouseName"],
 "StartPaymentData":["providerOrderId"],
 "SubmitSupplierApplicationData":["gstin"],
 "SubmitSupplierQuoteData":["acceptedAt", "deliveryTerms", "freightSnapshot", "validUntil"],
 "SupplierCoverageRate":["freeAbovePaise", "vehicleClass", "volumeCapacityM3", "weightCapacityKg"],
 "SupplierMissingProductInput":["brandText", "categoryId", "note", "notes", "quantityText", "searchContext", "sizeText"],
 "SupplierOrderSummary":["acceptBy", "acceptanceBlockReason", "customerContact", "deliveryWindow", "siteAccessNotes"],
 "SupplierOrderSummary.customerContact":["city", "instructions", "line1", "line2", "locality", "name", "phone", "postalCode"],
 "SupplierOrderSummary.items[]":["dailyDealId", "returnPolicySnapshot", "returnPolicyVersionId"],
 "SupplierQuote":["acceptedAt", "deliveryTerms", "freightSnapshot", "validUntil"],
 "SupplierQuoteInput.lines[]":["listingId"],
 "SupplierStatementData":["codCommissionReceivablesNextCursor", "settlementsNextCursor"],
 "SupplierSuggestionsPage":["nextCursor"],
 "SupplierSuggestionsPage.items[]":["brandText", "categoryId", "quantityText", "sizeText"],
 "SupportCaseDetail":["orderId", "previousCursor", "resolvedAt", "shipmentReview"],
 "SupportCasePage":["nextCursor"],
 "SupportCaseSummary":["orderId", "resolvedAt"],
 "TransferStockData":["reason"],
 "UploadMediaData":["sha256"],
 "Version":["commit", "commitShort", "environment"],
 "VerifiedRefundRequest":["approvalAt", "providerCompletedAt", "providerRefundId", "returnRequestId", "supplierOrderId"],
 "WarehouseCreate":["address"],
 "get /api/v2/admin/availability-review/{kind} 200.data":["nextCursor"],
 "get /api/v2/admin/catalog/listings 200.data":["nextCursor"],
 "get /api/v2/admin/catalog/listings 200.data.items[]":["approvalBlockReason", "imageUrl", "maxOrderQty", "mrpPaise", "productName", "publishedAt", "supplierName"],
 "get /api/v2/admin/finance/journals/{journalId} 200.data":["postedAt"],
 "get /api/v2/admin/finance/journals/{journalId} 200.data.lines[]":["memo"],
 "get /api/v2/admin/finance/payouts 200.data":["nextCursor"],
 "get /api/v2/admin/finance/payouts-reconciliation 200.data":["nextCursor"],
 "get /api/v2/admin/finance/payouts-reconciliation 200.data.payouts[]":["providerPayoutId"],
 "get /api/v2/admin/finance/suppliers/{supplierId}/beneficiaries 200.data":["nextCursor"],
 "get /api/v2/admin/home/deals 200.data":["nextCursor"],
 "get /api/v2/admin/return-policies 200.data":["nextCursor", "nextPage"],
 "get /api/v2/admin/reviews 200.data":["nextCursor"],
 "get /api/v2/catalog/products 200.data":["nextCursor"],
 "get /api/v2/catalog/products/{productId} 200.data":["brand", "description", "familyId", "fromListingId", "fromMinimumQuantity", "fromPackSize", "fromPrice", "fromPriceTaxInclusive", "fromPriceTaxRateBps", "fromUnit", "hsnCode", "imageUrl", "netWeightKg", "optionKey", "optionLabel", "supplierCount"],
 "get /api/v2/catalog/products/{productId} 200.data.attributeDefinitions[]":["choices", "unitLabel"],
 "get /api/v2/catalog/products/{productId}/options 200.data":["nextCursor"],
 "get /api/v2/catalog/products/{productId}/similar 200.data":["nextCursor"],
 "get /api/v2/me/catalog/nearby-suppliers 200.data":["nextCursor"],
 "get /api/v2/me/catalog/nearby-suppliers 200.data.items[]":["distanceKm", "eta", "freeAbovePaise", "nextOpening"],
 "get /api/v2/me/catalog/products 200.data":["nextCursor"],
 "get /api/v2/me/catalog/products/{productId}/offers 200.data":["nextCursor"],
 "get /api/v2/me/catalog/products/{productId}/offers 200.data.items[]":["deliveryFeePaise", "freeAbovePaise", "maxOrderQty", "minimumPaise", "supplierName", "unitPrice"],
 "get /api/v2/me/catalog/products/{productId}/options 200.data":["nextCursor"],
 "get /api/v2/me/catalog/products/{productId}/similar 200.data":["nextCursor"],
 "get /api/v2/me/catalog/suppliers 200.data":["nextCursor"],
 "get /api/v2/me/catalog/suppliers 200.data.items[]":["distanceKm", "eta", "freeAbovePaise", "nextOpening"],
 "get /api/v2/me/home/deals 200.data":["areaId", "nextCursor"],
 "get /api/v2/me/home/featured 200.data":["nextCursor"],
 "get /api/v2/me/notifications 200.data":["nextCursor"],
 "get /api/v2/me/product-suggestions/{id} 200.data":["brandText", "categoryId", "customerName", "historyNextCursor", "notes", "originName", "originSupplierId", "originSupplierName", "quantityText", "searchContext", "sizeText", "sourcedProductId"],
 "get /api/v2/me/sites 200.data":["nextCursor"],
 "get /api/v2/me/sites 200.data.items[]":["accessNotes", "addressId", "contactName", "contactPhone"],
 "get /api/v2/orders 200.data":["nextCursor"],
 "get /api/v2/orders/{orderId}/reviews 200.data":["nextCursor"],
 "get /api/v2/suppliers/{supplierId}/checkout-delivery 200.data":["nextCursor"],
 "get /api/v2/suppliers/{supplierId}/checkout-delivery 200.data.items[]":["confirmation"],
 "get /api/v2/suppliers/{supplierId}/checkout-delivery 200.data.items[].location":["city", "locality", "postalCode"],
 "get /api/v2/suppliers/{supplierId}/delivery 200.data":["nextCursor"],
 "get /api/v2/suppliers/{supplierId}/finance/beneficiaries 200.data":["nextCursor"],
 "get /api/v2/suppliers/{supplierId}/finance/payouts 200.data":["nextCursor"],
 "get /api/v2/suppliers/{supplierId}/orders 200.data":["nextCursor"],
 "get /api/v2/suppliers/{supplierId}/reviews 200.data":["nextCursor"],
 "get /api/v2/suppliers/{supplierId}/reviews/manage 200.data":["nextCursor"],
 "patch /api/v2/admin/catalog/categories/{categoryId} body":["imageId", "parentId", "popularOrder"],
 "patch /api/v2/admin/catalog/products/{productId} body":["description", "hsnCode", "netWeightKg", "optionKey", "optionLabel"],
 "patch /api/v2/admin/catalog/sourcing/{id} body":["assignedSupplierId"],
 "patch /api/v2/admin/delivery/areas/{areaId} body":["centerLat", "centerLng", "radiusKm"],
 "patch /api/v2/admin/home/featured/{id} body":["areaId", "endsAt", "startsAt"],
 "patch /api/v2/me/addresses/{addressId} body":["latitude", "line2", "longitude"],
 "patch /api/v2/me/projects/{projectId} body":["reference"],
 "patch /api/v2/me/sites/{siteId} body":["accessNotes", "contactName", "contactPhone", "projectId"],
 "patch /api/v2/suppliers/{supplierId}/inventory/warehouses/{warehouseId} body":["address"],
 "patch /api/v2/suppliers/{supplierId}/listings/{listingId} body":["maxOrderQty", "mrpPaise"],
 "post /api/v2/admin/catalog/categories body":["parentId"],
 "post /api/v2/admin/catalog/families body":["brandId"],
 "post /api/v2/admin/catalog/products body":["brandId", "description", "familyId", "hsnCode", "netWeightKg", "optionKey", "optionLabel"],
 "post /api/v2/admin/delivery/areas body":["centerLat", "centerLng", "radiusKm"],
 "post /api/v2/admin/home/deals body":["areaId", "globalQtyLimit", "perCustomerQtyLimit"],
 "post /api/v2/admin/home/featured body":["areaId", "endsAt", "startsAt"],
 "post /api/v2/admin/return-policies body":["windowDays"],
 "post /api/v2/me/product-suggestions body":["brandText", "categoryId", "note", "notes", "quantityText", "searchContext", "sizeText"],
 "post /api/v2/me/projects body":["reference"],
 "post /api/v2/me/sites body":["accessNotes", "contactName", "contactPhone", "projectId"],
 "post /api/v2/me/supplier-applications/{supplierId} body":["gstin"],
 "post /api/v2/supplier-applications body":["gstin"],
 "post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/reject 200.data":["codCollectionDuePaise", "codObligationAmountPaise", "refundAmountPaise", "refundRequestId"],
 "put /api/v2/admin/catalog/categories/{categoryId}/specifications/{key} body":["choices", "unitLabel"],
 "put /api/v2/admin/marketplace-settings body":["codLimitPaise", "supportPhone", "supportWhatsapp"],
};
// Nullable nodes that are not an object property (the free-form
// JsonValue schema itself); every other nullable:true must appear
// in NULLABLE_EXACT under its parent object.
const NULLABLE_NON_PROPERTY=[
 "JsonValue",
];
function validateEnumNullableExact(specDoc){
 const loc=specLocations(specDoc);
 assert.deepEqual(loc.enums,ENUM_EXACT,
  'enum set at a location drifted; update the exact pin deliberately');
 assert.deepEqual(loc.nullable,NULLABLE_EXACT,
  'nullable field set drifted; update the exact pin deliberately');
 const propertyNullable=new Set();
 for(const [where,fields] of Object.entries(loc.nullable))
  for(const f of fields)propertyNullable.add(`${where}.${f}`);
 assert.deepEqual(
  loc.nullableNodes.filter(w=>!propertyNullable.has(w)).sort(),
  [...NULLABLE_NON_PROPERTY].sort(),
  'nullable node outside an object property drifted');
 assert.deepEqual(loc.nullableFalse,[],
  'nullable:false is noise that hides a flip; omit it');
 assert.deepEqual(loc.enumNullableMismatch,[],
  'nullable enum must list null, and a null enum value must be nullable');
 return {enums:Object.keys(loc.enums).length,
  nullableObjects:Object.keys(loc.nullable).length,
  nullableNodes:loc.nullableNodes.length};
}
test('enum/nullable: exact set pinned at every location',()=>{
 const counts=validateEnumNullableExact(spec);
 assert.deepEqual(counts,{enums:361,nullableObjects:280,
  nullableNodes:835});
});

// Query/header parameter parity: documented params must be read by
// the route's handler graph (an invented param fails), params the
// registration itself reads must be documented (a dropped param
// fails), required flags are explicit and the required set is exact.
const REQUIRED_PARAMS=[
 "get /api/v2/admin/delivery/areas query:cityId",
 "get /api/v2/admin/home/best-selling query:addressId",
 "get /api/v2/catalog/listings query:productId",
 "get /api/v2/delivery/areas query:cityId",
 "get /api/v2/delivery/suppliers/{supplierId}/eligibility query:addressId",
 "get /api/v2/me/catalog/nearby-suppliers query:addressId",
 "get /api/v2/me/catalog/products query:addressId",
 "get /api/v2/me/catalog/products/{productId}/offers query:addressId",
 "get /api/v2/me/catalog/products/{productId}/options query:addressId",
 "get /api/v2/me/catalog/products/{productId}/similar query:addressId",
 "get /api/v2/me/catalog/suppliers query:addressId",
 "get /api/v2/me/home/best-selling query:addressId",
 "get /api/v2/me/home/deals query:addressId",
 "get /api/v2/me/home/featured query:addressId",
 "get /api/v2/me/offers/{listingId}/availability query:addressId",
 "get /api/v2/me/offers/{listingId}/availability query:quantity",
 "post /api/v2/admin/finance/refunds/requests/{returnId} header:Idempotency-Key",
 "post /api/v2/admin/finance/settlements/drafts header:Idempotency-Key",
 "post /api/v2/admin/finance/settlements/{settlementId}/payout-intent header:Idempotency-Key",
 "post /api/v2/checkouts header:Idempotency-Key",
 "post /api/v2/checkouts/{quoteId}/place header:Idempotency-Key",
 "post /api/v2/me/product-suggestions header:Idempotency-Key",
 "post /api/v2/orders/{orderId}/cod header:Idempotency-Key",
 "post /api/v2/orders/{orderId}/payments header:Idempotency-Key",
 "post /api/v2/orders/{orderId}/returns header:Idempotency-Key",
 "post /api/v2/rfqs header:Idempotency-Key",
 "post /api/v2/rfqs/{rfqId}/quotes/{quoteId}/order header:Idempotency-Key",
 "post /api/v2/suppliers/{supplierId}/inventory/adjustments header:Idempotency-Key",
 "post /api/v2/suppliers/{supplierId}/inventory/transfers header:Idempotency-Key",
 "post /api/v2/suppliers/{supplierId}/listings header:Idempotency-Key",
 "post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/cod header:Idempotency-Key",
 "post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/shipments header:Idempotency-Key",
 "post /api/v2/suppliers/{supplierId}/rfqs/{rfqId}/quotes header:Idempotency-Key",
 "post /api/v2/suppliers/{supplierId}/sourcing header:Idempotency-Key",
 "post /api/v2/support/cases header:Idempotency-Key",
 "post /api/v2/webhooks/razorpay header:x-razorpay-event-id",
 "post /api/v2/webhooks/razorpay header:x-razorpay-signature",
];
const PARAM_NOT_DERIVED=[
 // Exact empty today: every documented query/header parameter is
 // derived from its route's handler graph.
];
function validateParameters(specDoc){
 const idx=sharedIndex();
 const routes=new Map(terminalRoutes(extractRoutes())
  .map(r=>[`${r.method} ${r.path}`,r]));
 const required=[],notDerived=[],failures=[];
 let documented=0;
 const queryNames=text=>{
  const names=new Set();
  for(const m of text.matchAll(/req\.query\.([A-Za-z_$][\w$]*)/g))
   names.add('query:'+m[1]);
  for(const m of text.matchAll(/\{([^{}]*)\}\s*=\s*req\.query/g))
   for(const part of m[1].split(',')){
    const name=part.trim().split(/[:=]/)[0].trim();
    if(/^[A-Za-z_$][\w$]*$/.test(name))names.add('query:'+name);
   }
  return names;
 };
 const headerNames=text=>{
  const names=new Set();
  for(const m of text.matchAll(
   /req\.(?:header|get)\(['"]([^'"]+)['"]\)/g))
   names.add('header:'+m[1].toLowerCase());
  for(const m of text.matchAll(/req\.headers\[['"]([^'"]+)['"]\]/g))
   names.add('header:'+m[1].toLowerCase());
  // Transport headers are the media type / auth scheme, documented
  // as content/security, not as parameters.
  names.delete('header:content-type');
  names.delete('header:authorization');
  return names;
 };
 for(const [path,methods] of Object.entries(specDoc.paths))
  for(const [method,op] of Object.entries(methods)){
   if(!op||typeof op!=='object')continue;
   const key=`${method} ${path}`;
   const route=routes.get(key);
   assert.ok(route,`spec operation has no handler route: ${key}`);
   const refs=(op.parameters||[]).filter(p=>p.$ref)
    .map(p=>p.$ref.split('/').pop());
   assert.ok(refs.length===0||
    refs.join(',')==='Cursor,Limit,PageFlag',
    `${key} pagination parameter refs drifted: ${refs}`);
   const doc=new Map();
   for(const par of op.parameters||[]){
    const resolved=par.$ref
     ?specDoc.components.parameters[par.$ref.split('/').pop()]:par;
    assert.equal(typeof resolved.required,'boolean',
     `${key} parameter ${resolved.name} must state required explicitly`);
    if(resolved.in==='path')
     assert.equal(resolved.required,true,
      `${key} path parameter ${resolved.name} must be required`);
    else{
     documented++;
     doc.set(resolved.in==='header'
      ?`header:${resolved.name.toLowerCase()}`
      :`${resolved.in}:${resolved.name}`,resolved);
     if(resolved.required)
      required.push(`${key} ${resolved.in}:${resolved.name}`);
    }
   }
   const bodies=routeGraph(idx,route);
   const graphDerived=new Set();
   for(const b of bodies){
    queryNames(b.text).forEach(n=>graphDerived.add(n));
    headerNames(b.text).forEach(n=>graphDerived.add(n));
    if(/parsePageQuery\(/.test(b.text)){
     graphDerived.add('query:cursor');graphDerived.add('query:limit');
     graphDerived.add('query:page');
    }
   }
   for(const name of doc.keys())
    if(!graphDerived.has(name))notDerived.push(`${key} ${name}`);
   // Params the registration itself reads must be documented.
   const callDerived=new Set([...queryNames(route.call),
    ...headerNames(route.call)]);
   if(/\blistQuery\(req\)/.test(route.call)){
    const src=idx.files[route.file]||'';
    const at=src.indexOf('const listQuery=');
    assert.ok(at>=0,`${key} listQuery not defined in ${route.file}`);
    queryNames(src.slice(at,at+600)).forEach(n=>callDerived.add(n));
   }
   if(/\bidem\(req\)/.test(route.call)||
      route.call.includes("'Idempotency-Key'"))
    callDerived.add('header:idempotency-key');
   if(/req\.query\)/.test(route.call)&&
      bodies.some(b=>/parsePageQuery\(/.test(b.text))){
    callDerived.add('query:cursor');callDerived.add('query:limit');
    callDerived.add('query:page');
   }
   for(const name of callDerived)
    if(!doc.has(name))
     failures.push(`${key} handler reads ${name} but spec `+
      'does not document it');
  }
 assert.deepEqual(failures,[],'undocumented parameters read by handlers');
 assert.deepEqual(required.sort(),[...REQUIRED_PARAMS].sort(),
  'required query/header parameter set drifted');
 assert.deepEqual(notDerived.sort(),[...PARAM_NOT_DERIVED].sort(),
  'documented parameters not derived from handler graph drifted; '+
  'derive them or pin the entry deliberately');
 return {documented,required:required.length};
}
test('parameters: query/header parity with handler source',()=>{
 validateParameters(spec);
});

// Nested response recursion: every object inside response data
// (items, nested DTOs, snapshot objects) must equal an object shape
// reachable from its own route, or the exact pinned shape below
// where the handler builds it by spread/select-transform/snapshot
// JSON that no literal in the graph spells out. The pin list is
// exact: a new underivable nested object fails instead of joining
// silently, and renaming a pinned field fails against the pin.
const NESTED_RESPONSE_PIN={
 "AddressSnapshot":["city", "cityId", "instructions", "latitude", "line1", "line2", "locality", "longitude", "phoneE164", "postalCode", "recipientName", "siteAccessNotes", "stateCode"],
 "AdminPhotosPage.items[]":["attached", "canApprove", "canReject", "categoryCovers", "categoryCoversTruncated", "createdAt", "decodable", "galleryEntries", "galleryEntriesTruncated", "id", "proposedProduct", "proposedProductId", "reviewStatus", "source", "uploadedBySupplier", "uploadedBySupplierId", "uploadedByUserId"],
 "AdminProductGalleryData.items[]":["createdAt", "decodable", "image", "imageId", "legacySupplierPhoto", "position", "source"],
 "AdminProductGalleryData.items[].image":["reviewStatus", "uploadedBySupplier", "uploadedBySupplierId", "uploadedByUserId"],
 "AdminProductGalleryData.items[].image.uploadedBySupplier":["displayName"],
 "AdminSuggestionsPage.items[]":["assignedAdminId", "assignedSupplierId", "brandText", "categoryId", "createdAt", "customerId", "customerName", "duplicateOfId", "id", "lastActorId", "materialName", "notes", "originName", "originSupplierId", "originSupplierName", "originType", "publicNumber", "quantityText", "resolutionNote", "searchContext", "sizeText", "sourcedProductId", "status", "updatedAt", "version"],
 "AttributeDefinitionAdmin":["active", "categoryId", "choices", "displayOrder", "key", "label", "required", "unitLabel", "valueType"],
 "AttributeDefinitionPublic":["choices", "key", "label", "required", "unitLabel", "valueType"],
 "BestSellingItem":["availabilityScope", "brand", "canAdd", "category", "code", "deliveredOrderCount", "description", "eligibleOffers", "eta", "familyId", "fromListingId", "fromMinimumQuantity", "fromPackSize", "fromPrice", "fromPriceTaxInclusive", "fromPriceTaxRateBps", "fromUnit", "hsnCode", "id", "imageUrl", "images", "imagesTruncated", "latestDeliveryAt", "name", "netWeightKg", "offerCount", "offersTruncated", "optionCount", "optionKey", "optionLabel", "priceStatus", "requiresAddress", "requiresDeliveryConfirmation", "requiresOfferSelection", "serviceability", "specification", "stockStatus", "storeStatus", "supplierCount"],
 "BillingAddress":["city", "line1", "line2", "pinCode", "state"],
 "CancelReviewedReplacementData.lines[]":["orderItemId", "segregatedQty", "sellableQty"],
 "CheckSupplierDeliveryData":["areaId", "freeAbovePaise", "message", "minimumOrderPaise", "previewOnly", "reason", "serviceable", "standardDeliveryFeePaise"],
 "CheckoutBreakdown":["addressId", "addressSnapshot", "cartVersion", "commissionPolicyVersion", "commissionRateBps", "deliveryBeforePromotionPaise", "deliveryConfirmationRequired", "deliveryPaise", "discountPaise", "items", "promotionAmountPaise", "promotionCode", "promotionType", "siteId", "subtotalPaise", "suppliers", "taxPaise", "totalPaise"],
 "CheckoutBreakdown.items[]":["brandName", "cessPaise", "cgstPaise", "dailyDealId", "discountPaise", "hsnCode", "igstPaise", "lineTotalPaise", "listingId", "listingVersion", "packSize", "productName", "quantity", "returnTerms", "sgstPaise", "sku", "supplierId", "taxInclusive", "taxPaise", "taxRateBps", "taxablePaise", "unitCode", "unitPrice", "utgstPaise"],
 "CheckoutBreakdown.suppliers[]":["areaId", "deliveryPaise", "discountPaise", "freeAbovePaise", "minimumPaise", "rateId", "subtotalPaise", "supplierId", "taxPaise", "totalPaise"],
 "CustomerReturnsPage.items[]":["claimKind", "createdAt", "customerId", "evidenceMediaIds", "financialStatus", "id", "items", "reason", "resolutionNote", "status", "supplierOrderId", "updatedAt"],
 "CustomerReturnsPage.items[].items[]":["orderItemId", "quantity", "receiptCondition", "receivedQuantity"],
 "CustomerSuggestion.history[]":["createdAt", "status"],
 "get /api/v2/me/product-suggestions/{id} 200.data.history[]":["createdAt", "status"],
 "CustomerSuggestionListItem":["brandText", "categoryId", "createdAt", "customerName", "id", "materialName", "notes", "originName", "originSupplierId", "originSupplierName", "originType", "publicNumber", "quantityText", "searchContext", "sizeText", "sourcedProductId", "status", "updatedAt"],
 "DeliveryConfirmationSnapshot":["confirmedAt", "deliveryFrom", "deliveryUntil", "id"],
 "FeaturedItem":["availabilityScope", "brand", "canAdd", "category", "code", "description", "displayOrder", "eligibleOffers", "eta", "familyId", "fromListingId", "fromMinimumQuantity", "fromPackSize", "fromPrice", "fromPriceTaxInclusive", "fromPriceTaxRateBps", "fromUnit", "hsnCode", "id", "imageUrl", "images", "imagesTruncated", "name", "netWeightKg", "offerCount", "offersTruncated", "optionCount", "optionKey", "optionLabel", "placementId", "priceStatus", "requiresAddress", "requiresDeliveryConfirmation", "requiresOfferSelection", "serviceability", "specification", "stockStatus", "storeStatus", "supplierCount"],
 "FreightSnapshot":["amountPaise", "baseFeePaise", "bracketIds", "distanceEvidence", "distanceSource", "handlingFeePaise", "perCubicMetreKmPaise", "perKmPaise", "perTonneKmPaise", "rateId", "roadDistanceKm", "trips", "vehicleClass", "version", "volumeCapacityM3", "volumeM3", "weightCapacityKg", "weightKg"],
 "FulfillmentShipment.events[].rejectedLines[]":["orderItemId", "reason", "rejectedQty"],
 "ListCustomerRfqsPage.items[]":["createdAt", "id", "items", "notes", "projectId", "publicNumber", "responseDueAt", "siteSnapshot", "status"],
 "ListCustomerRfqsPage.items[].items[]":["description", "id", "productId", "quantity", "specification", "unitCode"],
 "ListMyAddressesPage.items[]":["cityId", "cityName", "createdAt", "gpsAccuracyM", "gpsCapturedAt", "gpsConsent", "id", "isDefault", "label", "latitude", "line1", "line2", "locality", "longitude", "phoneE164", "postalCode", "recipientName", "stateCode"],
 "ListStockPage.items[]":["availableQty", "id", "listingId", "onHandQty", "reservedQty", "updatedAt", "version", "warehouseId"],
 "MasterProductItem":["active", "allowedUnitCodes", "allowedUnitCodesTruncated", "brand", "brandId", "brandName", "brandSlug", "category", "categoryId", "categoryName", "categorySlug", "code", "coverImageId", "coverImageUrl", "defaultTaxRateBps", "description", "familyId", "gstVerified", "hasApprovedPhoto", "hasPhoto", "id", "imageUrl", "myListing", "myListings", "myListingsTruncated", "name", "productActive", "readiness"],
 "PayoutBeneficiary":["accountHolder", "active", "bankValidationApproved", "externalPayoutExecutionOnly", "id", "ifsc", "maskedBankAccount", "providerFundAccountId", "supplierId", "validationId", "verifiedAt"],
 "PayoutTransferStatus":["amountPaise", "bankEvidenceType", "completedAt", "createdAt", "currency", "externalReferenceId", "id", "maskedBankAccount", "payoutExecutionByBuildtoApi", "payoutStatusMeaning", "providerPayoutId", "settlementId", "settlementStatus", "status", "supplierId"],
 "PendingListingsPage.items[]":["active", "id", "imageUrl", "maxOrderQty", "minOrderQty", "mrpPaise", "packSize", "priceTiers", "priceTiersTruncated", "productId", "productName", "publishedAt", "sku", "status", "stepQty", "supplierId", "supplierName", "taxInclusive", "taxRateBps", "unitCode", "unitPrice", "version"],
 "PriceTier":["effectiveFrom", "effectiveUntil", "minQty", "pricePerUnit"],
 "PublicCategoriesPage.items[]":["allowedUnitCodes", "allowedUnitCodesTruncated", "attributeDefinitions", "attributeDefinitionsTruncated", "displayOrder", "id", "imageUrl", "name", "parentId", "popularOrder", "slug"],
 "PublicSupplierReview":["comment", "createdAt", "id", "rating", "status", "supplierId"],
 "RequestStockedRevisionData":["id", "quoteId", "revisionRequested", "rfqId", "status"],
 "ReturnPolicyListItem":["canReview", "category", "categoryId", "conditions", "createdAt", "effectiveFrom", "exchangeAllowed", "exclusions", "id", "listing", "listingId", "platformVersion", "platformVersionId", "returnsAllowed", "reviewBlockReason", "reviewStatus", "reviewedAt", "reviewedByUserId", "revokedAt", "revokedByUserId", "scope", "scopeKey", "supportInstructions", "title", "updatedAt", "version", "windowDays"],
 "ReturnPolicySnapshot":["conditions", "effectiveFrom", "exchangeAllowed", "exclusions", "id", "platformVersionId", "returnsAllowed", "scope", "supportInstructions", "title", "version", "windowDays"],
 "ReturnTerms":["policy", "status"],
 "ShipmentReview":["caseId", "caseNumber", "custody", "disposition", "items", "nextStep", "note", "replacement", "replacementShipmentId", "shipmentId", "warehouseId"],
 "SupplierOrderSummary":["acceptBy", "acceptanceBlockReason", "canAccept", "canReject", "canRejectUnpaid", "codRecordedPaise", "codStatus", "codVerifiedPaise", "createdAt", "customerContact", "deliveryWindow", "id", "items", "placedAt", "purchaseOrderId", "settingsSnapshotState", "siteAccessNotes", "snapshotInvalid", "status", "totalPaise"],
 "TaxInvoice":["buyer", "cessPaise", "cgstPaise", "currency", "financialYear", "id", "igstPaise", "invoiceNumber", "issuedAt", "kind", "lines", "seller", "sgstPaise", "status", "supplierId", "supplierOrderId", "taxPaise", "taxablePaise", "totalPaise", "utgstPaise"],
 "TaxInvoice.buyer":["buyerTaxIdentity", "city", "gstin", "line1", "locality", "phoneE164", "postalCode", "purchaseOrderNumber", "recipientName", "stateCode"],
 "TaxInvoice.lines":["delivery", "items", "policy"],
 "TaxInvoice.lines.delivery":["amountPaise", "classification", "taxPaise"],
 "TaxInvoice.lines.items[]":["cessPaise", "cgstPaise", "discountPaise", "hsn", "igstPaise", "lineTotalPaise", "name", "quantity", "sgstPaise", "sku", "taxPaise", "taxRateBps", "taxablePaise", "unitCode", "unitPrice", "utgstPaise"],
 "TaxInvoice.seller":["address", "gstRegistration", "gstin", "legalName"],
 "TaxInvoice.seller.address":["city", "line1", "locality", "postalCode", "stateCode"],
 "WarehouseAddress":["city", "line1", "locality", "postalCode", "stateCode"],
 "get /api/v2/me/catalog/nearby-suppliers 200.data.items[]":["areaId", "deliveryFeePaise", "deliveryMode", "displayName", "distanceKm", "eta", "freeAbovePaise", "id", "minimumPaise", "nextOpening", "requiresDeliveryConfirmation", "serviceability", "stockStatus", "storeStatus"],
 "get /api/v2/me/catalog/products/{productId}/offers 200.data.items[]":["deliveryFeePaise", "deliveryMode", "freeAbovePaise", "listingId", "listingVersion", "maxOrderQty", "minOrderQty", "minimumPaise", "packSize", "priceTiers", "priceTiersTruncated", "stepQty", "stockStatus", "supplierId", "supplierName", "taxInclusive", "taxRateBps", "unitCode", "unitPrice"],
 "get /api/v2/me/catalog/suppliers 200.data.items[]":["areaId", "deliveryFeePaise", "deliveryMode", "displayName", "distanceKm", "eta", "freeAbovePaise", "id", "minimumPaise", "nextOpening", "requiresDeliveryConfirmation", "serviceability", "stockStatus", "storeStatus"],
 "get /api/v2/me/sites 200.data.items[]":["accessNotes", "active", "addressId", "contactName", "contactPhone", "createdAt", "id", "name", "projectId"],
};
const _literalCache=new Map(),_typeShapeCache=new Map(),
 _objectSetCache=new Map();
function literalObjectSets(file,name,text){
 // Route bodies all share the name '<route>', so the cache key
 // must include the body text itself, not only file:name.
 let hash=0;
 for(let i=0;i<text.length;i++)hash=(hash*31+text.charCodeAt(i))|0;
 const cacheKey=file+':'+name+':'+text.length+':'+hash;
 if(_literalCache.has(cacheKey))return _literalCache.get(cacheKey);
 const sets=[];
 for(let i=0;i<text.length;i++){
  if(text[i]!=='{')continue;
  try{
   const {keys,conditional}=objectKeysAt(text,i);
   const all=[...keys,
    ...conditional.filter(k=>!k.startsWith('...'))];
   if(all.length)sets.push(sorted([...new Set(all)]).join('|'));
  }catch{/* not an object literal */}
 }
 _literalCache.set(cacheKey,sets);return sets;
}
function typeObjectSets(idx,file){
 if(_typeShapeCache.has(file))return _typeShapeCache.get(file);
 const src=idx.files[file]||'',sets=[];
 for(const m of src.matchAll(
  /(?:type\s+\w+\s*=\s*|interface\s+\w+\s*)\{/g)){
  const open=m.index+m[0].length-1;
  let depth=0,end=open;
  for(let j=open;j<src.length;j++){
   if(src[j]==='{')depth++;
   else if(src[j]==='}'){depth--;if(!depth){end=j;break;}}
  }
  const fields=[];let d=0,cur='';
  const flush=()=>{
   const f=cur.trim().match(/^([A-Za-z_$][\w$]*)\??:/);
   if(f)fields.push(f[1]);cur='';
  };
  for(const ch of src.slice(open+1,end)){
   if('{[(<'.includes(ch))d++;
   if('}])>'.includes(ch))d--;
   if((ch===';'||ch===',')&&d===0)flush();else cur+=ch;
  }
  flush();
  if(fields.length)sets.push(sorted([...new Set(fields)]).join('|'));
 }
 _typeShapeCache.set(file,sets);return sets;
}
function validateResponseNested(specDoc){
 const idx=sharedIndex();
 const routes=new Map(terminalRoutes(extractRoutes())
  .map(r=>[`${r.method} ${r.path}`,r]));
 let total=0,derived=0,pinned=0;const failures=[];
 for(const [path,methods] of Object.entries(specDoc.paths))
  for(const [method,op] of Object.entries(methods)){
   if(!op||typeof op!=='object'||!op.responses)continue;
   const key=`${method} ${path}`;
   const route=routes.get(key);
   assert.ok(route,`spec operation has no handler route: ${key}`);
   const bodies=routeGraph(idx,route);
   const candidates=new Set();
   for(const b of bodies){
    let hash=0;
    for(let i=0;i<b.text.length;i++)
     hash=(hash*31+b.text.charCodeAt(i))|0;
    const cacheKey=b.file+':'+b.name+':'+b.text.length+':'+hash;
    if(!_objectSetCache.has(cacheKey))
     _objectSetCache.set(cacheKey,
      objectSetsIn(idx,b.file,b.text)
       .map(s=>sorted([...new Set(s.keys)]).join('|')));
    _objectSetCache.get(cacheKey).forEach(k=>candidates.add(k));
    literalObjectSets(b.file,b.name,b.text)
     .forEach(k=>candidates.add(k));
    typeObjectSets(idx,b.file).forEach(k=>candidates.add(k));
   }
   for(const [code,resp] of Object.entries(op.responses)){
    if(!code.startsWith('2'))continue;
    const media=resp.content?.['application/json'];
    if(!media)continue; // binary routes classified in DTO gate
    const root=media.schema.$ref
     ?specDoc.components.schemas[media.schema.$ref.split('/').pop()]
     :media.schema;
    const data=root.properties?.data;
    if(!data)continue;
    const walk=(node,where,stack)=>{
     if(!node||typeof node!=='object')return;
     if(node.$ref){
      const name=node.$ref.split('/').pop();
      if(stack.has(name))return;
      const ns=new Set(stack);ns.add(name);
      return walk(specDoc.components.schemas[name],name,ns);
     }
     if(node.type==='object'&&node.properties&&
        Object.keys(node.properties).length){
      total++;
      const props=sorted(Object.keys(node.properties));
      if(candidates.has(props.join('|')))derived++;
      else if(NESTED_RESPONSE_PIN[where]&&
       NESTED_RESPONSE_PIN[where].join('|')===props.join('|'))pinned++;
      else failures.push(`${key} ${code} ${where} [${props}] `+
       'matches no object reachable from its route and is not '+
       'an exact pinned nested shape');
     }
     for(const [k,v] of Object.entries(node.properties||{}))
      walk(v,`${where}.${k}`,stack);
     if(node.items)walk(node.items,`${where}[]`,stack);
     for(const k of ['oneOf','anyOf','allOf'])
      (node[k]||[]).forEach((v,i)=>
       walk(v,`${where}.${k}[${i}]`,stack));
     if(node.additionalProperties&&
        typeof node.additionalProperties==='object')
      walk(node.additionalProperties,`${where}.*`,stack);
    };
    walk(data,`${key} ${code}.data`,new Set());
   }
  }
 assert.deepEqual(failures,[],
  'nested response objects drifted from their own route handlers');
 return {total,derived,pinned};
}
test('nested response objects derive or match exact pin',()=>{
 const counts=validateResponseNested(spec);
 assert.deepEqual(counts,{total:698,
  derived:592,pinned:106});
});

test('negative round 8: swaps, nested and nullable flips fail',()=>{
 const clone=()=>structuredClone(spec);
 // Enum swap between two fields in one DTO: each set still exists
 // somewhere in the handlers, but not at that location.
 let mutated=clone();
 const tax=mutated.components.schemas.TaxInvoice.properties;
 [tax.kind.enum,tax.status.enum]=[tax.status.enum,tax.kind.enum];
 assert.throws(()=>validateEnumNullableExact(mutated),
  /enum set at a location drifted/);
 // Enum swap between query parameters on different routes.
 mutated=clone();
 const paramEnum=(doc,path,name)=>doc.paths[path].get.parameters
  .find(p=>p.name===name).schema;
 const a=paramEnum(mutated,'/api/v2/admin/suppliers','status');
 const b=paramEnum(mutated,'/api/v2/admin/catalog/sourcing','status');
 [a.enum,b.enum]=[b.enum,a.enum];
 assert.throws(()=>validateEnumNullableExact(mutated),
  /enum set at a location drifted/);
 // Array-items enum replaced with another existing set.
 mutated=clone();
 const itemsEnum=mutated.components.schemas.OwnSupplierApplicationDetailData
  .properties.requiredDocuments.items;
 itemsEnum.enum=['APPROVED','INVENTED'];
 assert.throws(()=>validateEnums(mutated),/enums drifted/);
 assert.throws(()=>validateEnumNullableExact(mutated),
  /enum set at a location drifted/);
 // Nullable flip on a DTO field, and nullable added where absent.
 mutated=clone();
 delete mutated.components.schemas.CatalogCard.properties
  .description.nullable;
 assert.throws(()=>validateEnumNullableExact(mutated),
  /nullable field set drifted/);
 mutated=clone();
 mutated.components.schemas.CatalogCard.properties.name.nullable=true;
 assert.throws(()=>validateEnumNullableExact(mutated),
  /nullable field set drifted/);
 // Nested input rename (required field, optional set unchanged).
 mutated=clone();
 const billing=mutated.paths['/api/v2/me/supplier-applications/{supplierId}']
  .post.requestBody.content['application/json'].schema
  .properties.billingAddress;
 billing.properties.lineX=billing.properties.line1;
 delete billing.properties.line1;
 billing.required=billing.required.map(r=>r==='line1'?'lineX':r);
 assert.throws(()=>validateInputBodies(mutated),
  /input bodies drifted/);
 // Nested component input rename.
 mutated=clone();
 const rfqItem=mutated.components.schemas.RfqCreateInput
  .properties.items.items;
 rfqItem.properties.descriptionX=rfqItem.properties.description;
 delete rfqItem.properties.description;
 rfqItem.required=rfqItem.required
  .map(r=>r==='description'?'descriptionX':r);
 assert.throws(()=>validateInputBodies(mutated),
  /input bodies drifted/);
 // Listing-create field renamed (flat master-catalog schema; the
 // oneOf variants it replaced no longer exist).
 mutated=clone();
 const variant=mutated.components.schemas.ListingCreate;
 variant.properties.skuX=variant.properties.sku;
 delete variant.properties.sku;
 variant.required=variant.required.map(r=>r==='sku'?'skuX':r);
 assert.throws(()=>validateInputBodies(mutated),
  /input bodies drifted/);
 // Body deleted from a route whose handler reads it, body added
 // to a route whose handler does not, and required flipped.
 mutated=clone();
 delete mutated.paths['/api/v2/me/product-suggestions'].post.requestBody;
 assert.throws(()=>validateInputBodies(mutated),
  /input bodies drifted/);
 mutated=clone();
 mutated.paths['/api/v2/catalog/listings'].get.requestBody={
  required:true,content:{'application/json':{schema:{
   type:'object',additionalProperties:false,required:['x'],
   properties:{x:{type:'string'}}}}}};
 assert.throws(()=>validateInputBodies(mutated),
  /input bodies drifted/);
 mutated=clone();
 mutated.paths['/api/v2/media'].post.requestBody.required=false;
 assert.throws(()=>validateInputBodies(mutated),
  /requestBody\.required must be true/);
 // Nested response rename, add and remove.
 mutated=clone();
 const events=mutated.components.schemas.FulfillmentShipment
  .properties.events.items;
 events.properties.fromStatusX=events.properties.fromStatus;
 delete events.properties.fromStatus;
 events.required=events.required
  .map(r=>r==='fromStatus'?'fromStatusX':r);
 assert.throws(()=>validateResponseNested(mutated),
  /nested response objects drifted/);
 mutated=clone();
 mutated.components.schemas.FreightSnapshot.properties.invented=
  {type:'string'};
 assert.throws(()=>validateResponseNested(mutated),
  /nested response objects drifted/);
 mutated=clone();
 delete mutated.components.schemas.FreightSnapshot.properties.trips;
 mutated.components.schemas.FreightSnapshot.required=
  mutated.components.schemas.FreightSnapshot.required
   .filter(r=>r!=='trips');
 assert.throws(()=>validateResponseNested(mutated),
  /nested response objects drifted/);
 // Invented query parameter, dropped documented parameter and
 // required flip.
 mutated=clone();
 mutated.paths['/api/v2/catalog/listings'].get.parameters.push(
  {name:'invented',in:'query',required:false,
   schema:{type:'string'}});
 assert.throws(()=>validateParameters(mutated),
  /not derived from handler graph/);
 mutated=clone();
 const families=mutated.paths['/api/v2/admin/catalog/families'].get;
 families.parameters=families.parameters
  .filter(p=>p.name!=='cursor');
 assert.throws(()=>validateParameters(mutated),
  /undocumented parameters/);
 mutated=clone();
 mutated.paths['/api/v2/rfqs'].post.parameters
  .find(p=>p.name==='Idempotency-Key').required=false;
 assert.throws(()=>validateParameters(mutated),
  /required query\/header parameter set drifted/);
});
