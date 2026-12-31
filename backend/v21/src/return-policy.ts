import type {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,uuid,requiredString,integer,boolean} from './catalog-validation';
import {requireAdminPermission} from './permissions';
import {serializable} from './transaction';
import {containsLiteral,cappedResult,parseChoiceCursor,keysetWhere} from './pagination';
type Tx=Prisma.TransactionClient;
function invalid(message:string):never{throw new ApiError(400,'INVALID_RETURN_POLICY',message);}
function conflict(message:string):never{throw new ApiError(409,'RETURN_POLICY_CONFLICT',message);}
function missing():never{throw new ApiError(404,'NOT_FOUND','Return policy or offer not found.');}
async function manager(tx:Tx,userId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${userId}::uuid FOR SHARE`;
 return requireAdminPermission(tx,userId,'RETURN_POLICY_MANAGE');
}
async function lockVersions(tx:Tx){
 await tx.$queryRaw`SELECT pg_advisory_xact_lock(541922,1107)::text AS locked`;
}
function date(x:unknown):Date{
 if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(x))return invalid('Use a UTC ISO timestamp.');
 const d=new Date(x);
 if(!Number.isFinite(d.valueOf())||d.toISOString()!==x.replace(/(\d{2})Z$/,'$1.000Z')&&d.toISOString()!==x)return invalid('Invalid effective timestamp.');
 return d;
}
type ReturnPolicyRow={id:string;scope:string;scopeKey:string;categoryId:string|null;
 listingId:string|null;platformVersionId:string|null;version:number;
 returnsAllowed:boolean;exchangeAllowed:boolean;windowDays:number|null;
 reviewStatus:string;effectiveFrom:Date|null};
/** Audit before/after whitelist: policy structure only. Free-text title/
 * conditions/exclusions/support instructions and reviewer identities are
 * never dumped into the audit log. */
export function returnPolicyAuditState(r:ReturnPolicyRow){
 return {id:r.id,scope:r.scope,categoryId:r.categoryId,listingId:r.listingId,
  platformVersionId:r.platformVersionId,version:r.version,
  returnsAllowed:r.returnsAllowed,exchangeAllowed:r.exchangeAllowed,
  windowDays:r.windowDays,reviewStatus:r.reviewStatus,
  effectiveFrom:r.effectiveFrom?.toISOString()??null};
}
async function audit(tx:Tx,userId:string,role:string,id:string,action:string,
 before?:ReturnPolicyRow,after?:ReturnPolicyRow){
 await tx.auditEvent.create({data:{actorUserId:userId,actorRole:'ADMIN_'+role,entityType:'ReturnPolicyVersion',entityId:id,action,
  ...(before?{beforeState:returnPolicyAuditState(before)}:{}),
  ...(after?{afterState:returnPolicyAuditState(after)}:{})}});
}
const termFields=['title','returnsAllowed','exchangeAllowed','windowDays','conditions','exclusions','supportInstructions'] as const;
function terms(o:Record<string,unknown>){
 const returnsAllowed=boolean(o.returnsAllowed,'returnsAllowed'),exchangeAllowed=boolean(o.exchangeAllowed,'exchangeAllowed');
 if(!returnsAllowed&&!exchangeAllowed&&o.windowDays!==null)invalid('Window must be null when neither return nor exchange is offered.');
 return {title:requiredString(o.title,'title',160),returnsAllowed,exchangeAllowed,
 windowDays:returnsAllowed||exchangeAllowed?integer(o.windowDays,'windowDays',0,2147483647):null,
 conditions:requiredString(o.conditions,'conditions',4000),exclusions:requiredString(o.exclusions,'exclusions',4000),
 supportInstructions:requiredString(o.supportInstructions,'supportInstructions',1000)};
}
async function currentRoot(tx:Tx,at:Date){
 const rows=await tx.$queryRaw<{id:string}[]>`SELECT id FROM "ReturnPolicyVersion" WHERE scope='PLATFORM' AND "effectiveFrom"<=${at} AND ("reviewStatus"='APPROVED' OR ("reviewStatus"='REVOKED' AND "revokedAt">="effectiveFrom")) ORDER BY "effectiveFrom" DESC,id LIMIT 1`;
 return rows[0]?tx.returnPolicyVersion.findUnique({where:{id:rows[0].id}}):null;
}
export async function createReturnPolicy(db:PrismaClient,userId:string,input:unknown){
 const o=record(input,['scope','categoryId','listingId','platformVersionId',...termFields]);
 const scope=o.scope;if(scope!=='PLATFORM'&&scope!=='CATEGORY'&&scope!=='LISTING')return invalid('Choose PLATFORM, CATEGORY or LISTING.');
 const categoryId=scope==='CATEGORY'?uuid(o.categoryId,'categoryId').toLowerCase():null;
 const listingId=scope==='LISTING'?uuid(o.listingId,'listingId').toLowerCase():null;
 const platformVersionId=scope==='PLATFORM'?null:uuid(o.platformVersionId,'platformVersionId').toLowerCase();
 if((scope!=='CATEGORY'&&o.categoryId!==undefined&&o.categoryId!==null)||(scope!=='LISTING'&&o.listingId!==undefined&&o.listingId!==null)||(scope==='PLATFORM'&&o.platformVersionId!==undefined&&o.platformVersionId!==null))invalid('Scope identifiers must match the selected scope.');
 const scopeKey=scope==='PLATFORM'?scope:scope+':'+(categoryId??listingId);
 const data=terms(o);
 return serializable(db,async tx=>{
  const {role}=await manager(tx,userId);await lockVersions(tx);
  if(categoryId&&!await tx.category.findUnique({where:{id:categoryId},select:{id:true}}))missing();
  if(listingId&&!await tx.supplierListing.findUnique({where:{id:listingId},select:{id:true}}))missing();
  if(platformVersionId){
   const root=await tx.returnPolicyVersion.findUnique({where:{id:platformVersionId}});
   if(!root||root.scope!=='PLATFORM'||root.reviewStatus!=='APPROVED')conflict('Overrides require an approved platform version.');
  }
  const latest=await tx.returnPolicyVersion.findFirst({where:{scopeKey},orderBy:{version:'desc'},select:{version:true}});
  const row=await tx.returnPolicyVersion.create({data:{...data,scope,scopeKey,categoryId,listingId,platformVersionId,version:(latest?.version??0)+1}});
  await audit(tx,userId,role,row.id,'RETURN_POLICY_DRAFT_CREATED',undefined,row);return row;
 });
}
export async function listReturnPolicies(db:PrismaClient,userId:string,page:number,status?:string){
 const skip=integer(page,'page',0,100000)*50;
 if(status!==undefined&&!['DRAFT','APPROVED','REJECTED','REVOKED'].includes(status))invalid('Invalid review status.');
 return serializable(db,async tx=>{
  await manager(tx,userId);
  const rows=await tx.returnPolicyVersion.findMany({where:status?{reviewStatus:status}:{},include:{category:{select:{name:true}},listing:{select:{sku:true,product:{select:{name:true}},supplier:{select:{displayName:true}}}},platformVersion:{select:{title:true,version:true}}},orderBy:[{createdAt:'desc'},{id:'desc'}],skip,take:51});
  const items=await Promise.all(rows.slice(0,50).map(async r=>{
   const creator=r.reviewStatus==='DRAFT'?await tx.auditEvent.findFirst({where:{entityType:'ReturnPolicyVersion',entityId:r.id,action:'RETURN_POLICY_DRAFT_CREATED'},select:{actorUserId:true}}):null;
   const canReview=r.reviewStatus==='DRAFT'&&!!creator?.actorUserId&&creator.actorUserId!==userId;
   return {...r,canReview,reviewBlockReason:r.reviewStatus==='DRAFT'&&!canReview?(creator?.actorUserId===userId?'Needs another reviewer':'Draft provenance unavailable'):null};
  }));
  return {items,nextPage:rows.length>50?page+1:null,nextCursor:null,hasMore:rows.length>50,truncated:rows.length>50};
 });
}
export async function reviewReturnPolicy(db:PrismaClient,userId:string,id:string,input:unknown){
 uuid(id,'id');
 const o=record(input,['decision','effectiveFrom']);
 const decision=o.decision;
 if(decision!=='APPROVED'&&decision!=='REJECTED'&&decision!=='REVOKED')return invalid('Choose APPROVED, REJECTED or REVOKED.');
 if(decision!=='APPROVED'&&o.effectiveFrom!==undefined)invalid('Only approval sets an effective time.');
 return serializable(db,async tx=>{
  const {role}=await manager(tx,userId);await lockVersions(tx);
  const row=await tx.returnPolicyVersion.findUnique({where:{id}});if(!row)missing();
  const now=new Date();
  if(decision==='REVOKED'){
   if(row.reviewStatus!=='APPROVED')conflict('Only an approved policy may be revoked.');
   const result=await tx.returnPolicyVersion.update({where:{id},data:{reviewStatus:'REVOKED',revokedByUserId:userId,revokedAt:now}});
   await audit(tx,userId,role,id,'RETURN_POLICY_REVOKED',row,result);return result;
  }
  if(row.reviewStatus!=='DRAFT')conflict('Reviewed policies cannot be edited. Create a new draft.');
  const created=await tx.auditEvent.findFirst({where:{entityType:'ReturnPolicyVersion',entityId:id,action:'RETURN_POLICY_DRAFT_CREATED'},select:{actorUserId:true}});
  if(!created?.actorUserId)conflict('Draft provenance unavailable. Create a new audited draft.');
  if(created.actorUserId===userId)throw new ApiError(403,'INDEPENDENT_REVIEW_REQUIRED','Another authorized administrator must review this draft.');
  let effectiveFrom:Date|null=null;
  if(decision==='APPROVED'){
   effectiveFrom=o.effectiveFrom===undefined?now:date(o.effectiveFrom);
   if(effectiveFrom<now)invalid('Effective time must not precede approval.');
   const versions=await tx.$queryRaw<{effectiveFrom:Date}[]>`SELECT "effectiveFrom" FROM "ReturnPolicyVersion" WHERE "scopeKey"=${row.scopeKey} AND "effectiveFrom" IS NOT NULL AND ("reviewStatus"='APPROVED' OR ("reviewStatus"='REVOKED' AND "revokedAt">="effectiveFrom")) ORDER BY "effectiveFrom" DESC LIMIT 1`;
   const latest=versions[0];
   if(latest?.effectiveFrom&&effectiveFrom<=latest.effectiveFrom)conflict('New effective time must follow previous effective versions.');
   if(row.scope!=='PLATFORM'){
    const root=await currentRoot(tx,effectiveFrom);
    if(!root||(root.reviewStatus==='REVOKED'&&(!root.revokedAt||root.revokedAt<=effectiveFrom))||root.id!==row.platformVersionId)conflict('Platform policy changed. Submit a new override for the current platform version.');
   }
  }
  const result=await tx.returnPolicyVersion.update({where:{id},data:{reviewStatus:decision,reviewedByUserId:userId,reviewedAt:now,effectiveFrom}});
  await audit(tx,userId,role,id,'RETURN_POLICY_'+decision,row,result);return result;
 });
}
// Public terms are returned only for an exact, currently visible offer.
// No policy is not equivalent to no returns: keep the unknown state explicit.
export async function publicReturnPolicy(db:PrismaClient,listingId:string){
 uuid(listingId,'listingId');
 return serializable(db,async tx=>{
  const at=new Date();
  const listing=await tx.supplierListing.findFirst({where:{id:listingId,status:'APPROVED',active:true,deletedAt:null,publishedAt:{not:null,lte:at},supplier:{approval:'APPROVED',suspendedAt:null},unit:{active:true},product:{active:true,OR:[{familyId:null},{family:{is:{active:true}}}]}},select:{product:{select:{categoryId:true}}}});
  if(!listing)missing();
  const visible=await tx.$queryRaw<{visible:boolean}[]>`
   WITH RECURSIVE ancestry(id,parent_id,active) AS (
    SELECT id,"parentId",active FROM "Category" WHERE id=${listing.product.categoryId}::uuid
    UNION ALL SELECT c.id,c."parentId",c.active FROM "Category" c JOIN ancestry a ON c.id=a.parent_id
   ) SELECT COALESCE(bool_and(active) AND bool_or(parent_id IS NULL),false) AS visible FROM ancestry`;
  if(!visible[0]?.visible)missing();
  return {listingId,...await resolveReturnTerms(tx,listingId,at)};
 });
}
export async function resolveReturnTerms(tx:Tx,listingId:string,at:Date){
 const resolved=await tx.$queryRaw<{id:string|null}[]>`SELECT buildto_v11_resolve_return_policy(${listingId}::uuid,${at}::timestamptz) AS id`;
  const id=resolved[0]?.id;
  if(!id)return {status:'UNKNOWN' as const,policy:null};
  const policy=await tx.returnPolicyVersion.findUnique({where:{id},select:{id:true,scope:true,version:true,platformVersionId:true,title:true,returnsAllowed:true,exchangeAllowed:true,windowDays:true,conditions:true,exclusions:true,supportInstructions:true,effectiveFrom:true}});
  if(!policy)conflict('Effective policy unavailable.');
  return {status:'REVIEWED' as const,policy:{...policy,effectiveFrom:policy.effectiveFrom?.toISOString()??null}};
}

export async function returnPolicyChoices(db:PrismaClient,userId:string,kind:string,search:string,cursorInput?:unknown){
 if(search.length>100)invalid('Search must be at most 100 characters.');
 const cursor=parseChoiceCursor(cursorInput);
 return serializable(db,async tx=>{
  await manager(tx,userId);const contains=containsLiteral(search);
  if(kind==='categories'){
   const anchor=cursor?await tx.category.findFirst({where:{name:contains,id:cursor},select:{id:true,name:true}}):null;
   if(cursor&&!anchor)invalid('Choice cursor not found.');
   const rows=await tx.category.findMany({where:{name:contains,...keysetWhere('name','asc',anchor)},select:{id:true,name:true,slug:true},orderBy:[{name:'asc'},{id:'asc'}],take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.name+' · '+x.slug}));
  }
  if(kind==='listings'){
   const scope={deletedAt:null,OR:[{sku:contains},{product:{name:contains}},{supplier:{displayName:contains}}]};
   if(cursor&&!await tx.supplierListing.findFirst({where:{...scope,id:cursor},select:{id:true}}))invalid('Choice cursor not found.');
   const rows=await tx.supplierListing.findMany({where:{...scope,...(cursor?{id:{gt:cursor}}:{})},select:{id:true,sku:true,product:{select:{name:true}},supplier:{select:{displayName:true}}},orderBy:{id:'asc'},take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.product.name+' · '+x.supplier.displayName+' · '+x.sku}));
  }
  if(kind==='platform'){
   const scope={scope:'PLATFORM' as const,reviewStatus:'APPROVED' as const,title:contains};
   const anchor=cursor?await tx.returnPolicyVersion.findFirst({where:{...scope,id:cursor},select:{id:true,version:true}}):null;
   if(cursor&&!anchor)invalid('Choice cursor not found.');
   const rows=await tx.returnPolicyVersion.findMany({where:{...scope,...keysetWhere('version','desc',anchor)},select:{id:true,title:true,version:true,effectiveFrom:true},orderBy:[{version:'desc'},{id:'desc'}],take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.title+' · Version '+x.version+' · '+(x.effectiveFrom?.toISOString()??'Not effective')}));
  }
  return invalid('Unknown policy choice.');
 });
}
