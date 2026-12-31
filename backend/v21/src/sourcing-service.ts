import {createHash,randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,requiredString,integer,uuid} from './catalog-validation';
import {isUuid,requireAdminPermission,requireSupplierPermission} from './permissions';
import {serializable} from './transaction';
import {stableRequestHash} from './contracts';
import {executeIdempotently} from './idempotency';
import {activeCategoryIds,visibleProductWhere,approvedPhotoProductWhere} from './catalog-visibility';
import {containsLiteral,cappedResult,parseChoiceCursor,keysetWhere} from './pagination';
import {assertDeepLink} from './notification-links';

type Tx=Prisma.TransactionClient;
const statuses=['NEW','UNDER_REVIEW','SOURCED','DECLINED','DUPLICATE'] as const;
type Status=typeof statuses[number];
const notFound=()=>new ApiError(404,'NOT_FOUND','Sourcing request not found.');
const statusValue=(x:unknown):Status=>{
 if(typeof x!=='string'||!(statuses as readonly string[]).includes(x))throw new ApiError(400,'INVALID_SOURCING_STATUS','Invalid sourcing status.');
 return x as Status;
};
const nullableId=(x:unknown,k:string)=>x===undefined||x===null?null:uuid(x,k);
const optionalText=(x:unknown,k:string,max:number)=>x===undefined||x===null?null:requiredString(x,k,max);
function requestId(x:string){if(!isUuid(x))throw notFound();return x;}
const PHOTO_FIELDS=['imageUrl','imageId','photo','photoUrl','photoId','mediaId','galleryImageId','categoryName','productName'];
function parse(input:unknown,supplierOrigin=false){
 // Master catalog lock: admins create products, categories and photos.
 // A sourcing request is name/note/category-hint only; a supplier (or
 // customer) photo attached here must never become master photo proof.
 if(input&&typeof input==='object'&&!Array.isArray(input)&&
  PHOTO_FIELDS.some(k=>(input as Record<string,unknown>)[k]!==undefined))
  throw new ApiError(422,'MASTER_CATALOG_ONLY','Photos are managed by catalog admins. Describe the missing product instead.');
 const o=record(input,['categoryId','searchContext','materialName','brandText','sizeText','quantityText','notes','note']);
 // Supplier must not choose a category (master-catalog lock): a supplier
 // missing-product request is name/note only; admin assigns category.
 if(supplierOrigin&&o.categoryId!==undefined&&o.categoryId!==null)
  throw new ApiError(422,'MASTER_CATALOG_ONLY','Categories are managed by catalog admins. Describe the missing product instead.');
 const materialName=requiredString(o.materialName,'materialName',240);
 if(materialName.length<2)throw new ApiError(400,'INVALID_MATERIAL','Enter a material name.');
 // Vendor missing-product sheet free-text detail is a NOTE, not a
 // brand: supplier submissions accept notes/note, and legacy vendor
 // clients that still send it as brandText have it stored as notes
 // (documented legacy alias), never as brandText. Customer brandText
 // stays a real brand field.
 const legacyVendorNote=supplierOrigin?optionalText(o.brandText,'notes',2000):null;
 const notes=optionalText(o.notes??o.note,'notes',2000)??legacyVendorNote;
 return {categoryId:nullableId(o.categoryId,'categoryId'),searchContext:optionalText(o.searchContext,'searchContext',240),
  materialName,brandText:supplierOrigin?null:optionalText(o.brandText,'brandText',160),
  sizeText:optionalText(o.sizeText,'sizeText',160),
  quantityText:optionalText(o.quantityText,'quantityText',100),notes};
}
const customerSelect={id:true,publicNumber:true,categoryId:true,searchContext:true,materialName:true,brandText:true,
 sizeText:true,quantityText:true,notes:true,status:true,createdAt:true,updatedAt:true,originSupplierId:true,originType:true,
 customer:{select:{displayName:true}},
 originSupplier:{select:{displayName:true}},
 sourcedProduct:{select:{id:true,active:true,categoryId:true,familyId:true,family:{select:{active:true}},gallery:{where:{image:{reviewStatus:'APPROVED',decodeVerifiedAt:{not:null}}},select:{imageId:true},take:1}}}} as const;
