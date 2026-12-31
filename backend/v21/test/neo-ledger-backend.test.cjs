'use strict';
// Neo-ledger backend fixes (fake DB, no Postgres): bank-reference
// normalization, ADMIN_<role> audit actors, integration-gate bootstrap,
// OpenAPI truth, daily-deal canAdd, EXIF stripping, settings snapshot
// fail-closed on a non-object addressSnapshot.
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const sharp=require('sharp');
const generated=require('../../generated/buildto-v21');
if(!generated.Prisma.TransactionIsolationLevel)
 generated.Prisma.TransactionIsolationLevel={Serializable:'Serializable'};
try{generated.Prisma.sql`SELECT 1`;}catch{
 generated.Prisma.sql=(strings,...values)=>({strings,values});}
const {Prisma}=generated;
// Local stub Decimal lacks mod/floor; real generated client has both.
if(!Prisma.Decimal.prototype.mod)
 Prisma.Decimal.prototype.mod=function(o){
  return new Prisma.Decimal(this.toNumber()%Number(o?.v??o));};
if(!Prisma.Decimal.prototype.floor)
 Prisma.Decimal.prototype.floor=function(){
  return new Prisma.Decimal(Math.floor(this.toNumber()));};
const dec=v=>new Prisma.Decimal(v);
const {approveSettlement}=require('../dist/finance-service.js');
const {createFeatured}=require('../dist/featured.js');
const {createReturnPolicy}=require('../dist/return-policy.js');
const {createDailyDeal,dailyDealFeed}=require('../dist/daily-deals.js');
const {sanitizeCatalogPhoto}=require('../dist/catalog-photos.js');
const {uploadMedia}=require('../dist/media.js');
const {resolveSettingsSnapshot,requireValidSettingsSnapshot}=
 require('../dist/marketplace-settings.js');
const {assertIntegrationTestDatabaseFromEnv}=require('./integration-db.cjs');

const adminTx=(role='OPERATIONS')=>({
 $queryRaw:async()=>[],
 adminMembership:{findUnique:async()=>({role,active:true,revokedAt:null})},
 auditEvent:{create:async({data})=>{adminTx.lastAudit=data;return {id:randomUUID()};}},
});
const asDb=tx=>({$transaction:async work=>work(tx)});

test('approveSettlement: mixed-case/spacing duplicate bank reference is rejected',async()=>{
 const settlementId=randomUUID(),supplierId=randomUUID(),orderId=randomUUID();
 let lockKey=null,uniquenessValue=null;
 const tx={
  adminMembership:{findUnique:async()=>({role:'FINANCE',active:true,revokedAt:null})},
  settlement:{findUnique:async()=>({id:settlementId,supplierId,status:'ON_HOLD',
   periodStart:new Date(0),periodEnd:new Date(),createdAt:new Date(),
   grossPaise:100n,commissionPaise:0n,payablePaise:100n,transfers:[],
   lines:[{supplierOrderId:orderId,grossPaise:100n,commissionPaise:0n,netPaise:100n}]})},
  supplierOrder:{findMany:async()=>[{purchaseOrderId:randomUUID()}]},
  $queryRaw:async sql=>{
   const text=sql.strings.join(' ');
   if(text.includes('pg_advisory_xact_lock')){lockKey=sql.values[0];return [{locked:null}];}
   if(text.includes('"AuditEvent"')){
    uniquenessValue=sql.values[sql.values.length-1];
    // Historical attestation stored unnormalized on the payout path:
    // the shared history lookup must still find it.
    return uniquenessValue==='BANK REF 123456'
     ?[{id:randomUUID(),entityType:'PayoutTransfer',entityId:randomUUID(),
       action:'PAYOUT_BANK_STATEMENT_HUMAN_ATTESTED',
       storedReference:'  bank   ref 123456 '}]:[];
   }
   return [{id:orderId}];
  },
  supplierMember:{findUnique:async()=>null},
  supplier:{findFirst:async()=>({id:supplierId})},
  auditEvent:{findFirst:async({where})=>{
   if(where.action==='SETTLEMENT_DRAFT_ON_HOLD')return {actorUserId:randomUUID()};
   return null;
  }},
 };
 await assert.rejects(
  ()=>approveSettlement(asDb(tx),randomUUID(),settlementId,
   {bankStatementReference:'  bank   ref 123456 '}),
  e=>e.code==='BANK_REFERENCE_ALREADY_USED');
 assert.equal(uniquenessValue,'BANK REF 123456');
 assert.equal(lockKey,'bank-statement:BANK REF 123456'); // shared with payout path
});

