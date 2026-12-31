'use strict';
// Neo PR144 round-2 backend blockers (fake DB, no Postgres): BMP mask/
// padding payload rebuild, bank tab/newline historical evasion, daily
// optionCount forcing the deal product, integration gate explicit
// opt-in only, partial caps completed, typeahead cursor paging.
const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {randomUUID}=require('node:crypto');
const generated=require('../../generated/buildto-v21');
if(!generated.Prisma.TransactionIsolationLevel)
 generated.Prisma.TransactionIsolationLevel={Serializable:'Serializable'};
try{generated.Prisma.sql`SELECT 1`;}catch{
 generated.Prisma.sql=(strings,...values)=>({strings,values});
 generated.Prisma.join=values=>({values});}
if(!generated.Prisma.raw)
 generated.Prisma.raw=x=>({strings:[String(x)],values:[]});
const {Prisma}=generated;
if(!Prisma.Decimal.prototype.floor)
 Prisma.Decimal.prototype.floor=function(){
  return new Prisma.Decimal(Math.floor(this.toNumber()));};
const dec=v=>new Prisma.Decimal(v);
const {sanitizeCatalogPhoto}=require('../dist/catalog-photos.js');
const {normalizeBankStatementReference,bankStatementReferenceMatches,
 findBankStatementAttestations}=require('../dist/bank-statement-reference.js');
const {dailyDealFeed}=require('../dist/daily-deals.js');
const {assertIntegrationTestDatabaseFromEnv}=require('./integration-db.cjs');
const {listingDTO}=require('../dist/catalog-read.js');
const {listSupplierCoverage}=require('../dist/delivery-admin.js');
const {merchandisingChoices}=require('../dist/featured.js');
const {cappedResult,parseChoiceCursor}=require('../dist/pagination.js');
const asDb=tx=>({$transaction:async work=>work(tx)});

// --- BMP -----------------------------------------------------------------
function bmp({dibSize=40,bpp=32,width=2,height=2,maskPayload='',
 paddingPayload=0}={}){
 const paletteBytes=bpp<=8?2**bpp*4:0;
 const offset=14+dibSize+paletteBytes;
 const stride=Math.floor((bpp*width+31)/32)*4;
 const pixelBytes=stride*Math.abs(height),end=offset+pixelBytes;
 const b=Buffer.alloc(end);
 b.write('BM');b.writeUInt32LE(end,2);b.writeUInt32LE(offset,10);
 b.writeUInt32LE(dibSize,14);b.writeInt32LE(width,18);
 b.writeInt32LE(height,22);b.writeUInt16LE(1,26);b.writeUInt16LE(bpp,28);
 b.writeUInt32LE(0,30);b.writeUInt32LE(pixelBytes,34); // BI_RGB
 if(maskPayload&&dibSize>40)b.write(maskPayload,54);
 const rowBytes=Math.ceil(bpp*width/8);
 for(let row=0;row<Math.abs(height);row++){
  for(let i=0;i<rowBytes;i++)b[offset+row*stride+i]=0x11+i;
  for(let i=rowBytes;i<stride;i++)b[offset+row*stride+i]=paddingPayload;
 }
 return b;
}
test('BMP: 52/56 mask payload under BI_RGB is dropped, canonical rebuild',async()=>{
 for(const dibSize of [52,56]){
  const out=await sanitizeCatalogPhoto(
   bmp({dibSize,bpp:32,maskPayload:'GPSMASKPAYLOAD'}),'image/bmp');
  assert.equal(out.bytes.readUInt32LE(14),40,'canonical DIB length');
  assert.equal(out.bytes.length,14+40+16);
  assert.equal(out.bytes.includes(Buffer.from('GPSMASK')),false);
  assert.equal(out.bytes[54],0x11,'pixels preserved');
 }
 // Mask DIB at non-mask bpp and DIB lengths beyond 56 fail closed.
 await assert.rejects(()=>sanitizeCatalogPhoto(
  bmp({dibSize:52,bpp:24}),'image/bmp'),e=>e.code==='UNSUPPORTED_IMAGE');
 await assert.rejects(()=>sanitizeCatalogPhoto(
  bmp({dibSize:108,bpp:32}),'image/bmp'),e=>e.code==='UNSUPPORTED_IMAGE');
});
test('BMP: stride padding payload zeroed; zero dimensions rejected',async()=>{
 // 24bpp width 1: 3 pixel bytes + 1 padding byte per row.
 const out=await sanitizeCatalogPhoto(
  bmp({bpp:24,width:1,height:3,paddingPayload:0x47}),'image/bmp');
 const offset=out.bytes.readUInt32LE(10);
 for(let row=0;row<3;row++){
  assert.equal(out.bytes[offset+row*4+3],0,'padding zeroed');
  assert.equal(out.bytes[offset+row*4],0x11,'pixel kept');
 }
 await assert.rejects(()=>sanitizeCatalogPhoto(
  bmp({width:0}),'image/bmp'),e=>e.code==='UNSUPPORTED_IMAGE');
 await assert.rejects(()=>sanitizeCatalogPhoto(
  bmp({height:0}),'image/bmp'),e=>e.code==='UNSUPPORTED_IMAGE');
});

