'use strict';
// OpenAPI parity gate (Neo blocker 5): the spec must not drift from the
// handlers. Every operation needs a unique operationId, every 2xx response
// needs a schema (no bare "OK"), DTO key sets are derived from the handler
// return objects (only the schema->function mapping is named), input
// property sets are derived from handler field lists for every body, and
// enum/empty/status gates are pure functions with negative tests proving
// they fail on a mutated spec/handler instead of falling back.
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
    const ident=rest.match(/^([A-Za-z_$][\w$]*)/);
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
 const files={},funcs={},imports={};
 for(const file of fs.readdirSync(SRC).filter(f=>f.endsWith('.ts'))){
  const src=fs.readFileSync(pathMod.join(SRC,file),'utf8');
  files[file]=src;funcs[file]=Object.create(null);imports[file]=Object.create(null);
  const braceBody=from=>{
   const b=src.indexOf('{',from);if(b<0)return '';
   let depth=0,inq=null,esc=false;
   for(let j=b;j<src.length;j++){
    const ch=src[j];
    if(inq){if(esc)esc=false;else if(ch==='\\')esc=true;else if(ch===inq)inq=null;}
    else if(ch==="'"||ch==='"'||ch==='`')inq=ch;
    else if(ch==='{')depth++;
    else if(ch==='}'){depth--;if(depth===0)return src.slice(b,j+1);}
   }
   return src.slice(b);
  };
  for(const m of src.matchAll(/(?:export\s+)?(?:async\s+)?function\s+([A-Za-z_$][\w$]*)\s*\(/g)){
   let depth=0,j=m.index+m[0].length-1;
   for(;j<src.length;j++){
    if(src[j]==='(')depth++;
    else if(src[j]===')'){depth--;if(depth===0)break;}
   }
   funcs[file][m[1]]=braceBody(j);
  }
  for(const m of src.matchAll(/(?:export\s+)?const\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*(?:async\s*)?\([^)]*\)\s*(?::[^=]+?)?=>\s*\{/g))
   funcs[file][m[1]]=braceBody(m.index+m[0].length-1);
  for(const m of src.matchAll(/import\s*\{([^}]+)\}\s*from\s*'\.\/([\w-]+)'/g))
   for(let part of m[1].split(',')){
    part=part.trim().replace(/^type\s+/,'');if(!part)continue;
    const [orig,alias]=part.includes(' as ')?part.split(' as ').map(x=>x.trim()):[part,part];
    imports[file][alias]=[m[2]+'.ts',orig];
   }
 }
 return {files,funcs,imports};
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
 const routes=extractRoutes();
 const specKeys=new Set(ops.map(({method,path})=>`${method} ${path}`));
 const seen=new Set();
 for(const r of routes){
  if(r.file==='app.ts'&&r.method==='post'&&r.path==='/api/v2/media')continue;
  const path=r.path==='/api/v2/catalog/images/{imageId}'
   ?'/api/v2/catalog/images/{mediaId}':r.path;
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

// Input property sets derived from handler field lists for EVERY
// body (the old gate spot-checked 3 inputs; COD review, checkout,
// cart line, returns, RFQ freight, address GPS and supplier
// resubmit bodies were all missing handler-accepted fields).
function handlerFieldLists(){
 const lists=new Set(),consts={};
 const sources=handlerSources();
 const keyOf=fields=>sorted(fields).join('|');
 for(const src of sources)
  for(const m of src.matchAll(
   /const\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*\[([^\]]*)\]/g)){
   const fields=[...m[2].matchAll(/'([A-Za-z][A-Za-z0-9_]*)'/g)]
    .map(x=>x[1]);
   if(fields.length&&fields.length===
    (m[2].match(/'[^']*'/g)||[]).length){
    (consts[m[1]]=consts[m[1]]||[]).push(fields);
    lists.add(keyOf(fields));
    for(const sp of m[2].matchAll(/\.\.\.([A-Za-z_$][\w$]*)/g))
     for(const base of consts[sp[1]]||[])
      lists.add(keyOf([...base,...fields]));
   }
  }
 for(const src of sources)
  for(const m of src.matchAll(/\[([^\[\]]*)\]/g)){
   const inner=m[1];
   const fields=[...inner.matchAll(/'([A-Za-z][A-Za-z0-9_]*)'/g)]
    .map(x=>x[1]);
   if(fields.length&&fields.length===
    (inner.match(/'[^']*'/g)||[]).length&&
    /^[\s,'A-Za-z0-9_.\-]+$/.test(inner)){
    lists.add(keyOf(fields));
    for(const sp of inner.matchAll(/\.\.\.([A-Za-z_$][\w$]*)/g))
     for(const base of consts[sp[1]]||[])
      lists.add(keyOf([...base,...fields]));
   }
  }
 return lists;
}
const INPUT_ALLOWLIST={
 // Webhook envelopes are parsed by the signature verifiers, not a
 // record() field list.
 'post /api/v2/webhooks/clerk':'webhook envelope',
 'post /api/v2/webhooks/razorpay':'webhook envelope',
 // listingFields() partial mode rejects identity fields from the
 // full create list; the spec is the editable subset.
 'patch /api/v2/suppliers/{supplierId}/listings/{listingId}':
  'editable subset of listingFields',
 // Single-field bodies validated by direct key check, not a list.
 'post /api/v2/orders/{orderId}/payments':'only paymentMethod check',
 'post /api/v2/admin/finance/payouts/{payoutId}/reconcile':
  'only providerPayoutId check',
 // Settings keys const plus expectedVersion/reason command fields.
 'put /api/v2/admin/marketplace-settings':'keys const + command fields',
};
function validateInputBodies(specDoc){
 const lists=handlerFieldLists();
 let checked=0,exact=0;
 const seenAllow=new Set();
 for(const [path,methods] of Object.entries(specDoc.paths))
  for(const [method,op] of Object.entries(methods)){
   const sch=op?.requestBody?.content?.['application/json']?.schema;
   if(!sch)continue;
   const resolved=sch.$ref
    ?specDoc.components.schemas[sch.$ref.split('/').pop()]:sch;
   const props=Object.keys(resolved.properties||{});
   if(!props.length)continue;
   checked++;
   const route=`${method} ${path}`;
   if(lists.has(sorted(props).join('|'))){exact++;continue;}
   assert.ok(INPUT_ALLOWLIST[route],
    `${route} body properties ${sorted(props)} match no handler `+
    'field list; a handler-accepted field is missing or invented');
   seenAllow.add(route);
  }
 assert.deepEqual([...seenAllow].sort(),
  Object.keys(INPUT_ALLOWLIST).sort(),
  'input allowlist drifted; derive the body or justify the entry');
 assert.ok(exact>=85,`input derivation shrank: ${exact}/${checked} exact`);
 return {checked,exact};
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
 const routes=extractRoutes();
 let checked=0;
 for(const r of routes){
  if(r.file==='app.ts'&&r.method==='post'&&r.path==='/api/v2/media')continue;
  const path=r.path==='/api/v2/catalog/images/{imageId}'
   ?'/api/v2/catalog/images/{mediaId}':r.path;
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
  /match no handler field list/);
 mutated=clone();
 mutated.paths['/api/v2/admin/finance/cod/{receiptId}/review']
  .post.requestBody.content['application/json'].schema
  .properties.invented={type:'string'};
 assert.throws(()=>validateInputBodies(mutated),
  /match no handler field list/);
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

// Round 6 (Neo PR144): required/enum/input/media exact, not sampled.
test('required: every schema optional set is exact pinned',()=>{
 const OPTIONAL={
  ListingCreate:['maxOrderQty','minOrderQty','mrpPaise','packSize','sku','stepQty','taxInclusive','taxRateBps'],
  MasterToggleInput:['expectedListingId','expectedVersion','maxOrderQty','minOrderQty','mrpPaise','packSize','stepQty','taxInclusive','taxRateBps','unitCode','unitPrice'],SupplierMissingProductInput:['brandText','categoryId','note','notes','quantityText','searchContext','sizeText'],
  AddressInput:['gpsAccuracyM','gpsCapturedAt','gpsConsent','isDefault','latitude','line2','longitude'],
  FlatDeliveryRateInput:['freeAbovePaise'],WarehouseCreate:['address'],
  RfqCreateInput:['notes','projectId','responseDueAt'],
  SupplierQuoteInput:['deliveryPaise','deliveryTerms','freight','validUntil'],
  PromotionInput:['amountPaise','capPaise','globalLimit','minCartPaise','perUserLimit','percentageBps'],
  CheckoutInput:['dailyDealIds','promotionCode','siteId'],
  FreightRateInput:['perCubicMetreKmPaise','perKmPaise','perTonneKmPaise','volumeCapacityM3','weightCapacityKg'],
  CheckSupplierDeliveryData:['areaId','freeAbovePaise','message','minimumOrderPaise','reason','standardDeliveryFeePaise'],
  RequestStockedRevisionData:['id','quoteId','revisionRequested','rfqId','status'],
  DisposeRejectedShipmentData:['replacementShipmentId'],
  AddressSnapshot:['siteAccessNotes'],BillingAddress:['line2'],
  ShipmentReview:['caseId','caseNumber','custody','disposition','nextStep','note','replacement','replacementShipmentId'],
 };
 const seen={};
 for(const [name,sch] of Object.entries(schemas)){
  const props=Object.keys(sch.properties||{});
  if(!props.length)continue;
  const req=sch.required||[];
  assert.ok(req.every(r=>props.includes(r)),`${name} required not in properties`);
  const optional=sorted(props.filter(p=>!req.includes(p)));
  if(optional.length)seen[name]=optional;
 }
 assert.deepEqual(seen,Object.fromEntries(Object.entries(OPTIONAL)
  .map(([k,v])=>[k,sorted(v)])),
  'optional-field set drifted; derive required from handler, do not sample');
 assert.ok(DTO_SOURCES.length>=25);
});
test('enum: every enum value derives from handler/Prisma source',()=>{
 const prisma=fs.readFileSync(pathMod.join(__dirname,'..','..','prisma','v21','schema.prisma'),'utf8');
 const corpus=handlerSources().join('\n')+'\n'+prisma;
 let fields=0;
 const walk=node=>{
  if(!node||typeof node!=='object')return;
  if(Array.isArray(node))return node.forEach(walk);
  for(const [field,prop] of Object.entries(node.properties||{}))
   if(prop&&Array.isArray(prop.enum)){
    fields++;
    for(const v of prop.enum)
     if(typeof v==='string')
      assert.ok(corpus.includes(`'${v}'`)||corpus.includes(`"${v}"`)||
       new RegExp(`^\\s*${v}\\s*$`,'m').test(prisma),
       `${field} enum value ${v} not derived from handler/Prisma`);
   }
  Object.values(node).forEach(walk);
 };
 walk(spec);
 assert.ok(fields>300,`expected all enum fields checked, saw ${fields}`);
});
test('input exact counts and media route derived, not skipped',()=>{
 const {checked,exact}=validateInputBodies(spec);
 assert.ok(checked>=96);assert.equal(exact,checked-6);
 // app.ts POST /media is only auth+body-limit pre-handler; the real
 // handler in media.ts is derived: record list, purpose enum, 201.
 const media=fs.readFileSync(pathMod.join(SRC,'media.ts'),'utf8');
 assert.ok(media.includes("record(input,['purpose','mimeType','base64'])"));
 assert.ok(media.includes("['EVIDENCE','CATALOG_IMAGE']"));
 assert.ok(media.includes("app.post('/api/v2/media',auth"));
 assert.ok(media.includes('res.status(201)'));
 const op=spec.paths['/api/v2/media'].post;
 assert.deepEqual(Object.keys(op.responses).filter(c=>c.startsWith('2')),['201']);
 const body=op.requestBody.content['application/json'].schema;
 assert.deepEqual(sorted(Object.keys(body.properties)),
  ['base64','mimeType','purpose']);
 assert.deepEqual(sorted(body.required),['base64','mimeType','purpose']);
 assert.deepEqual(sorted(body.properties.purpose.enum),
  ['CATALOG_IMAGE','EVIDENCE']);
});
