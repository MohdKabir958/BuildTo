'use strict';
// Shared bootstrap gate for every DB-backed suite. Suites mutate the
// database they run against, so instantiation of PrismaClient from the
// ambient DATABASE_URL is refused unless ALL of these hold:
//   1. explicit opt-in: BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST is set
//      (there is NO default allowlist — a loopback URL alone, even to a
//      database named *_test, never opts itself in), and
//   2. the DATABASE_URL host is loopback,
//   3. the database name is a *_test name (non-test names fail closed
//      even when allowlisted), and
//   4. the exact "hostname/dbname" (or "hostname:port/dbname") is listed
//      in that allowlist.
// Nothing opts in implicitly: backend/package.json test:v21:api carries
// no allowlist. Each CI workflow that runs DB suites sets the opt-in
// explicitly in its job env next to DATABASE_URL, for its own disposable
// service-container database. Locally, export it yourself for your own
// disposable test database, e.g.
//   BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST=127.0.0.1/buildto_v21_test \
//     node --test v21/test/<suite>.test.cjs
const {assertIntegrationTestDatabase,INTEGRATION_ALLOWLIST_ENV}=
 require('../dist/integration-test-gate.js');
function assertIntegrationTestDatabaseFromEnv(env=process.env){
 assertIntegrationTestDatabase(env.DATABASE_URL,env[INTEGRATION_ALLOWLIST_ENV]);
}
// Batch 9 master-photo gate: a sellable fixture product needs an
// admin-approved decode-verified gallery photo, exactly like a published master in
// production. Suites seeding approved listings call this for their product
// instead of relying on legacy photo-less visibility.
const JPEG=Buffer.from('/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==','base64');
async function approveProductPhoto(db,productId){
 const existing=await db.productGalleryImage.findFirst({
  where:{productId,image:{reviewStatus:'APPROVED',decodeVerifiedAt:{not:null}}},select:{imageId:true}});
 if(existing)return existing.imageId;
 const img=await db.catalogImage.create({data:{mimeType:'image/jpeg',
  bytes:JPEG,reviewStatus:'APPROVED',decodeVerifiedAt:new Date()}});
 const count=await db.productGalleryImage.count({where:{productId}});
 await db.productGalleryImage.create({data:{productId,imageId:img.id,
  position:count}});
 await db.product.update({where:{id:productId},
  data:{imageUrl:'/api/v2/catalog/images/'+img.id}});
 return img.id;
}
module.exports={assertIntegrationTestDatabaseFromEnv,approveProductPhoto};
