'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const key=()=>randomUUID();
const photo=tx=>tx.catalogImage.create({data:{mimeType:'image/png',bytes:Buffer.from([137,80,78,71,13,10,26,10])}});
async function fixture(tx){
 const c=await tx.category.create({data:{slug:key(),name:'Gallery category'}});
 const p=await tx.product.create({data:{code:key(),categoryId:c.id,name:'Gallery product'}});
 const images=await Promise.all([1,2,3].map(()=>photo(tx)));
 return {c,p,images};
}
const attach=(tx,p,i,position)=>tx.productGalleryImage.create({data:{productId:p.id,imageId:i.id,position}});
const ordered=(tx,p)=>tx.productGalleryImage.findMany({where:{productId:p.id},orderBy:{position:'asc'},include:{image:{select:{id:true,mimeType:true}}}});
async function rollback(work){
 const sentinel=new Error('gallery test rollback');
 await assert.rejects(db.$transaction(async tx=>{await work(tx);throw sentinel;},{timeout:20000}),e=>e===sentinel);
}
async function rejectsSQL(work,code='23514'){
 await assert.rejects(db.$transaction(work,{timeout:20000}),e=>e?.code==='P2010'&&(Array.isArray(code)?code.includes(e.meta?.code):e.meta?.code===code));
}
test('gallery stores three byte-backed photos in explicit order; first is cover',()=>rollback(async tx=>{
 const {p,images}=await fixture(tx);
 await attach(tx,p,images[2],2);await attach(tx,p,images[0],0);await attach(tx,p,images[1],1);
 assert.deepEqual((await ordered(tx,p)).map(x=>x.imageId),images.map(x=>x.id));
 assert.equal((await ordered(tx,p))[0].image.mimeType,'image/png');
}));
test('gallery replacement/reorder is atomic and removing cover promotes the next ordered photo',()=>rollback(async tx=>{
 const {p,images}=await fixture(tx);
 for(let i=0;i<3;i++)await attach(tx,p,images[i],i);
 await tx.productGalleryImage.deleteMany({where:{productId:p.id}});
 for(const [i,n] of [2,0,1].entries())await attach(tx,p,images[n],i);
 assert.deepEqual((await ordered(tx,p)).map(x=>x.imageId),[images[2].id,images[0].id,images[1].id]);
 await tx.productGalleryImage.delete({where:{productId_imageId:{productId:p.id,imageId:images[2].id}}});
 assert.equal((await ordered(tx,p))[0].imageId,images[0].id);
 assert(await tx.catalogImage.findUnique({where:{id:images[2].id}}));
}));
test('duplicate photo, duplicate position, invalid positions and thirteenth photo rejected',async()=>{
 for(const mode of ['photo','position','negative','limit']){
  await rejectsSQL(async tx=>{
   const {p,images}=await fixture(tx);
   await attach(tx,p,images[0],0);
   const imageId=mode==='photo'?images[0].id:images[1].id;
   const position=mode==='photo'?1:mode==='position'?0:mode==='negative'?-1:12;
   await tx.$executeRaw`INSERT INTO "ProductGalleryImage" ("productId","imageId","position") VALUES (${p.id}::uuid,${imageId}::uuid,${position})`;
  },['photo','position'].includes(mode)?'23505':'23514');
 }
 await rollback(async tx=>{
  const {p}=await fixture(tx);
  for(let i=0;i<12;i++)await attach(tx,p,await photo(tx),i);
  assert.equal((await ordered(tx,p)).length,12);
 });
});
test('gallery rejects missing products or images and cannot reference evidence-only media',async()=>{
 for(const mode of ['product','image','evidence']){
  await rejectsSQL(async tx=>{
   const {p,images}=await fixture(tx);let imageId=mode==='image'?key():images[0].id;
   if(mode==='evidence'){
    const e=await tx.mediaAsset.create({data:{objectKey:key(),mimeType:'image/png',sizeBytes:8n}});
    imageId=e.id;
   }
   const productId=mode==='product'?key():p.id;
   await tx.$executeRaw`INSERT INTO "ProductGalleryImage" ("productId","imageId","position") VALUES (${productId}::uuid,${imageId}::uuid,0)`;
  },'23503');
 }
});
test('referenced bytes cannot be deleted through gallery, category cover or legacy cover',async()=>{
 for(const mode of ['gallery','category','legacy']){
  await rejectsSQL(async tx=>{
   const {p,c,images}=await fixture(tx);const i=images[0];
   if(mode==='gallery')await attach(tx,p,i,0);
   if(mode==='category')await tx.category.update({where:{id:c.id},data:{imageId:i.id}});
   if(mode==='legacy')await tx.product.update({where:{id:p.id},data:{imageUrl:'/api/v2/catalog/images/'+i.id}});
   await tx.$executeRaw`DELETE FROM "CatalogImage" WHERE id=${i.id}::uuid`;
  },mode==='legacy'?'23514':['23503','23001']); // PG18 reports RESTRICT violations as 23001.
 }
});
test('detaching shared photo preserves other product and category references; unreferenced blob can be removed',()=>rollback(async tx=>{
 const {p,c,images}=await fixture(tx);const i=images[0];
 const other=await tx.product.create({data:{code:key(),categoryId:c.id,name:'Other product'}});
 await attach(tx,p,i,0);await attach(tx,other,i,0);
 await tx.category.update({where:{id:c.id},data:{imageId:i.id}});
 await tx.productGalleryImage.deleteMany({where:{productId:p.id}});
 assert.equal((await ordered(tx,other))[0].imageId,i.id);
 assert.equal((await tx.category.findUniqueOrThrow({where:{id:c.id}})).imageId,i.id);
 await tx.catalogImage.delete({where:{id:images[1].id}});
 assert.equal(await tx.catalogImage.findUnique({where:{id:images[1].id}}),null);
}));
test('upload provenance supports legacy/admin and supplier records; supplier without uploader rejected',async()=>{
 await rollback(async tx=>{
  const user=await tx.user.create({data:{displayName:'Uploader'}});
  const supplier=await tx.supplier.create({data:{slug:key(),legalName:'Gallery supplier',displayName:'Gallery supplier'}});
  const i=await tx.catalogImage.create({data:{mimeType:'image/png',bytes:Buffer.from([1]),uploadedByUserId:user.id,uploadedBySupplierId:supplier.id}});
  assert.equal(i.uploadedByUserId,user.id);assert.equal(i.uploadedBySupplierId,supplier.id);
  assert.equal((await photo(tx)).uploadedBySupplierId,null);
 });
 await rejectsSQL(async tx=>{
  const s=await tx.supplier.create({data:{slug:key(),legalName:'Gallery supplier',displayName:'Gallery supplier'}});
  const i=await photo(tx);
  await tx.$executeRaw`UPDATE "CatalogImage" SET "uploadedBySupplierId"=${s.id}::uuid WHERE id=${i.id}::uuid`;
 });
});