test('featured/daily-deal/return-policy audits store ADMIN_<role>',async()=>{
 // Featured
 let tx=adminTx('OPERATIONS');
 tx.product={findFirst:async()=>({id:randomUUID()})};
 tx.homeFeaturedPlacement={create:async({data})=>({id:randomUUID(),...data,
  reviewedByUserId:null,reviewedAt:null,updatedAt:new Date()})};
 await createFeatured(asDb(tx),randomUUID(),
  {productId:randomUUID(),areaId:null,displayOrder:1,startsAt:null,endsAt:null});
 assert.equal(adminTx.lastAudit.actorRole,'ADMIN_OPERATIONS');
 assert.equal(adminTx.lastAudit.action,'FEATURED_DRAFT_CREATED');

 // Return policy
 tx=adminTx('OWNER');
 tx.returnPolicyVersion={findFirst:async()=>null,
  create:async({data})=>({id:randomUUID(),...data,reviewStatus:'DRAFT',
   effectiveFrom:null})};
 await createReturnPolicy(asDb(tx),randomUUID(),
  {scope:'PLATFORM',categoryId:null,listingId:null,platformVersionId:null,
   title:'Standard',returnsAllowed:true,exchangeAllowed:false,windowDays:7,
   conditions:'Unused',exclusions:'Cut to size',supportInstructions:'Call us'});
 assert.equal(adminTx.lastAudit.actorRole,'ADMIN_OWNER');
 assert.equal(adminTx.lastAudit.action,'RETURN_POLICY_DRAFT_CREATED');

 // Daily deal
 tx=adminTx('OPERATIONS');
 const listingId=randomUUID();
 tx.supplierListing={findFirst:async()=>({id:listingId,supplierId:randomUUID(),
  unitPrice:dec('100'),unitCode:'BAG',packSize:dec('1'),taxRateBps:1800,
  taxInclusive:true,minOrderQty:dec('1'),stepQty:dec('1'),maxOrderQty:null})};
 tx.supplierPriceTier={count:async()=>0};
 tx.$queryRaw=async(sql)=>{const text=(Array.isArray(sql)?sql:(sql.strings||[String(sql)])).join('?');
  if(text.includes('WITH RECURSIVE visible'))return [{id:randomUUID()}];
  if(text.includes('SELECT l.id FROM "SupplierListing" l'))return [{id:listingId}];
  return [];};
 tx.listingDailyDeal={create:async({data})=>({id:randomUUID(),...data,
  reviewStatus:'DRAFT',reviewedByUserId:null,reviewedAt:null,
  revokedByUserId:null,revokedAt:null,updatedAt:new Date()})};
 const day=86400000,off=330*60000;
 const midnight=(Math.floor((Date.now()+off)/day)+1)*day-off;
 await createDailyDeal(asDb(tx),randomUUID(),
  {listingId,areaId:null,dealPrice:'90',maxOrderQty:'5',
   globalQtyLimit:null,perCustomerQtyLimit:null,
   startsAt:new Date(midnight-3*3600000).toISOString(),
   endsAt:new Date(midnight-3600000).toISOString()});
 assert.equal(adminTx.lastAudit.actorRole,'ADMIN_OPERATIONS');
 assert.equal(adminTx.lastAudit.action,'DAILY_DEAL_DRAFT_CREATED');
});

