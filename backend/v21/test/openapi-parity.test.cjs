'use strict';
// OpenAPI parity gate (Neo blocker 5): the spec must not drift from the
// handlers. Every operation needs a unique operationId, every 2xx response
// needs a schema (no bare "OK"), and the response/input schemas below must
// match the exact key sets the DTOs return/accept. Fixture keys are copied
// from the handler DTOs named beside each entry; if a DTO gains/loses a
// field, update the spec and this fixture together.
const test=require('node:test');
const assert=require('node:assert/strict');
const spec=require('../openapi.json');
const METHODS=['get','post','put','patch','delete'];
const ops=[];
for(const [path,methods] of Object.entries(spec.paths))
 for(const method of METHODS)
  if(methods[method])ops.push({method,path,op:methods[method]});
const schemas=spec.components.schemas;
const sorted=a=>[...a].sort();

// Exact DTO key sets (all keys always present unless noted optional).
const DTO_KEYS={
 // review-service.ts dto(): public view drops supplierOrderId/customerId.
 PublicSupplierReview:['id','supplierId','rating','comment','status','createdAt'],
 ModeratedReview:['id','supplierOrderId','supplierId','rating','comment','status','createdAt','customerId'],
 // payout-beneficiary-service.ts dto()
 PayoutBeneficiary:['id','supplierId','providerFundAccountId','validationId','maskedBankAccount',
  'accountHolder','ifsc','active','verifiedAt','bankValidationApproved','externalPayoutExecutionOnly'],
 // payout-service.ts dto()
 PayoutTransferStatus:['id','settlementId','supplierId','amountPaise','currency','status',
  'providerPayoutId','externalReferenceId','maskedBankAccount','createdAt','completedAt',
  'settlementStatus','bankEvidenceType','payoutExecutionByBuildtoApi','payoutStatusMeaning'],
 // delivery-admin.ts configureFlatDeliveryFee() return value
 FlatDeliveryRate:['id','supplierId','areaId','active','baseFeePaise','handlingFeePaise',
  'freeAbovePaise','effectiveFrom'],
 // freight.ts configureFreightRate() return value
 FreightRate:['id','vehicleClass','quoteRequired'],
 // delivery-admin.ts listSupplierCoverage() rates[] entries
 SupplierCoverageRate:['id','baseFeePaise','quoteRequired','vehicleClass','perKmPaise',
  'perTonneKmPaise','perCubicMetreKmPaise','weightCapacityKg','volumeCapacityM3',
  'handlingFeePaise','freeAbovePaise'],
 // daily-deals.ts dailyDealFeed() items[]
 DailyDealItem:['id','dailyDealId','listingId','listingVersion','productId','supplierId',
  'supplierName','name','brand','familyId','optionKey','optionLabel','netWeightKg','imageUrl',
  'areaId','rateId','unitCode','packSize','referencePrice','dealPrice','discountPercent',
  'taxInclusive','taxRateBps','minOrderQty','stepQty','maxOrderQty','dealMaxOrderQty',
  'globalRemaining','customerRemaining','supplierMinimumPaise','minimumPaise','deliveryFeePaise',
  'freeAbovePaise','optionCount','offerCount','supplierCount','offersTruncated',
  'requiresOfferSelection','offerMeta','eligibleOffers','startsAt','endsAt','timezone','canAdd',
  'storeStatus','stockStatus','serviceability','deliveryMode','eta','requiresDeliveryConfirmation'],
 DailyDealEligibleOffer:['listingId','supplierId','supplierName','deliveryFeePaise','minimumPaise',
  'freeAbovePaise','listingVersion','unitCode','packSize','minOrderQty','maxOrderQty','stepQty',
  'unitPrice','taxInclusive','taxRateBps','priceTiers','priceTiersTruncated','deliveryMode','stockStatus'],
 // daily-deals.ts dto() (admin create/review) and listDailyDeals() items[]
 DailyDealAdmin:['id','listingId','areaId','saleUnitCode','packSize','taxRateBps','taxInclusive',
  'referencePrice','dealPrice','maxOrderQty','globalQtyLimit','perCustomerQtyLimit','startsAt',
  'endsAt','reviewStatus','reviewedByUserId','reviewedAt','revokedByUserId','revokedAt','updatedAt'],
 // Sibling response DTOs swept with the same rule.
 CodReceipt:['id','supplierOrderId','supplierId','shipmentId','receiptNumber','collectedPaise',
  'currency','status','receivedAt','verifiedAt'],
 RazorpayPayment:['id','orderId','provider','paymentMethod','status','providerOrderId',
  'amountPaise','capturedPaise','currency','keyId','createdAt'],
 VerifiedRefundRequest:['id','orderId','returnRequestId','supplierOrderId','status','provider',
  'currency','amountPaise','providerRefundId','approvalAt','providerCompletedAt',
  'customerBankCredit','createdAt','reason'],
 FullReturnCreditNote:['id','invoiceNumber','financialYear','kind','status','sourceInvoiceId',
  'returnRequestId','currency','taxablePaise','taxPaise','cgstPaise','sgstPaise','utgstPaise',
  'igstPaise','cessPaise','totalPaise','issuedAt'],
 CustomerReturn:['id','supplierOrderId','customerId','reason','claimKind','status','resolutionNote',
  'createdAt','updatedAt','items','evidenceMediaIds','financialStatus'],
 FinanceSettlement:['id','supplierId','settlementKey','periodStart','periodEnd','status','grossPaise',
  'commissionPaise','refundPaise','adjustmentPaise','payablePaise','createdAt','approvedById',
  'paidAt','payoutState','lines','transfers'],
 FulfillmentShipment:['id','shipmentNumber','supplierOrderId','supplierId','warehouseId','status',
  'carrierName','carrierPhoneE164','vehicleLabel','trackingReference','scheduledFrom','scheduledTo',
  'dispatchedAt','deliveredAt','createdAt','handoverMethod','handoverVerified','failureReview',
  'replacementForShipmentId','items','events'],
};
// catalog-listings.ts supplierMasterProducts() items[] and
// toggleMasterProduct() return (listingDTO keys + on).
DTO_KEYS.MasterProductItem=['id','code','name','description','active','familyId',
 'brand','category','categoryId','categoryName','categorySlug','brandId','brandName',
 'brandSlug','imageUrl','coverImageId','coverImageUrl','hasPhoto','hasApprovedPhoto',
 'productActive','defaultTaxRateBps','gstVerified','allowedUnitCodes','myListing'];
