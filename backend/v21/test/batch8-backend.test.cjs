'use strict';
// Batch 8 backend boundary tests (no database): bare-cap pagination,
// audit whitelist, corrupt-vs-absent settings, integration gate AND,
// revoked assignee + deepLink cap, wildcard escaping, option parity,
// OpenAPI schemas.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const {randomUUID}=require('node:crypto');
const {parsePageQuery,pageResult,cappedResult,escapeLike,containsLiteral,
 keysetWhere}=require('../dist/pagination.js');
const {assertIntegrationTestDatabase,integrationTestDatabaseAllowed}=
 require('../dist/integration-test-gate.js');
const {isValidDeepLink,assertDeepLink,MAX_DEEP_LINK_LENGTH}=
 require('../dist/notification-links.js');
const {featuredAuditState,merchandisingChoices}=require('../dist/featured.js');
const {dailyDealAuditState}=require('../dist/daily-deals.js');
const {returnPolicyAuditState}=require('../dist/return-policy.js');
const {readMarketplaceSettings,getMarketplaceSettings,
 requireMarketplaceSettings}=require('../dist/marketplace-settings.js');
const {getCommissionPolicy,requireCommissionPolicy}=require('../dist/commission-policy.js');
const {adminNotificationHandlers}=require('../dist/admin-notification-handlers.js');
const {notifyUser}=require('../dist/supplier-notification-handlers.js');
const {listCustomerRfqs}=require('../dist/rfq-service.js');
const {Prisma}=require('../../generated/buildto-v21');
const uuid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');

test('cap boundary: 100 rows complete, 101st row is explicit hasMore+cursor',()=>{
 const rows=Array.from({length:101},(_,i)=>({id:uuid(i+1)}));
 const full=pageResult(rows.slice(0,100),100,x=>x);
 assert.equal(full.items.length,100);
 assert.equal(full.nextCursor,null);assert.equal(full.hasMore,false);
 assert.equal(full.truncated,false);
 const over=pageResult(rows,100,x=>x);
 assert.equal(over.items.length,100);
 assert.equal(over.nextCursor,uuid(100));
 assert.equal(over.hasMore,true);assert.equal(over.truncated,true);
 const choice=cappedResult(rows.slice(0,51),50,x=>x);
 assert.equal(choice.items.length,50);assert.equal(choice.truncated,true);
 assert.equal(choice.nextCursor,uuid(50)); // real cursor to page to completeness
 assert.equal(cappedResult(rows.slice(0,50),50,x=>x).truncated,false);
 assert.deepEqual(keysetWhere('createdAt','desc',null),{});
});

test('page query: limit bounds, page flag, cursor shape fail closed',()=>{
 assert.deepEqual(parsePageQuery(undefined,'X',100),{limit:100,cursor:undefined});
 assert.deepEqual(parsePageQuery({page:'true',limit:'1',cursor:uuid(1)},'X',100),
  {limit:1,cursor:uuid(1)});
 for(const q of [{limit:'0'},{limit:'101'},{limit:'abc'},{page:'false'},
  {cursor:''},{cursor:'x'.repeat(201)},{cursor:'a\nb'}])
  assert.throws(()=>parsePageQuery(q,'X',100),undefined,JSON.stringify(q));
});

test('RFQ list defaults to cursor page; 101st RFQ reachable, not dropped',async()=>{
 const mk=n=>({id:uuid(n),publicNumber:'RFQ-'+n,projectId:null,siteSnapshot:null,
  notes:null,status:'OPEN',responseDueAt:null,createdAt:new Date(1700000000000-n*1000),
  updatedAt:new Date(),items:[]});
 const all=Array.from({length:101},(_,i)=>mk(i+1));
 const db={rfq:{
  findFirst:async({where})=>all.find(r=>r.id===where.id)??null,
  findMany:async({where,take})=>{
   let rows=all;
   if(where.OR){const lt=where.OR[0].createdAt.lt;
    rows=all.filter(r=>r.createdAt<lt);}
   return rows.slice(0,take);}}};
 const page1=await listCustomerRfqs(db,uuid(999));
 assert.equal(page1.items.length,100);assert.equal(page1.hasMore,true);
 assert.equal(page1.nextCursor,uuid(100));
 const page2=await listCustomerRfqs(db,uuid(999),{cursor:page1.nextCursor});
 assert.equal(page2.items.length,1);assert.equal(page2.items[0].id,uuid(101));
 assert.equal(page2.nextCursor,null);assert.equal(page2.truncated,false);
 await assert.rejects(listCustomerRfqs(db,uuid(999),{limit:'101'}));
 await assert.rejects(listCustomerRfqs(db,uuid(999),{cursor:uuid(555)}),
  e=>e.status===404);
});

