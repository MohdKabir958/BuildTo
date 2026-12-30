import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {requireAdminPermission,isUuid} from './permissions';
import {serializable} from './transaction';
import {parsePageQuery,pageResult,keysetWhere,type PageQuery} from './pagination';
import {assertDeepLink} from './notification-links';
import {forceOffListings} from './catalog-forced-off';

const STATES=['DRAFT','PENDING','UNDER_REVIEW','CHANGES_REQUESTED','APPROVED','REJECTED','SUSPENDED'] as const;
type State=typeof STATES[number];
const GST=['REGULAR','COMPOSITION','UNREGISTERED','EXEMPT'] as const;

// Strictly temporary UAT override: only the approved V2.1 staging runtime may
// read this expiring staging-database setting. Production never trusts it.
// Does NOT bypass authenticated admin permission, independent review,
// required applicant details, active owner, or the required audit reason.
export const SUPPLIER_TEST_BYPASS_KEY='staging.supplierDocumentReviewBypass.v1';
export function isStagingSupplierTestBypass(value:unknown,environment:string|undefined,now=Date.now()):boolean{
 if(environment!=='staging'||!value||typeof value!=='object'||Array.isArray(value))return false;
 const p=value as Record<string,unknown>;
 if(p.enabled!==true||p.scope!=='SUPPLIER_APPROVAL_WITHOUT_DOCUMENTS_UAT'||
    typeof p.expiresAt!=='string'||!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/.test(p.expiresAt))return false;
 const until=Date.parse(p.expiresAt);
 return Number.isFinite(until)&&until>now&&until<=now+7*24*60*60*1000;
}
async function stagingDocumentBypassEnabled(db:PrismaClient|Prisma.TransactionClient):Promise<boolean>{
 if(process.env.BUILDTO_V21_ENV!=='staging')return false;
 const policy=await db.appSetting.findUnique({where:{key:SUPPLIER_TEST_BYPASS_KEY},select:{value:true}});
 return isStagingSupplierTestBypass(policy?.value,process.env.BUILDTO_V21_ENV);
}
const no=(code:string,message:string,status=400):never=>{throw new ApiError(status,code,message);};
const obj=(x:unknown):Record<string,unknown>=>
 x&&typeof x==='object'&&!Array.isArray(x)?x as Record<string,unknown>:no('INVALID_INPUT','JSON object required.');
const only=(x:Record<string,unknown>,keys:string[])=>{
 if(Object.keys(x).some(k=>!keys.includes(k)))no('INVALID_INPUT','Unexpected input field.');
};
const text=(x:unknown,name:string,min=1,max=250):string=>{
 if(typeof x!=='string'||x.trim().length<min||x.trim().length>max||/[\x00-\x1f\x7f]/.test(x))
  return no('INVALID_INPUT','Invalid '+name+'.');
 return x.trim();
};
const uuid=(id:string)=>isUuid(id)?id:no('NOT_FOUND','Supplier not found.',404);
const reason=(x:unknown)=>text(x,'audit reason',8,400);
const iso=(x:Date|null)=>x?.toISOString()??null;
const summary=(s:{
 id:string;slug:string;legalName:string;displayName:string;approval:State;gstRegistration:string;
 gstin:string|null;verifiedAt:Date|null;suspendedAt:Date|null;createdAt:Date;updatedAt:Date;
})=>({id:s.id,slug:s.slug,legalName:s.legalName,displayName:s.displayName,approval:s.approval,
 gstRegistration:s.gstRegistration,gstin:s.gstin,verifiedAt:iso(s.verifiedAt),
 suspendedAt:iso(s.suspendedAt),createdAt:s.createdAt.toISOString(),
 // Queue position time: resubmission moves the application to the back.
 updatedAt:s.updatedAt.toISOString()});
