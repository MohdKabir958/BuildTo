#!/usr/bin/env node
// One-time, explicitly approved default DEVELOPMENT branch migration recovery.
// No schema reset, manual ledger writes, data seed, or secret logging.
import {createRequire} from 'node:module';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {resolve} from 'node:path';
const require=createRequire(import.meta.url);
const {PrismaClient}=require('../../generated/buildto-v21');
const {migrationName,migrationPath,expectedCatalog,verifyExistingSchema}=require('./schema-contract.cjs');
const root=fileURLToPath(new URL('../../',import.meta.url));
const cli=resolve(root,'node_modules/prisma/build/index.js');
const schema=resolve(root,'prisma/v21/schema.prisma');
let db;
function prisma(args,raw){
 const result=spawnSync(process.execPath,[cli,...args,'--schema',schema],
  {cwd:root,env:{...process.env,DATABASE_URL:raw},stdio:'pipe',encoding:'utf8'});
 if(result.error||result.status!==0)throw new Error('V21_PRISMA_RECOVERY_FAILED');
}
try{
 const raw=process.env.MIGRATION_DATABASE_URL;
 let u;
 try{u=new URL(raw??'');}catch{throw new Error('V21_DEFAULT_TEST_URL_REQUIRED');}
 if(process.env.BUILDTO_V21_BASELINE_CONFIRM!=='default-test:br-sweet-cake-b5lw07mn' ||
   !['postgres:','postgresql:'].includes(u.protocol) ||
   u.hostname!=='ep-wispy-shadow-b552l4i6.c-7.us-east-2.aws.neon.tech' ||
   u.pathname!=='/neondb' || u.searchParams.getAll('sslmode').length!==1 ||
   !['require','verify-ca','verify-full'].includes(u.searchParams.get('sslmode')) ||
   process.env.NODE_TLS_REJECT_UNAUTHORIZED==='0')
  throw new Error('V21_DEFAULT_TEST_TARGET_DENIED');
 db=new PrismaClient({datasources:{db:{url:raw}}});
 await verifyExistingSchema(db,{baselineOnly:true});
 const rows=await db.$queryRawUnsafe('SELECT migration_name,checksum,finished_at,rolled_back_at,applied_steps_count FROM "_prisma_migrations"');
 const checksum=createHash('sha256').update(readFileSync(migrationPath)).digest('hex');
 if(rows.length!==1||rows[0].migration_name!==migrationName||rows[0].checksum!==checksum||
   rows[0].finished_at!==null||rows[0].rolled_back_at!==null||rows[0].applied_steps_count!==0)
  throw new Error('V21_DEFAULT_TEST_LEDGER_UNEXPECTED');
 const tables=expectedCatalog().tables;
 for(const table of tables){
  if(!/^[A-Za-z][A-Za-z0-9]*$/.test(table))throw new Error('V21_DEFAULT_TEST_TABLE_INVALID');
  const result=await db.$queryRawUnsafe('SELECT EXISTS(SELECT 1 FROM public."'+table+'") AS populated');
  if(result[0]?.populated!==false)throw new Error('V21_DEFAULT_TEST_NOT_EMPTY');
 }
 await db.$disconnect();
 // Existing original schema already passed the baseline contract. Let Prisma
 // preserve/resolve the failed attempt; never re-run original CREATE TABLE SQL.
 prisma(['migrate','resolve','--applied',migrationName],raw);
 prisma(['migrate','deploy'],raw);
 prisma(['migrate','status'],raw);
 db=new PrismaClient({datasources:{db:{url:raw}}});
 await verifyExistingSchema(db);
 console.log('PASS: default test schema upgraded through official Prisma migration commands. No seed performed.');
}catch(e){
 const code=e instanceof Error && /^V21_[A-Z0-9_]+$/.test(e.message)?e.message:'V21_DEFAULT_TEST_RECOVERY_STOPPED';
 console.error(code+'; inspect migration status securely before any retry. No URL logged.');
 process.exitCode=1;
}finally{await db?.$disconnect().catch(()=>{});}
