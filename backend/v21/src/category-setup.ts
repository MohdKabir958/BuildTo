import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,uuid,code,requiredString,boolean,integer} from './catalog-validation';
import {requireAdminPermission} from './permissions';
import {serializable} from './transaction';
import {normalizeIdentityText,sqlNormalizedIdentity} from './whitespace';
import {sanitizeCatalogPhoto} from './catalog-photos';
import {forceOffListings} from './catalog-forced-off';
type Tx=Prisma.TransactionClient;
export const categorySetupSelect={id:true,parentId:true,slug:true,name:true,displayOrder:true,popularOrder:true,imageId:true,active:true,createdAt:true} as const;
export function categorySetupDTO(c:Prisma.CategoryGetPayload<{select:typeof categorySetupSelect}>){return {...c,createdAt:c.createdAt.toISOString()};}
const missing=()=>new ApiError(404,'NOT_FOUND','Category not found.');
async function manager(tx:Tx,userId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${userId}::uuid FOR SHARE`;
 return requireAdminPermission(tx,userId,'CATALOG_APPROVE');
}
async function lockCategory(tx:Tx,id:string){
 uuid(id,'categoryId');await tx.$queryRaw`SELECT id FROM "Category" WHERE id=${id}::uuid FOR UPDATE`;
 const row=await tx.category.findUnique({where:{id},select:categorySetupSelect});if(!row)throw missing();return row;
}
export async function validateCategoryGraph(tx:Tx,id:string|null,parentId:string|null,name:string,slug:string,checkParent:boolean){
 await tx.$executeRaw`SELECT pg_advisory_xact_lock(541922,1101)`;
 const duplicates=await tx.$queryRaw<{id:string}[]>`SELECT id FROM "Category" WHERE (${id}::uuid IS NULL OR id<>${id}::uuid)
 AND (slug=${slug} OR ("parentId" IS NOT DISTINCT FROM ${parentId}::uuid AND ${sqlNormalizedIdentity(Prisma.sql`name`)}=${sqlNormalizedIdentity(Prisma.sql`${name}`)})) LIMIT 1`;
 if(duplicates.length)throw new ApiError(409,'DUPLICATE_CATEGORY','A category with this slug or sibling name already exists (including archived categories).');
 if(!parentId||!checkParent)return;
 const ancestors=await tx.$queryRaw<{id:string;active:boolean}[]>`WITH RECURSIVE a AS (SELECT id,"parentId",active FROM "Category" WHERE id=${parentId}::uuid UNION SELECT c.id,c."parentId",c.active FROM "Category" c JOIN a ON c.id=a."parentId") SELECT id,active FROM a`;
 if(id&&ancestors.some(a=>a.id===id))throw new ApiError(422,'CATEGORY_CYCLE','A category cannot be moved under itself or a descendant.');
 if(!ancestors.length||ancestors.some(a=>!a.active))throw new ApiError(422,'PARENT_CATEGORY_UNAVAILABLE','Choose an active parent with active ancestors.');
}
async function audit(tx:Tx,userId:string,id:string,action:string,before:Prisma.InputJsonValue,after:Prisma.InputJsonValue,role:string){
 await tx.auditEvent.create({data:{actorUserId:userId,actorRole:'ADMIN_'+role,entityType:'Category',entityId:id,action,beforeState:before,afterState:after}});
}
async function detail(tx:Tx,id:string){
 const row=await tx.category.findUnique({where:{id},select:{...categorySetupSelect,allowedUnits:{orderBy:{unitCode:'asc'},select:{unitCode:true,active:true,unit:{select:{name:true,active:true}}},take:101},attributeDefinitions:{orderBy:[{displayOrder:'asc'},{key:'asc'}],take:101}}});
 if(!row)throw missing();
 const {allowedUnits,attributeDefinitions,...c}=row;
 return {...categorySetupDTO(c),
  allowedUnits:allowedUnits.slice(0,100),
  allowedUnitsTruncated:allowedUnits.length>100,
  attributeDefinitions:attributeDefinitions.slice(0,100),
  attributeDefinitionsTruncated:attributeDefinitions.length>100};
}
export async function categoryDetail(db:PrismaClient,userId:string,id:string){
 uuid(id,'categoryId');return serializable(db,async tx=>{await manager(tx,userId);return detail(tx,id);});
}
export async function saveCategoryUnits(db:PrismaClient,userId:string,id:string,input:unknown){
 const o=record(input,['unitCodes']);if(!Array.isArray(o.unitCodes)||o.unitCodes.length>100)throw new ApiError(400,'INVALID_UNITS','Select up to 100 selling units.');
 const codes=o.unitCodes.map(x=>code(x,'unitCode',20));if(new Set(codes).size!==codes.length)throw new ApiError(400,'DUPLICATE_UNIT','Choose each unit once.');
 return serializable(db,async tx=>{
  const access=await manager(tx,userId);await lockCategory(tx,id);
  const valid=await tx.unitOfMeasure.count({where:{code:{in:codes},active:true}});
  if(valid!==codes.length)throw new ApiError(422,'UNIT_UNAVAILABLE','Choose active units from the unit master.');
  const before=await tx.categoryAllowedUnit.findMany({where:{categoryId:id},orderBy:{unitCode:'asc'},take:101});
  await tx.categoryAllowedUnit.updateMany({where:{categoryId:id,unitCode:{notIn:codes}},data:{active:false}});
  for(const unitCode of codes)await tx.categoryAllowedUnit.upsert({where:{categoryId_unitCode:{categoryId:id,unitCode}},create:{categoryId:id,unitCode,active:true},update:{active:true}});
  if(codes.length)
   // Removing a selling unit forces off offers using it in this category;
   // re-adding the unit later must not resurrect them.
   await forceOffListings(tx,{actorId:userId,actorRole:'ADMIN_'+access.role,
    reason:'CATEGORY_UNIT_REMOVED',
    where:{unitCode:{notIn:codes},product:{categoryId:id}}});
  const after=await tx.categoryAllowedUnit.findMany({where:{categoryId:id},orderBy:{unitCode:'asc'},take:101});
  await audit(tx,userId,id,'CATEGORY_UNITS_UPDATED',before,after,access.role);return detail(tx,id);
 });
}
export async function saveCategoryDefinition(db:PrismaClient,userId:string,id:string,key:string,input:unknown){
 if(!/^[a-z][a-z0-9_]{0,39}$/.test(key))throw new ApiError(400,'INVALID_SPEC_KEY','Use a lowercase key with letters, numbers or underscores (max 40).');
 const o=record(input,['label','valueType','unitLabel','choices','required','active','displayOrder']);
 const label=requiredString(o.label,'label',160),type=o.valueType;
 if(typeof type!=='string'||!['TEXT','DECIMAL','INTEGER','BOOLEAN','CHOICE'].includes(type))throw new ApiError(400,'INVALID_SPEC_TYPE','Choose a supported specification type.');
 const unitLabel=o.unitLabel==null?null:requiredString(o.unitLabel,'unitLabel',40);
 if(unitLabel&&!['DECIMAL','INTEGER'].includes(type))throw new ApiError(400,'INVALID_SPEC_UNIT','Only numeric specifications accept a unit label.');
 let choices:string[]|null=null;
 if(type==='CHOICE'){
  if(!Array.isArray(o.choices)||!o.choices.length||o.choices.length>50)throw new ApiError(400,'INVALID_SPEC_CHOICES','Provide 1–50 choices.');
  choices=o.choices.map(x=>normalizeIdentityText(requiredString(x,'choice',160)));
  if(choices.some(x=>!x))throw new ApiError(400,'INVALID_SPEC_CHOICES','Choices must be visible text.');
  // Identity-normalized: 'Bag', 'Bag\u2061' and fullwidth/NBSP variants
  // are one choice, not two (case-only comparison let them both in).
  if(new Set(choices.map(x=>normalizeIdentityText(x).toLowerCase())).size!==choices.length)throw new ApiError(400,'DUPLICATE_SPEC_CHOICE','Choices must be unique.');
 }else if(o.choices!=null)throw new ApiError(400,'INVALID_SPEC_CHOICES','Only choice specifications accept choices.');
 const data={label,valueType:type,unitLabel,choices:choices??Prisma.DbNull,required:boolean(o.required,'required'),active:boolean(o.active,'active'),displayOrder:integer(o.displayOrder,'displayOrder',0,1000000)};
 return serializable(db,async tx=>{
  const access=await manager(tx,userId);await lockCategory(tx,id);
  const where={categoryId_key:{categoryId:id,key}};
  const old=await tx.categoryAttributeDefinition.findUnique({where});
  // Never change the meaning of an existing key. Retire it and create a new key.
  if(old&&(old.valueType!==type||old.unitLabel!==unitLabel||JSON.stringify(old.choices)!==JSON.stringify(choices)))throw new ApiError(409,'SPEC_IDENTITY_LOCKED','Archive this definition and create a new key to change its type, unit or choices.');
  const saved=await tx.categoryAttributeDefinition.upsert({where,create:{categoryId:id,key,...data},update:data});
  await audit(tx,userId,id,'CATEGORY_SPECIFICATION_UPDATED',old??{},saved,access.role);return detail(tx,id);
 });
}
export async function uploadCategoryImage(db:PrismaClient,userId:string,id:string,body:unknown,declared:string){
 if(!Buffer.isBuffer(body)||!body.length)throw new ApiError(415,'UNSUPPORTED_IMAGE','Choose a supported image file.');
 await requireAdminPermission(db,userId,'CATALOG_APPROVE'); // before decode; manager() re-checks in tx
 const {mimeType,bytes:safeBytes}=await sanitizeCatalogPhoto(body,declared);
 return serializable(db,async tx=>{
  const access=await manager(tx,userId);const old=await lockCategory(tx,id);
  const image=await tx.catalogImage.create({data:{mimeType,bytes:safeBytes,uploadedByUserId:userId,reviewStatus:'APPROVED',decodeVerifiedAt:new Date()},select:{id:true}});
  await tx.category.update({where:{id},data:{imageId:image.id}});
  await audit(tx,userId,id,'CATEGORY_IMAGE_REPLACED',{imageId:old.imageId},{imageId:image.id},access.role);return detail(tx,id);
 });
}
export async function categoryImagePreview(db:PrismaClient,userId:string,id:string){
 uuid(id,'categoryId');await requireAdminPermission(db,userId,'CATALOG_APPROVE');
 const row=await db.category.findUnique({where:{id},select:{image:{select:{mimeType:true,bytes:true,reviewStatus:true}}}});
 if(!row)throw missing();
 return {dataUrl:row.image?.reviewStatus==='APPROVED'?'data:'+row.image.mimeType+';base64,'+Buffer.from(row.image.bytes).toString('base64'):null};
}
