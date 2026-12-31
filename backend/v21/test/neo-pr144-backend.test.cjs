'use strict';
// PR144 Neo backend blockers (fake DB, no Postgres): shared bank-statement
// reference lock/history across settlement+payout incl. historical
// unnormalized rows, strict BMP rebuild, present-null settings snapshot,
// integration gate with no default allowlist, truthful daily-deal meta.
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const sharp=require('sharp');
const generated=require('../../generated/buildto-v21');
if(!generated.Prisma.TransactionIsolationLevel)
 generated.Prisma.TransactionIsolationLevel={Serializable:'Serializable'};
try{generated.Prisma.sql`SELECT 1`;}catch{
 generated.Prisma.sql=(strings,...values)=>({strings,values});
 generated.Prisma.join=values=>({values});}
const {Prisma}=generated;
if(!Prisma.Decimal.prototype.mod)
 Prisma.Decimal.prototype.mod=function(o){
  return new Prisma.Decimal(this.toNumber()%Number(o?.v??o));};
if(!Prisma.Decimal.prototype.floor)
 Prisma.Decimal.prototype.floor=function(){
  return new Prisma.Decimal(Math.floor(this.toNumber()));};
const dec=v=>new Prisma.Decimal(v);
const {normalizeBankStatementReference,bankStatementReferenceMatches,
 bankStatementReferenceLockKey,BANK_STATEMENT_ACTIONS}=
 require('../dist/bank-statement-reference.js');
const {approveSettlement}=require('../dist/finance-service.js');
const {attestBankDebit}=require('../dist/payout-bank-statement.js');
const {sanitizeCatalogPhoto}=require('../dist/catalog-photos.js');
const {dailyDealFeed}=require('../dist/daily-deals.js');
const {resolveSettingsSnapshot,requireValidSettingsSnapshot}=
 require('../dist/marketplace-settings.js');
const {assertIntegrationTestDatabaseFromEnv}=require('./integration-db.cjs');
const asDb=tx=>({$transaction:async work=>work(tx)});

test('bank reference: one normalization for both paths',()=>{
 assert.equal(normalizeBankStatementReference('  bank   ref 123456 '),
  'BANK REF 123456');
 assert.equal(normalizeBankStatementReference('bank-ref/2026.01'),
  'BANK-REF/2026.01');
 assert.equal(normalizeBankStatementReference('short'),null);
 assert.equal(normalizeBankStatementReference('has*bad*chars123'),null);
 assert.equal(normalizeBankStatementReference(42),null);
 assert.equal(normalizeBankStatementReference(null),null);
 assert.equal(bankStatementReferenceMatches(' bank  ref 123456 ',
  'BANK REF 123456'),true);
 assert.equal(bankStatementReferenceMatches('BANK REF 999999',
  'BANK REF 123456'),false);
 assert.equal(bankStatementReferenceMatches(null,'BANK REF 123456'),false);
 assert.deepEqual([...BANK_STATEMENT_ACTIONS],
  ['SETTLEMENT_RECONCILIATION_ATTESTED',
   'PAYOUT_BANK_STATEMENT_HUMAN_ATTESTED']);
});

// Fake tx whose $queryRaw dispatches on SQL text and records the shared
// advisory-lock key + history lookup, like the real Prisma.sql shape.
function bankTx(historyRows,extra={}){
 const seen={lockKeys:[],historySql:null,historyValue:null};
 const tx={
  adminMembership:{findUnique:async()=>({role:'FINANCE',active:true,revokedAt:null})},
  supplierMember:{findUnique:async()=>null},
  $queryRaw:async sql=>{
   const text=sql.strings.join(' ');
   if(text.includes('pg_advisory_xact_lock')){
    seen.lockKeys.push(sql.values[0]);return [{locked:null}];}
   if(text.includes('"AuditEvent"')){
    seen.historySql=text;
    seen.historyValue=sql.values[sql.values.length-1];
    return historyRows;}
   return [{id:randomUUID()}]; // row locks (parent order / settlement)
  },
  ...extra,
 };
 return {tx,seen};
}