async function lockSupplier(tx:Prisma.TransactionClient,id:string){
 const rows=await tx.$queryRaw<{id:string}[]>(Prisma.sql`SELECT id FROM "Supplier" WHERE id=${id}::uuid FOR UPDATE`);
 if(rows.length===0)no('NOT_FOUND','Supplier not found.',404);
}
async function reviewer(tx:Prisma.TransactionClient,actor:string,id:string){
 await tx.$queryRaw(Prisma.sql`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${actor}::uuid FOR SHARE`);
 const access=await requireAdminPermission(tx,actor,'SUPPLIER_APPROVE');
 const related=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:id,userId:actor}}});
 if(related)no('INDEPENDENT_SUPPLIER_REVIEW_REQUIRED','Supplier personnel cannot review their own application.',403);
 return access;
}
async function audit(tx:Prisma.TransactionClient,actor:string,id:string,action:string,before:Prisma.InputJsonObject,after:Prisma.InputJsonObject,role:string){
 await tx.auditEvent.create({data:{
  actorUserId:actor,actorRole:'ADMIN_'+role,action,entityType:'Supplier',entityId:id,
  beforeState:before,afterState:after
 }});
}
// In-app notifications only (no push/SMS claim). Simple words for supplier/admin.
async function notifyUsers(tx:Prisma.TransactionClient,userIds:string[],title:string,body:string,supplierId:string,eventType='SUPPLIER_APPLICATION_UPDATED',decision?:string){
 const unique=[...new Set(userIds)];
 if(!unique.length)return;
 await tx.notification.createMany({data:unique.map(userId=>({
  userId,kind:'SYSTEM' as const,title,body,
  deepLink:assertDeepLink('/supplier-applications/'+supplierId),payload:{supplierId,eventType,...(decision?{decision}:{})}}))});
}
async function notifyAdmins(tx:Prisma.TransactionClient,title:string,body:string,supplierId:string){
 // Keyset until exhausted: a take cap silently dropped admins past it.
 let cursor:string|null=null;
 for(;;){
  const admins:{userId:string}[]=await tx.adminMembership.findMany({
   where:{active:true,revokedAt:null,role:{in:['OWNER','OPERATIONS']},
    user:{status:'ACTIVE',deletedAt:null},...(cursor?{userId:{gt:cursor}}:{})},
   select:{userId:true},orderBy:{userId:'asc'},take:100});
  await notifyUsers(tx,admins.map(a=>a.userId),title,body,supplierId);
  if(admins.length<100)break;
  cursor=admins[admins.length-1].userId;
 }
}
async function notifyOwners(tx:Prisma.TransactionClient,supplierId:string,title:string,body:string,decision?:string){
 let cursor:string|null=null;
 for(;;){
  const owners:{userId:string}[]=await tx.supplierMember.findMany({
   // No active:true here: an applicant OWNER member stays inactive until
   // approval, and CHANGES_REQUESTED/REJECTED notices must still reach
   // them. Revoked members and inactive/deleted users stay excluded.
   where:{supplierId,role:'OWNER',revokedAt:null,
    user:{status:'ACTIVE',deletedAt:null},...(cursor?{userId:{gt:cursor}}:{})},
   select:{userId:true},orderBy:{userId:'asc'},take:100});
  await notifyUsers(tx,owners.map(o=>o.userId),title,body,supplierId,'SUPPLIER_APPLICATION_DECISION',decision);
  if(owners.length<100)break;
  cursor=owners[owners.length-1].userId;
 }
}
export async function submitSupplierApplication(db:PrismaClient,actor:string,input:unknown){
 const d=obj(input);only(d,['slug','legalName','displayName','contactEmail','contactPhone','gstRegistration','gstin','billingAddress']);
 const slug=text(d.slug,'slug',3,100).toLowerCase();
 if(!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug))no('INVALID_SLUG','Slug must be lowercase, hyphen-delimited.');
 const legalName=text(d.legalName,'legal name',3,250);
 const displayName=text(d.displayName,'display name',3,200);
 const email=text(d.contactEmail,'email',6,320).toLowerCase();
 if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))no('INVALID_EMAIL','Contact email must be verified.');
 if(d.contactPhone==null||d.contactPhone==='')no('PHONE_REQUIRED','A mobile number is required.');
 const phone=text(d.contactPhone,'phone',8,20);
 if(!/^\+[1-9]\d{7,14}$/.test(phone))no('INVALID_PHONE','Use E.164 contact phone.');
 if(typeof d.gstRegistration!=='string'||!GST.includes(d.gstRegistration as typeof GST[number]))
  no('INVALID_GST_REGISTRATION','Select a supported GST registration.');
 const gstRegistration=d.gstRegistration as typeof GST[number];
 const gstin=d.gstin==null?null:text(d.gstin,'GSTIN',15,15).toUpperCase();
 if(gstin&&!/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/.test(gstin))
  no('INVALID_GSTIN','Invalid GSTIN format.');
 if(['REGULAR','COMPOSITION'].includes(gstRegistration)&&!gstin)no('GSTIN_REQUIRED','GSTIN required for registered business.');
 if(['UNREGISTERED','EXEMPT'].includes(gstRegistration)&&gstin)no('INVALID_GSTIN','GSTIN not allowed for unregistered/exempt status.');
 const address=obj(d.billingAddress);only(address,['line1','line2','city','state','pinCode']);
 const billing={
  line1:text(address.line1,'address',5,250),city:text(address.city,'city',2,100),
  state:text(address.state,'state',2,100),pinCode:text(address.pinCode,'PIN',6,6),
  ...(address.line2?{line2:text(address.line2,'address line 2',1,250)}:{})
 };
 if(!/^[1-9]\d{5}$/.test(billing.pinCode))no('INVALID_PIN','Six-digit Indian PIN is required.');
 try {
  return await serializable(db,async tx=>{
   await tx.$queryRaw(Prisma.sql`SELECT pg_advisory_xact_lock(hashtextextended(${actor}, 54117)) IS NULL AS locked`);
   const user=await tx.user.findUnique({where:{id:actor},select:{email:true,clerkUserId:true,status:true,deletedAt:true}});
   if(!user||user.status!=='ACTIVE'||!user.clerkUserId||user.deletedAt||user.email?.toLowerCase()!==email)
    no('VERIFIED_CONTACT_REQUIRED','Use the verified email on your synchronized Clerk account.',403);
   const open=await tx.supplierMember.findFirst({where:{
    userId:actor,role:'OWNER',supplier:{approval:{in:['PENDING','UNDER_REVIEW','CHANGES_REQUESTED']}}
   }});
   if(open)no('APPLICATION_ALREADY_OPEN','Finish existing supplier application first.',409);
   const created=await tx.supplier.create({data:{
    slug,legalName,displayName,contactEmail:email,contactPhone:phone,gstRegistration,
    gstin,billingAddress:billing,approval:'PENDING',
    members:{create:{userId:actor,role:'OWNER',active:false}}
   },select:{id:true,slug:true,legalName:true,displayName:true,approval:true,gstRegistration:true,gstin:true,verifiedAt:true,suspendedAt:true,createdAt:true,updatedAt:true}});
   await tx.auditEvent.create({data:{
    actorUserId:actor,actorRole:'SUPPLIER_APPLICANT',action:'SUPPLIER_APPLICATION_SUBMITTED',
    entityType:'Supplier',entityId:created.id
   }});
   await notifyAdmins(tx,'New supplier application','Ek nayi dukaan ne apply kiya hai. Check karke approve karo.',created.id);
   return summary(created);
  });
 }catch(e){
  if(e instanceof Prisma.PrismaClientKnownRequestError && e.code==='P2002')
   no('DUPLICATE_SUPPLIER','A supplier with this slug or GSTIN already exists.',409);
  throw e;
 }
}
export async function ownSupplierApplications(db:PrismaClient,actor:string,q?:PageQuery){
 const {limit,cursor}=parsePageQuery(q,'Supplier application',50);
 const scope={members:{some:{userId:actor,role:'OWNER' as const}}};
 const anchor=cursor?await db.supplier.findFirst({where:{...scope,id:uuid(cursor)},
  select:{id:true,createdAt:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Application cursor not found.');
 const rows=await db.supplier.findMany({where:{...scope,...keysetWhere('createdAt','desc',anchor)},
  orderBy:[{createdAt:'desc'},{id:'desc'}],take:limit+1,
  select:{id:true,slug:true,legalName:true,displayName:true,approval:true,gstRegistration:true,gstin:true,verifiedAt:true,suspendedAt:true,createdAt:true,updatedAt:true}});
 return pageResult(rows,limit,summary);
}
export async function attachSupplierDocument(db:PrismaClient,actor:string,id:string,input:unknown){
 uuid(id);const d=obj(input);only(d,['mediaId','documentType']);
 const mediaId=text(d.mediaId,'media ID',36,36);
 if(!isUuid(mediaId))no('INVALID_MEDIA','Invalid evidence ID.');
 if(d.documentType!=='BUSINESS_REGISTRATION'&&d.documentType!=='GST_CERTIFICATE')
  no('INVALID_DOCUMENT_TYPE','Only business registration or GST evidence supported.');
 return serializable(db,async tx=>{
  await lockSupplier(tx,id);
  const member=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:id,userId:actor}}});
  if(!member||member.role!=='OWNER'||member.revokedAt)no('NOT_FOUND','Supplier not found.',404);
  const supplier=await tx.supplier.findUniqueOrThrow({where:{id},select:{approval:true}});
  if(!['PENDING','UNDER_REVIEW','CHANGES_REQUESTED','REJECTED'].includes(supplier.approval))
   no('DOCUMENT_LOCKED','Cannot attach evidence after approval.',409);
  const media=await tx.mediaAsset.findUnique({where:{id:mediaId},select:{ownerUserId:true,sizeBytes:true,mimeType:true,sha256:true,purpose:true,productId:true}});
  if(!media||media.purpose!=='EVIDENCE'||media.productId||media.ownerUserId!==actor||!media.sha256||media.sizeBytes>BigInt(10485760)||
   !['application/pdf','image/jpeg','image/png'].includes(media.mimeType))
   no('EVIDENCE_UNAVAILABLE','Use a verified private PDF/JPEG/PNG asset owned by your account.',403);
  if(await tx.supplierDocument.findFirst({where:{mediaId}}))
   no('EVIDENCE_ALREADY_LINKED','Evidence is already attached to an application.',409);
  const doc=await tx.supplierDocument.create({data:{
   supplierId:id,mediaId,documentType:d.documentType as 'BUSINESS_REGISTRATION'|'GST_CERTIFICATE',status:'UPLOADED'
  },select:{id:true,documentType:true,status:true,createdAt:true}});
  await tx.auditEvent.create({data:{
   actorUserId:actor,actorRole:'SUPPLIER_APPLICANT',action:'SUPPLIER_DOCUMENT_ATTACHED',
   entityType:'SupplierDocument',entityId:doc.id
  }});
  return {id:doc.id,documentType:doc.documentType,status:doc.status,createdAt:doc.createdAt.toISOString()};
 });
}

