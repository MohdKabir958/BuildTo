'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {PrismaClient}=require('../../generated/buildto-v21');
require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const key=()=>randomUUID();
const category=(tx,extra={})=>tx.category.create({data:{slug:key(),name:'v1.1 fixture category',...extra}});
const brand=(tx)=>tx.brand.create({data:{slug:key(),name:'v1.1 fixture brand'}});
const family=(tx,c,b=null)=>tx.productFamily.create({data:{code:key(),name:'AAC size options',categoryId:c.id,brandId:b?.id??null}});
const product=(tx,c,f,b=null,extra={})=>tx.product.create({data:{code:key(),name:'AAC block',categoryId:c.id,brandId:b?.id??null,familyId:f?.id??null,optionKey:f?'4-inch':null,optionLabel:f?'4 inch':null,...extra}});
async function rollback(work){
 const sentinel=new Error('test fixture rollback');
 await assert.rejects(db.$transaction(async tx=>{await work(tx);throw sentinel;},{timeout:20000}),e=>e===sentinel);
}
async function invalid(work,code='23514'){
 await assert.rejects(db.$transaction(work,{timeout:20000}),e=>e?.code==='P2010'&&e.meta?.code===code);
}

test('category hierarchy, image, merchandising order, approved unit and typed attributes persist',()=>rollback(async tx=>{
 const parent=await category(tx,{active:true});
 const photo=await tx.catalogImage.create({data:{mimeType:'image/png',bytes:Buffer.from([1])}});
 const child=await category(tx,{parentId:parent.id,imageId:photo.id,popularOrder:2,active:true});
 const unit=await tx.unitOfMeasure.create({data:{code:'CI'+key().slice(0,8),name:'Test bag',dimension:'COUNT',active:true}});
 await tx.categoryAllowedUnit.create({data:{categoryId:child.id,unitCode:unit.code}});
 await tx.categoryAttributeDefinition.create({data:{categoryId:child.id,key:'grade',label:'Grade',valueType:'CHOICE',choices:['A','B'],required:true}});
 await tx.categoryAttributeDefinition.create({data:{categoryId:child.id,key:'thickness',label:'Thickness',valueType:'DECIMAL',unitLabel:'mm'}});
 const loaded=await tx.category.findUniqueOrThrow({where:{id:child.id},include:{image:true,allowedUnits:true,attributeDefinitions:true}});
 assert.equal(loaded.parentId,parent.id);assert.equal(loaded.image.id,photo.id);assert.equal(loaded.popularOrder,2);
 assert.equal(loaded.allowedUnits[0].unitCode,unit.code);assert.equal(loaded.attributeDefinitions.length,2);
}));
test('physical product options group by family, while independent product and seller offers are retained',()=>rollback(async tx=>{
 const c=await category(tx);const b=await brand(tx);const f=await family(tx,c,b);
 const first=await product(tx,c,f,b,{netWeightKg:'12.500'});
 const second=await product(tx,c,f,b,{optionKey:'6-inch',optionLabel:'6 inch'});
 const standalone=await product(tx,c,null,b);
 const result=await tx.productFamily.findUniqueOrThrow({where:{id:f.id},include:{products:true}});
 assert.deepEqual(result.products.map(p=>p.id).sort(),[first.id,second.id].sort());
 assert.equal(first.netWeightKg.toFixed(3),'12.500');assert.equal(second.netWeightKg,null);assert.equal(standalone.familyId,null);
 const unit=await tx.unitOfMeasure.create({data:{code:'CI'+key().slice(0,8),name:'Test unit',dimension:'COUNT',active:true}});
 const suppliers=await Promise.all([1,2].map(i=>tx.supplier.create({data:{slug:key(),legalName:'Fixture '+i,displayName:'Fixture '+i,approval:'APPROVED'}})));
 for(const supplier of suppliers)await tx.supplierListing.create({data:{supplierId:supplier.id,productId:first.id,sku:key(),unitCode:unit.code,unitPrice:'12.50'}});
 assert.equal(await tx.supplierListing.count({where:{productId:first.id}}),2);
 assert.equal(await tx.product.count({where:{familyId:f.id}}),2);
}));
test('reject category self-parent and ancestor cycles',async()=>{
 await invalid(async tx=>{const c=await category(tx);await tx.$executeRaw`UPDATE "Category" SET "parentId"=${c.id}::uuid WHERE id=${c.id}::uuid`;});
 await invalid(async tx=>{const a=await category(tx);const b=await category(tx,{parentId:a.id});const c=await category(tx,{parentId:b.id});await tx.$executeRaw`UPDATE "Category" SET "parentId"=${c.id}::uuid WHERE id=${a.id}::uuid`;});
});
test('reject invalid popularity and malformed attribute definition',async()=>{
 await invalid(async tx=>{const c=await category(tx);await tx.$executeRaw`UPDATE "Category" SET "popularOrder"=-1 WHERE id=${c.id}::uuid`;});
 for(const choices of [null,'[]','[2]','[""]']){
  await invalid(async tx=>{const c=await category(tx);await tx.$executeRaw`INSERT INTO "CategoryAttributeDefinition" ("categoryId","key","label","valueType","choices") VALUES (${c.id}::uuid,'grade','Grade','CHOICE',${choices}::jsonb)`;});
 }
});
test('reject family mismatches, incomplete options, invalid weight and duplicate option key',async()=>{
 await invalid(async tx=>{const c=await category(tx);const other=await category(tx);const f=await family(tx,c);const p=await product(tx,other,null);await tx.$executeRaw`UPDATE "Product" SET "familyId"=${f.id}::uuid,"optionKey"='4-inch',"optionLabel"='4 inch' WHERE id=${p.id}::uuid`;});
 await invalid(async tx=>{const c=await category(tx);const b=await brand(tx);const f=await family(tx,c,b);const p=await product(tx,c,null);await tx.$executeRaw`UPDATE "Product" SET "familyId"=${f.id}::uuid,"optionKey"='4-inch',"optionLabel"='4 inch' WHERE id=${p.id}::uuid`;});
 await invalid(async tx=>{const c=await category(tx);const p=await product(tx,c,null);await tx.$executeRaw`UPDATE "Product" SET "optionKey"='4-inch' WHERE id=${p.id}::uuid`;});
 await invalid(async tx=>{const c=await category(tx);const p=await product(tx,c,null);await tx.$executeRaw`UPDATE "Product" SET "netWeightKg"=0 WHERE id=${p.id}::uuid`;});
 await invalid(async tx=>{const c=await category(tx);const f=await family(tx,c);await product(tx,c,f);const p=await product(tx,c,f,null,{optionKey:'6-inch',optionLabel:'6 inch'});await tx.$executeRaw`UPDATE "Product" SET "optionKey"='4-inch' WHERE id=${p.id}::uuid`;},'23505');
});
test('referenced family category/brand and a listed physical option key cannot be reassigned',async()=>{
 await invalid(async tx=>{const c=await category(tx);const other=await category(tx);const f=await family(tx,c);await tx.$executeRaw`UPDATE "ProductFamily" SET "categoryId"=${other.id}::uuid WHERE id=${f.id}::uuid`;});
 await invalid(async tx=>{const c=await category(tx);const f=await family(tx,c);const p=await product(tx,c,f);const supplier=await tx.supplier.create({data:{slug:key(),legalName:'Fixture',displayName:'Fixture',approval:'APPROVED'}});const unit=await tx.unitOfMeasure.create({data:{code:'CI'+key().slice(0,8),name:'Fixture',dimension:'COUNT',active:true}});await tx.supplierListing.create({data:{supplierId:supplier.id,productId:p.id,sku:key(),unitCode:unit.code,unitPrice:'12.50'}});await tx.$executeRaw`UPDATE "Product" SET "optionKey"='changed' WHERE id=${p.id}::uuid`;});
});