test('settlement attestation: historical payout row blocks, shared lock',async()=>{
 const settlementId=randomUUID(),supplierId=randomUUID(),orderId=randomUUID();
 const {tx,seen}=bankTx(
  [{id:randomUUID(),entityType:'PayoutTransfer',entityId:randomUUID(),
    action:'PAYOUT_BANK_STATEMENT_HUMAN_ATTESTED',
    storedReference:' bank   ref 123456'}],
  {settlement:{findUnique:async()=>({id:settlementId,supplierId,
     status:'ON_HOLD',periodStart:new Date(0),periodEnd:new Date(),
     createdAt:new Date(),grossPaise:100n,commissionPaise:0n,
     payablePaise:100n,transfers:[],
     lines:[{supplierOrderId:orderId,grossPaise:100n,commissionPaise:0n,
      netPaise:100n}]})},
   supplierOrder:{findMany:async()=>[{purchaseOrderId:randomUUID()}]},
   supplier:{findFirst:async()=>({id:supplierId})},
   auditEvent:{findFirst:async()=>({actorUserId:randomUUID()})}});
 await assert.rejects(
  ()=>approveSettlement(asDb(tx),randomUUID(),settlementId,
   {bankStatementReference:'BANK REF 123456'}),
  e=>e.code==='BANK_REFERENCE_ALREADY_USED');
 assert.deepEqual(seen.lockKeys,['bank-statement:BANK REF 123456']);
 assert.equal(seen.historyValue,'BANK REF 123456');
 // History lookup normalizes the stored value, so unnormalized
 // historical rows cannot evade it.
 assert.match(seen.historySql,/regexp_replace/);
 assert.match(seen.historySql,/bankStatementReference/);
});

function payoutTx(historyRows,existing=null){
 const payoutId=randomUUID(),supplierId=randomUUID();
 const {tx,seen}=bankTx(historyRows,{
  payoutTransfer:{findUnique:async()=>({settlementId:randomUUID(),
   status:'SUCCEEDED',providerRef:'pay_123',amountPaise:100n,
   account:{supplierId}})},
  auditEvent:{findFirst:async({where})=>{
   if(where.action==='PAYOUT_BANK_STATEMENT_HUMAN_ATTESTED')return existing;
   if(where.action==='PAYOUT_PROVIDER_PROCESSED')
    return {actorUserId:randomUUID(),
     afterState:{providerUtr:'UTR12345678',amountPaise:'100'}};
   return {actorUserId:randomUUID()}; // intent requested by someone else
  }}});
 return {tx,seen,payoutId};
}

test('payout attestation: historical settlement row blocks, same lock key',async()=>{
 const {tx,seen,payoutId}=payoutTx(
  [{id:randomUUID(),entityType:'Settlement',entityId:randomUUID(),
    action:'SETTLEMENT_RECONCILIATION_ATTESTED',
    storedReference:'bank ref 123456'}]);
 await assert.rejects(
  ()=>attestBankDebit(asDb(tx),randomUUID(),payoutId,
   {bankStatementReference:'  BANK   REF 123456 ',providerUtr:'UTR12345678'}),
  e=>e.code==='BANK_STATEMENT_REFERENCE_REUSED');
 // Identical lock key to the settlement path for the same reference.
 assert.deepEqual(seen.lockKeys,
  [bankStatementReferenceLockKey('BANK REF 123456')]);
 assert.equal(seen.historyValue,'BANK REF 123456');
});

test('payout attestation: own historical unnormalized row replays',async()=>{
 const {tx,payoutId}=payoutTx([],
  {afterState:{bankStatementReference:' bank  ref 123456 ',
   providerUtr:'UTR12345678'}});
 const out=await attestBankDebit(asDb(tx),randomUUID(),payoutId,
  {bankStatementReference:'BANK REF 123456',providerUtr:'UTR12345678'});
 assert.equal(out.replayed,true);
});

// --- BMP strict rebuild -------------------------------------------------
function bmp({dibSize=40,bpp=24,width=1,height=1,colorsUsed=0,gap=0,
 paletteReserved=0,trailing='',imageSize=null,fileSize=null}={}){
 const paletteBytes=bpp<=8?(colorsUsed||2**bpp)*4:0;
 const offset=14+dibSize+paletteBytes+gap;
 const stride=Math.floor((bpp*width+31)/32)*4;
 const pixelBytes=stride*Math.abs(height),end=offset+pixelBytes;
 const b=Buffer.alloc(end+trailing.length);
 b.write('BM');b.writeUInt32LE(fileSize??end,2);b.writeUInt32LE(offset,10);
 b.writeUInt32LE(dibSize,14);b.writeInt32LE(width,18);
 b.writeInt32LE(height,22);b.writeUInt16LE(1,26);b.writeUInt16LE(bpp,28);
 b.writeUInt32LE(0,30);b.writeUInt32LE(imageSize??pixelBytes,34);
 b.writeUInt32LE(2835,38);b.writeUInt32LE(colorsUsed,46);
 for(let i=0;i<paletteBytes;i+=4)b[14+dibSize+i+3]=paletteReserved;
 if(gap)b.write('GPS-GAP-PAYLOAD',14+dibSize+paletteBytes);
 if(trailing)b.write(trailing,end);
 b[end-1]=255;
 return b;
}
const bmpRejects=async bytes=>assert.rejects(
 ()=>sanitizeCatalogPhoto(bytes,'image/bmp'),
 e=>e.code==='UNSUPPORTED_IMAGE');