test('integration bootstrap gate: remote and non-allowlisted loopback refused',()=>{
 const gate=(DATABASE_URL,allow)=>()=>assertIntegrationTestDatabaseFromEnv(
  {DATABASE_URL,BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST:allow});
 // No default allowlist: even the disposable CI database name on
 // loopback is refused without explicit opt-in.
 assert.throws(gate('postgresql://postgres:postgres@127.0.0.1:5432/buildto_v21_test'),
  /loopback \*_test/);
 assert.throws(gate('postgresql://postgres:postgres@localhost/buildto_v21_test'),
  /loopback \*_test/);
 gate('postgresql://postgres:postgres@127.0.0.1:5432/buildto_v21_test',
  '127.0.0.1/buildto_v21_test')();
 // Remote host, even with the disposable name or an allowlist entry: refused.
 assert.throws(gate('postgresql://u:p@db.example.com/buildto_v21_test'),
  /loopback \*_test/);
 assert.throws(gate('postgresql://u:p@db.example.com/buildto_v21_test',
  'db.example.com/buildto_v21_test'),/loopback \*_test/);
 // Loopback but a different (e.g. local production copy) database: refused.
 assert.throws(gate('postgresql://u:p@127.0.0.1:5432/production'),
  /loopback \*_test/);
 assert.throws(gate(undefined),/required/);
 // Explicit allowlist replaces the default and is honoured exactly.
 gate('postgresql://u:p@127.0.0.1:5433/my_test','127.0.0.1:5433/my_test')();
 assert.throws(gate('postgresql://u:p@127.0.0.1:5432/buildto_v21_test',
  '127.0.0.1/other_test'),/loopback \*_test/);
});

test('daily-deal feed: canAdd false when offer selection is required',async()=>{
 const userId=randomUUID(),addressId=randomUUID(),dealId=randomUUID(),
  listingId=randomUUID(),productId=randomUUID(),supplierId=randomUUID();
 const feed=async optionCount=>{
  const tx={
   address:{findFirst:async()=>({id:addressId})},
   $queryRaw:async strings=>{
    const sql=Array.isArray(strings)?strings.join(' '):'';
    if(sql.includes('WITH RECURSIVE'))return [{id:randomUUID()}];
    return [{id:dealId,listingId,productId,areaId:randomUUID(),
     rateId:randomUUID(),minimumPaise:0n,deliveryFeePaise:0n,
     freeAbovePaise:null,optionCount,offerCount:1,supplierCount:1,stock:dec('10'),globalRemaining:null,
     customerRemaining:null,availableQty:dec('5'),
     endsAt:new Date(Date.now()+3600000)}];
   },
   listingDailyDeal:{findMany:async()=>[{id:dealId,saleUnitCode:'BAG',
    packSize:dec('1'),referencePrice:dec('100'),dealPrice:dec('90'),
    taxInclusive:true,taxRateBps:1800,maxOrderQty:dec('5'),
    startsAt:new Date(),endsAt:new Date(Date.now()+3600000),
    listing:{id:listingId,productId,supplierId,version:1,
     minOrderQty:dec('1'),stepQty:dec('1'),
     supplier:{displayName:'Seller'},
     product:{id:productId,name:'Cement',familyId:randomUUID(),
      optionKey:'50',optionLabel:'50 kg',netWeightKg:null,brand:null,
      gallery:[],images:[]}}}]},
  };
  return dailyDealFeed(asDb(tx),userId,addressId,undefined,undefined,10);
 };
 const multi=await feed(2);
 assert.equal(multi.items[0].requiresOfferSelection,true);
 assert.equal(multi.items[0].canAdd,false);
 const single=await feed(1);
 assert.equal(single.items[0].requiresOfferSelection,false);
 assert.equal(single.items[0].canAdd,true);
});

async function jpegWithExif(){
 const base=await sharp({create:{width:4,height:4,channels:3,
  background:'red'}}).jpeg().toBuffer();
 const payload=Buffer.concat([Buffer.from('Exif\0\0','ascii'),
  Buffer.from('GPS-LAT-28.61-LON-77.20','ascii')]);
 const app1=Buffer.alloc(4+payload.length);
 app1[0]=0xff;app1[1]=0xe1;app1.writeUInt16BE(payload.length+2,2);
 payload.copy(app1,4);
 return Buffer.concat([base.subarray(0,2),app1,base.subarray(2)]);
}
const hasApp1=b=>{for(let i=0;i+1<b.length;i++)
 if(b[i]===0xff&&b[i+1]===0xe1)return true;return false;};

