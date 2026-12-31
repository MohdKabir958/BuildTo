import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,uuid,code,requiredString,boolean,requireNonemptyPatch} from './catalog-validation';
import {requireAdminPermission} from './permissions';
import {serializable} from './transaction';
import {activeCategoryIds} from './catalog-visibility';
import {forceOffListings} from './catalog-forced-off';
import {normalizeIdentityText,sqlNormalizedIdentity} from './whitespace';
type Tx=Prisma.TransactionClient;
export const productSetupSelect={id:true,code:true,name:true,categoryId:true,brandId:true,familyId:true,optionKey:true,optionLabel:true,netWeightKg:true,physicalIdentityLocked:true,description:true,hsnCode:true,specification:true,active:true} as const;
export function productSetupDTO(p:Prisma.ProductGetPayload<{select:typeof productSetupSelect}>){return {...p,netWeightKg:p.netWeightKg?.toString()??null};}
const familySelect={id:true,code:true,name:true,categoryId:true,brandId:true,active:true} as const;
export const locked=()=>new ApiError(409,'PHYSICAL_IDENTITY_LOCKED','Listed physical identity is immutable. Create a distinct product option instead.');
export async function validateCategory(tx:Tx,categoryId:string){
 if(!(await activeCategoryIds(tx,categoryId)).includes(categoryId))throw new ApiError(422,'CATEGORY_INACTIVE','Choose a category with active ancestry.');
}
export async function validateFamily(tx:Tx,familyId:string,categoryId:string,brandId:string|null,active:boolean){
 const f=await tx.productFamily.findUnique({where:{id:familyId}});
 if(!f||f.categoryId!==categoryId||f.brandId!==brandId)throw new ApiError(422,'FAMILY_MISMATCH','Family category and brand must match the product.');
 if(active&&!f.active)throw new ApiError(409,'FAMILY_INACTIVE','Activate the family before publishing its options.');
}
export async function validateOption(tx:Tx,familyId:string|null,key:string|null,label:string|null,id?:string){
 if(!familyId){if(key!==null||label!==null)throw new ApiError(422,'INVALID_OPTION','Standalone products cannot have family option keys or labels.');return;}
 if(!key||!label)throw new ApiError(422,'INVALID_OPTION','Family options require a unique key and label.');
 // optionKey is an ASCII slug (case-only variance), but optionLabel is
 // free text: Prisma insensitive equals missed NBSP/fullwidth/format-
 // char variants ('50 kg Bag' vs '50\u00A0kg Bag\u2061'), minting a
 // duplicate option. Compare both sides identity-normalized in SQL.
 const duplicates=await tx.$queryRaw<{id:string}[]>`SELECT id FROM "Product"
  WHERE "familyId"=${familyId}::uuid
   AND (${id??null}::uuid IS NULL OR id<>${id??null}::uuid)
   AND (lower("optionKey")=lower(${key})
    OR ${sqlNormalizedIdentity(Prisma.sql`"optionLabel"`)}
       =${sqlNormalizedIdentity(Prisma.sql`${label}`)})
  LIMIT 1`;
 if(duplicates.length)throw new ApiError(409,'DUPLICATE_OPTION','This family already has that option key or label (including archived options).');
}
// A CHOICE value that is only an invisible/whitespace/fullwidth variant
// of a defined choice is that choice; store the canonical spelling.
const canonicalChoice=(choices:unknown,value:unknown)=>
 typeof value==='string'&&Array.isArray(choices)?choices.find(
  c=>typeof c==='string'&&normalizeIdentityText(c).toLowerCase()===
   normalizeIdentityText(value).toLowerCase()):undefined;