test('wildcard search is literal: % _ and backslash escaped everywhere',async()=>{
 assert.equal(escapeLike('100%'),'100\\%');
 assert.equal(escapeLike('a_b'),'a\\_b');
 assert.equal(escapeLike('a\\b'),'a\\\\b');
 assert.equal(escapeLike('%_\\'),'\\%\\_\\\\');
 assert.deepEqual(containsLiteral('%'),{contains:'\\%',mode:'insensitive'});
 // Featured choices: the contains predicate reaching Prisma is escaped,
 // and a 51st match is an explicit truncated signal.
 let seenWhere;
 const tx={$queryRaw:async()=>[{id:uuid(1)}],
  adminMembership:{findUnique:async()=>({role:'OWNER',active:true,revokedAt:null})},
  product:{findMany:async input=>{seenWhere=input.where;
   return Array.from({length:51},(_,i)=>({id:uuid(i+1),name:'Cement %',code:'C'+i}));}}};
 const db={...tx,$transaction:async work=>work(tx)};
 const out=await merchandisingChoices(db,uuid(9),'products','100%_\\');
 const or=seenWhere.AND[0].AND[1].OR;
 assert.equal(or[0].name.contains,'100\\%\\_\\\\');
 assert.equal(out.items.length,50);assert.equal(out.truncated,true);
 assert.equal(out.hasMore,true);
 for(const file of ['featured.ts','sourcing-service.ts','return-policy.ts']){
  const src=fs.readFileSync(path.join(__dirname,'../src',file),'utf8');
  assert.match(src,/containsLiteral\(search\)/,file);
  assert.ok(!/contains:\{contains:search/.test(src),file+' raw contains remains');
 }
});

test('audit whitelist: featured/daily/return states carry safe fields only',()=>{
 const featured=featuredAuditState({id:uuid(1),productId:uuid(2),areaId:null,
  displayOrder:3,active:true,startsAt:new Date(),endsAt:null,
  reviewedByUserId:uuid(3),reviewedAt:new Date(),secret:'nope'});
 assert.deepEqual(Object.keys(featured).sort(),
  ['active','areaId','displayOrder','endsAt','id','productId','startsAt']);
 assert.ok(!JSON.stringify(featured).includes('nope'));
 const daily=dailyDealAuditState({id:uuid(1),listingId:uuid(2),areaId:null,
  saleUnitCode:'BAG',packSize:new Prisma.Decimal(1),taxRateBps:1800,
  taxInclusive:true,referencePrice:new Prisma.Decimal(100),
  dealPrice:new Prisma.Decimal(90),maxOrderQty:new Prisma.Decimal(10),
  globalQtyLimit:null,perCustomerQtyLimit:null,startsAt:new Date(),
  endsAt:new Date(),reviewStatus:'APPROVED',reviewedByUserId:uuid(3),
  revokedByUserId:uuid(4),secret:'nope'});
 assert.ok(!('reviewedByUserId' in daily)&&!('revokedByUserId' in daily));
 assert.ok(!JSON.stringify(daily).includes('nope'));
 const ret=returnPolicyAuditState({id:uuid(1),scope:'PLATFORM',scopeKey:'PLATFORM',
  categoryId:null,listingId:null,platformVersionId:null,version:2,
  returnsAllowed:true,exchangeAllowed:false,windowDays:7,
  reviewStatus:'APPROVED',effectiveFrom:new Date(),
  title:'secret title',conditions:'secret conditions',
  exclusions:'secret',supportInstructions:'secret',reviewedByUserId:uuid(3)});
 assert.ok(!JSON.stringify(ret).includes('secret'));
 assert.deepEqual(Object.keys(ret).sort(),
  ['categoryId','effectiveFrom','exchangeAllowed','id','listingId',
   'platformVersionId','returnsAllowed','reviewStatus','scope','version','windowDays']);
 for(const file of ['featured.ts','daily-deals.ts','return-policy.ts']){
  const src=fs.readFileSync(path.join(__dirname,'../src',file),'utf8');
  assert.ok(!/beforeState:dto\(|afterState:dto\(/.test(src),file+' raw dto audit');
 }
});

function settingsDb(row){
 return {appSetting:{findUnique:async()=>row},
  adminMembership:{findUnique:async()=>({role:'OWNER',active:true,revokedAt:null})}};
}
test('settings corrupt vs absent: distinct, admin GET never echoes raw',async()=>{
 const absent=await readMarketplaceSettings(settingsDb(null));
 assert.equal(absent.configured,false);assert.equal(absent.corrupt,false);
 assert.equal(absent.version,0);
 await assert.rejects(requireMarketplaceSettings(settingsDb(null)),
  e=>e.code==='MARKETPLACE_SETTINGS_NOT_CONFIGURED'&&e.status===409);
 const corruptRow={version:7,value:{schemaVersion:1,codEnabled:'yes',
  supportPhone:'+919999999999',rawSecret:'do-not-echo'}};
 await assert.rejects(readMarketplaceSettings(settingsDb(corruptRow)),
  e=>e.code==='MARKETPLACE_SETTINGS_INVALID'&&e.status===503);
 const adminView=await getMarketplaceSettings(settingsDb(corruptRow),uuid(1));
 assert.equal(adminView.configured,true);assert.equal(adminView.corrupt,true);
 assert.equal(adminView.version,7);assert.equal(adminView.codEnabled,null);
 assert.ok(!JSON.stringify(adminView).includes('do-not-echo'));
 assert.ok(!JSON.stringify(adminView).includes('9999999999'));
 const absentView=await getMarketplaceSettings(settingsDb(null),uuid(1));
 assert.equal(absentView.configured,false);assert.equal(absentView.corrupt,false);
 // Commission sibling: same distinction.
 const finDb=row=>({appSetting:{findUnique:async()=>row},
  adminMembership:{findUnique:async()=>({role:'FINANCE',active:true,revokedAt:null})}});
 assert.deepEqual(await getCommissionPolicy(finDb(null),uuid(1)),
  {configured:false,corrupt:false,rateBps:null,version:0,basis:'NET_MATERIALS'});
 const corruptCommission=await getCommissionPolicy(
  finDb({version:3,value:{schemaVersion:1,basis:'NET_MATERIALS',rateBps:'x',rawSecret:'no'}}),uuid(1));
 assert.equal(corruptCommission.corrupt,true);
 assert.equal(corruptCommission.rateBps,null);assert.equal(corruptCommission.version,3);
 assert.ok(!JSON.stringify(corruptCommission).includes('rawSecret'));
 await assert.rejects(requireCommissionPolicy(
  {appSetting:{findUnique:async()=>({version:3,value:{bogus:1}})}}),
  e=>e.code==='COMMISSION_POLICY_INVALID');
});

test('integration gate requires loopback AND explicit allowlist',()=>{
 const allow='127.0.0.1/buildto_v21_test,localhost/buildto_v21_test';
 assert.equal(integrationTestDatabaseAllowed(
  'postgresql://u:p@127.0.0.1:5432/buildto_v21_test',allow),true);
 // Loopback but not allowlisted (e.g. local production copy): refused.
 assert.equal(integrationTestDatabaseAllowed(
  'postgresql://u:p@127.0.0.1:5432/production',allow),false);
 assert.equal(integrationTestDatabaseAllowed(
  'postgresql://u:p@localhost/buildto_v21_test',undefined),false);
 assert.equal(integrationTestDatabaseAllowed(
  'postgresql://u:p@localhost/buildto_v21_test',''),false);
 // Allowlisted name on a remote host: refused (shared staging *_test).
 assert.equal(integrationTestDatabaseAllowed(
  'postgresql://u:p@db.example.com/buildto_v21_test',
  'db.example.com/buildto_v21_test'),false);
 assert.equal(integrationTestDatabaseAllowed(
  'postgresql://u:p@db.example.com/app_test',allow),false);
 assert.throws(()=>assertIntegrationTestDatabase(
  'postgresql://u:p@127.0.0.1/other',allow),/loopback \*_test/);
 assert.throws(()=>assertIntegrationTestDatabase(undefined,allow),/required/);
});

function noticeDb(){
 const notices=[];const records=new Map();
 const tx={$queryRaw:async()=>[{locked:true}],
  idempotencyRecord:{
   findUnique:async({where})=>{const k=where.actorId_scope_requestKey;
    return records.get(k.actorId+':'+k.scope+':'+k.requestKey)??null;},
   create:async({data})=>{const row={id:randomUUID(),...data,resultRef:null,responseCode:null};
    records.set(data.actorId+':'+data.scope+':'+data.requestKey,row);
    records.set('id:'+row.id,row);return row;},
   update:async({where,data})=>{const row=records.get('id:'+where.id);
    Object.assign(row,data);return row;},
   delete:async()=>({})},
  notification:{create:async({data})=>{const row={id:randomUUID(),...data};
   notices.push(row);return {id:row.id};}}};
 return {notices,tx,$transaction:async work=>work(tx)};
}
test('revoked admin assignee receives nothing; active assignee does',async()=>{
 const caseId=randomUUID(),customerId=randomUUID(),assigneeId=randomUUID();
 for(const active of [false,true]){
  const db=noticeDb();
  db.adminMembership={findMany:async()=>[],
   findFirst:async()=>active?{userId:assigneeId}:null};
  db.supportCase={findUnique:async()=>({id:caseId,customerId,assigneeId,
   status:'OPEN',purchaseOrderId:null})};
  await adminNotificationHandlers(db).get('CUSTOMER_SUPPORT_CASE_OPENED')({
   id:randomUUID(),eventKey:'support:'+randomUUID(),
   eventType:'CUSTOMER_SUPPORT_CASE_OPENED',aggregateType:'SupportCase',
   aggregateId:caseId,payload:{caseId},attempts:1});
  assert.equal(db.notices.length,active?1:0,
   active?'active assignee notified':'revoked assignee must not be notified');
  if(active)assert.equal(db.notices[0].userId,assigneeId);
 }
});

test('deepLink cap and allowlist enforced before any write',async()=>{
 assert.equal(isValidDeepLink('/admin/support/cases/'+uuid(1)),true);
 assert.equal(isValidDeepLink('/orders/'+uuid(1)),true);
 assert.equal(isValidDeepLink('/admin/'+'x'.repeat(MAX_DEEP_LINK_LENGTH)),false);
 assert.equal(isValidDeepLink('https://evil.example/admin'),false);
 assert.equal(isValidDeepLink('//evil.example/admin'),false);
 assert.equal(isValidDeepLink('/admin/../orders'),false);
 assert.equal(isValidDeepLink('/unknown/path'),false);
 assert.throws(()=>assertDeepLink('/orders/'+'x'.repeat(300)),/INVALID_DEEP_LINK/);
 const db={}; // must fail before touching the database
 await assert.rejects(notifyUser(db,
  {id:uuid(1),eventKey:'k:'+uuid(2),eventType:'X',aggregateType:'Y',
   aggregateId:uuid(3),payload:{},attempts:1},uuid(4),
  {kind:'ORDER',title:'t',body:'b',deepLink:'/orders/'+'x'.repeat(300),payload:{}}),
  /INVALID_DEEP_LINK/);
});

test('similar/daily optionCount uses unfiltered family offers; daily offerMeta',()=>{
 const addr=fs.readFileSync(path.join(__dirname,'../src/address-catalog.ts'),'utf8');
 const related=addr.slice(addr.indexOf('async function addressRelated'));
 assert.match(related,/family_products AS/);
 assert.match(related,/JOIN family_offers e/);
 assert.ok(!/JOIN eligible_offers e ON e\."productId"=p2\.id/.test(related),
  'similar optionCount must not count from the filtered visible set');
 const daily=fs.readFileSync(path.join(__dirname,'../src/daily-deals.ts'),'utf8');
 for(const field of ['optionCount','offerMeta','eligibleOffers','deliveryFeePaise',
  'minimumPaise','freeAbovePaise','requiresOfferSelection','family_offers'])
  assert.ok(daily.includes(field),'daily deals missing '+field);
 const catalog=fs.readFileSync(path.join(__dirname,'../src/catalog-read.ts'),'utf8');
 assert.match(catalog,/offersTruncated:row\._count\.listings>MAX_OFFERS/);
 assert.match(catalog,/priceTiersTruncated/);
});

test('OpenAPI schemas for cursor pages, choices, settings, daily parity',()=>{
 const spec=require('../openapi.json');
 for(const name of ['ChoicePage','OfferMeta','MarketplaceSettings',
  'CommissionPolicy','DailyDealItem'])
  assert.ok(spec.components.schemas[name],name);
 // Round 3: generic CursorPage/CatalogCardOptionFields deleted; every
 // page schema carries its own typed items (nested-zero ratchet).
 assert.equal(spec.components.schemas.CursorPage,undefined);
 assert.equal(spec.components.schemas.CatalogCardOptionFields,undefined);
 assert.equal(spec.components.schemas.MarketplaceSettings.properties.corrupt.type,'boolean');
 assert.ok(spec.components.parameters.Cursor);
 assert.equal(spec.components.parameters.Limit.schema.maximum,100);
 for(const route of ['/api/v2/rfqs','/api/v2/admin/promotions',
  '/api/v2/catalog/categories',
  '/api/v2/admin/returns','/api/v2/delivery/cities']){
  const op=spec.paths[route].get;
  const refs=(op.parameters||[]).map(p=>p.$ref||p.name);
  assert.ok(refs.includes('#/components/parameters/Cursor'),route+' cursor');
  assert.ok(refs.includes('#/components/parameters/Limit'),route+' limit');
  const dataRef=op.responses['200'].content['application/json'].schema
   .properties.data.$ref;
  assert.notEqual(dataRef,'#/components/schemas/CursorPage',
   route+' must use a scoped typed page, not generic CursorPage');
  const pageSchema=spec.components.schemas[dataRef.split('/').pop()];
  assert.ok(pageSchema.properties.items.items.$ref||
   pageSchema.properties.items.items.properties,
   route+' page items are typed');
 }
 const payouts=spec.paths['/api/v2/suppliers/{supplierId}/finance/payouts'].get;
 assert.ok((payouts.parameters||[]).map(p=>p.$ref||p.name)
  .includes('#/components/parameters/Cursor'),'payouts cursor');
 assert.equal(payouts.responses['200'].content['application/json'].schema
  .properties.data.properties.items.items.$ref,
  '#/components/schemas/PayoutTransferStatus','payouts typed items');
 for(const route of ['/api/v2/admin/home/choices/{kind}',
  '/api/v2/admin/catalog/sourcing/choices/{kind}',
  '/api/v2/admin/return-policies/choices/{kind}'])
  assert.equal(spec.paths[route].get.responses['200'].content['application/json']
   .schema.properties.data.$ref,'#/components/schemas/ChoicePage',route);
 assert.equal(spec.paths['/api/v2/admin/marketplace-settings'].get.responses['200']
  .content['application/json'].schema.properties.data.$ref,
  '#/components/schemas/MarketplaceSettings');
});
