import {serializable} from './transaction';
import {randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,slug,requiredString,code,uuid,integer,boolean,
 exactDecimal,specification,requireNonemptyPatch} from './catalog-validation';
import {requireAdminPermission} from './permissions';
import {publishOutbox} from './outbox';
import {categorySetupSelect,categorySetupDTO,validateCategoryGraph} from './category-setup';
import {productSetupSelect,productSetupDTO,validateCategory,validateFamily,validateOption,validateTypedSpecs,locked} from './product-setup';
import {forceOffListings} from './catalog-forced-off';
import {normalizeIdentityText} from './whitespace';
// Identity fields (category name, option label) are stored canonical:
// invisible format chars / NBSP / fullwidth variants never persist.
const identityString=(x:unknown,name:string,max:number)=>{
 const value=normalizeIdentityText(requiredString(x,name,max));
 if(!value)throw new ApiError(400,'INVALID_'+name.toUpperCase(),'Invalid '+name+'.');
 return value;};

type Tx=Prisma.TransactionClient;
async function admin(tx:Tx,userId:string) {
  // Force a row lock so an in-flight revocation cannot overtake this mutation.
  await tx.$queryRaw(Prisma.sql`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${userId}::uuid FOR SHARE`);
  return requireAdminPermission(tx,userId,'CATALOG_APPROVE');
}
async function audit(tx:Tx,actorUserId:string,entityType:string,entityId:string,action:string,role:string) {
  await tx.auditEvent.create({data:{actorUserId,actorRole:'ADMIN_'+role,action,entityType,entityId}});
  await publishOutbox(tx,{eventKey:'catalog:'+randomUUID(),aggregateType:entityType,
    aggregateId:entityId,eventType:action,payload:{entityId,entityType}});
}
const serial=serializable;