async function weightFixture(tx,{grouped=true,weight='50.000'}={}){
 const c=await category(tx);
 const f=grouped?await family(tx,c):null;
 const p=await product(tx,c,f,null,{name:'Cement 50 kg',netWeightKg:weight,...(grouped?{optionKey:'50-kg',optionLabel:'50 kg'}:{})});
 const supplier=await tx.supplier.create({data:{slug:key(),legalName:'Weight fixture',displayName:'Weight fixture',approval:'APPROVED'}});
 const unit=await tx.unitOfMeasure.create({data:{code:'CI'+key().slice(0,8),name:'Bag',dimension:'COUNT',active:true}});
 const listing=await tx.supplierListing.create({data:{supplierId:supplier.id,productId:p.id,sku:key(),unitCode:unit.code,unitPrice:'350.00'}});
 return {c,f,p,listing};
}
test('a listed 50 kg product cannot be changed to 25 kg, grouped or standalone',async()=>{
 for(const grouped of [true,false]){
  await invalid(async tx=>{
   const {p}=await weightFixture(tx,{grouped});
   const persisted=await tx.product.findUniqueOrThrow({where:{id:p.id}});
   assert.equal(persisted.netWeightKg.toFixed(3),'50.000');
   assert.equal(persisted.physicalIdentityLocked,true);
   await tx.$executeRaw`UPDATE "Product" SET "netWeightKg"=25 WHERE id=${p.id}::uuid`;
  });
 }
});
test('listed weight cannot be erased, set after unknown weight, or unlocked',async()=>{
 await invalid(async tx=>{const {p}=await weightFixture(tx);await tx.$executeRaw`UPDATE "Product" SET "netWeightKg"=NULL WHERE id=${p.id}::uuid`;});
 await invalid(async tx=>{const {p}=await weightFixture(tx,{weight:null});await tx.$executeRaw`UPDATE "Product" SET "netWeightKg"=25 WHERE id=${p.id}::uuid`;});
 await invalid(async tx=>{const {p}=await weightFixture(tx);await tx.$executeRaw`UPDATE "Product" SET "physicalIdentityLocked"=false,"netWeightKg"=25 WHERE id=${p.id}::uuid`;});
});
test('a retired listing still locks weight and the option label cannot disguise a weight change',async()=>{
 await invalid(async tx=>{const {p,listing}=await weightFixture(tx);await tx.supplierListing.update({where:{id:listing.id},data:{active:false,deletedAt:new Date()}});await tx.$executeRaw`UPDATE "Product" SET "netWeightKg"=25 WHERE id=${p.id}::uuid`;});
 await invalid(async tx=>{const {p}=await weightFixture(tx);await tx.$executeRaw`UPDATE "Product" SET "optionLabel"='25 kg' WHERE id=${p.id}::uuid`;});
});
test('listing cannot be redirected from 50 kg to a distinct 25 kg product',async()=>{
 await invalid(async tx=>{const {c,f,listing}=await weightFixture(tx);const replacement=await product(tx,c,f,null,{optionKey:'25-kg',optionLabel:'25 kg',netWeightKg:'25.000'});await tx.$executeRaw`UPDATE "SupplierListing" SET "productId"=${replacement.id}::uuid WHERE id=${listing.id}::uuid`;});
});
test('unlisted draft weight remains editable, a new 25 kg option is valid, and normal metadata and price edits survive',()=>rollback(async tx=>{
 const {c,f,p,listing}=await weightFixture(tx);
 const replacement=await product(tx,c,f,null,{optionKey:'25-kg',optionLabel:'25 kg',netWeightKg:'20.000'});
 const corrected=await tx.product.update({where:{id:replacement.id},data:{netWeightKg:'25.000'}});
 assert.equal(corrected.netWeightKg.toFixed(3),'25.000');
 assert.equal(corrected.physicalIdentityLocked,false);
 const unchanged=await tx.product.update({where:{id:p.id},data:{netWeightKg:'50.000',description:'Updated usage instructions'}});
 assert.equal(unchanged.netWeightKg.toFixed(3),'50.000');
 assert.equal(unchanged.physicalIdentityLocked,true);
 const repriced=await tx.supplierListing.update({where:{id:listing.id},data:{unitPrice:'365.00'}});
 assert.equal(repriced.unitPrice.toFixed(2),'365.00');assert.equal(repriced.productId,p.id);
 const newListing=await tx.supplierListing.create({data:{supplierId:listing.supplierId,productId:replacement.id,sku:key(),unitCode:listing.unitCode,unitPrice:'190.00'}});
 assert.equal(newListing.productId,replacement.id);
 assert.equal((await tx.product.findUniqueOrThrow({where:{id:replacement.id}})).physicalIdentityLocked,true);
}));
test('the first listing locks physical identity even after the last unused listing is deleted',async()=>{
 await invalid(async tx=>{const {p,listing}=await weightFixture(tx);await tx.supplierListing.delete({where:{id:listing.id}});await tx.$executeRaw`UPDATE "Product" SET "netWeightKg"=25 WHERE id=${p.id}::uuid`;});
});