test('BMP: gap/palette/profile payloads cannot survive',async()=>{
 // Clean 24bpp: rebuilt, ppm zeroed, sizes exact, trailing dropped.
 const clean=await sanitizeCatalogPhoto(
  bmp({trailing:'GPS-TRAILING'}),'image/bmp');
 assert.equal(clean.bytes.length,58);
 assert.equal(clean.bytes.readUInt32LE(2),58);
 assert.equal(clean.bytes.readUInt32LE(38),0);
 assert.equal(clean.bytes.includes(Buffer.from('GPS')),false);
 // Gap between header and pixels (payload hiding place): rejected.
 await bmpRejects(bmp({gap:16}));
 // Palette present but offset skips past it into a gap: rejected.
 await bmpRejects(bmp({bpp:8,gap:8}));
 // Exact palette layout accepted; palette reserved bytes zeroed.
 const pal=await sanitizeCatalogPhoto(
  bmp({bpp:8,paletteReserved:0x47}),'image/bmp');
 assert.equal(pal.bytes.length,14+40+256*4+4);
 for(let i=14+40+3;i<14+40+256*4;i+=4)assert.equal(pal.bytes[i],0);
 // colorsUsed smaller than 2^bpp with exact offset: accepted.
 const pal2=await sanitizeCatalogPhoto(bmp({bpp:4,colorsUsed:2}),'image/bmp');
 assert.equal(pal2.bytes.length,14+40+8+4);
 // colorsUsed beyond palette capacity / palette on truecolor: rejected.
 await bmpRejects(bmp({bpp:8,colorsUsed:300}));
 await bmpRejects(bmp({bpp:24,colorsUsed:2}));
 // V4/V5 DIB (ICC profile fields) and arbitrary DIB sizes: rejected.
 await bmpRejects(bmp({dibSize:108}));
 await bmpRejects(bmp({dibSize:124}));
 await bmpRejects(bmp({dibSize:64}));
 // Mask DIB (52/56) only at 16/32bpp, and rebuilt canonical 40-byte:
 // under BI_RGB the mask fields are not image data, so they are dropped
 // instead of copied verbatim (payload channel).
 const masked=await sanitizeCatalogPhoto(bmp({dibSize:56,bpp:32}),'image/bmp');
 assert.equal(masked.bytes.length,14+40+4);
 assert.equal(masked.bytes.readUInt32LE(14),40);
 await bmpRejects(bmp({dibSize:52,bpp:24}));
 // Lying size fields: rejected.
 await bmpRejects(bmp({imageSize:9999}));
 await bmpRejects(bmp({fileSize:9999}));
});

test('sharp re-encode strips ICC profile as well as EXIF',async()=>{
 const withIcc=await sharp({create:{width:4,height:4,channels:3,
  background:'red'}}).withIccProfile('srgb').jpeg().toBuffer();
 assert.ok((await sharp(withIcc).metadata()).icc?.length>0);
 const clean=await sanitizeCatalogPhoto(withIcc,'image/jpeg');
 const meta=await sharp(clean.bytes).metadata();
 assert.equal(meta.icc,undefined);
 assert.equal(meta.exif,undefined);
});

test('settings snapshot: present null is invalid, missing key absent',()=>{
 assert.equal(resolveSettingsSnapshot({marketplaceSettings:null}).kind,
  'invalid');
 assert.equal(resolveSettingsSnapshot({city:'Prayagraj'}).kind,'absent');
 assert.throws(()=>requireValidSettingsSnapshot({marketplaceSettings:null}),
  e=>e.code==='MARKETPLACE_SETTINGS_SNAPSHOT_INVALID');
 assert.equal(requireValidSettingsSnapshot({}),null);
});