const plain=(v:Prisma.JsonValue|Prisma.InputJsonObject)=>v&&typeof v==='object'&&!Array.isArray(v)?v as Record<string,Prisma.JsonValue>:{};
// Definitions are direct-category rules, not inferred inherited schemas.
// Archived and pre-existing legacy values are retained, not silently erased.
export async function validateTypedSpecs(tx:Tx,categoryId:string,input:Prisma.InputJsonObject,previous?:Prisma.JsonValue,identityLocked=false){
 const old=plain(previous??{}),next=plain(input);
 const defs=await tx.categoryAttributeDefinition.findMany({where:{categoryId}});
 const byKey=new Map(defs.map(d=>[d.key,d]));
 const out:Record<string,Prisma.JsonValue>={...next};
 for(const [key,value] of Object.entries(old)){
  const def=byKey.get(key);
  if(!def?.active||identityLocked){
   if(Object.prototype.hasOwnProperty.call(next,key)&&JSON.stringify(next[key])!==JSON.stringify(value))throw new ApiError(409,identityLocked?'PHYSICAL_SPEC_LOCKED':'HISTORICAL_SPEC_LOCKED','Existing specification '+key+' is protected. Create a distinct option for a changed physical value.');
   out[key]=value;
  }
 }
 for(const [key,value] of Object.entries(next)){
  const def=byKey.get(key);
  if(!def?.active){
   if(Object.prototype.hasOwnProperty.call(old,key))continue;
   // Preserve legacy flat spec compatibility for categories without definitions.
   if(defs.length||identityLocked)throw new ApiError(422,'UNKNOWN_SPECIFICATION','Specification '+key+' is not an active category definition.');
   continue;
  }
  let valid=false;
  switch(def.valueType){
   case 'TEXT':valid=typeof value==='string'&&value.trim().length>0;break;
   case 'BOOLEAN':valid=typeof value==='boolean';break;
   case 'INTEGER':valid=typeof value==='number'&&Number.isSafeInteger(value);break;
   case 'DECIMAL':valid=typeof value==='number'&&Number.isFinite(value)&&Math.abs(value)<=1e12;break;
   case 'CHOICE':{const c=canonicalChoice(def.choices,value);valid=c!==undefined;if(c!==undefined)out[key]=c;break;}
  }
  if(!valid)throw new ApiError(422,'INVALID_TYPED_SPECIFICATION','Invalid '+def.label+' ('+def.valueType+').');
 }
 for(const def of defs.filter(d=>d.active)){
  const value=out[def.key];
  if(def.required&&(value===undefined||value===null||value===''))throw new ApiError(422,'REQUIRED_SPECIFICATION','Required specification: '+def.label+'.');
  if(value!==undefined&&!Object.prototype.hasOwnProperty.call(next,def.key)){
   // A retained value must still satisfy the current schema.
   let valid=false;
   switch(def.valueType){
    case 'TEXT':valid=typeof value==='string'&&value.trim().length>0;break;
    case 'BOOLEAN':valid=typeof value==='boolean';break;
    case 'INTEGER':valid=typeof value==='number'&&Number.isSafeInteger(value);break;
    case 'DECIMAL':valid=typeof value==='number'&&Number.isFinite(value)&&Math.abs(value)<=1e12;break;
    case 'CHOICE':valid=canonicalChoice(def.choices,value)!==undefined;break;
   }
   if(!valid)throw new ApiError(422,'INVALID_TYPED_SPECIFICATION','Invalid '+def.label+' ('+def.valueType+').');
  }
 }
 return out as Prisma.InputJsonObject;
}
async function manager(tx:Tx,actor:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${actor}::uuid FOR SHARE`;
 return requireAdminPermission(tx,actor,'CATALOG_APPROVE');
}
export async function families(db:PrismaClient,actor:string,q:{limit?:number;cursor?:string}){
 await requireAdminPermission(db,actor,'CATALOG_APPROVE');
 const limit=q.limit??25;if(!Number.isSafeInteger(limit)||limit<1||limit>50)throw new ApiError(400,'INVALID_LIMIT','Limit must be 1–50.');
 if(q.cursor!==undefined)uuid(q.cursor,'cursor');
 const rows=await db.productFamily.findMany({where:q.cursor?{id:{gt:q.cursor}}:{},select:familySelect,orderBy:{id:'asc'},take:limit+1});
 return {items:rows.slice(0,limit),nextCursor:rows.length>limit?rows[limit-1].id:null};
}
export async function createFamily(db:PrismaClient,actor:string,input:unknown){
 const o=record(input,['code','name','categoryId','brandId']);
 const data={code:code(o.code,'code',80),name:requiredString(o.name,'name',240),categoryId:uuid(o.categoryId,'categoryId'),brandId:o.brandId==null?null:uuid(o.brandId,'brandId'),active:false};
 return serializable(db,async tx=>{
  const access=await manager(tx,actor);await validateCategory(tx,data.categoryId);
  if(data.brandId&&!await tx.brand.findUnique({where:{id:data.brandId}}))throw new ApiError(422,'BRAND_NOT_FOUND','Choose an existing brand.');
  const f=await tx.productFamily.create({data,select:familySelect});
  await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,entityType:'ProductFamily',entityId:f.id,action:'CATALOG_FAMILY_CREATED',afterState:f}});
  return f;
 });
}
export async function updateFamily(db:PrismaClient,actor:string,id:string,input:unknown){
 uuid(id,'familyId');const o=record(input,['name','active']);requireNonemptyPatch(o);
 const data:{name?:string;active?:boolean}={};
 if(o.name!==undefined)data.name=requiredString(o.name,'name',240);
 if(o.active!==undefined)data.active=boolean(o.active,'active');
 return serializable(db,async tx=>{
  const access=await manager(tx,actor);await tx.$queryRaw`SELECT id FROM "ProductFamily" WHERE id=${id}::uuid FOR UPDATE`;
  const old=await tx.productFamily.findUnique({where:{id},select:familySelect});if(!old)throw new ApiError(404,'NOT_FOUND','Family not found.');
  if(data.active===true)await validateCategory(tx,old.categoryId);
  if(data.active===false&&await tx.product.count({where:{familyId:id,active:true}}))throw new ApiError(409,'FAMILY_IN_USE','Archive active product options first.');
  const f=await tx.productFamily.update({where:{id},data,select:familySelect});
  if(data.active===false&&old.active)
   await forceOffListings(tx,{actorId:actor,actorRole:'ADMIN_'+access.role,
    reason:'FAMILY_DEACTIVATED',where:{product:{familyId:id}}});
  await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'ADMIN_'+access.role,entityType:'ProductFamily',entityId:f.id,action:'CATALOG_FAMILY_UPDATED',beforeState:old,afterState:f}});
  return f;
 });
}
export async function productSetupDetail(db:PrismaClient,actor:string,id:string){
 uuid(id,'productId');return serializable(db,async tx=>{
  await manager(tx,actor);
  const p=await tx.product.findUnique({where:{id},select:productSetupSelect});if(!p)throw new ApiError(404,'NOT_FOUND','Product not found.');
  return productSetupDTO(p);
 });
}
