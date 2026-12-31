'use strict';
// Neo PR144 round-3 backend blockers (fake DB, no Postgres): NBSP/Unicode
// whitespace sibling sweep, poll pagination disclosure (notifications +
// support), membership nullability, customer-care DTO shapes.
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const generated=require('../../generated/buildto-v21');
if(!generated.Prisma.TransactionIsolationLevel)
 generated.Prisma.TransactionIsolationLevel={Serializable:'Serializable'};
try{generated.Prisma.sql`SELECT 1`;}catch{
 generated.Prisma.sql=(strings,...values)=>({strings,values});
 generated.Prisma.join=values=>({values});}
if(!generated.Prisma.raw)
 generated.Prisma.raw=x=>({strings:[String(x)],values:[]});
const {collapseWhitespace,normalizeIdentityText,SQL_FORMAT_CHARS_PATTERN,
 SQL_WHITESPACE_RUN_PATTERN}=
 require('../dist/whitespace.js');
const {normalizeBankStatementReference,bankStatementReferenceMatches,
 findBankStatementAttestations}=require('../dist/bank-statement-reference.js');
const {validateCategoryGraph,saveCategoryDefinition}=
 require('../dist/category-setup.js');
const {validateOption,validateTypedSpecs}=require('../dist/product-setup.js');
const {customerNotifications}=require('../dist/customer-extras-service.js');
const {customerCases,adminCases,getSupportCase}=require('../dist/support-service.js');
const {listOwnMemberships}=require('../dist/permissions.js');

test('NBSP and Unicode spaces normalize like ASCII whitespace everywhere',()=>{
 const plain='UTR 1234567890 AB';
 for(const variant of [
  'UTR\u00A01234567890\u00A0AB',
  '\u00A0UTR\t1234567890\nAB\u00A0',
  'UTR\u30001234567890\u202FAB',
  'UTR\u20031234567890\uFEFFAB',
 ])
  assert.equal(normalizeBankStatementReference(variant),plain,variant);
 assert.equal(bankStatementReferenceMatches(
  '\u00A0utr\u00A01234567890\u00A0ab ',plain),true);
 assert.equal(collapseWhitespace('\u00A0a\u3000 b\t'), 'a b');
 // NFKC + invisible format characters are the same identity too:
 // fullwidth letters/digits, zero-width space/joiner, word joiner and
 // soft hyphen must not mint a second bank reference.
 for(const variant of [
  '\uFF35\uFF34\uFF32 1234567890 AB',
  'UTR\u200B 1234567890\u2060 AB',
  'UTR\u00AD 1234567890 AB',
  '\u200BUTR\u200D 1234567890 AB\u200C',
 ])
  assert.equal(normalizeBankStatementReference(variant),plain,variant);
 assert.equal(bankStatementReferenceMatches(
  '\uFF55\uFF54\uFF52\u00A01234567890 \u200BAB',plain),true);
 assert.equal(normalizeIdentityText('Ram\u200B Kumar'),'Ram Kumar');
 // U+2061-U+2064 invisible operators and the rest of the Cf class:
 // the old five-char list let 'UTR\u2061123' mint a second identity.
 for(const cp of [0x2061,0x2062,0x2063,0x2064,0x2066,0x206A,0x061C,
  0x200E,0x200F,0x202A,0x202E,0xFFF9,0x034F,0x115F,0x17B4,0x2800,
  0xFE0F,0xE0020,0xE01EF]){
  const ch=String.fromCodePoint(cp);
  assert.equal(normalizeIdentityText('UTR'+ch+'123'),'UTR123',
   `U+${cp.toString(16)} must strip`);
  // Pattern is range-based (e.g. U+2060-U+2064): the codepoint must
  // fall inside one of its ranges, not merely appear as a literal.
  const cps=[...SQL_FORMAT_CHARS_PATTERN.slice(1,-2)];
  let covered=false;
  for(let i=0;i<cps.length;i++){
   if(cps[i+1]==='-'&&cps[i+2]){
    if(cp>=cps[i].codePointAt(0)&&cp<=cps[i+2].codePointAt(0))covered=true;
    i+=2;
   }else if(cps[i].codePointAt(0)===cp)covered=true;
  }
  assert.ok(covered,`format pattern missing U+${cp.toString(16)}`);
 }
 assert.equal(normalizeBankStatementReference('UTR\u2061 1234567890 AB'),
  plain);
 // Visible combining marks are not format chars: they survive (NFKC
 // composes them), so distinct names stay distinct.
 assert.notEqual(normalizeIdentityText('Cafe\u0301'),
  normalizeIdentityText('Cafe'));
 for(const ch of ['\u00AD','\u180E','\u200B','\u200F','\u2060','\u2064'])
  assert.ok(SQL_FORMAT_CHARS_PATTERN.includes(ch),
   `format pattern missing U+${ch.codePointAt(0).toString(16)}`);
 // The SQL pattern must carry the actual Unicode characters (Postgres
 // regexp \s is ASCII-only and would let NBSP-padded rows evade).
 for(const ch of ['\u00A0','\u1680','\u2000','\u200A','\u2028','\u202F','\u205F','\u3000','\uFEFF'])
  assert.ok(SQL_WHITESPACE_RUN_PATTERN.includes(ch),
   `pattern missing U+${ch.codePointAt(0).toString(16)}`);
});