// --- Bank statement reference whitespace --------------------------------
test('bank reference: tab/newline padding is the same reference',async()=>{
 assert.equal(normalizeBankStatementReference('\t\n BANK\tREF\n123456 \r\n'),
  'BANK REF 123456');
 assert.equal(bankStatementReferenceMatches('\tbank\nref  123456\n',
  'BANK REF 123456'),true);
 // History SQL collapses whitespace before btrim (btrim alone removes
 // spaces only, so tab/newline-padded historical rows evaded it).
 let seenSql='';
 const flatten=v=>v&&typeof v==='object'&&Array.isArray(v.strings)
  ?v.strings.join(' ')+' '+v.values.map(flatten).join(' '):'';
 const tx={$queryRaw:async sql=>{seenSql=flatten(sql);return[];}};
 await findBankStatementAttestations(tx,'BANK REF 123456');
 assert.match(seenSql,/upper\(btrim\(regexp_replace\(/);
 assert.ok(!/btrim\("afterState"/.test(seenSql),
  'btrim must not run before whitespace collapse');
 // Sibling category-name duplicate check uses the same shared
 // expression (sqlNormalizedIdentity in whitespace.ts), whose shape
 // is collapse -> strip format chars -> collapse -> btrim.
 const categorySrc=fs.readFileSync(
  path.join(__dirname,'../src/category-setup.ts'),'utf8');
 assert.match(categorySrc,/sqlNormalizedIdentity\(Prisma\.sql`name`\)/);
 const whitespaceSrc=fs.readFileSync(
  path.join(__dirname,'../src/whitespace.ts'),'utf8');
 assert.match(whitespaceSrc,
  /btrim\(regexp_replace\(regexp_replace\(regexp_replace\(\s*normalize\(\$\{value\},NFKC\)/);
 assert.ok(!/regexp_replace\(trim\(/.test(categorySrc));
});

// --- Daily deal optionCount ---------------------------------------------
test('daily deal: option0/offer1 cannot dead-end the card',async()=>{
 const userId=randomUUID(),addressId=randomUUID();
 const sqlSeen=[];
 const row={id:randomUUID(),listingId:randomUUID(),productId:randomUUID(),
  areaId:randomUUID(),rateId:randomUUID(),minimumPaise:0n,
  deliveryFeePaise:0n,freeAbovePaise:null,optionCount:0,offerCount:1,
  supplierCount:0,stock:dec('10'),globalRemaining:null,
  customerRemaining:null,availableQty:dec('5'),
  endsAt:new Date(Date.now()+3600000)};
 const tx={
  address:{findFirst:async()=>({id:addressId})},
  $queryRaw:async strings=>{
   const sql=Array.isArray(strings)?strings.join(' '):'';
   if(sql.includes('WITH RECURSIVE'))return [{id:randomUUID()}];
   sqlSeen.push(sql);return [row];},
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
  undefined,10);
 const item=out.items[0];
 assert.equal(item.optionCount,1);
 assert.equal(item.offerCount,1);
 assert.equal(item.supplierCount,1);
 assert.equal(item.requiresOfferSelection,false);
 assert.equal(item.canAdd,true,'single deal offer must be addable');
 assert.deepEqual(item.eligibleOffers[0].priceTiers,[]);
 assert.equal(item.eligibleOffers[0].priceTiersTruncated,false);
 // SQL forces the deal product into optionCount, like offer/supplier.
 assert.match(sqlSeen.join(' '),/UNION SELECT orderable\."productId"/);
});

// --- Integration gate -----------------------------------------------------
test('integration gate: explicit opt-in only, non-test DB fails closed',()=>{
 const pkg=require('../../package.json');
 assert.ok(!pkg.scripts['test:v21:api'].includes('ALLOWLIST'),
  'package.json must not auto-opt-in loopback buildto_v21_test');
 const gate=(DATABASE_URL,allow)=>()=>assertIntegrationTestDatabaseFromEnv(
  {DATABASE_URL,BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST:allow});
 // No opt-in: refused even for loopback *_test.
 assert.throws(gate('postgresql://u:p@127.0.0.1:5432/buildto_v21_test'),
  /loopback \*_test/);
 // Explicit opt-in for a non-test database: still refused.
 assert.throws(gate('postgresql://u:p@127.0.0.1:5432/production',
  '127.0.0.1/production'),/loopback \*_test/);
 assert.throws(gate('postgresql://u:p@127.0.0.1:5432/buildto',
  '127.0.0.1/buildto'),/loopback \*_test/);
 // Explicit opt-in for exactly that loopback test DB: allowed.
 gate('postgresql://u:p@127.0.0.1:5432/buildto_v21_test',
  '127.0.0.1/buildto_v21_test')();
 // Every CI workflow running the DB suite opts in explicitly in job env.
 const wfDir=path.join(__dirname,'../../../.github/workflows');
 for(const file of fs.readdirSync(wfDir).filter(f=>f.endsWith('.yml'))){
  const src=fs.readFileSync(path.join(wfDir,file),'utf8');
  if(src.includes('test:v21:api'))
   assert.ok(src.includes('BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST'),
    file+' must opt in explicitly');
 }
});

// --- Partial caps completed ----------------------------------------------
test('caps: tiers beyond master-catalog max 12 are disclosed-truncated',()=>{
 // Master catalog validity caps a current tier set at 12 (readiness
 // rejects more); a legacy row beyond that must disclose truncation,
 // never silently present a partial tier list as complete.
 const tiers=Array.from({length:40},(_,i)=>({
  minQty:dec(String(i+1)),pricePerUnit:dec('90'),
  effectiveFrom:new Date(0),effectiveUntil:null}));
 const dto=listingDTO({id:randomUUID(),productId:randomUUID(),
  supplierId:randomUUID(),supplier:{displayName:'S'},sku:'SKU',
  unitCode:'BAG',packSize:dec('1'),minOrderQty:dec('1'),stepQty:dec('1'),
  maxOrderQty:null,unitPrice:dec('100'),mrpPaise:null,taxRateBps:1800,
  taxInclusive:true,status:'APPROVED',active:true,version:1,
  product:{name:'Cement',imageUrl:null},publishedAt:new Date(),
  priceTiers:tiers});
 assert.equal(dto.priceTiers.length,12);
 assert.equal(dto.priceTiersTruncated,true);
});
test('caps: supplier coverage rates beyond 1000 are complete',async()=>{
 const supplierId=randomUUID(),areaId=randomUUID();
 const rate=(i)=>({id:randomUUID(),areaId,baseFeePaise:100n,
  handlingFeePaise:0n,freeAbovePaise:null,perKmPaise:0n,
  perTonneKmPaise:0n,perCubicMetreKmPaise:0n,weightCapacityKg:null,
  volumeCapacityM3:null,vehicleClass:null,freightBrackets:[]});
 let rateQuery;
 const db={
  supplierMember:{findUnique:async()=>({role:'OWNER',active:true,
   revokedAt:null,supplier:{approval:'APPROVED',suspendedAt:null}})},
  supplierServiceArea:{findMany:async()=>[{areaId,active:true,
   minimumPaise:0n,area:{name:'Area',cityId:randomUUID(),active:true}}]},
  supplierDeliveryRate:{findMany:async input=>{
   rateQuery=input;
   return Array.from({length:1005},(_,i)=>rate(i));}},
 };
 const out=await listSupplierCoverage(db,randomUUID(),supplierId,{});
 assert.equal(out.items[0].rates.length,1005);
 assert.equal(out.ratesTruncated,false);
 assert.equal(rateQuery.take,undefined,'no 1001-row cap on rates query');
});

// --- Typeahead cursor paging ----------------------------------------------
test('typeahead: 51st choice is reachable by cursor, anchor-checked',async()=>{
 const rows=Array.from({length:51},(_,i)=>({
  id:'00000000-0000-4000-8000-'+String(i+1).padStart(12,'0'),
  name:'Cement '+String(i).padStart(2,'0'),code:'C'+i}));
 let seenWhere;
 const tx={$queryRaw:async()=>[{id:randomUUID()}],
  adminMembership:{findUnique:async()=>({role:'OWNER',active:true,
   revokedAt:null})},
  category:{findMany:async()=>[{id:randomUUID()}]},
  product:{
   findFirst:async({where})=>rows.find(r=>r.id===where.AND[1].id)||null,
   findMany:async input=>{seenWhere=input.where;return rows;}}};
 const db=asDb(tx);
 const first=await merchandisingChoices(db,randomUUID(),'products','cement');
 assert.equal(first.items.length,50);
 assert.equal(first.truncated,true);
 assert.equal(first.nextCursor,rows[49].id);
 const second=await merchandisingChoices(db,randomUUID(),'products',
  'cement',first.nextCursor);
 assert.ok(second.items.length>=1);
 // Keyset predicate on (name,id) reached Prisma for page two.
 assert.match(JSON.stringify(seenWhere),/Cement 49/);
 // Foreign/bogus cursor fails closed; malformed cursor rejected.
 await assert.rejects(()=>merchandisingChoices(db,randomUUID(),'products',
  'cement',randomUUID()),e=>e.code==='INVALID_FEATURED_PLACEMENT');
 assert.throws(()=>parseChoiceCursor('not-a-uuid'),
  e=>e.code==='INVALID_CURSOR');
 assert.equal(cappedResult(rows.slice(0,50),50,x=>x).nextCursor,null);
});
