'use strict';
// CI-only isolated harness, not used by production startup or bundled portal.
const assert=require('node:assert/strict');
assert.equal(process.env.CI,'true');
assert.equal(process.env.NODE_ENV,'test');
assert.equal(process.env.DATABASE_URL,'postgresql://postgres:postgres@127.0.0.1:5432/buildto_v21_test');
const {PrismaClient}=require('../../generated/buildto-v21'),{createV21App}=require('../dist/app'),{ApiError}=require('../dist/errors'),{InMemoryTestLimiter}=require('../dist/rateLimit');
const db=new PrismaClient();
async function main(){
 const identities={};
 for(const [token,role] of [['category-fixture-catalog','CATALOG'],['category-fixture-finance','FINANCE']]){
  const u=await db.user.create({data:{clerkUserId:'user_'+token.replaceAll('-','_'),displayName:role,status:'ACTIVE'}});
  await db.adminMembership.create({data:{userId:u.id,role,active:true}});identities[token]=u.clerkUserId;
 }
 const legacyCategory=await db.category.create({data:{slug:'ci-product-review',name:'CI Product Review',active:true}});
 await db.product.create({data:{code:'CI-LEGACY-REVIEW',name:'CI Legacy Review Product',categoryId:legacyCategory.id,active:false}});
 const app=createV21App({db,allowedOrigins:['http://127.0.0.1:4173'],proxyHops:0,limiter:new InMemoryTestLimiter(),log:()=>{},identityVerifier:{verify:async token=>{if(!identities[token])throw new ApiError(401,'INVALID_SESSION','Test identity required');return {subject:identities[token],sessionId:'sess_category_browser_fixture'};}}});
 app.listen(4174,'127.0.0.1',()=>console.log('Isolated category API ready'));
}
main().catch(e=>{console.error(e);process.exit(1);});