const supplierSelect={id:true,publicNumber:true,categoryId:true,materialName:true,brandText:true,sizeText:true,quantityText:true,status:true,createdAt:true,updatedAt:true} as const;
const adminSelect={...supplierSelect,customerId:true,searchContext:true,notes:true,assignedAdminId:true,assignedSupplierId:true,
 sourcedProductId:true,duplicateOfId:true,resolutionNote:true,version:true,lastActorId:true,
 originSupplierId:true,originType:true,customer:{select:{displayName:true}},
 originSupplier:{select:{displayName:true}}} as const;
const customerHistory={status:true,createdAt:true} as const;
const adminHistory={version:true,actorId:true,status:true,assignedAdminId:true,assignedSupplierId:true,sourcedProductId:true,duplicateOfId:true,createdAt:true} as const;
async function categoryActive(tx:Tx,id:string){
 const rows=await tx.$queryRaw<{valid:boolean}[]>`WITH RECURSIVE tree AS (
 SELECT id,"parentId",active FROM "Category" WHERE id=${id}::uuid
 UNION SELECT c.id,c."parentId",c.active FROM "Category" c JOIN tree t ON c.id=t."parentId"
 ) SELECT COALESCE(bool_and(active),false) AS valid FROM tree`;
 return rows[0]?.valid===true;
}
// Origin truth: explicit originType on new rows; a legacy null
// originSupplierId predates origin tracking and reads UNKNOWN,
// never CUSTOMER. originName is the exact origin display name
// (supplier for SUPPLIER, customer for CUSTOMER, null for UNKNOWN).
function originFields(row:{originSupplierId:string|null;originType:string|null;
 originSupplier:{displayName:string}|null;
 customer:{displayName:string|null}|null}){
 const originType=row.originType==='SUPPLIER'||row.originSupplierId?'SUPPLIER'
  :row.originType==='CUSTOMER'?'CUSTOMER':'UNKNOWN';
 const customerName=row.customer?.displayName??null;
 const originSupplierName=row.originSupplier?.displayName??null;
 return {originType,customerName,originSupplierName,
  originName:originType==='SUPPLIER'?originSupplierName
   :originType==='CUSTOMER'?customerName:null};
}
async function customerDTO(tx:Tx,row:Prisma.ProductSourcingRequestGetPayload<{select:typeof customerSelect}>){
 const {sourcedProduct,originSupplier,customer,originType:_stored,...safe}=row;
 const sourcedProductId=sourcedProduct?.active&&sourcedProduct.gallery.length>0&&(!sourcedProduct.familyId||sourcedProduct.family?.active===true)&&await categoryActive(tx,sourcedProduct.categoryId)?sourcedProduct.id:null;
 return {...safe,sourcedProductId,
  ...originFields({...row,originSupplier,customer})};
}
function adminDTO<T extends {originSupplierId:string|null;originType:string|null;
 originSupplier:{displayName:string}|null;
 customer:{displayName:string|null}|null}>(row:T){
 const {originSupplier,customer,originType:_stored,...safe}=row;
 return {...safe,...originFields(row)};
}
async function liveCustomer(tx:Tx,actorId:string){
 const found=await tx.$queryRaw<{id:string}[]>`SELECT id FROM "User" WHERE id=${actorId}::uuid AND status='ACTIVE' AND "deletedAt" IS NULL FOR SHARE`;
 if(!found.length)throw new ApiError(403,'ACCOUNT_SUSPENDED','Account unavailable.');
}
async function catalogAdmin(tx:Tx,actorId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${actorId}::uuid FOR SHARE`;
 const access=await requireAdminPermission(tx,actorId,'CATALOG_APPROVE');
 await liveCustomer(tx,actorId);
 return access;
}
const noticeText:Record<Status,{title:string;body:string}>={
 NEW:{title:'Product suggestion received',body:'Your request has been received by our sourcing team.'},
 UNDER_REVIEW:{title:'Product suggestion under review',body:'Our sourcing team is reviewing your request.'},
 SOURCED:{title:'Product sourced',body:'Our team has linked a catalog product to your request. Open the suggestion for details.'},
 DECLINED:{title:'Product suggestion closed',body:'Our team could not source the requested product. Open your suggestion for status.'},
 DUPLICATE:{title:'Product suggestion reviewed',body:'Your request matches a previously reviewed suggestion.'}
};
// The existing in-app inbox is the delivery mechanism. Atomic with the
// request/version change; a retry cannot generate another notice. No private
// customer text, other request IDs or supplier IDs enter the inbox payload.
async function notice(tx:Tx,row:{id:string;customerId:string;status:string;version:number}){
 const status=statusValue(row.status),copy=noticeText[status];
 await tx.notification.create({data:{userId:row.customerId,kind:'SUPPORT',...copy,
  deepLink:assertDeepLink('/product-suggestions/'+row.id),payload:{sourcingRequestId:row.id,status,version:row.version,eventType:'SOURCING_REQUEST_'+status}}});
}
async function audit(tx:Tx,row:{id:string;status:string;version:number;
 originSupplierId?:string|null;originType?:string|null},
 actorId:string,action:string,role:string,actorSupplierId?:string|null){
 // Origin is preserved from the request row on every audit (create
 // and admin review alike); the actor's supplier is separate.
 await tx.auditEvent.create({data:{actorUserId:actorId,actorSupplierId:actorSupplierId??null,actorRole:role,action,entityType:'ProductSourcingRequest',entityId:row.id,afterState:{status:row.status,version:row.version,originSupplierId:row.originSupplierId??null,originType:row.originType??(row.originSupplierId?'SUPPLIER':'UNKNOWN')}}});
}

export const MAX_SOURCING_HISTORY=100;
function historyCursorValue(x:unknown):number|undefined{
 if(x===undefined)return undefined;
 const n=typeof x==='string'&&/^[0-9]+$/.test(x)?Number(x):NaN;
 if(!Number.isSafeInteger(n)||n<0)
  throw new ApiError(400,'INVALID_CURSOR','Invalid history cursor.');
 return n;
}
function historyPage<T extends {version:number}>(rows:T[]){
 const truncated=rows.length>MAX_SOURCING_HISTORY;
 const page=rows.slice(0,MAX_SOURCING_HISTORY);
 return {history:page,historyTruncated:truncated,
  historyNextCursor:truncated&&page.length
   ?String(page[page.length-1].version):null};
}
const historyWhere=(cursor?:number)=>
 cursor===undefined?{}:{where:{version:{gt:cursor}}};
async function ownDetail(db:PrismaClient,actorId:string,id:string,historyCursor?:unknown){
 requestId(id);
 return serializable(db,async tx=>{
  const cursor=historyCursorValue(historyCursor);
  const row=await tx.productSourcingRequest.findFirst({where:{id,customerId:actorId},select:{...customerSelect,history:{...historyWhere(cursor),select:{...customerHistory,version:true},orderBy:{version:'asc' as const},take:MAX_SOURCING_HISTORY+1}}});
  if(!row)throw notFound();
  const {history,...safe}=row;
  const page=historyPage(history);
  return {...await customerDTO(tx,safe),
   history:page.history.filter((h,i)=>i===0||h.status!==page.history[i-1].status)
    .map(({version:_v,...h})=>h),
   historyTruncated:page.historyTruncated,
   historyNextCursor:page.historyNextCursor};
 });
}
export async function submitSuggestion(db:PrismaClient,actorId:string,key:string,input:unknown){
 return submitSourcing(db,actorId,key,input,null);
}
async function submitSourcing(db:PrismaClient,actorId:string,key:string,
 input:unknown,originSupplierId:string|null){
 const cmd=parse(input,originSupplierId!==null);
 // Identity is part of the request: the same key/body from a customer, or
 // from the same user acting for two suppliers, is a different request.
 const hash=stableRequestHash({...cmd,originSupplierId});
 if(!/^[A-Za-z0-9:_-]{8,180}$/.test(key))throw new ApiError(400,'BAD_IDEMPOTENCY_KEY','Invalid request key.');
 const scope=originSupplierId?'supplier-sourcing:'+originSupplierId:'product-sourcing';
 const storedKey=originSupplierId
  ?createHash('sha256').update(scope+':'+key).digest('hex'):key;
 const where={customerId_requestKey:{customerId:actorId,requestKey:storedKey}};
 let id:string,replayed:boolean;
 try{
  const result=await executeIdempotently(db,{actorId,scope,requestKey:key,requestPayload:{...cmd,originSupplierId},expiresAt:new Date(Date.now()+86400000),execute:async tx=>{
   // Membership, identity and creation are one transaction: a supplier
   // suspended/revoked between check and insert cannot slip a request in,
   // and a replay re-verifies current membership before returning the row.
   const access=originSupplierId
    ?await supplierScope(tx,actorId,originSupplierId):null;
   await liveCustomer(tx,actorId);
   // Durable request key survives expiry of the general idempotency record.
   const existing=await tx.productSourcingRequest.findUnique({where,select:{id:true,requestHash:true}});
   if(existing){
    if(existing.requestHash!==hash)throw new ApiError(409,'IDEMPOTENCY_KEY_REUSED','Request key was used with different input.');
    return {result:existing.id,resultRef:existing.id,responseCode:200};
   }
   if(cmd.categoryId&&!await categoryActive(tx,cmd.categoryId))throw new ApiError(422,'CATEGORY_UNAVAILABLE','Choose an available category.');
   const created=await tx.productSourcingRequest.create({data:{...cmd,publicNumber:'SRC-'+randomUUID().replaceAll('-','').toUpperCase(),customerId:actorId,originSupplierId,originType:originSupplierId?'SUPPLIER':'CUSTOMER',lastActorId:actorId,requestKey:storedKey,requestHash:hash},
    select:{id:true,customerId:true,status:true,version:true,originSupplierId:true,originType:true}});
   await notice(tx,created);
   await audit(tx,created,actorId,'SOURCING_REQUEST_CREATED',
    access?'SUPPLIER_'+access.role:'CUSTOMER',originSupplierId);
   return {result:created.id,resultRef:created.id,responseCode:201};
  }});
  id=result.resultRef;replayed=result.kind==='replayed'||result.responseCode===200;
 }catch(e){
  // Concurrent unique-key races may surface as P2002 rather than 40001.
  // Never blindly return the conflicting row: scope and normalized hash match.
  if((e as {code?:string})?.code!=='P2002')throw e;
  const existing=await db.productSourcingRequest.findUnique({where,select:{id:true,requestHash:true}});
  if(!existing)throw e;
  if(existing.requestHash!==hash)throw new ApiError(409,'IDEMPOTENCY_KEY_REUSED','Request key was used with different input.');
  id=existing.id;replayed=true;
 }
 // Idempotent replay skips execute(): re-verify current supplier membership
 // before returning a supplier-origin request.
 if(originSupplierId)
  await serializable(db,tx=>supplierScope(tx,actorId,originSupplierId));
 return {value:await ownDetail(db,actorId,id),replayed};
}
type Query={cursor?:string;status?:string};
async function pageWhere(tx:Tx,scope:Prisma.ProductSourcingRequestWhereInput,q:Query){
 const status=q.status===undefined?undefined:statusValue(q.status);
 const where:Prisma.ProductSourcingRequestWhereInput={...scope,...(status?{status}:{})};
 if(q.cursor!==undefined){
  if(!isUuid(q.cursor))throw new ApiError(400,'INVALID_CURSOR','Invalid sourcing cursor.');
  // Anchor to authorized scope, independent of mutable status filters.
  const anchor=await tx.productSourcingRequest.findFirst({where:{...scope,id:q.cursor},select:{id:true,createdAt:true}});
  if(!anchor)throw notFound();
  return {where:{AND:[where,{OR:[{createdAt:{lt:anchor.createdAt}},{createdAt:anchor.createdAt,id:{lt:anchor.id}}]}]},orderBy:[{createdAt:'desc' as const},{id:'desc' as const}],take:51};
 }
 return {where,orderBy:[{createdAt:'desc' as const},{id:'desc' as const}],take:51};
}
function page<T extends {id:string}>(rows:T[]){const hasMore=rows.length>50;return {items:rows.slice(0,50),nextCursor:hasMore?rows[49].id:null,hasMore,truncated:hasMore};}
export async function customerSuggestions(db:PrismaClient,actorId:string,q:Query){
 return serializable(db,async tx=>{
  const rows=await tx.productSourcingRequest.findMany({...await pageWhere(tx,{customerId:actorId},q),select:customerSelect});
  const result=page(rows);return {...result,items:await Promise.all(result.items.map(x=>customerDTO(tx,x)))};
 });
}
export const getCustomerSuggestion=ownDetail;
export async function adminSuggestions(db:PrismaClient,actorId:string,q:Query){
 return serializable(db,async tx=>{
  await catalogAdmin(tx,actorId);
  const result=page(await tx.productSourcingRequest.findMany({...await pageWhere(tx,{},q),select:adminSelect}));
  return {...result,items:result.items.map(adminDTO)};
 });
}
export async function getAdminSuggestion(db:PrismaClient,actorId:string,id:string,historyCursor?:unknown){
 requestId(id);
 return serializable(db,async tx=>{
  await catalogAdmin(tx,actorId);
  const cursor=historyCursorValue(historyCursor);
  const row=await tx.productSourcingRequest.findUnique({where:{id},select:{...adminSelect,history:{...historyWhere(cursor),select:adminHistory,orderBy:{version:'asc' as const},take:MAX_SOURCING_HISTORY+1}}});
  if(!row)throw notFound();
  const page=historyPage(row.history);
  return {...adminDTO(row),history:page.history,
   historyTruncated:page.historyTruncated,
   historyNextCursor:page.historyNextCursor};
 });
}
async function supplierScope(tx:Tx,actorId:string,supplierId:string){
 await tx.$queryRaw`SELECT "supplierId" FROM "SupplierMember" WHERE "supplierId"=${supplierId}::uuid AND "userId"=${actorId}::uuid FOR SHARE`;
 await tx.$queryRaw`SELECT id FROM "Supplier" WHERE id=${supplierId}::uuid FOR SHARE`;
 return requireSupplierPermission(tx,actorId,supplierId,'CATALOG_WRITE');
}
export async function supplierSuggestions(db:PrismaClient,actorId:string,supplierId:string,cursor?:string){
 requestId(supplierId);
 return serializable(db,async tx=>{
  await supplierScope(tx,actorId,supplierId);
  return page(await tx.productSourcingRequest.findMany({...await pageWhere(tx,{assignedSupplierId:supplierId},{cursor,status:'UNDER_REVIEW'}),select:supplierSelect}));
 });
}
export async function getSupplierSuggestion(db:PrismaClient,actorId:string,supplierId:string,id:string){
 requestId(supplierId);requestId(id);
 return serializable(db,async tx=>{
  await supplierScope(tx,actorId,supplierId);
  const row=await tx.productSourcingRequest.findFirst({where:{id,assignedSupplierId:supplierId,status:'UNDER_REVIEW'},select:supplierSelect});
  if(!row)throw notFound();return row;
 });
}
export async function reviewSuggestion(db:PrismaClient,actorId:string,id:string,input:unknown){
 requestId(id);
 const o=record(input,['expectedVersion','status','assignedAdminId','assignedSupplierId','sourcedProductId','duplicateOfId','resolutionNote']);
 const version=integer(o.expectedVersion,'expectedVersion',0,2147483646);
 const status=statusValue(o.status);
 return serializable(db,async tx=>{
  const access=await catalogAdmin(tx,actorId);
  await tx.$queryRaw`SELECT id FROM "ProductSourcingRequest" WHERE id=${id}::uuid FOR UPDATE`;
  const old=await tx.productSourcingRequest.findUnique({where:{id}});
  if(!old)throw notFound();
  if(old.version!==version)throw new ApiError(409,'SOURCING_VERSION_CONFLICT','Request changed. Reload and retry.');
  if(!(old.status==='NEW'&&status==='UNDER_REVIEW'||old.status==='UNDER_REVIEW'&&status!=='NEW'))
   throw new ApiError(409,'SOURCING_TRANSITION_DENIED','Request cannot move to that status.');
  const assignedAdminId=o.assignedAdminId===undefined?old.assignedAdminId??actorId:uuid(o.assignedAdminId,'assignedAdminId');
  await catalogAdmin(tx,assignedAdminId);
  const assignedSupplierId=o.assignedSupplierId===undefined?old.assignedSupplierId:nullableId(o.assignedSupplierId,'assignedSupplierId');
  if(assignedSupplierId!==old.assignedSupplierId&&status!=='UNDER_REVIEW')throw new ApiError(400,'INVALID_ASSIGNMENT','Assign suppliers only during review.');
  if(assignedSupplierId!==null&&assignedSupplierId!==old.assignedSupplierId){
   await tx.$queryRaw`SELECT id FROM "Supplier" WHERE id=${assignedSupplierId}::uuid FOR SHARE`;
   const supplier=await tx.supplier.findFirst({where:{id:assignedSupplierId,approval:'APPROVED',suspendedAt:null},select:{id:true}});
   if(!supplier)throw new ApiError(422,'SUPPLIER_UNAVAILABLE','Choose an approved active supplier.');
  }
  const sourcedProductId=nullableId(o.sourcedProductId,'sourcedProductId'),duplicateOfId=nullableId(o.duplicateOfId,'duplicateOfId');
  const resolutionNote=optionalText(o.resolutionNote,'resolutionNote',1000);
  if(status==='SOURCED'){
   if(!sourcedProductId||duplicateOfId)throw new ApiError(400,'SOURCED_PRODUCT_REQUIRED','Choose an approved catalog product.');
   const ids=await activeCategoryIds(tx);
   // SOURCED means sellable master: active product in an active category
   // WITH an admin-approved gallery photo. A no-photo master cannot be
   // toggled on, so linking it would tell the requester a lie.
   const product=await tx.product.findFirst({where:{...visibleProductWhere(ids),...approvedPhotoProductWhere,id:sourcedProductId},select:{id:true}});
   if(!product)throw new ApiError(422,'PRODUCT_UNAVAILABLE','Choose an active product with an approved photo.');
  }else if(sourcedProductId)throw new ApiError(400,'UNEXPECTED_PRODUCT','Only sourced requests may link a product.');
  if(status==='DUPLICATE'){
   if(!duplicateOfId||duplicateOfId===id)throw new ApiError(400,'INVALID_DUPLICATE','Choose a resolved canonical request.');
   if(!await tx.productSourcingRequest.findFirst({where:{id:duplicateOfId,status:{in:['SOURCED','DECLINED']}},select:{id:true}}))
    throw new ApiError(422,'DUPLICATE_UNAVAILABLE','Choose a resolved canonical request.');
  }else if(duplicateOfId)throw new ApiError(400,'UNEXPECTED_DUPLICATE','Only duplicate requests may link another request.');
  if(status==='DECLINED'&&!resolutionNote)throw new ApiError(400,'DECLINE_REASON_REQUIRED','Enter a decline reason.');
  if(status==='UNDER_REVIEW'&&resolutionNote)throw new ApiError(400,'UNEXPECTED_RESOLUTION','Review is not a terminal resolution.');
  if(old.status===status&&old.assignedAdminId===assignedAdminId&&old.assignedSupplierId===assignedSupplierId)
   throw new ApiError(400,'EMPTY_PATCH','No sourcing changes.');
  const saved=await tx.productSourcingRequest.updateMany({where:{id,version},data:{status,assignedAdminId,assignedSupplierId,sourcedProductId,duplicateOfId,resolutionNote,lastActorId:actorId,version:{increment:1}}});
  if(saved.count!==1)throw new ApiError(409,'SOURCING_VERSION_CONFLICT','Request changed. Reload and retry.');
  const full=await tx.productSourcingRequest.findUniqueOrThrow({where:{id},select:{...adminSelect,history:{select:adminHistory,orderBy:{version:'asc' as const},take:MAX_SOURCING_HISTORY+1}}});
  const page=historyPage(full.history);
  const row={...adminDTO(full),history:page.history,
   historyTruncated:page.historyTruncated,
   historyNextCursor:page.historyNextCursor};
  if(old.status!==row.status)await notice(tx,full);
  await audit(tx,full,actorId,'SOURCING_REQUEST_UPDATED','ADMIN_'+access.role);
  return row;
 });
}

export async function sourcingChoices(db:PrismaClient,actorId:string,kind:string,search:string,cursorInput?:unknown){
 if(search.length>100)throw new ApiError(400,'INVALID_QUERY','Search must be at most 100 characters.');
 const cursor=parseChoiceCursor(cursorInput);
 const badCursor=()=>new ApiError(400,'INVALID_CURSOR','Choice cursor not found.');
 return serializable(db,async tx=>{
  await catalogAdmin(tx,actorId);
  const contains=containsLiteral(search);
  if(kind==='admins'){
   // Null-name legacy admins stay choosable on empty search (label
   // falls back to userId); a name search cannot match a null name.
   const scope:Prisma.AdminMembershipWhereInput={active:true,revokedAt:null,role:{in:['OWNER','CATALOG']},user:{status:'ACTIVE',deletedAt:null,...(search?{displayName:contains}:{})}};
   if(cursor&&!await tx.adminMembership.findFirst({where:{...scope,userId:cursor},select:{userId:true}}))throw badCursor();
   const rows=await tx.adminMembership.findMany({where:{...scope,...(cursor?{userId:{gt:cursor}}:{})},select:{userId:true,user:{select:{displayName:true}}},orderBy:{userId:'asc'},take:51});
   return cappedResult(rows,50,x=>({id:x.userId,label:x.user.displayName??x.userId}),x=>x.userId);
  }
  if(kind==='suppliers'){
   const scope={approval:'APPROVED' as const,suspendedAt:null,displayName:contains};
   const anchor=cursor?await tx.supplier.findFirst({where:{...scope,id:cursor},select:{id:true,displayName:true}}):null;
   if(cursor&&!anchor)throw badCursor();
   const rows=await tx.supplier.findMany({where:{...scope,...keysetWhere('displayName','asc',anchor)},select:{id:true,displayName:true},orderBy:[{displayName:'asc'},{id:'asc'}],take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.displayName}));
  }
  if(kind==='products'){
   const ids=await activeCategoryIds(tx);
   const scope={AND:[{...visibleProductWhere(ids),...approvedPhotoProductWhere},{OR:[{name:contains},{code:contains}]}]};
   const anchor=cursor?await tx.product.findFirst({where:{AND:[scope,{id:cursor}]},select:{id:true,name:true}}):null;
   if(cursor&&!anchor)throw badCursor();
   const rows=await tx.product.findMany({where:{AND:[scope,keysetWhere('name','asc',anchor)]},select:{id:true,name:true,code:true},orderBy:[{name:'asc'},{id:'asc'}],take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.name+' · '+x.code}));
  }
  if(kind==='duplicates'){
   const scope:Prisma.ProductSourcingRequestWhereInput={status:{in:['SOURCED','DECLINED']},OR:[{publicNumber:contains},{materialName:contains}]};
   const anchor=cursor?await tx.productSourcingRequest.findFirst({where:{...scope,id:cursor},select:{id:true,createdAt:true}}):null;
   if(cursor&&!anchor)throw badCursor();
   const rows=await tx.productSourcingRequest.findMany({where:{AND:[scope,...(anchor?[{OR:[{createdAt:{lt:anchor.createdAt}},{createdAt:anchor.createdAt,id:{gt:anchor.id}}]}]:[])]},select:{id:true,publicNumber:true,materialName:true},orderBy:[{createdAt:'desc'},{id:'asc'}],take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.publicNumber+' · '+x.materialName}));
  }
  throw new ApiError(400,'INVALID_QUERY','Unknown sourcing choice.');
 });
}

// Batch 9 missing-product path: a supplier who cannot find a master product
// submits name/note through the same sourcing queue admins already review.
// Membership is verified first; the request itself is the shared suggestion
// record, so admin list/detail/review need no second inbox.
export async function submitSupplierSuggestion(db:PrismaClient,actorId:string,supplierId:string,key:string,input:unknown){
 requestId(supplierId);
 return submitSourcing(db,actorId,key,input,supplierId);
}