/** Private review progress for this applicant's own supplier application. */
export async function ownSupplierApplicationDetail(db:PrismaClient,actor:string,id:string){
 uuid(id);
 const found=await db.supplier.findFirst({where:{
  id,members:{some:{userId:actor,role:'OWNER',revokedAt:null}}
 },select:{
  id:true,slug:true,legalName:true,displayName:true,approval:true,gstRegistration:true,
  gstin:true,verifiedAt:true,suspendedAt:true,createdAt:true,updatedAt:true,
  contactPhone:true,billingAddress:true,
  documents:{orderBy:{createdAt:'desc'},select:{
   id:true,documentType:true,status:true,reviewNote:true,createdAt:true
  }}
 }});
 if(found===null)throw new ApiError(404,'NOT_FOUND','Supplier application not found.');
 const {documents,contactPhone,billingAddress,...supplier}=found;
 const rejection=['REJECTED','CHANGES_REQUESTED'].includes(supplier.approval)?await db.auditEvent.findFirst({where:{entityType:'Supplier',entityId:id,action:'SUPPLIER_APPROVAL_CHANGED'},orderBy:{createdAt:'desc'},select:{afterState:true}}):null;
 const state=rejection?.afterState as Record<string,unknown>|null;
 const supplierFeedback=['REJECTED','CHANGES_REQUESTED'].includes(String(state?.approval))&&typeof state?.supplierFeedback==='string'?state.supplierFeedback:null;
 return {...summary(supplier),contactPhone,billingAddress,supplierFeedback,
  requiredDocuments:['BUSINESS_REGISTRATION',...(['REGULAR','COMPOSITION'].includes(supplier.gstRegistration)?['GST_CERTIFICATE']:[])],canResubmit:['REJECTED','CHANGES_REQUESTED'].includes(supplier.approval),canEdit:['REJECTED','CHANGES_REQUESTED'].includes(supplier.approval),documents:documents.map(d=>({
  id:d.id,documentType:d.documentType,status:d.status,
  reviewNote:d.reviewNote,createdAt:d.createdAt.toISOString()
 }))};
}

