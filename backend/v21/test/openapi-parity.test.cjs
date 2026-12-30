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
 'availableQty','stockStatus'];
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
 // Payout intent/reconcile wrap the payout: {payout,replayed[,providerStatus]}.
 const intent=data('post','/api/v2/admin/finance/settlements/{settlementId}/payout-intent','201');
 assert.deepEqual(sorted(intent.required),['payout','replayed']);
 assert.equal(intent.properties.payout.$ref,'#/components/schemas/PayoutTransferStatus');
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
test('status parity: 201 only where the handler creates; both only replay',()=>{
 // Idempotent-create POSTs: first submission 201, replay 200. Every
 // other operation documents exactly the one status its handler sends
 // (route extraction vs spec, 62 spurious both-200/201 removed).
 const REPLAY_BOTH=new Set([
  '/api/v2/suppliers/{supplierId}/listings',
  '/api/v2/suppliers/{supplierId}/inventory/adjustments',
  '/api/v2/suppliers/{supplierId}/inventory/transfers',
  '/api/v2/rfqs','/api/v2/suppliers/{supplierId}/rfqs/{rfqId}/quotes',
  '/api/v2/checkouts','/api/v2/checkouts/{quoteId}/place',
  '/api/v2/orders/{orderId}/payments','/api/v2/orders/{orderId}/cod',
  '/api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/cod',
  '/api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/invoices',
  '/api/v2/suppliers/{supplierId}/orders/{supplierOrderId}/shipments',
  '/api/v2/orders/{orderId}/returns','/api/v2/support/cases',
  '/api/v2/admin/finance/settlements/drafts',
  '/api/v2/suppliers/{supplierId}/returns/{returnId}/credit-note',
  '/api/v2/admin/finance/refunds/requests/{returnId}',
  '/api/v2/admin/finance/suppliers/{supplierId}/beneficiaries',
  '/api/v2/admin/finance/settlements/{settlementId}/payout-intent',
  '/api/v2/me/product-suggestions',
  '/api/v2/suppliers/{supplierId}/sourcing',
  '/api/v2/rfqs/{rfqId}/quotes/{quoteId}/order',
 ]);
 for(const {method,path,op} of ops){
  const codes=Object.keys(op.responses||{}).filter(c=>c.startsWith('2'));
  if(method!=='post')
   assert.ok(!codes.includes('201'),
    `${method} ${path} documents 201 but handler never creates`);
  if(codes.includes('200')&&codes.includes('201'))
   assert.ok(method==='post'&&REPLAY_BOTH.has(path),
    `${method} ${path} documents both 200 and 201 outside replay set`);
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
  '#/components/schemas/MissingProductSuggestionInput');
 assert.deepEqual(schemas.MissingProductSuggestionInput.required,['materialName']);
});
