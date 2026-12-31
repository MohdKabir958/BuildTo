import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,uuid,integer,quantity} from './catalog-validation';
import {checkedQuantity} from './checkout-validation';
import {requireAdminPermission,requireSupplierPermission} from './permissions';
import {serializable} from './transaction';
import {executeIdempotently} from './idempotency';
import {activeCategoryIds,sellableProductWhere,sellableListingIds} from './catalog-visibility';
type Tx=Prisma.TransactionClient;
type Kind='schedules'|'slas';
function invalid(message:string):never{throw new ApiError(400,'INVALID_AVAILABILITY_INPUT',message);}
function conflict(message:string):never{throw new ApiError(409,'AVAILABILITY_CONFLICT',message);}
function missing():never{throw new ApiError(404,'NOT_FOUND','Availability record not found.');}
function date(x:unknown):Date{
 if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(x))return invalid('Use a UTC ISO timestamp.');
 const d=new Date(x);if(!Number.isFinite(d.valueOf())||d.toISOString()!==x.replace(/(\d{2})Z$/,'$1.000Z')&&d.toISOString()!==x)return invalid('Invalid timestamp.');return d;
}
function kindValue(k:string):Kind{if(k!=='schedules'&&k!=='slas')return missing();return k;}
async function lockSupplier(tx:Tx,supplierId:string){
 const rows=await tx.$queryRaw<{id:string}[]>`SELECT id FROM "Supplier" WHERE id=${supplierId}::uuid FOR UPDATE`;if(!rows.length)missing();
}
async function manager(tx:Tx,userId:string,supplierId:string){
 uuid(supplierId,'supplierId');
 await tx.$queryRaw`SELECT "supplierId" FROM "SupplierMember" WHERE "supplierId"=${supplierId}::uuid AND "userId"=${userId}::uuid FOR SHARE`;
 await requireSupplierPermission(tx,userId,supplierId,'DELIVERY_MANAGE');await lockSupplier(tx,supplierId);
 return requireSupplierPermission(tx,userId,supplierId,'DELIVERY_MANAGE');
}
async function admin(tx:Tx,userId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${userId}::uuid FOR SHARE`;
 return requireAdminPermission(tx,userId,'SERVICE_AREA_MANAGE');
}
async function audit(tx:Tx,userId:string,kind:Kind,id:string,action:string,role:string){
 await tx.auditEvent.create({data:{actorUserId:userId,actorRole:role,action,entityType:kind==='schedules'?'SupplierOperatingSchedule':'SupplierOfferDeliverySla',entityId:id}});
}
async function validateHours(tx:Tx,weekly:unknown,exceptions:unknown){
 if(!Array.isArray(weekly)||weekly.length!==7||exceptions===null||typeof exceptions!=='object'||Array.isArray(exceptions))invalid('Provide seven weekday arrays and a date-keyed exceptions object.');
 const rows=await tx.$queryRaw<{valid:boolean}[]>`SELECT buildto_v11_valid_operating_schedule(${JSON.stringify(weekly)}::jsonb,${JSON.stringify(exceptions)}::jsonb) AS valid`;
 if(!rows[0]?.valid)invalid('Invalid opening hours, overlapping intervals or holiday dates.');
 return {weeklyHours:weekly as Prisma.InputJsonValue,exceptions:exceptions as Prisma.InputJsonValue};
}
async function offerRate(tx:Tx,supplierId:string,listingId:string,rateId:string,now:Date){
 const ids=await activeCategoryIds(tx);
 const listing=await tx.supplierListing.findFirst({where:{id:listingId,supplierId,active:true,status:'APPROVED',deletedAt:null,publishedAt:{not:null,lte:now},product:sellableProductWhere(ids),unit:{active:true}}});
 const rate=await tx.supplierDeliveryRate.findFirst({where:{id:rateId,supplierId,active:true,effectiveFrom:{lte:now},OR:[{effectiveTo:null},{effectiveTo:{gt:now}}],area:{active:true,city:{active:true}}}});
 if(!listing||!rate||
  !(await sellableListingIds(tx,[listingId],ids,now)).has(listingId))missing();
 const coverage=await tx.supplierServiceArea.findUnique({where:{supplierId_areaId:{supplierId,areaId:rate.areaId}}});
 if(!coverage?.active)conflict('Active delivery coverage is required.');
 return {listing,rate};
}
export async function submitAvailability(db:PrismaClient,userId:string,supplierId:string,kind:string,input:unknown,key?:string){
 const k=kindValue(kind);
 const create=async(tx:Tx)=>{
  const access=await manager(tx,userId,supplierId);
  const now=new Date();
  if(k==='schedules'){
   const o=record(input,['weeklyHours','exceptions']);const hours=await validateHours(tx,o.weeklyHours,o.exceptions??{});
   const last=await tx.supplierOperatingSchedule.findFirst({where:{supplierId},orderBy:{revision:'desc'},select:{revision:true}});
   const row=await tx.supplierOperatingSchedule.create({data:{supplierId,revision:(last?.revision??0)+1,timezone:'Asia/Kolkata',...hours}});
   await audit(tx,userId,k,row.id,'AVAILABILITY_SUBMITTED','SUPPLIER_'+access.role);return row;
  }
  const o=record(input,['listingId','rateId','maxQuantity','dispatchMinMinutes','dispatchMaxMinutes','transitMinMinutes','transitMaxMinutes','validFrom','validUntil']);
  const listingId=uuid(o.listingId,'listingId'),rateId=uuid(o.rateId,'rateId');
  const {listing,rate}=await offerRate(tx,supplierId,listingId,rateId,now);
  const maxQuantity=quantity(o.maxQuantity,'maxQuantity');checkedQuantity(listing,maxQuantity);
  const dispatchMinMinutes=integer(o.dispatchMinMinutes,'dispatchMinMinutes',0,43200),dispatchMaxMinutes=integer(o.dispatchMaxMinutes,'dispatchMaxMinutes',dispatchMinMinutes,43200);
  const transitMinMinutes=integer(o.transitMinMinutes,'transitMinMinutes',0,43200),transitMaxMinutes=integer(o.transitMaxMinutes,'transitMaxMinutes',transitMinMinutes,43200);
  const validFrom=date(o.validFrom),validUntil=date(o.validUntil);
  if(!dispatchMaxMinutes&&!transitMaxMinutes||validUntil<=validFrom||validUntil<=now||rate.effectiveTo&&validUntil>rate.effectiveTo)invalid('Invalid delivery range or validity interval.');
  const last=await tx.supplierOfferDeliverySla.findFirst({where:{listingId,rateId},orderBy:{revision:'desc'},select:{revision:true}});
  const row=await tx.supplierOfferDeliverySla.create({data:{supplierId,listingId,rateId,revision:(last?.revision??0)+1,saleUnitCode:listing.unitCode,packSize:listing.packSize,maxQuantity,dispatchMinMinutes,dispatchMaxMinutes,transitMinMinutes,transitMaxMinutes,validFrom,validUntil}});
  await audit(tx,userId,k,row.id,'AVAILABILITY_SUBMITTED','SUPPLIER_'+access.role);return row;
 };
 if(key===undefined)return serializable(db,create);
 const saved=await executeIdempotently(db,{actorId:userId,scope:'availability:'+k+':'+supplierId,requestKey:key,requestPayload:input,expiresAt:new Date(Date.now()+7*86400000),execute:async tx=>{
  const row=await create(tx);return {result:row.id,resultRef:row.id,responseCode:201};
 }});
 return serializable(db,async tx=>{
  await requireSupplierPermission(tx,userId,supplierId,'DELIVERY_MANAGE');
  const row=k==='schedules'?await tx.supplierOperatingSchedule.findFirst({where:{id:saved.resultRef,supplierId}}):await tx.supplierOfferDeliverySla.findFirst({where:{id:saved.resultRef,supplierId}});
  if(!row)return missing();
  return row;
 });
}
export async function listAvailability(db:PrismaClient,userId:string,kind:string,supplierId?:string,page=0){
 const k=kindValue(kind),skip=integer(page,'page',0,100000)*50;
 return serializable(db,async tx=>{
  if(supplierId){uuid(supplierId,'supplierId');await requireSupplierPermission(tx,userId,supplierId,'DELIVERY_MANAGE');}
  else await admin(tx,userId);
  const where=supplierId?{supplierId}:{reviewStatus:'DRAFT'};
  const rows=k==='schedules'?await tx.supplierOperatingSchedule.findMany({where,orderBy:[{createdAt:'desc'},{id:'desc'}],skip,take:51}):await tx.supplierOfferDeliverySla.findMany({where,orderBy:[{createdAt:'desc'},{id:'desc'}],skip,take:51});
  return {items:rows.slice(0,50),nextPage:rows.length>50?page+1:null};
 });
}
export async function reviewAvailability(db:PrismaClient,userId:string,kind:string,id:string,input:unknown){
 const k=kindValue(kind);uuid(id,'id');
 const o=record(input,k==='schedules'?['decision','effectiveFrom']:['decision']);
 const decision=o.decision;if(decision!=='APPROVED'&&decision!=='REJECTED')invalid('Choose APPROVED or REJECTED.');
 if(decision==='REJECTED'&&o.effectiveFrom!==undefined)invalid('Rejected schedules cannot become effective.');
 return serializable(db,async tx=>{
  const access=await admin(tx,userId);
  const row=k==='schedules'?await tx.supplierOperatingSchedule.findUnique({where:{id}}):await tx.supplierOfferDeliverySla.findUnique({where:{id}});
  if(!row)missing();
  await lockSupplier(tx,row.supplierId);
  const membership=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:row.supplierId,userId}}});
  if(membership?.active&&!membership.revokedAt)throw new ApiError(403,'INDEPENDENT_REVIEW_REQUIRED','A supplier member cannot approve or reject their own supplier records.');
  if(row.reviewStatus!=='DRAFT')conflict('Already reviewed. Submit a new revision.');
  const now=new Date(),data={reviewStatus:decision,reviewedByUserId:userId,reviewedAt:now};
  if(decision==='APPROVED'){
   const supplier=await tx.supplier.findUnique({where:{id:row.supplierId}});
   if(supplier?.approval!=='APPROVED'||supplier.suspendedAt)conflict('Supplier is not active.');
  }
  if(k==='schedules'){
   let effectiveFrom:Date|null=null;
   if(decision==='APPROVED'){
    effectiveFrom=o.effectiveFrom===undefined?now:date(o.effectiveFrom);
    if(effectiveFrom<now)invalid('Effective time must not precede approval.');
    // An approved future schedule must not block an urgent earlier change.
    // Effective time determines precedence; existing future versions remain intact.
    if(await tx.supplierOperatingSchedule.findFirst({where:{supplierId:row.supplierId,reviewStatus:'APPROVED',effectiveFrom}}))conflict('A reviewed schedule already starts at that exact time.');
   }
   const result=await tx.supplierOperatingSchedule.update({where:{id},data:{...data,effectiveFrom}});
   await audit(tx,userId,k,id,'AVAILABILITY_'+decision,'ADMIN_'+access.role);return result;
  }
  const sla=await tx.supplierOfferDeliverySla.findUniqueOrThrow({where:{id}});
  // The database also prevents changing the historic listing/unit identity.
  const listing=await tx.supplierListing.findUniqueOrThrow({where:{id:sla.listingId}});
  if(decision==='APPROVED'){
   if(listing.unitCode!==sla.saleUnitCode||!listing.packSize.eq(sla.packSize))conflict('Listing unit or pack changed; reject this draft and submit a matching revision.');
   const {listing:current,rate}=await offerRate(tx,sla.supplierId,sla.listingId,sla.rateId,now);
   checkedQuantity(current,sla.maxQuantity);
   if(sla.validUntil<=now||rate.effectiveTo&&sla.validUntil>rate.effectiveTo)conflict('Delivery input is no longer valid.');
   if(await tx.supplierOfferDeliverySla.findFirst({where:{listingId:sla.listingId,rateId:sla.rateId,reviewStatus:'APPROVED',validFrom:{lt:sla.validUntil},validUntil:{gt:sla.validFrom}}}))conflict('Approved validity intervals must not overlap.');
  }
  const result=await tx.supplierOfferDeliverySla.update({where:{id},data});
  await audit(tx,userId,k,id,'AVAILABILITY_'+decision,'ADMIN_'+access.role);return result;
 });
}

export async function adminAvailabilityPage(db:PrismaClient,userId:string,kind:string,status:string,cursor?:string){
 const k=kindValue(kind);if(!['DRAFT','APPROVED','REJECTED','ALL'].includes(status))invalid('Invalid availability status.');
 if(cursor)uuid(cursor,'cursor');
 return serializable(db,async tx=>{
  await admin(tx,userId);
  const where={...(status==='ALL'?{}:{reviewStatus:status}),...(cursor?{id:{gt:cursor}}:{})};
  if(k==='schedules'){
   const rows=await tx.supplierOperatingSchedule.findMany({where,include:{supplier:{select:{displayName:true,approval:true,suspendedAt:true}}},orderBy:{id:'asc'},take:51});
   return {items:await Promise.all(rows.slice(0,50).map(async r=>{
    const member=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:r.supplierId,userId}},select:{active:true,revokedAt:true}});
    const approvalBlockReason=member?.active&&!member.revokedAt?'Independent reviewer required.':r.supplier.approval!=='APPROVED'||r.supplier.suspendedAt?'Supplier is not active.':null;
    return {...r,approvalBlockReason,canApprove:r.reviewStatus==='DRAFT'&&!approvalBlockReason,canReject:r.reviewStatus==='DRAFT'&&!(member?.active&&!member.revokedAt)};
   })),nextCursor:rows.length>50?rows[49].id:null};
  }
  const rows=await tx.supplierOfferDeliverySla.findMany({where,include:{listing:{select:{sku:true,product:{select:{name:true}},supplier:{select:{displayName:true,approval:true,suspendedAt:true}}}},rate:{select:{area:{select:{name:true,city:{select:{name:true}}}}}}},orderBy:{id:'asc'},take:51});
  const now=new Date();
  const items=await Promise.all(rows.slice(0,50).map(async r=>{
   const member=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:r.supplierId,userId}},select:{active:true,revokedAt:true}});
   let approvalBlockReason:string|null=member?.active&&!member.revokedAt?'Independent reviewer required.':r.listing.supplier.approval!=='APPROVED'||r.listing.supplier.suspendedAt?'Supplier is not active.':null;
   if(!approvalBlockReason&&r.reviewStatus==='DRAFT'){
    try{
     const {listing,rate}=await offerRate(tx,r.supplierId,r.listingId,r.rateId,now);
     if(listing.unitCode!==r.saleUnitCode||!listing.packSize.eq(r.packSize))conflict('Listing unit or pack changed.');
     checkedQuantity(listing,r.maxQuantity);
     if(r.validUntil<=now||rate.effectiveTo&&r.validUntil>rate.effectiveTo)conflict('Delivery input is no longer valid.');
     if(await tx.supplierOfferDeliverySla.findFirst({where:{listingId:r.listingId,rateId:r.rateId,reviewStatus:'APPROVED',validFrom:{lt:r.validUntil},validUntil:{gt:r.validFrom}},select:{id:true}}))conflict('Approved validity intervals overlap.');
    }catch(e){if(!(e instanceof ApiError))throw e;approvalBlockReason=e.message;}
   }
   return {...r,approvalBlockReason,canApprove:r.reviewStatus==='DRAFT'&&!approvalBlockReason,canReject:r.reviewStatus==='DRAFT'&&!(member?.active&&!member.revokedAt)};
  }));
  return {items,nextCursor:rows.length>50?rows[49].id:null};
 });
}