function flattenSql(q){
 const strings=[],values=[];
 const walk=v=>{
  if(v&&typeof v==='object'&&Array.isArray(v.strings)&&
   Array.isArray(v.values)){strings.push(...v.strings);v.values.forEach(walk);}
  else values.push(v);};
 walk(q);return{strings,values};
}
test('bank history and category duplicate SQL bind the Unicode pattern',async()=>{
 let bankQuery;
 const tx={$queryRaw:async q=>{bankQuery=q;return[];}};
 await findBankStatementAttestations(tx,'UTR 1234567890 AB');
 bankQuery=flattenSql(bankQuery);
 assert.ok(bankQuery.values.includes(SQL_WHITESPACE_RUN_PATTERN),
  'bank attestation lookup must bind the shared whitespace pattern');
 assert.ok(bankQuery.values.includes(SQL_FORMAT_CHARS_PATTERN),
  'bank attestation lookup must bind the format-char pattern');
 assert.ok(bankQuery.strings.join('').includes("normalize("),
  'bank attestation lookup must NFKC-normalize stored values in SQL');
 // Postgres normalize() takes the form as a bare keyword, not a string:
 // normalize(x,'NFKC') is a syntax error at runtime (mocked tx here
 // cannot catch it, so pin the exact spelling).
 assert.ok(bankQuery.strings.join('').includes(',NFKC)'),
  'bank SQL must use unquoted NFKC keyword');
 assert.ok(!bankQuery.strings.join('').includes("'NFKC'"),
  "bank SQL must not quote 'NFKC'");
 let categoryQuery;
 const ctx={$executeRaw:async()=>1,$queryRaw:async(strings,...values)=>{
   categoryQuery={strings:[...strings],values};return[];},
  category:{findUnique:async()=>null}};
 await validateCategoryGraph(ctx,null,null,'Cement Bags','cement-bags',false)
  .catch(()=>{});
 categoryQuery=flattenSql(categoryQuery);
 const bound=categoryQuery.values.filter(v=>v===SQL_WHITESPACE_RUN_PATTERN);
 assert.equal(bound.length,4,
  'category duplicate check collapses stored and input names with the pattern');
 assert.equal(categoryQuery.values.filter(
  v=>v===SQL_FORMAT_CHARS_PATTERN).length,2,
  'category duplicate check strips format chars on both sides');
 assert.ok(categoryQuery.strings.join('').includes('normalize('),
  'category duplicate check NFKC-normalizes both sides');
 assert.equal(categoryQuery.strings.join('').split(',NFKC)').length-1,2,
  'category SQL must use unquoted NFKC keyword on both sides');
 assert.ok(!categoryQuery.strings.join('').includes("'NFKC'"),
  "category SQL must not quote 'NFKC'");
});

