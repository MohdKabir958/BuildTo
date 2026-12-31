'use strict';
// Real-Postgres proof for identity normalization (Neo PR144): the
// mocked-tx tests in neo-pr144-backend-r3 pin SQL shape only and
// cannot catch a Postgres syntax/semantics error (that is how
// normalize(x,'NFKC') shipped green). This suite executes the exact
// shared expression and the three duplicate/match lookups against a
// real database. It runs in CI (test:v21:api with the integration DB
// allowlist set); locally it skips unless the same explicit opt-in
// is present — it never invents a database from the ambient env.
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');

const optedIn=Boolean(process.env.DATABASE_URL&&
 process.env.BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST);
if(!optedIn){
 test('identity normalization SQL parity (real DB)',{skip:
  'integration DB not opted in (DATABASE_URL + allowlist); runs in CI'},
  ()=>{});
}else{
 require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
 const {Prisma,PrismaClient}=require('../../generated/buildto-v21');
 const {normalizeIdentityText,sqlNormalizedIdentity}=
  require('../dist/whitespace.js');
 const {findBankStatementAttestations}=
  require('../dist/bank-statement-reference.js');
 const {validateCategoryGraph}=require('../dist/category-setup.js');
 const {validateOption}=require('../dist/product-setup.js');
 const db=new PrismaClient();
 test.after(async()=>db.$disconnect());

 test('SQL expression matches JS normalization on every variant class',
  async()=>{
   const variants=[
    'UTR 1234567890 AB',
    'UTR\u2061 1234567890\u2062 AB',
    '\uFF35\uFF34\uFF32\u00A01234567890\u3000AB',
    'UTR\u200B\uFEFF1234567890\u202E AB\u2066',
    'Ram\u2063 Kumar',
    'Cafe\u0301',
   ];
   for(const variant of variants){
    const rows=await db.$queryRaw(Prisma.sql`
     SELECT ${sqlNormalizedIdentity(Prisma.sql`${variant}`)} AS v`);
    assert.equal(rows[0].v,normalizeIdentityText(variant).toLowerCase(),
     `SQL/JS parity for ${JSON.stringify(variant)}`);
   }
  });

 test('bank/category/option lookups find invisible-variant duplicates',
  async()=>{
   const suffix=randomUUID().slice(0,8);
   // Unique per run: the audit row below is append-only (the
   // buildto_audit_immutable trigger rejects UPDATE/DELETE), so it
   // stays in the disposable test DB and must never collide with a
   // later suite attesting the same reference. Root category names
   // are a shared namespace too, so suffix those as well.
   const reference='UTR 1234567890 '+suffix.toUpperCase();
   const audit=await db.auditEvent.create({data:{
    entityType:'Settlement',entityId:randomUUID(),
    action:'SETTLEMENT_RECONCILIATION_ATTESTED',
    afterState:{bankStatementReference:
     'UTR\u2061 1234567890 '+suffix.toUpperCase()}}});
   const category=await db.category.create({data:{
    slug:'neo144-'+suffix,name:'Cement Bags '+suffix,active:true}});
   const family=await db.productFamily.create({data:{
    code:'NEO144-'+suffix.toUpperCase(),name:'Neo144 family',
    categoryId:category.id,active:true}});
   const product=await db.product.create({data:{
    code:'NEO144-P-'+suffix.toUpperCase(),categoryId:category.id,
    name:'Neo144 product',familyId:family.id,
    optionKey:'50kg-bag',optionLabel:'50 kg Bag'}});
   try{
    const found=await findBankStatementAttestations(db,reference);
    assert.ok(found.some(r=>r.id===audit.id),
     'U+2061 bank reference must match the normalized lookup');
    await assert.rejects(db.$transaction(tx=>validateCategoryGraph(
     tx,null,null,'Cement\u00A0Bags\u2061 '+suffix,'other-'+suffix,false)),
     e=>e.code==='DUPLICATE_CATEGORY');
    await assert.rejects(db.$transaction(tx=>validateOption(
     tx,family.id,'50kg-box','50\u00A0kg Bag\u2061')),
     e=>e.code==='DUPLICATE_OPTION');
    // Negative: a genuinely different label/name passes both checks.
    await db.$transaction(tx=>validateOption(
     tx,family.id,'25kg-bag','25 kg Bag'));
    await db.$transaction(tx=>validateCategoryGraph(
     tx,null,null,'Steel Rods '+suffix,'steel-'+suffix,false));
   }finally{
    await db.product.delete({where:{id:product.id}});
    await db.productFamily.delete({where:{id:family.id}});
    await db.category.delete({where:{id:category.id}});
    // No auditEvent delete: AuditEvent is append-only
    // (buildto_audit_immutable raises 23514 on DELETE — that is what
    // failed this test in every real-DB CI job). The unique-per-run
    // reference above makes the leftover row harmless.
   }
  });
}