test('catalog photo sanitizer strips JPEG EXIF APP1/GPS before storage',async()=>{
 const dirty=await jpegWithExif();
 assert.equal(hasApp1(dirty),true);
 const clean=await sanitizeCatalogPhoto(dirty,'image/jpeg');
 assert.equal(clean.mimeType,'image/jpeg');
 assert.equal(hasApp1(clean.bytes),false);
 assert.equal(clean.bytes.includes(Buffer.from('GPS-LAT')),false);
 assert.equal(clean.bytes.includes(Buffer.from('Exif')),false);
 const meta=await sharp(clean.bytes).metadata();
 assert.equal(meta.format,'jpeg');assert.equal(meta.exif,undefined);
 // Magic bytes alone no longer pass: undecodable bytes fail closed.
 await assert.rejects(
  ()=>sanitizeCatalogPhoto(Buffer.from([0xff,0xd8,0xff,0xd9]),'image/jpeg'),
  e=>e.code==='UNSUPPORTED_IMAGE');
 // BMP trailing payload is truncated to header + pixel array.
 const bmp=Buffer.alloc(58);bmp.write('BM');bmp.writeUInt32LE(58,2);
 bmp.writeUInt32LE(54,10);bmp.writeUInt32LE(40,14);
 bmp.writeInt32LE(1,18);bmp.writeInt32LE(1,22);
 bmp.writeUInt16LE(1,26);bmp.writeUInt16LE(24,28);bmp[56]=255;
 const bmpClean=await sanitizeCatalogPhoto(
  Buffer.concat([bmp,Buffer.from('GPS-TRAILING')]),'image/bmp');
 assert.equal(bmpClean.bytes.length,58);
 assert.equal(bmpClean.bytes.includes(Buffer.from('GPS')),false);
});

test('media uploadMedia path already re-encodes: stored bytes carry no EXIF',async()=>{
 const dirty=await jpegWithExif();
 const files=new Map();
 const store={put:async(k,b)=>files.set(k,b),get:async k=>files.get(k),
  remove:async k=>files.delete(k)};
 const tx={$queryRawUnsafe:async()=>[{locked:true}],
  mediaAsset:{aggregate:async()=>({_count:0,_sum:{sizeBytes:0n}}),
   create:async({data})=>({id:data.id,mimeType:data.mimeType,
    sizeBytes:data.sizeBytes,sha256:data.sha256})}};
 const saved=await uploadMedia(asDb(tx),store,randomUUID(),
  {purpose:'EVIDENCE',mimeType:'image/jpeg',base64:dirty.toString('base64')});
 assert.equal(saved.mimeType,'image/png');
 const stored=files.get(saved.id);
 assert.equal(hasApp1(stored),false);
 assert.equal(stored.includes(Buffer.from('GPS-LAT')),false);
});

test('non-object addressSnapshot is invalid (fail closed), legacy object absent',()=>{
 for(const bad of [null,undefined,'junk',42,[]])
  assert.equal(resolveSettingsSnapshot(bad).kind,'invalid',String(bad));
 assert.equal(resolveSettingsSnapshot({city:'Prayagraj'}).kind,'absent');
 assert.throws(()=>requireValidSettingsSnapshot('junk'),
  e=>e.code==='MARKETPLACE_SETTINGS_SNAPSHOT_INVALID');
 assert.equal(requireValidSettingsSnapshot({}),null);
});

test('OpenAPI truth: reviews status, payouts-reconciliation, ratesTruncated',()=>{
 const spec=require('../openapi.json');
 const reviews=spec.paths['/api/v2/admin/reviews'].get;
 const status=reviews.parameters.find(p=>p.name==='status');
 assert.deepEqual(status.schema.enum,
  ['PENDING','PUBLISHED','HIDDEN','REJECTED']);
 assert.equal(status.schema.default,'PENDING');
 assert.equal(status.required,false);

 const payouts=spec.paths['/api/v2/admin/finance/payouts-reconciliation'].get;
 assert.doesNotMatch(payouts.summary,/latest 100/);
 const data=payouts.responses['200'].content['application/json']
  .schema.properties.data;
 assert.deepEqual([...data.required].sort(),
  ['bankStatementAPIReconciled','hasMore','missingBankAttestation',
   'nextCursor','payoutExecutionEnabledByApi','payouts','truncated']);
 assert.deepEqual(
  [...data.properties.payouts.items.required].sort(),
  ['amountPaise','bankStatementAttested','id','providerPayoutId',
   'status','supplierId']);

 const coverage=spec.paths['/api/v2/suppliers/{supplierId}/delivery'].get;
 const covData=coverage.responses['200'].content['application/json']
  .schema.properties.data;
 assert.equal(covData.properties.ratesTruncated.type,'boolean');
 assert.match(covData.properties.ratesTruncated.description,/1001st/);
 assert.ok(covData.required.includes('ratesTruncated'));
});