function notificationDb(rows,userId){
 return {notification:{
  findFirst:async({where})=>rows.find(r=>r.id===where.id&&r.userId===where.userId)||null,
  findMany:async({where,take})=>{
   let out=rows.filter(r=>r.userId===where.userId);
   if(where.OR){
    const lt=where.OR[0].createdAt.lt,eq=where.OR[1];
    out=out.filter(r=>r.createdAt<lt||
     (r.createdAt.getTime()===eq.createdAt.getTime()&&r.id<eq.id.lt));
   }
   return out.slice(0,take);
  },
  count:async({where})=>rows.filter(r=>r.userId===where.userId&&!r.readAt).length,
 }};
}
test('notifications poll page discloses hasMore/truncated and pages by cursor',async()=>{
 const userId=randomUUID(),at=new Date('2026-12-30T10:00:00.000Z');
 const rows=Array.from({length:51},(_,i)=>({
  id:`00000000-0000-4000-8000-${String(1000+i).padStart(12,'0')}`,
  userId,kind:'ORDER',title:'t'+i,body:'b',deepLink:null,payload:{},
  readAt:i<5?at:null,createdAt:at,
 })).sort((a,b)=>b.id.localeCompare(a.id));
 const db=notificationDb(rows,userId);
 const page1=await customerNotifications(db,userId,undefined,50);
 assert.equal(page1.items.length,50);
 assert.equal(page1.hasMore,true);
 assert.equal(page1.truncated,true);
 assert.equal(page1.unreadCount,46);
 assert.ok(page1.nextCursor.endsWith('|'+page1.items[49].id));
 const page2=await customerNotifications(db,userId,page1.nextCursor,50);
 assert.equal(page2.items.length,1);
 assert.equal(page2.hasMore,false);
 assert.equal(page2.truncated,false);
 assert.equal(page2.nextCursor,null);
 assert.notEqual(page2.items[0].id,page1.items[49].id);
 await assert.rejects(customerNotifications(db,userId,'garbage',50),
  /Invalid notification cursor/);
 await assert.rejects(
  customerNotifications(db,userId,at.toISOString()+'|'+randomUUID(),50),
  /Invalid notification cursor/);
 await assert.rejects(customerNotifications(db,userId,undefined,51),
  /Limit must be 1-50/);
});

const caseRow=(i,at)=>({id:`00000000-0000-4000-8000-${String(2000+i).padStart(12,'0')}`,
 publicNumber:'SUP-'+i,customerId:randomUUID(),purchaseOrderId:null,
 subject:'Help with order '+i,priority:'NORMAL',status:'OPEN',
 assigneeId:null,createdAt:at,resolvedAt:null});
test('support lists disclose hasMore/truncated; detail shape is summary+messages',async()=>{
 const at=new Date('2026-12-30T10:00:00.000Z');
 const rows=Array.from({length:3},(_,i)=>caseRow(i,at));
 const db={supportCase:{
   findMany:async({take})=>rows.slice(0,take),
   findFirst:async()=>rows[0],
   findUnique:async()=>rows[0],
  },
  supportMessage:{findMany:async()=>[]},
  shipment:{findFirst:async()=>null},
  adminMembership:{findUnique:async()=>({role:'SUPPORT',active:true,revokedAt:null})},
 };
 const page=await customerCases(db,rows[0].customerId,undefined,undefined,undefined,'2');
 assert.equal(page.items.length,2);
 assert.equal(page.hasMore,true);
 assert.equal(page.truncated,true);
 assert.equal(page.nextCursor,rows[1].id);
 assert.deepEqual(Object.keys(page.items[0]).sort(),
  ['createdAt','id','orderId','priority','publicNumber','resolvedAt','status','subject']);
 assert.equal(page.items[0].orderId,null);
 assert.equal(page.items[0].resolvedAt,null);
 const admin=await adminCases(db,randomUUID(),undefined,undefined,'2');
 assert.equal(admin.hasMore,true);
 assert.equal(admin.truncated,true);
 const detail=await getSupportCase(db,rows[0].customerId,rows[0].id);
 assert.deepEqual(detail.messages,[]);
 assert.equal(detail.shipmentReview,null);
 assert.equal(detail.previousCursor,null);
});