export async function createCategory(db:PrismaClient,actor:string,input:unknown) {
 const o=record(input,['slug','name','parentId','displayOrder']);
 const values={
   slug:slug(o.slug,'slug',140),
   name:identityString(o.name,'name',160),
   parentId:o.parentId===undefined||o.parentId===null?null:uuid(o.parentId,'parentId'),
   displayOrder:o.displayOrder===undefined?0:integer(o.displayOrder,'displayOrder',0,1000000),
 };
 return serial(db,async tx=>{
   const access=await admin(tx,actor);
   await validateCategoryGraph(tx,null,values.parentId,values.name,values.slug,true);
   const created=await tx.category.create({data:{...values,active:false},select:categorySetupSelect});
   await audit(tx,actor,'Category',created.id,'CATALOG_CATEGORY_CREATED',access.role);
   return categorySetupDTO(created);
 });
}
export async function updateCategory(db:PrismaClient,actor:string,id:string,input:unknown) {
 uuid(id,'categoryId');
 const o=record(input,['name','displayOrder','active','parentId','popularOrder','imageId']);
 requireNonemptyPatch(o);
 const data:{
   name?:string;displayOrder?:number;active?:boolean;parentId?:string|null;popularOrder?:number|null;imageId?:string|null
 }={};
 if(o.name!==undefined)data.name=identityString(o.name,'name',160);
 if(o.displayOrder!==undefined)data.displayOrder=integer(o.displayOrder,'displayOrder',0,1000000);
 if(o.active!==undefined)data.active=boolean(o.active,'active');
 if(o.parentId!==undefined)data.parentId=o.parentId===null?null:uuid(o.parentId,'parentId');
 if(o.popularOrder!==undefined)data.popularOrder=o.popularOrder===null?null:integer(o.popularOrder,'popularOrder',0,1000000);
 if(o.imageId!==undefined)data.imageId=o.imageId===null?null:uuid(o.imageId,'imageId');
 return serial(db,async tx=>{
   const access=await admin(tx,actor);
   await tx.$executeRaw`SELECT pg_advisory_xact_lock(541922,1101)`;
   const cat=await tx.category.findUnique({where:{id},select:categorySetupSelect});
   if(!cat)throw new ApiError(404,'NOT_FOUND','Resource not found.');
   const parent=data.parentId===undefined?cat.parentId:data.parentId;
   if(data.name!==undefined||data.parentId!==undefined||data.active===true)await validateCategoryGraph(tx,id,parent,data.name??cat.name,cat.slug,data.parentId!==undefined||data.active===true);
   if(data.imageId&&!await tx.catalogImage.findFirst({where:{id:data.imageId,reviewStatus:'APPROVED',decodeVerifiedAt:{not:null},uploadedBySupplierId:null,proposedProductId:null},select:{id:true}}))throw new ApiError(422,'CATEGORY_IMAGE_UNAVAILABLE','Choose an approved admin category image.');
   if(data.active===false && cat.active){
     const [products,children]=await Promise.all([
       tx.product.count({where:{categoryId:id,active:true}}),
       tx.category.count({where:{parentId:id,active:true}})
     ]);
     if(products||children)throw new ApiError(409,'CATEGORY_IN_USE','Deactivate products and child categories first.');
   }
   const updated=await tx.category.update({where:{id},data,select:categorySetupSelect});
   if(data.active===false&&cat.active){
    // Deactivation forces offers off in the whole subtree so reactivating
    // the category cannot silently resurrect them.
    const subtree=await tx.$queryRaw<{id:string}[]>`WITH RECURSIVE t AS (
     SELECT id FROM "Category" WHERE id=${id}::uuid
     UNION SELECT c.id FROM "Category" c JOIN t ON c."parentId"=t.id)
     SELECT id FROM t`;
    await forceOffListings(tx,{actorId:actor,actorRole:'ADMIN_'+access.role,
     reason:'CATEGORY_DEACTIVATED',
     where:{product:{categoryId:{in:subtree.map(r=>r.id)}}}});
   }
   await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,action:'CATALOG_CATEGORY_UPDATED',entityType:'Category',entityId:id,beforeState:categorySetupDTO(cat),afterState:categorySetupDTO(updated)}});
   await publishOutbox(tx,{eventKey:'catalog:'+randomUUID(),aggregateType:'Category',aggregateId:id,eventType:'CATALOG_CATEGORY_UPDATED',payload:{entityId:id,entityType:'Category'}});
   return categorySetupDTO(updated);
 });
}
export async function createBrand(db:PrismaClient,actor:string,input:unknown) {
 const o=record(input,['slug','name']);
 const data={slug:slug(o.slug,'slug',160),name:requiredString(o.name,'name',160)};
 return serial(db,async tx=>{
   const access=await admin(tx,actor);
   const row=await tx.brand.create({data,select:{id:true,slug:true,name:true}});
   await audit(tx,actor,'Brand',row.id,'CATALOG_BRAND_CREATED',access.role);
   return row;
 });
}
function hsn(input:unknown) {
 if(input===null)return null;
 if(typeof input!=='string'||!/^[0-9]{4,12}$/.test(input))
  throw new ApiError(400,'INVALID_HSN','HSN must contain 4–12 digits.');
 return input;
}
export async function createProduct(db:PrismaClient,actor:string,input:unknown) {
 const o=record(input,['code','name','categoryId','brandId','description','hsnCode','specification','familyId','optionKey','optionLabel','netWeightKg']);
 const data={
   code:code(o.code,'code',80),name:requiredString(o.name,'name',240),
   categoryId:uuid(o.categoryId,'categoryId'),
   brandId:o.brandId===undefined||o.brandId===null?null:uuid(o.brandId,'brandId'),
   description:o.description===undefined||o.description===null?null:requiredString(o.description,'description',4000),
   hsnCode:o.hsnCode===undefined?null:hsn(o.hsnCode),
   specification:o.specification===undefined?{}:specification(o.specification),
   familyId:o.familyId==null?null:uuid(o.familyId,'familyId'),
   optionKey:o.optionKey==null?null:slug(o.optionKey,'optionKey',120),
   optionLabel:o.optionLabel==null?null:identityString(o.optionLabel,'optionLabel',160),
   netWeightKg:o.netWeightKg==null?null:exactDecimal(o.netWeightKg,'netWeightKg',15,3,true),
   active:false,
 };
 return serial(db,async tx=>{
   const access=await admin(tx,actor);
   await validateCategory(tx,data.categoryId);
   if(data.familyId)await validateFamily(tx,data.familyId,data.categoryId,data.brandId,false);
   await validateOption(tx,data.familyId,data.optionKey,data.optionLabel);
   data.specification=await validateTypedSpecs(tx,data.categoryId,data.specification);
   if(data.brandId && !(await tx.brand.findUnique({where:{id:data.brandId},select:{id:true}})))
     throw new ApiError(422,'BRAND_NOT_FOUND','Brand does not exist.');
   const row=await tx.product.create({data,select:productSetupSelect});
   await audit(tx,actor,'Product',row.id,'CATALOG_PRODUCT_CREATED',access.role);
   return productSetupDTO(row);
 });
}
export async function updateProduct(db:PrismaClient,actor:string,id:string,input:unknown) {
 uuid(id,'productId');
 const o=record(input,['name','description','hsnCode','specification','active','optionKey','optionLabel','netWeightKg']);
 requireNonemptyPatch(o);
 const data:{
   name?:string;description?:string|null;hsnCode?:string|null;
   specification?:Prisma.InputJsonObject;active?:boolean;optionKey?:string|null;optionLabel?:string|null;netWeightKg?:Prisma.Decimal|null
 }={};
 if(o.name!==undefined)data.name=requiredString(o.name,'name',240);
 if(o.description!==undefined)data.description=o.description===null?null:requiredString(o.description,'description',4000);
 if(o.hsnCode!==undefined)data.hsnCode=hsn(o.hsnCode);
 if(o.specification!==undefined)data.specification=specification(o.specification);
 if(o.optionKey!==undefined)data.optionKey=o.optionKey===null?null:slug(o.optionKey,'optionKey',120);
 if(o.optionLabel!==undefined)data.optionLabel=o.optionLabel===null?null:identityString(o.optionLabel,'optionLabel',160);
 if(o.netWeightKg!==undefined)data.netWeightKg=o.netWeightKg===null?null:exactDecimal(o.netWeightKg,'netWeightKg',15,3,true);
 if(o.active!==undefined)data.active=boolean(o.active,'active');
 return serial(db,async tx=>{
   const access=await admin(tx,actor);
   await tx.$queryRaw`SELECT id FROM "Product" WHERE id=${id}::uuid FOR UPDATE`;
   const previous=await tx.product.findUnique({where:{id},select:productSetupSelect});
   if(!previous)throw new ApiError(404,'NOT_FOUND','Resource not found.');
   const key=data.optionKey===undefined?previous.optionKey:data.optionKey;
   const label=data.optionLabel===undefined?previous.optionLabel:data.optionLabel;
   const weight=data.netWeightKg===undefined?previous.netWeightKg:data.netWeightKg;
   if(previous.physicalIdentityLocked&&(key!==previous.optionKey||normalizeIdentityText(label??'')!==normalizeIdentityText(previous.optionLabel??'')||(weight?.toString()??null)!==(previous.netWeightKg?.toString()??null)))throw locked();
   if(data.optionKey!==undefined||data.optionLabel!==undefined)await validateOption(tx,previous.familyId,key,label,id);
   if(data.active===true){
     await validateCategory(tx,previous.categoryId);
     const photo=await tx.productGalleryImage.findFirst({where:{productId:id,image:{reviewStatus:'APPROVED',decodeVerifiedAt:{not:null}}},select:{imageId:true}});
     if(!photo)throw new ApiError(422,'PRODUCT_PHOTO_REQUIRED','Add an approved gallery photo before publishing.');
     if(previous.familyId)await validateFamily(tx,previous.familyId,previous.categoryId,previous.brandId,true);
   }
   if(data.specification!==undefined||data.active===true) data.specification=await validateTypedSpecs(tx,previous.categoryId,data.specification??specification(previous.specification),previous.specification,previous.physicalIdentityLocked);
   const row=await tx.product.update({where:{id},data,select:productSetupSelect});
   if(data.active===false&&previous.active)
    await forceOffListings(tx,{actorId:actor,actorRole:'ADMIN_'+access.role,
     reason:'PRODUCT_DEACTIVATED',where:{productId:id}});
   await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,action:'CATALOG_PRODUCT_UPDATED',entityType:'Product',entityId:id,beforeState:productSetupDTO(previous),afterState:productSetupDTO(row)}});
   await publishOutbox(tx,{eventKey:'catalog:'+randomUUID(),aggregateType:'Product',aggregateId:id,eventType:'CATALOG_PRODUCT_UPDATED',payload:{entityId:id,entityType:'Product'}});
   return productSetupDTO(row);
 });
}
export async function addProductConversion(db:PrismaClient,actor:string,id:string,input:unknown) {
 uuid(id,'productId');
 const o=record(input,['fromUnit','toUnit','multiplier']);
 const fromUnit=code(o.fromUnit,'fromUnit',20);
 const toUnit=code(o.toUnit,'toUnit',20);
 if(fromUnit===toUnit)throw new ApiError(400,'INVALID_CONVERSION','Use different units.');
 const multiplier=exactDecimal(o.multiplier,'multiplier',15,9,true);
 return serial(db,async tx=>{
   const access=await admin(tx,actor);
   if(!await tx.product.findUnique({where:{id},select:{id:true}}))
     throw new ApiError(404,'NOT_FOUND','Product not found.');
   const units=await tx.unitOfMeasure.findMany({where:{code:{in:[fromUnit,toUnit]},active:true},select:{code:true}});
   if(units.length!==2)throw new ApiError(422,'UNIT_UNAVAILABLE','Both units must be active.');
   const row=await tx.productUnitConversion.create({data:{productId:id,fromUnit,toUnit,multiplier},
     select:{id:true,productId:true,fromUnit:true,toUnit:true,multiplier:true}});
   await audit(tx,actor,'ProductUnitConversion',row.id,'CATALOG_CONVERSION_CREATED',access.role);
   return {...row,multiplier:row.multiplier.toString()};
 });
}