export async function resubmitSupplierApplication(db:PrismaClient,actor:string,id:string,input:unknown){
 uuid(id);const d=obj(input);
 only(d,['correctionNote','legalName','displayName','contactPhone','gstRegistration','gstin','billingAddress']);
 const correctionNote=text(d.correctionNote,'correction note',8,400);
 // Optional corrected fields. Slug and verified email stay fixed (identity).
 const edits:Prisma.SupplierUpdateInput={};
 if(d.legalName!==undefined)edits.legalName=text(d.legalName,'legal name',3,250);
 if(d.displayName!==undefined)edits.displayName=text(d.displayName,'display name',3,200);
 if(d.contactPhone!==undefined){
  const phone=text(d.contactPhone,'phone',8,20);
  if(!/^\+[1-9]\d{7,14}$/.test(phone))no('INVALID_PHONE','Use E.164 contact phone.');
  edits.contactPhone=phone;
 }
 let gstRegistration:typeof GST[number]|undefined,gstin:string|null|undefined;
 if(d.gstRegistration!==undefined){
  if(typeof d.gstRegistration!=='string'||!GST.includes(d.gstRegistration as typeof GST[number]))
   no('INVALID_GST_REGISTRATION','Select a supported GST registration.');
  gstRegistration=d.gstRegistration as typeof GST[number];
 }
 if(d.gstin!==undefined){
  gstin=d.gstin===null?null:text(d.gstin,'GSTIN',15,15).toUpperCase();
  if(gstin&&!/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/.test(gstin))
   no('INVALID_GSTIN','Invalid GSTIN format.');
 }
 if(d.billingAddress!==undefined){
  const address=obj(d.billingAddress);only(address,['line1','line2','city','state','pinCode']);
  const billing={line1:text(address.line1,'address',5,250),city:text(address.city,'city',2,100),
   state:text(address.state,'state',2,100),pinCode:text(address.pinCode,'PIN',6,6),
   ...(address.line2?{line2:text(address.line2,'address line 2',1,250)}:{})};
  if(!/^[1-9]\d{5}$/.test(billing.pinCode))no('INVALID_PIN','Six-digit Indian PIN is required.');
  edits.billingAddress=billing;
 }
 try{
 return await serializable(db,async tx=>{
  await tx.$queryRaw(Prisma.sql`SELECT pg_advisory_xact_lock(hashtextextended(${actor}, 54117)) IS NULL AS locked`);
  await lockSupplier(tx,id);
  const member=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:id,userId:actor}}});
  if(!member||member.role!=='OWNER'||member.revokedAt)no('NOT_FOUND','Supplier not found.',404);
  const old=await tx.supplier.findUniqueOrThrow({where:{id}});
  if(!['REJECTED','CHANGES_REQUESTED'].includes(old.approval))
   no('ILLEGAL_TRANSITION','Only applications needing correction may be edited and resubmitted.',409);
  const user=await tx.user.findUnique({where:{id:actor},select:{email:true,clerkUserId:true,status:true,deletedAt:true}});
  if(!user||user.status!=='ACTIVE'||!user.clerkUserId||user.deletedAt||user.email?.toLowerCase()!==old.contactEmail?.toLowerCase())
   no('VERIFIED_CONTACT_REQUIRED','Use your verified applicant account.',403);
  const open=await tx.supplierMember.findFirst({where:{userId:actor,role:'OWNER',supplierId:{not:id},supplier:{approval:{in:['PENDING','UNDER_REVIEW','CHANGES_REQUESTED']}}}});
  if(open)no('APPLICATION_ALREADY_OPEN','Finish your existing application first.',409);
  const finalGst=gstRegistration??old.gstRegistration;
  const finalGstin=gstin!==undefined?gstin:old.gstin;
  if(['REGULAR','COMPOSITION'].includes(finalGst)&&!finalGstin)no('GSTIN_REQUIRED','GSTIN required for registered business.');
  if(['UNREGISTERED','EXEMPT'].includes(finalGst)&&finalGstin)no('INVALID_GSTIN','GSTIN not allowed for unregistered/exempt status.');
  if(gstRegistration!==undefined)edits.gstRegistration=gstRegistration;
  if(gstin!==undefined)edits.gstin=gstin;
  // Identity/GST change invalidates verified evidence: a document verified
  // for the old legal name/GSTIN must never approve the new identity.
  const legalChanged=typeof edits.legalName==='string'&&edits.legalName!==old.legalName;
  const gstChanged=(gstRegistration!==undefined&&gstRegistration!==old.gstRegistration)||
   (gstin!==undefined&&gstin!==old.gstin);
  const invalidatedTypes=[...(legalChanged?['BUSINESS_REGISTRATION','GST_CERTIFICATE']:[]),
   ...(gstChanged&&!legalChanged?['GST_CERTIFICATE']:[])];
  let invalidatedDocuments:{id:string;documentType:string}[]=[];
  if(invalidatedTypes.length){
   invalidatedDocuments=await tx.supplierDocument.findMany({where:{
    supplierId:id,status:'VERIFIED',documentType:{in:invalidatedTypes}},
    select:{id:true,documentType:true}});
   if(invalidatedDocuments.length)await tx.supplierDocument.updateMany({
    where:{id:{in:invalidatedDocuments.map(d=>d.id)}},
    data:{status:'PENDING',verifiedById:null,
     reviewNote:'Identity or GST changed. Document must be checked again.'}});
  }
  const saved=await tx.supplier.update({where:{id},data:{...edits,approval:'PENDING'}});
  await tx.auditEvent.create({data:{actorUserId:actor,actorRole:'SUPPLIER_APPLICANT',action:'SUPPLIER_APPLICATION_RESUBMITTED',entityType:'Supplier',entityId:id,beforeState:{approval:old.approval},afterState:{approval:'PENDING',correctionNote,editedFields:Object.keys(edits),invalidatedDocuments}}});
  await notifyAdmins(tx,'Supplier corrected application','Dukaan ne sudhaar karke dobara bheja hai. Check karo.',id);
  return summary(saved);
 });
 }catch(e){
  if(e instanceof Prisma.PrismaClientKnownRequestError && e.code==='P2002')
   no('DUPLICATE_SUPPLIER','A supplier with this GSTIN already exists.',409);
  throw e;
 }
}
export async function adminSupplierQueue(db:PrismaClient,actor:string,query:{status?:string;cursor?:string;limit?:number}){
 await requireAdminPermission(db,actor,'SUPPLIER_APPROVE');
 const limit=query.limit??25;
 if(!Number.isSafeInteger(limit)||limit<1||limit>100)no('INVALID_LIMIT','Limit must be 1–100.');
 const status=query.status;
 if(status!==undefined&&!STATES.includes(status as State))no('INVALID_STATUS','Invalid supplier state.');
 // Oldest waiting first by last submission/resubmission time (updatedAt),
 // so a corrected application joins the back of the queue. Cursor = updatedAt|id.
 let cursorWhere:Prisma.SupplierWhereInput={};
 if(query.cursor){
  const parts=query.cursor.split('|');
  if(parts.length!==2||!isUuid(parts[1])||Number.isNaN(Date.parse(parts[0])))
   no('INVALID_CURSOR','Invalid queue cursor.');
  const at=new Date(parts[0]);
  cursorWhere={OR:[{updatedAt:{gt:at}},{updatedAt:at,id:{gt:parts[1]}}]};
 }
 const rows=await db.supplier.findMany({where:{
  ...(status?{approval:status as State}:{}),...cursorWhere
 },orderBy:[{updatedAt:'asc'},{id:'asc'}],take:limit+1,select:{
  id:true,slug:true,legalName:true,displayName:true,approval:true,gstRegistration:true,gstin:true,verifiedAt:true,suspendedAt:true,createdAt:true,updatedAt:true
 }});
 const page=rows.slice(0,limit);
 return {items:page.map(summary),
  nextCursor:rows.length>limit?page[page.length-1].updatedAt.toISOString()+'|'+page[page.length-1].id:null};
}
export async function adminSupplierDetail(db:PrismaClient,actor:string,id:string){
 uuid(id);await requireAdminPermission(db,actor,'SUPPLIER_APPROVE');
 const found=await db.supplier.findUnique({where:{id},select:{
  id:true,slug:true,legalName:true,displayName:true,approval:true,gstRegistration:true,gstin:true,verifiedAt:true,suspendedAt:true,createdAt:true,updatedAt:true,
  businessType:true,contactEmail:true,contactPhone:true,billingAddress:true,
  members:{where:{role:'OWNER'},select:{userId:true,active:true,user:{select:{displayName:true,email:true}}}},
  documents:{select:{id:true,documentType:true,status:true,reviewNote:true,expiresAt:true,createdAt:true,
   media:{select:{id:true,mimeType:true,sizeBytes:true,sha256:true}}},orderBy:{createdAt:'asc'}}
 }});
 if(!found)throw new ApiError(404,'NOT_FOUND','Supplier not found.');
 const {members,documents,businessType,contactEmail,contactPhone,billingAddress,...base}=found;
 const resubmission=await db.auditEvent.findFirst({where:{entityType:'Supplier',entityId:id,action:'SUPPLIER_APPLICATION_RESUBMITTED'},orderBy:{createdAt:'desc'},select:{afterState:true}});
 const correction=(resubmission?.afterState as Record<string,unknown>|null)?.correctionNote;
 return {...summary(base),businessType,contactEmail,contactPhone,billingAddress,
  applicantCorrectionNote:typeof correction==='string'?correction:null,
  reviewPolicy:{stagingTestWithoutDocuments:await stagingDocumentBypassEnabled(db),supplierFeedback:true},
  owners:members.map(x=>({userId:x.userId,active:x.active,displayName:x.user.displayName,email:x.user.email})),
  documents:documents.map(x=>({id:x.id,documentType:x.documentType,status:x.status,reviewNote:x.reviewNote,
   expiresAt:iso(x.expiresAt),createdAt:x.createdAt.toISOString(),
   downloadPath:"/api/v2/media/"+x.media.id+"?format=base64",mimeType:x.media.mimeType,sizeBytes:x.media.sizeBytes.toString(),digestAvailable:Boolean(x.media.sha256)}))
 };
}
export async function reviewSupplierDocument(db:PrismaClient,actor:string,id:string,documentId:string,input:unknown){
 uuid(id);uuid(documentId);const d=obj(input);only(d,['decision','reason']);
 if(d.decision!=='VERIFIED'&&d.decision!=='REJECTED')no('INVALID_DECISION','Choose VERIFIED or REJECTED.');
 const why=reason(d.reason);
 return serializable(db,async tx=>{
  await lockSupplier(tx,id);const access=await reviewer(tx,actor,id);
  const supplier=await tx.supplier.findUniqueOrThrow({where:{id},select:{approval:true}});
  if(!['PENDING','UNDER_REVIEW','CHANGES_REQUESTED','REJECTED'].includes(supplier.approval))
   no('DOCUMENT_LOCKED','Document review is closed.',409);
  const old=await tx.supplierDocument.findFirst({where:{id:documentId,supplierId:id}});
  if(!old)throw new ApiError(404,'NOT_FOUND','Document not found.');
  if(!['UPLOADED','PENDING','REVIEWED'].includes(old.status))no('DOCUMENT_FINAL','Document has final decision.',409);
  const saved=await tx.supplierDocument.update({where:{id:documentId},data:{
   status:d.decision as 'VERIFIED'|'REJECTED',reviewNote:why,verifiedById:actor
  }});
  await audit(tx,actor,id,'SUPPLIER_DOCUMENT_REVIEWED',
   {documentId,status:old.status},{documentId,status:saved.status,reason:why},access.role);
  return {id:saved.id,status:saved.status,reviewNote:saved.reviewNote};
 });
}
export async function reviewSupplierApplication(db:PrismaClient,actor:string,id:string,input:unknown){
 uuid(id);const d=obj(input);only(d,['decision','reason','supplierFeedback']);
 const decision=d.decision as State;
 if(decision!=='UNDER_REVIEW'&&decision!=='CHANGES_REQUESTED'&&decision!=='APPROVED'&&decision!=='REJECTED'&&decision!=='SUSPENDED')
  no('INVALID_DECISION','Unsupported supplier transition.');
 const why=reason(d.reason);
 if(d.supplierFeedback!==undefined&&!['REJECTED','CHANGES_REQUESTED'].includes(decision))no('INVALID_INPUT','Supplier feedback is only accepted for rejection or correction request.');
 if(decision==='CHANGES_REQUESTED'&&d.supplierFeedback===undefined)no('SUPPLIER_FEEDBACK_REQUIRED','Tell the supplier what to correct.');
 const supplierFeedback=d.supplierFeedback===undefined?null:text(d.supplierFeedback,'supplier feedback',8,400);
 return serializable(db,async tx=>{
  await lockSupplier(tx,id);const access=await reviewer(tx,actor,id);
  const old=await tx.supplier.findUniqueOrThrow({where:{id}});
  const transitions:Record<string,readonly State[]>={
   PENDING:['UNDER_REVIEW','CHANGES_REQUESTED','APPROVED','REJECTED'],
   UNDER_REVIEW:['CHANGES_REQUESTED','APPROVED','REJECTED'],
   CHANGES_REQUESTED:['UNDER_REVIEW'],
   REJECTED:['UNDER_REVIEW'],
   APPROVED:['SUSPENDED'],
   SUSPENDED:['UNDER_REVIEW']
  };
  if(!transitions[old.approval]?.includes(decision))
   no('ILLEGAL_TRANSITION','Supplier review transition is not permitted.',409);
  let stagingDocumentBypassUsed=false;
  if(decision==='APPROVED'){
   if(!old.contactEmail||!old.billingAddress)
    no('INCOMPLETE_APPLICATION','Verified contact and billing address required.',409);
   const ownerCount=await tx.supplierMember.count({where:{supplierId:id,role:'OWNER',revokedAt:null}});
   if(ownerCount<1)no('OWNER_REQUIRED','Supplier requires an owner.',409);
   stagingDocumentBypassUsed=await stagingDocumentBypassEnabled(tx);
   if(!stagingDocumentBypassUsed){
    const required=['BUSINESS_REGISTRATION',...(['REGULAR','COMPOSITION'].includes(old.gstRegistration)?['GST_CERTIFICATE']:[])];
    const documents=await tx.supplierDocument.findMany({where:{supplierId:id,status:'VERIFIED',
     OR:[{expiresAt:null},{expiresAt:{gt:new Date()}}]},select:{documentType:true,verifiedById:true,media:{select:{sha256:true}}}});
    for(const type of required)if(!documents.some(doc=>doc.documentType===type&&doc.verifiedById&&doc.media.sha256))
     no('VERIFIED_DOCUMENTS_REQUIRED','Current independently verified business and applicable GST evidence required.',409);
   }
  }
  const saved=await tx.supplier.update({where:{id},data:{
   approval:decision,
   ...(decision==='APPROVED'?{verifiedAt:new Date(),suspendedAt:null}:{}),
   ...(decision==='SUSPENDED'?{suspendedAt:new Date()}:{}),
   ...(decision==='UNDER_REVIEW'?{suspendedAt:null}:{})
  },select:{
   id:true,slug:true,legalName:true,displayName:true,approval:true,gstRegistration:true,gstin:true,verifiedAt:true,suspendedAt:true,createdAt:true,updatedAt:true
  }});
  if(decision==='APPROVED')await tx.supplierMember.updateMany({where:{
   supplierId:id,role:'OWNER',revokedAt:null
  },data:{active:true}});
  if(old.approval==='APPROVED'&&decision!=='APPROVED')
   // Leaving APPROVED (suspend/reject/review) forces every offer off;
   // re-approval must not silently resurrect them.
   await forceOffListings(tx,{actorId:actor,actorRole:'ADMIN_'+access.role,
    reason:'SUPPLIER_SUSPENDED',where:{supplierId:id}});
  await audit(tx,actor,id,'SUPPLIER_APPROVAL_CHANGED',
   {approval:old.approval},{approval:decision,reason:why,
    ...(supplierFeedback?{supplierFeedback}:{}),
    stagingUnverifiedDocumentsBypass:stagingDocumentBypassUsed},access.role);
  const notice:Record<string,[string,string]>={
   CHANGES_REQUESTED:['Sudhaar chahiye','Admin ne kuch sudhaar manga hai. App me dekh ke theek karke dobara bhejo.'],
   APPROVED:['Dukaan approve ho gayi','Ab aap product list kar sakte hain.'],
   REJECTED:['Application approve nahi hui','Wajah app me dekho, theek karke dobara bhej sakte ho.'],
   SUSPENDED:['Dukaan roki gayi','Admin se sampark karo.'],
  };
  if(notice[decision])await notifyOwners(tx,id,notice[decision][0],notice[decision][1],decision);
  if(stagingDocumentBypassUsed)
   await audit(tx,actor,id,'STAGING_SUPPLIER_APPROVAL_WITHOUT_DOCUMENTS',
    {approval:old.approval},{approval:decision,reason:why,
     testOnly:true,productionVerificationNotCompleted:true},access.role);
  return summary(saved);
 });
}