test('membership: adminRole and cursor are nullable, suppliers are typed rows',async()=>{
 const userId=randomUUID();
 const supplierId=randomUUID();
 const db={
  adminMembership:{findUnique:async()=>null},
  supplierMember:{findMany:async()=>[{supplierId,role:'OWNER'}]},
 };
 const own=await listOwnMemberships(db,userId);
 assert.equal(own.adminRole,null);
 assert.deepEqual(own.suppliers,[{supplierId,role:'OWNER'}]);
 assert.equal(own.suppliersNextCursor,null);
 assert.equal(own.suppliersTruncated,false);
 const many={
  adminMembership:{findUnique:async()=>({role:'OPERATIONS',active:true,revokedAt:null})},
  supplierMember:{findMany:async({take})=>
   Array.from({length:take},(_,i)=>({supplierId:randomUUID(),role:'VIEWER'}))},
 };
 const paged=await listOwnMemberships(many,userId,{limit:'2'});
 assert.equal(paged.adminRole,'OPERATIONS');
 assert.equal(paged.suppliers.length,2);
 assert.equal(paged.suppliersTruncated,true);
 assert.equal(paged.suppliersNextCursor,paged.suppliers[1].supplierId);
});

test('option label and spec choices use identity normalization',async()=>{
 // validateOption: SQL compares optionLabel identity-normalized, so a
 // NBSP/U+2061 variant of an existing label is a duplicate.
 let optionQuery;
 const tx={$queryRaw:async(strings,...values)=>{
  optionQuery=flattenSql({strings:[...strings],values});return[{id:'x'}];}};
 await assert.rejects(
  validateOption(tx,randomUUID(),'50kg-bag','50\u00A0kg Bag\u2061'),
  e=>e.code==='DUPLICATE_OPTION');
 assert.ok(optionQuery.values.includes(SQL_FORMAT_CHARS_PATTERN));
 assert.ok(optionQuery.strings.join('').includes(',NFKC)'));
 assert.ok(!optionQuery.strings.join('').includes("'NFKC'"));
 // Spec choices: case-only uniqueness let invisible variants in.
 await assert.rejects(saveCategoryDefinition({},randomUUID(),randomUUID(),
  'grade',{label:'Grade',valueType:'CHOICE',unitLabel:null,
   choices:['Bag','Bag\u2061'],required:true,active:true,displayOrder:0}),
  e=>e.code==='DUPLICATE_SPEC_CHOICE');
 await assert.rejects(saveCategoryDefinition({},randomUUID(),randomUUID(),
  'grade',{label:'Grade',valueType:'CHOICE',unitLabel:null,
   choices:['\u2061\u200B'],required:true,active:true,displayOrder:0}),
  e=>e.code==='INVALID_SPEC_CHOICES');
 // CHOICE spec value: variant canonicalizes to the defined choice.
 const specTx={categoryAttributeDefinition:{findMany:async()=>[
  {key:'grade',label:'Grade',valueType:'CHOICE',choices:['Bag','Box'],
   required:true,active:true}]}};
 const out=await validateTypedSpecs(specTx,randomUUID(),
  {grade:' bag\u2061 '});
 assert.equal(out.grade,'Bag');
 await assert.rejects(validateTypedSpecs(specTx,randomUUID(),
  {grade:'Crate'}),e=>e.code==='INVALID_TYPED_SPECIFICATION');
});