test('integration gate: no default allowlist, explicit opt-in required',()=>{
 const gate=(DATABASE_URL,allow)=>()=>assertIntegrationTestDatabaseFromEnv(
  {DATABASE_URL,BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST:allow});
 // Loopback + named test DB is NOT enough without explicit opt-in.
 assert.throws(gate('postgresql://u:p@127.0.0.1:5432/buildto_v21_test'),
  /loopback \*_test/);
 assert.throws(gate('postgresql://u:p@localhost/buildto_v21_test',''),
  /loopback \*_test/);
 // Explicit opt-in for exactly that loopback named DB: allowed.
 gate('postgresql://u:p@127.0.0.1:5432/buildto_v21_test',
  '127.0.0.1/buildto_v21_test')();
 gate('postgresql://u:p@[::1]:5432/buildto_v21_test',
  '[::1]/buildto_v21_test')();
 // Opt-in does not rescue a remote host or a different database.
 assert.throws(gate('postgresql://u:p@db.example.com/buildto_v21_test',
  'db.example.com/buildto_v21_test'),/loopback \*_test/);
 assert.throws(gate('postgresql://u:p@127.0.0.1:5432/production',
  '127.0.0.1/buildto_v21_test'),/loopback \*_test/);
});

test('daily-deal meta: real counts, honest truncated, consistent canAdd',async()=>{
 const userId=randomUUID(),addressId=randomUUID();
 const feed=async(rows,limit=10)=>{
  const sqlSeen=[];
  const tx={
   address:{findFirst:async()=>({id:addressId})},
   $queryRaw:async strings=>{
    const sql=Array.isArray(strings)?strings.join(' '):'';
    if(sql.includes('WITH RECURSIVE'))return [{id:randomUUID()}];
    sqlSeen.push(sql);return rows;},
   listingDailyDeal:{findMany:async({where})=>where.id.in.map(id=>({
    id,saleUnitCode:'BAG',packSize:dec('1'),referencePrice:dec('100'),
    dealPrice:dec('90'),taxInclusive:true,taxRateBps:1800,
    maxOrderQty:dec('5'),startsAt:new Date(),
    endsAt:new Date(Date.now()+3600000),
    listing:{id:randomUUID(),productId:randomUUID(),
     supplierId:randomUUID(),version:1,minOrderQty:dec('1'),
     stepQty:dec('1'),supplier:{displayName:'Seller'},
     product:{id:randomUUID(),name:'Cement',familyId:randomUUID(),
      optionKey:'50',optionLabel:'50 kg',netWeightKg:null,brand:null,
      gallery:[],images:[]}}}))},
  };
  const out=await dailyDealFeed(asDb(tx),userId,addressId,undefined,
   undefined,limit);
  return {out,sql:sqlSeen.join(' ')};
 };
 const row=(optionCount,offerCount,supplierCount)=>({
  id:randomUUID(),listingId:randomUUID(),productId:randomUUID(),
  areaId:randomUUID(),rateId:randomUUID(),minimumPaise:0n,
  deliveryFeePaise:0n,freeAbovePaise:null,optionCount,offerCount,
  supplierCount,stock:dec('10'),globalRemaining:null,
  customerRemaining:null,availableQty:dec('5'),
  endsAt:new Date(Date.now()+3600000)});
 // Multiple eligible offers for the product: counts are real, the single
 // carried deal offer means truncated, and ADD must not bypass selection.
 const multi=await feed([row(1,3,2)]);
 assert.equal(multi.out.items[0].offerCount,3);
 assert.equal(multi.out.items[0].supplierCount,2);
 assert.equal(multi.out.items[0].offersTruncated,true);
 assert.equal(multi.out.items[0].eligibleOffers.length,1);
 assert.equal(multi.out.items[0].requiresOfferSelection,true);
 assert.equal(multi.out.items[0].canAdd,false);
 assert.match(multi.sql,/family_offers/);
 assert.match(multi.sql,/"offerCount"/);
 assert.match(multi.sql,/"supplierCount"/);
 // Truly single offer/option: not truncated, ADD allowed.
 const single=await feed([row(1,1,1)]);
 assert.equal(single.out.items[0].offersTruncated,false);
 assert.equal(single.out.items[0].requiresOfferSelection,false);
 assert.equal(single.out.items[0].canAdd,true);
 assert.equal(single.out.nextCursor,null);
 assert.equal(single.out.hasMore,false);
 assert.equal(single.out.truncated,false);
 // Cursor anchor consistency: truncated/hasMore iff nextCursor present.
 const paged=await feed([row(1,1,1),row(1,1,1)],1);
 assert.equal(paged.out.items.length,1);
 assert.ok(paged.out.nextCursor);
 assert.equal(paged.out.hasMore,true);
 assert.equal(paged.out.truncated,true);
});