DTO_KEYS.MasterListingState=['id','on','unitCode','packSize','minOrderQty','stepQty',
 'maxOrderQty','unitPrice','mrpPaise','taxRateBps','taxInclusive','status','active','version',
 'availableQty','stockStatus','gstVerified','defaultTaxRateBps','adminLockStatus'];
DTO_KEYS.MasterToggleData=['id','productId','supplierId','supplierName','sku','unitCode',
 'packSize','minOrderQty','stepQty','maxOrderQty','unitPrice','mrpPaise','taxRateBps',
 'taxInclusive','status','active','version','productName','imageUrl','publishedAt',
 'priceTiers','priceTiersTruncated','on','myListing','readiness'];
DTO_KEYS.MasterReadiness=['customerVisibleNow','blockers','stockStatus','availableQty',
 'serviceAreaCount','deliveryRateCount','storeStatus','nextOpening','gstVerified',
 'defaultTaxRateBps'];
DTO_KEYS.DailyDealAdminListItem=[...DTO_KEYS.DailyDealAdmin,'listingLabel','areaLabel'];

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

test('DTO schemas match handler key sets exactly (required = always present)',()=>{
 for(const [name,keys] of Object.entries(DTO_KEYS)){
  const schema=schemas[name];
  assert.ok(schema,`missing schema ${name}`);
  assert.deepEqual(sorted(Object.keys(schema.properties||{})),sorted(keys),
   `${name} properties drifted from DTO`);
  assert.deepEqual(sorted(schema.required||[]),sorted(keys),
   `${name} required must list every always-present DTO field`);
  assert.equal(schema.additionalProperties,false,`${name} must forbid extra fields`);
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
 // 288 on PR144; Batch 9 deletes 7 typed supplier-photo ops and adds
 // 3 typed master-catalog/sourcing ops (5 typed 2xx data schemas net
 // -2 after replay pairs), so the merged floor is 286. Generic stays 0.
 const TYPED_FLOOR=286;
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
const fs=require('node:fs');
const pathMod=require('node:path');
const SRC=pathMod.join(__dirname,'..','src');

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
// memberAccess(tx,actor,supplier,'ACTION') is the Batch 9 supplier gate
// (catalog-listings.ts) with the same literal-action contract.
const PERM_RE=/(?:require(?:Admin|Supplier)Permission|memberAccess)\([^)]*?'([A-Z_]+)'/g;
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
 'get /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/cod':['FINANCE_READ'],
 'get /api/v2/suppliers/{supplierId}/orders':['SUPPLIER_READ'],
 'post /api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/reject':['ORDERS_FULFILL'],
 // Batch 9: reviewListing() gates on reviewer()=CATALOG_APPROVE only;
 // extractor also reaches supplier helpers (seller/own) it shares DTO
 // code with, which are not permission gates on this admin route.
 'post /api/v2/admin/catalog/listings/{listingId}/review':['CATALOG_APPROVE'],
 // Customer suggestion submit shares submitSuggestion() with the
 // supplier route; CATALOG_WRITE gate is supplierScope() on the
 // supplier route only, customer route has no supplier permission.
 'post /api/v2/me/product-suggestions':[],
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
test('Batch 9 master catalog: supplier photo routes gone, toggle/list typed',()=>{
 for(const path of Object.keys(spec.paths))
  assert.ok(!path.includes('/product-photos'),`${path} supplier photo route must be removed`);
 const create=schemas.ListingCreate;
 assert.deepEqual(sorted(create.required),['productId','unitCode','unitPrice']);
 for(const forbidden of ['productName','categoryId','imageUrl','description','specification'])
  assert.ok(!(forbidden in create.properties),`ListingCreate must not accept ${forbidden}`);
 assert.ok(!schemas.NewProductListingProposal,'supplier product proposal schema removed');
 const toggle=spec.paths['/api/v2/suppliers/{supplierId}/master-products/{productId}/toggle'].put;
 assert.equal(toggle.requestBody.content['application/json'].schema.$ref,
  '#/components/schemas/MasterToggleInput');
 assert.deepEqual(sorted(schemas.MasterToggleInput.required),['on']);
 assert.deepEqual(sorted(Object.keys(schemas.MasterToggleInput.properties)),
  ['expectedVersion','maxOrderQty','minOrderQty','mrpPaise','on','packSize','stepQty',
   'taxInclusive','taxRateBps','unitCode','unitPrice']);
 const list=spec.paths['/api/v2/suppliers/{supplierId}/master-products'].get;
 assert.deepEqual(sorted(list.parameters.map(x=>x.name)),
  ['categoryId','cursor','limit','search','selectedOnly','supplierId']);
 const sourcing=spec.paths['/api/v2/suppliers/{supplierId}/sourcing'].post;
 assert.equal(sourcing.requestBody.content['application/json'].schema.$ref,
  '#/components/schemas/SupplierMissingProductInput');
 assert.deepEqual(schemas.SupplierMissingProductInput.required,['materialName']);
});

// --- Round 4 (Neo PR144): derive ALL, no sampled DTO/status fixtures. ---
test('every object schema is closed and empty properties are documented',()=>{
 // additionalProperties:true (or a missing key, which means true in
 // OpenAPI) anywhere would let undocumented fields pass as contract.
 // Empty properties are only genuine maps / empty-JSON actions, each
 // carrying a description that says which.
 let objects=0,empty=0;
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
    empty++;
    assert.ok(typeof node.description==='string'&&node.description.length>10,
     `${where} empty properties without a map/empty-body description`);
    assert.ok(node.additionalProperties===false||
     (node.additionalProperties&&typeof node.additionalProperties==='object'),
     `${where} empty properties must be a closed empty body or typed map`);
   }
  }
  for(const [k,v] of Object.entries(node))walk(v,`${where}/${k}`);
 };
 walk(spec,'spec');
 assert.ok(objects>700,`expected every DTO checked, saw ${objects}`);
 assert.ok(empty<=26,`empty-property schemas grew to ${empty}; type the fields`);
});

test('every status-like string field carries its derived enum',()=>{
 // Values derived from Prisma enums / handler literals. The allowlist is
 // exact: free-text fields that only look status-like, each bounded or
 // (Clerk webhook type) deliberately open because unknown event types are
 // accepted-and-ignored by clerk-webhooks.ts.
 const ALLOW=new Set([
  'type@/paths//api/v2/webhooks/clerk/post/requestBody/content/application/json/schema',
  'businessType@/components/schemas/AdminSupplierDetailData',
  'state@/components/schemas/BillingAddress',
  'entityType@/components/schemas/AdminAuditPage/properties/items/items',
  'actorRole@/components/schemas/AdminAuditPage/properties/items/items',
 ]);
 const seen=new Set();
 const walk=(node,where)=>{
  if(!node||typeof node!=='object')return;
  if(Array.isArray(node))return node.forEach((v,i)=>walk(v,`${where}[${i}]`));
  for(const [field,prop] of Object.entries(node.properties||{})){
   if(prop&&prop.type==='string'&&!prop.enum&&
    /(status|state|kind|type|role|priority|mode|method|provider|approval)$/i.test(field)){
    const key=`${field}@${where}`;
    seen.add(key);
    assert.ok(ALLOW.has(key),
     `${where}.${field} is a status-like string without an enum`);
    if(!key.startsWith('type@'))
     assert.ok(prop.maxLength>0,`${key} allowlisted but unbounded`);
   }
  }
  for(const [k,v] of Object.entries(node))walk(v,`${where}/${k}`);
 };
 walk(spec,'');
 assert.deepEqual([...seen].sort(),[...ALLOW].sort(),
  'status-like allowlist drifted; derive the enum or justify the entry');
 for(const {method,path,op} of ops)
  for(const par of op.parameters||[])
   if(['status','kind','reviewStatus'].includes(par.name))
    assert.ok(par.schema?.enum?.length,
     `${method} ${path} ?${par.name} parameter has no enum`);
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

function wrapperStatus(file,name){
 const src=fs.readFileSync(pathMod.join(SRC,file),'utf8');
 const at=src.search(new RegExp(`const ${name}\\s*=`));
 assert.ok(at>=0,`wrapper ${name} not defined in ${file}`);
 let seg=src.slice(at,at+900);
 const cut=seg.search(/\n(app\.|export |const [A-Za-z_$][\w$]*\s*=)/);
 if(cut>0)seg=seg.slice(0,cut);
 if(/res\.status\(created\?201:200\)/.test(seg)){
  const def=/created\s*=\s*(true|false)/.test(seg)&&
   seg.match(/created\s*=\s*(true|false)/)[1]==='true';
  return {createdFlag:true,defaultCreated:def};
 }
 const fixed=seg.match(/res\.status\((2\d\d)\)/);
 if(fixed)return {codes:[fixed[1]]};
 if(/res\.json\(|res\.type\([^)]*\)\.send\(|\.send\(/.test(seg))
  return {codes:['200']};
 assert.fail(`cannot derive status from wrapper ${name} in ${file}: ${seg.slice(0,200)}`);
}
function derivedCodes(r){
 const handler=r.args[r.args.length-1].trim();
 const call=handler.match(/^([A-Za-z_$][\w$]*)\(/);
 if(call&&!['async'].includes(call[1])){
  const w=wrapperStatus(r.file,call[1]);
  if(w.codes)return w.codes;
  const inner=handler.slice(handler.indexOf('(')+1,-1);
  const args=splitArgs(inner);
  const last=args[args.length-1];
  const created=last==='true'?true:last==='false'?false:w.defaultCreated;
  return [created?'201':'200'];
 }
 // Inline handler: every 2xx literal inside res.status(...) is a real
 // success branch (replayed/initializing ternaries included).
 const codes=new Set();
 for(const m of r.call.matchAll(/res\.status\(([^)]*)\)/g))
  for(const n of m[1].matchAll(/\b(2\d\d)\b/g))codes.add(n[1]);
 if(codes.size)return [...codes].sort();
 if(/res\.json\(|res\.send\(|res\.type\([^)]*\)\.send\(/.test(r.call))
  return ['200'];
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
