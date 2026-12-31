import {serializable} from './transaction';
import {randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {listingFields,record,uuid,integer,exactDecimal,boolean,code,quantity,rupeePrice,paise} from './catalog-validation';
import {listingDTO} from './catalog-read';
import {requireAdminPermission,requireSupplierPermission,SUPPLIER_PERMISSIONS,type SupplierAction,type SupplierRole} from './permissions';
import {publishOutbox} from './outbox';
import {executeIdempotently} from './idempotency';
import {activeCategoryIds,visibleProductWhere,sellableProductWhere} from './catalog-visibility';
import {forceOffListings} from './catalog-forced-off';
import {supplierOperatingHours} from './offer-availability';
import {readMarketplaceSettings} from './marketplace-settings';
import {parsePageQuery,pageResult,keysetWhere,escapeLike,type PageQuery} from './pagination';

type Tx=Prisma.TransactionClient;
const serial=serializable;
const select={
 id:true,productId:true,supplierId:true,sku:true,unitCode:true,packSize:true,
 minOrderQty:true,stepQty:true,maxOrderQty:true,unitPrice:true,mrpPaise:true,
 taxRateBps:true,taxInclusive:true,status:true,active:true,version:true,publishedAt:true,deletedAt:true,
 priceTiers:{where:{effectiveUntil:null},select:{
   minQty:true,pricePerUnit:true,effectiveFrom:true,effectiveUntil:true
 },orderBy:[{minQty:'asc' as const},{effectiveFrom:'desc' as const},{id:'asc' as const}]}, // complete tiers
 product:{select:{name:true,
  gallery:{where:{image:{reviewStatus:'APPROVED'}},select:{imageId:true,position:true},
   orderBy:{position:'asc' as const},take:1}}},
} satisfies Prisma.SupplierListingSelect;
function autoSku(name:string,unitCode:string){
 const stem=name.toUpperCase().replace(/[^A-Z0-9]+/g,'-').replace(/^-+|-+$/g,'').slice(0,36)||'ITEM';
 const nonce=randomUUID().replace(/-/g,'').slice(0,8).toUpperCase();
 return `${stem}-${unitCode}-${nonce}`.slice(0,100);
}
async function freshSku(tx:Tx,supplierId:string,name:string,unitCode:string){
 for(let i=0;i<5;i++){
  const sku=autoSku(name,unitCode);
  if(!await tx.supplierListing.findUnique({where:{supplierId_sku:{supplierId,sku}},select:{id:true}}))return sku;
 }
 throw new ApiError(409,'SKU_CONFLICT','Could not generate a product code. Retry.');
}
async function seller(tx:Tx,actorId:string,supplierId:string) {
 await tx.$queryRaw(Prisma.sql`SELECT "supplierId" FROM "SupplierMember" WHERE "userId"=${actorId}::uuid AND "supplierId"=${supplierId}::uuid FOR SHARE`);
 await tx.$queryRaw(Prisma.sql`SELECT id FROM "Supplier" WHERE id=${supplierId}::uuid FOR SHARE`);
 return requireSupplierPermission(tx,actorId,supplierId,'CATALOG_WRITE');
}
async function reviewer(tx:Tx,actorId:string) {
 await tx.$queryRaw(Prisma.sql`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${actorId}::uuid FOR SHARE`);
 return requireAdminPermission(tx,actorId,'CATALOG_APPROVE');
}
async function audit(tx:Tx,actor:string,entityId:string,action:string,actorRole:string,supplierId?:string) {
 await tx.auditEvent.create({data:{actorUserId:actor,actorSupplierId:supplierId,actorRole,
  action,entityType:'SupplierListing',entityId}});
 await publishOutbox(tx,{eventKey:'catalog:'+randomUUID(),aggregateType:'SupplierListing',
  aggregateId:entityId,eventType:action,payload:{listingId:entityId}});
}
async function assertCategoryUnit(tx:Tx,categoryId:string,unitCode:string) {
 const allowed=await tx.categoryAllowedUnit.findMany({where:{categoryId,active:true,unit:{active:true}},select:{unitCode:true}});
 if(allowed.length&&!allowed.some(row=>row.unitCode===unitCode))throw new ApiError(422,'CATEGORY_UNIT_NOT_ALLOWED','Choose a selling unit allowed for this category.');
}
async function assertCatalogReady(tx:Tx,productId:string,unitCode:string,requirePhoto=false) {
 const ids=await activeCategoryIds(tx);
 const [product,unit]=await Promise.all([
  tx.product.findFirst({where:{...visibleProductWhere(ids),id:productId},
   select:{id:true,categoryId:true,name:true,
    gallery:{where:{image:{reviewStatus:'APPROVED'}},select:{imageId:true},orderBy:{position:'asc'},take:1}}}),
  tx.unitOfMeasure.findUnique({where:{code:unitCode},select:{active:true}})
 ]);
 if(!product)throw new ApiError(422,'PRODUCT_NOT_PUBLISHED','Choose an active master product in an active category.');
 if(!unit?.active)throw new ApiError(422,'UNIT_INACTIVE','Choose an active unit of measure.');
 await assertCategoryUnit(tx,product.categoryId,unitCode);
 // Toggle-on publishes instantly, so the master must already carry an
 // admin-approved gallery photo; suppliers cannot supply one (Batch 9).
 if(requirePhoto&&!product.gallery.length)
  throw new ApiError(422,'MASTER_PHOTO_REQUIRED','This product has no approved photo yet. Ask catalog admin to add one.');
 return product;
}
// Admin decisions are terminal for the supplier at PRODUCT level, across
// every unit: a REJECTED BAG offer must not be sidestepped by toggling the
// same master product on in KG (or by creating a fresh KG row), and a
// PENDING row in any unit must finish admin review instead of being
// instant-approved through another unit. A SUSPENDED or ARCHIVED sibling
// in any unit blocks even when another row is approved, because selling
// through the other row is exactly the sidestep. REJECTED/PENDING only
// block when the requested unit has no already-APPROVED row: re-toggling
// or repricing an offer admin already approved is not a bypass, while a
// mere DRAFT sibling is not approval and never lifts the lock. The way
// back is the locked row itself (resubmit REJECTED, admin re-approves
// SUSPENDED), never a different unit.
const ADMIN_LOCKED=['REJECTED','SUSPENDED','ARCHIVED'] as const;
export function adminLockStatus(rows:{status:string}[]):string|null{
 return rows.find(r=>r.status==='SUSPENDED')?.status
  ??rows.find(r=>r.status==='ARCHIVED')?.status
  ??rows.find(r=>r.status==='REJECTED')?.status
  ??rows.find(r=>r.status==='PENDING')?.status??null;
}
function assertNoAdminLock(rows:{status:string;unitCode:string}[],unitCode:string,
 approvedSameUnit:boolean){
 const locked=rows.find(r=>r.status==='SUSPENDED'||r.status==='ARCHIVED')
  ??(!approvedSameUnit
   ?rows.find(r=>ADMIN_LOCKED.includes(r.status as typeof ADMIN_LOCKED[number]))
   :undefined);
 if(locked)throw new ApiError(409,'LISTING_'+locked.status+'_LOCKED',
  'Admin has '+locked.status.toLowerCase()+' this product offer. It cannot be published in any unit without admin review.');
 if(rows.some(r=>r.status==='PENDING'))
  throw new ApiError(409,'LISTING_PENDING_REVIEW',
   'This product offer is waiting for admin review and cannot be toggled on in any unit yet.');
}
// Taxable offers need a verified REGULAR GST registration at checkout
// (splitOrderGst); reject at publish time instead of selling an offer whose
// checkout can never complete. GST 0 (exempt/unregistered) stays allowed.
export function gstVerified(s:{gstRegistration:string;gstin:string|null;verifiedAt:Date|null}|null){
 return !!s&&s.gstRegistration==='REGULAR'&&!!s.verifiedAt&&!!s.gstin&&
  /^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][A-Z0-9]Z[A-Z0-9]$/.test(s.gstin);
}
async function assertTaxableSupplier(tx:Tx,supplierId:string,taxRateBps:number){
 if(taxRateBps<=0)return;
 const supplier=await tx.supplier.findUnique({where:{id:supplierId},
  select:{gstRegistration:true,gstin:true,verifiedAt:true}});
 if(!gstVerified(supplier))throw new ApiError(422,'GST_SUPPLIER_UNVERIFIED',
  'Taxable offers require a verified regular GST registration. Set GST to 0 or complete GST verification first.');
}
// MRP is a ceiling claim: zero or below the selling price is a false
// discount. An explicitly sent MRP is rejected; a stale carried MRP that a
// price rise overtakes is cleared (the toggle sheet may not show MRP, so a
// hidden carried value must never trap the supplier).
function resolveMrp(explicit:bigint|null|undefined,carried:bigint|null,
 unitPrice:Prisma.Decimal):bigint|null{
 const pricePaise=unitPrice.mul(100);
 if(explicit!==undefined){
  if(explicit!==null&&(explicit<=0n||new Prisma.Decimal(explicit.toString()).lt(pricePaise)))
   throw new ApiError(422,'MRP_BELOW_PRICE','MRP must be at least the selling price.');
  return explicit;
 }
 if(carried!==null&&(carried<=0n||new Prisma.Decimal(carried.toString()).lt(pricePaise)))
  return null;
 return carried;
}
// Member access that still works when the supplier itself is suspended or
// unapproved: hiding your own offers (toggle OFF) and seeing your selected
// products must never be blocked by the supplier's standing. Publishing
// (toggle ON) keeps the strict permission layer (404 for suspended).
async function memberAccess(tx:Tx,actorId:string,supplierId:string,
 action:SupplierAction):Promise<{role:SupplierRole}>{
 const member=await tx.supplierMember.findUnique({
  where:{supplierId_userId:{supplierId,userId:actorId}},
  select:{role:true,active:true,revokedAt:true}});
 if(!member||!member.active||member.revokedAt)
  throw new ApiError(404,'NOT_FOUND','Resource not found.');
 const role=member.role as SupplierRole;
 if(!SUPPLIER_PERMISSIONS[role]?.includes(action))
  throw new ApiError(403,'PERMISSION_DENIED','Insufficient supplier permission.');
 return {role};
}
async function findListing(tx:Tx,supplierId:string,id:string) {
 const row=await tx.supplierListing.findFirst({where:{id,supplierId,deletedAt:null},select});
 if(!row)throw new ApiError(404,'NOT_FOUND','Listing not found.');
 return row;
}
async function casUpdate(tx:Tx,id:string,version:number,data:Prisma.SupplierListingUpdateManyMutationInput) {
 const updated=await tx.supplierListing.updateMany({where:{id,version,deletedAt:null},data:{
  ...data,version:{increment:1}
 }});
 if(updated.count!==1)throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh the listing and retry with the current version.');
}

export async function ownListings(db:PrismaClient,actorId:string,supplierId:string,q?:PageQuery) {
 uuid(supplierId,'supplierId');
 await requireSupplierPermission(db,actorId,supplierId,'SUPPLIER_READ');
 const {limit,cursor}=parsePageQuery(q,'Listing',100);
 const anchor=cursor?await db.supplierListing.findFirst({
  where:{supplierId,deletedAt:null,id:uuid(cursor,'cursor')},select:{id:true,createdAt:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Listing cursor not found.');
 const rows=await db.supplierListing.findMany({
  where:{supplierId,deletedAt:null,...keysetWhere('createdAt','desc',anchor)},
  select,orderBy:[{createdAt:'desc'},{id:'desc'}],take:limit+1});
 return pageResult(rows,limit,listingDTO);
}
export async function ownApprovedListings(db:PrismaClient,actorId:string,supplierId:string,cursor?:string){
 uuid(supplierId,'supplierId');if(cursor)uuid(cursor,'cursor');
 return serial(db,async tx=>{
  await requireSupplierPermission(tx,actorId,supplierId,'SUPPLIER_READ');
  const ids=await activeCategoryIds(tx);
  const rows=await tx.supplierListing.findMany({where:{supplierId,deletedAt:null,active:true,status:'APPROVED',publishedAt:{not:null,lte:new Date()},unit:{active:true},product:sellableProductWhere(ids),...(cursor?{id:{gt:cursor}}:{})},select,orderBy:{id:'asc'},take:51});
  // One visible offer per product: collapse legacy duplicates in the page.
  const seen=new Set<string>(),page=rows.slice(0,50).filter(r=>{
   if(seen.has(r.productId))return false;seen.add(r.productId);return true;});
  return {items:page.map(listingDTO),nextCursor:rows.length>50?rows[49].id:null};
 });
}
export async function createListing(db:PrismaClient,actorId:string,supplierId:string,key:string,payload:unknown) {
 uuid(supplierId,'supplierId');
 const data=listingFields(payload);
 if(data.expectedVersion!==undefined)throw new ApiError(400,'UNEXPECTED_VERSION','Version not valid for new listing.');
 const productId=data.productId as string,unitCode=data.unitCode as string;
 const values={
  unitCode,supplierId,
  packSize:data.packSize as Prisma.Decimal,minOrderQty:data.minOrderQty as Prisma.Decimal,
  stepQty:data.stepQty as Prisma.Decimal,unitPrice:data.unitPrice as Prisma.Decimal,
  ...(data.maxOrderQty!==undefined?{maxOrderQty:data.maxOrderQty as Prisma.Decimal|null}:{}),
  mrpPaise:resolveMrp(data.mrpPaise as bigint|null|undefined,null,
   data.unitPrice as Prisma.Decimal),
  taxRateBps:data.taxRateBps as number,taxInclusive:data.taxInclusive as boolean,
  status:'PENDING' as const,active:false,publishedAt:null,
 };
  if(values.maxOrderQty!==undefined&&values.maxOrderQty!==null&&values.maxOrderQty.lt(values.minOrderQty))
  throw new ApiError(400,'INVALID_QUANTITY_RANGE','Maximum below minimum.');
  if(values.unitPrice.lte(0))
   throw new ApiError(422,'INVALID_PUBLIC_PRICE','Unit price must be positive.');
 const saved=await executeIdempotently(db,{
  actorId,scope:'supplier-listing:'+supplierId,requestKey:key,requestPayload:payload,
  expiresAt:new Date(Date.now()+86_400_000),
  execute:async tx=>{
   const access=await seller(tx,actorId,supplierId);
   const product=await assertCatalogReady(tx,productId as string,unitCode);
   // A fresh PENDING row must not sidestep an admin REJECTED/SUSPENDED/
   // ARCHIVED decision (or duplicate a PENDING review) in ANY unit.
   const siblings=await tx.supplierListing.findMany({
    where:{supplierId,productId,deletedAt:null},
    select:{status:true,unitCode:true}});
   assertNoAdminLock(siblings,unitCode,
    siblings.some(r=>r.unitCode===unitCode&&r.status==='APPROVED'));
   // GST default is server truth, not a dropped client field: an omitted
   // rate defaults to 18% only for a verified regular GST supplier, else
   // 0. An explicit taxable rate without verification is rejected here,
   // never stored as a PENDING offer whose approval must fail.
   const explicitTax=(payload as Record<string,unknown>).taxRateBps!==undefined;
   const supplier=await tx.supplier.findUnique({where:{id:supplierId},
    select:{gstRegistration:true,gstin:true,verifiedAt:true}});
   const taxRateBps=explicitTax?values.taxRateBps
    :gstVerified(supplier)?1800:0;
   await assertTaxableSupplier(tx,supplierId,taxRateBps);
   const sku=(data.sku as string|undefined)??await freshSku(tx,supplierId,product.name,unitCode);
   const created=await tx.supplierListing.create({data:{
    ...values,taxRateBps,productId:product.id,sku,
   },select:{id:true}});
   await audit(tx,actorId,created.id,'SUPPLIER_LISTING_CREATED','SUPPLIER_'+access.role,supplierId);
   return {result:created.id,resultRef:created.id,responseCode:201};
  },
 });
 // Always enforce *current* DB membership, including on replay.
 await requireSupplierPermission(db,actorId,supplierId,'CATALOG_WRITE');
 const row=await db.supplierListing.findFirst({where:{id:saved.resultRef,supplierId,deletedAt:null},select});
 if(!row)throw new ApiError(404,'NOT_FOUND','Listing not found.');
 return {listing:listingDTO(row),replayed:saved.kind==='replayed'};
}
export async function updateListing(db:PrismaClient,actorId:string,supplierId:string,id:string,payload:unknown) {
 uuid(supplierId,'supplierId');uuid(id,'listingId');
 const data=listingFields(payload,true);
  const expectedVersion=data.expectedVersion as number;
 delete data.expectedVersion;
 return serial(db,async tx=>{
  const access=await seller(tx,actorId,supplierId);
  const row=await findListing(tx,supplierId,id);
  if(!['DRAFT','REJECTED','APPROVED','PENDING'].includes(row.status))
   throw new ApiError(409,'LISTING_LOCKED','Listing cannot be edited in this state.');
  if(row.version!==expectedVersion)throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh listing before editing.');
  const nextPrice=(data.unitPrice as Prisma.Decimal|undefined)??row.unitPrice;
  if(row.priceTiers.some(tier=>tier.pricePerUnit.gt(nextPrice)))
   throw new ApiError(422,'INVALID_PRICE_TIERS','Lower the quantity prices before lowering the selling price.');
  // Editing commercial fields must not bypass catalog review or reactivate a hidden offer.
  const normalized={...data};
  const nextMin=data.minOrderQty as Prisma.Decimal|undefined;
  const nextMax=data.maxOrderQty as Prisma.Decimal|null|undefined;
  const min=nextMin??row.minOrderQty;
  let max=nextMax===undefined?row.maxOrderQty:nextMax;
  if(max!==null&&max.lt(min)){
   if(nextMax!==undefined)
    throw new ApiError(400,'INVALID_QUANTITY_RANGE','Maximum below minimum.');
   max=null;normalized.maxOrderQty=null; // stale carried maximum, cleared
  }
  normalized.mrpPaise=resolveMrp(
   data.mrpPaise as bigint|null|undefined,row.mrpPaise,nextPrice);
  const visible=row.status==='APPROVED'&&row.active&&row.publishedAt!==null;
  if(visible){
   // A visible offer stays publishable only while the master keeps its
   // approved photo and taxable terms keep a verified GST registration;
   // editing terms must not bypass either gate.
   await assertCatalogReady(tx,row.productId,row.unitCode,true);
   await assertTaxableSupplier(tx,supplierId,
    (data.taxRateBps as number|undefined)??row.taxRateBps);
  }else if(data.taxRateBps!==undefined){
   // Setting a taxable rate on a hidden row is the same GST claim:
   // reject it now instead of storing terms no publish path can accept.
   await assertTaxableSupplier(tx,supplierId,data.taxRateBps as number);
  }
  await casUpdate(tx,id,expectedVersion,normalized);
  await audit(tx,actorId,id,'SUPPLIER_LISTING_UPDATED','SUPPLIER_'+access.role);
  const updated=await findListing(tx,supplierId,id);
  return listingDTO(updated);
 });
}
export async function submitListing(db:PrismaClient,actorId:string,supplierId:string,id:string,payload:unknown) {
 uuid(supplierId,'supplierId');uuid(id,'listingId');
 const o=record(payload,['expectedVersion']);
 const version=integer(o.expectedVersion,'expectedVersion',0,2147483647);
 return serial(db,async tx=>{
  const access=await seller(tx,actorId,supplierId);
  const row=await findListing(tx,supplierId,id);
  if(row.version!==version)throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh listing before submitting.');
  if(!['DRAFT','REJECTED'].includes(row.status))throw new ApiError(409,'INVALID_LISTING_STATE','Only draft or rejected listings can be submitted for review.');
  const siblings=await tx.supplierListing.findMany({where:{supplierId,productId:row.productId,deletedAt:null,id:{not:id}},select:{status:true,unitCode:true}});
  assertNoAdminLock(siblings,row.unitCode,false);
  await assertCatalogReady(tx,row.productId,row.unitCode,true);
  if(row.unitPrice.lte(0))throw new ApiError(422,'INVALID_PUBLIC_PRICE','Publishable price must be positive.');
  await assertTaxableSupplier(tx,supplierId,row.taxRateBps);
  await casUpdate(tx,id,version,{status:'PENDING',active:false,publishedAt:null});
  await audit(tx,actorId,id,'SUPPLIER_LISTING_SUBMITTED','SUPPLIER_'+access.role);
  return listingDTO(await findListing(tx,supplierId,id));
 });
}
export async function replacePriceTiers(db:PrismaClient,actorId:string,supplierId:string,id:string,payload:unknown) {
 uuid(supplierId,'supplierId');uuid(id,'listingId');
 const o=record(payload,['expectedVersion','tiers']);
 const version=integer(o.expectedVersion,'expectedVersion',0,2147483647);
 if(!Array.isArray(o.tiers)||o.tiers.length>12)throw new ApiError(400,'INVALID_PRICE_TIERS','Maximum 12 quantity tiers.');
 const tiers=o.tiers.map((t,i)=>{
  const row=record(t,['minQty','pricePerUnit']);
  return {minQty:exactDecimal(row.minQty,'minQty',15,3,true),
    pricePerUnit:exactDecimal(row.pricePerUnit,'pricePerUnit',14,4,true),position:i};
 });
 for(let i=1;i<tiers.length;i++) {
  if(tiers[i].minQty.lte(tiers[i-1].minQty))throw new ApiError(400,'INVALID_PRICE_TIERS','Tiers must be strictly increasing by quantity.');
  if(tiers[i].pricePerUnit.gt(tiers[i-1].pricePerUnit))
   throw new ApiError(400,'INVALID_PRICE_TIERS','Higher quantities cannot increase the tier price.');
 }
 return serial(db,async tx=>{
  const access=await seller(tx,actorId,supplierId);
  const row=await findListing(tx,supplierId,id);
  if(row.version!==version)throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh listing before replacing tiers.');
  if(!['DRAFT','REJECTED','APPROVED','PENDING'].includes(row.status))
   throw new ApiError(409,'LISTING_LOCKED','Tier prices cannot change in this state.');
  if(tiers.length&&tiers[0].pricePerUnit.gt(row.unitPrice))
   throw new ApiError(400,'INVALID_PRICE_TIERS','Tier price cannot exceed base unit price.');
  for(const tier of tiers)if(tier.minQty.lt(row.minOrderQty))
   throw new ApiError(400,'INVALID_PRICE_TIERS','Tier minimum below listing minimum order.');
  await casUpdate(tx,id,version,{});
  // Keep both staged and formerly published tiers as history. Only an already
  // public approved listing may publish new active tiers without another review.
  const publish=row.status==='APPROVED'&&row.active&&row.publishedAt!==null;
  await tx.$executeRaw(Prisma.sql`
    UPDATE "SupplierPriceTier" SET "active"=false,
      "effectiveUntil"=GREATEST(NOW(), "effectiveFrom" + INTERVAL '1 millisecond')
    WHERE "listingId"=${id}::uuid AND "effectiveUntil" IS NULL
  `);
  const latest=await tx.supplierPriceTier.findFirst({where:{listingId:id},
    orderBy:{effectiveFrom:'desc'},select:{effectiveFrom:true}});
  const from=new Date(Math.max(Date.now(),(latest?.effectiveFrom.getTime()??0)+1));
  if(tiers.length)await tx.supplierPriceTier.createMany({data:tiers.map(t=>({
   listingId:id,minQty:t.minQty,pricePerUnit:t.pricePerUnit,active:publish,effectiveFrom:from,
  }))});
  await audit(tx,actorId,id,'SUPPLIER_LISTING_TIERS_REPLACED','SUPPLIER_'+access.role);
  return listingDTO(await findListing(tx,supplierId,id));
 });
}
export async function pendingListings(db:PrismaClient,actor:string,q?:PageQuery) {
 await requireAdminPermission(db,actor,'CATALOG_APPROVE');
 const {limit,cursor}=parsePageQuery(q,'Pending listing',100);
 const anchor=cursor?await db.supplierListing.findFirst({
  where:{status:'PENDING',deletedAt:null,id:uuid(cursor,'cursor')},select:{id:true,updatedAt:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Listing cursor not found.');
 const rows=await db.supplierListing.findMany({
  where:{status:'PENDING',deletedAt:null,...keysetWhere('updatedAt','asc',anchor)},
  select,orderBy:[{updatedAt:'asc'},{id:'asc'}],take:limit+1});
 return pageResult(rows,limit,listingDTO);
}
export async function reviewListing(db:PrismaClient,actor:string,id:string,payload:unknown) {
 uuid(id,'listingId');
 const o=record(payload,['decision','expectedVersion']);
 const decision=o.decision;
 if(!['APPROVE','REJECT','SUSPEND'].includes(String(decision)))
  throw new ApiError(400,'INVALID_REVIEW','Invalid review decision.');
 const version=integer(o.expectedVersion,'expectedVersion',0,2147483647);
 return serial(db,async tx=>{
  const access=await reviewer(tx,actor);
  // Row lock serializes tier activation against the supplier's reprice attempt.
  await tx.$queryRaw(Prisma.sql`SELECT id FROM "SupplierListing" WHERE id=${id}::uuid FOR UPDATE`);
  const row=await tx.supplierListing.findUnique({where:{id},select});
  if(!row||row.status==='ARCHIVED'||row.deletedAt)throw new ApiError(404,'NOT_FOUND','Listing not found.');
  if(row.version!==version)throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh listing before review.');
  if(await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:row.supplierId,userId:actor}},select:{userId:true}}))
   throw new ApiError(403,'INDEPENDENT_LISTING_REVIEW_REQUIRED','Independent catalog reviewer required.');
  if(decision==='SUSPEND' && row.status!=='APPROVED')
   throw new ApiError(409,'INVALID_LISTING_STATE','Only approved listings may be suspended.');
  if(decision!=='SUSPEND'&&row.status!=='PENDING'&&row.status!=='SUSPENDED')
   throw new ApiError(409,'INVALID_LISTING_STATE','Only pending or suspended listings may be approved or rejected.');
  if(decision==='APPROVE'){
   const supplier=await tx.supplier.findUnique({where:{id:row.supplierId},select:{approval:true,suspendedAt:true}});
   if(supplier?.approval!=='APPROVED'||supplier.suspendedAt)
    throw new ApiError(409,'SUPPLIER_NOT_APPROVED','Supplier approval required.');
   // Admin approval is a publish path: same photo/GST/MRP gates as toggle.
   await assertCatalogReady(tx,row.productId,row.unitCode,true);
   await assertTaxableSupplier(tx,row.supplierId,row.taxRateBps);
   resolveMrp(row.mrpPaise,null,row.unitPrice);
   if(row.unitPrice.lte(0))throw new ApiError(422,'INVALID_PUBLIC_PRICE','Unit price must be positive.');
   const siblings=await tx.supplierListing.findMany({
    where:{supplierId:row.supplierId,productId:row.productId,deletedAt:null,
     id:{not:id}},select:{status:true,unitCode:true}});
   assertNoAdminLock(siblings,row.unitCode,true);
   const currentTiers=[...row.priceTiers].sort((a,b)=>a.minQty.cmp(b.minQty));
   for(let i=0;i<currentTiers.length;i++){
     const tier=currentTiers[i];
     if(tier.minQty.lt(row.minOrderQty)||tier.pricePerUnit.gt(row.unitPrice)||tier.pricePerUnit.lte(0))
       throw new ApiError(422,'INVALID_PRICE_TIERS','Existing quantity tiers must match the submitted base price and minimum order.');
     if(i>0 && (tier.minQty.lte(currentTiers[i-1].minQty)||
       tier.pricePerUnit.gt(currentTiers[i-1].pricePerUnit)))
       throw new ApiError(422,'INVALID_PRICE_TIERS','Quantity-tier prices must decrease as quantity increases.');
   }
   await tx.supplierPriceTier.updateMany({where:{listingId:id,active:false,effectiveUntil:null},
    data:{active:true}});
   // Collapse duplicates BEFORE publishing: the partial unique index
   // (one visible offer per supplier+product) rejects the publish itself
   // while a sibling is still visible. Same transaction, so a failed
   // publish rolls the collapse back too.
   await forceOffListings(tx,{actorId:actor,actorRole:'ADMIN_'+access.role,
    reason:'DUPLICATE_COLLAPSED',
    where:{supplierId:row.supplierId,productId:row.productId,id:{not:id}}});
  }
  await casUpdate(tx,id,version,{
   status:decision==='APPROVE'?'APPROVED':decision==='REJECT'?'REJECTED':'SUSPENDED',
   active:decision==='APPROVE',
   publishedAt:decision==='APPROVE'?new Date():null,
  });
  if(decision!=='APPROVE')await tx.supplierPriceTier.updateMany({
   where:{listingId:id,active:true},data:{active:false}
  });
  await audit(tx,actor,id,'ADMIN_LISTING_'+String(decision==='APPROVE'?'APPROVED':decision==='REJECT'?'REJECTED':'SUSPENDED'),'ADMIN_'+access.role,row.supplierId);
  return listingDTO((await tx.supplierListing.findUniqueOrThrow({where:{id},select})));
 });
}

// Admin-only paginated review, distinct from the legacy pending-only API.
export async function adminListingPage(db:PrismaClient,actor:string,status?:string,cursor?:string){
 await requireAdminPermission(db,actor,'CATALOG_APPROVE');
 if(cursor)uuid(cursor,'cursor');
 const allowed=['DRAFT','PENDING','APPROVED','REJECTED','SUSPENDED','ARCHIVED'] as const;
 // Explicit status enum prevents unrestricted ORM filters.
 if(status&&!allowed.includes(status as typeof allowed[number]))throw new ApiError(400,'INVALID_LISTING_STATUS','Invalid listing status.');
 return serial(db,async tx=>{
  const access=await reviewer(tx,actor);
  const ids=await activeCategoryIds(tx);
  const rows=await tx.supplierListing.findMany({where:{deletedAt:null,...(status?{status:status as typeof allowed[number]}:{}),...(cursor?{id:{gt:cursor}}:{})},select:{...select,supplier:{select:{displayName:true,approval:true,suspendedAt:true,gstRegistration:true,gstin:true,verifiedAt:true,members:{where:{userId:actor},select:{userId:true}}}},unit:{select:{active:true}},product:{select:{name:true,code:true,active:true,categoryId:true,familyId:true,family:{select:{active:true}},gallery:{where:{image:{reviewStatus:'APPROVED'}},select:{imageId:true,position:true},orderBy:{position:'asc'},take:1}}}},orderBy:{id:'asc'},take:51});
  return {items:await Promise.all(rows.slice(0,50).map(async row=>{
   const productActive=row.product.active&&ids.includes(row.product.categoryId)&&(!row.product.familyId||row.product.family?.active===true);
   const hasApprovedPhoto=row.product.gallery.length>0;
   const tiers=row.priceTiers;const validTiers=tiers.every((t,i)=>t.minQty.gte(row.minOrderQty)&&t.pricePerUnit.gt(0)&&t.pricePerUnit.lte(row.unitPrice)&&(i===0||(t.minQty.gt(tiers[i-1].minQty)&&t.pricePerUnit.lte(tiers[i-1].pricePerUnit))));
   const categoryUnits=await tx.categoryAllowedUnit.findMany({where:{categoryId:row.product.categoryId,active:true,unit:{active:true}},select:{unitCode:true}});
   const allowedUnit=!categoryUnits.length||categoryUnits.some(x=>x.unitCode===row.unitCode);
   const mrpOk=row.mrpPaise===null||(row.mrpPaise>0n&&
    !new Prisma.Decimal(row.mrpPaise.toString()).lt(row.unitPrice.mul(100)));
   // Product-level admin lock: a SUSPENDED/ARCHIVED sibling in any unit
   // blocks approving this row, matching reviewListing enforcement.
   const lockSibling=await tx.supplierListing.findFirst({
    where:{supplierId:row.supplierId,productId:row.productId,deletedAt:null,
     id:{not:row.id},status:{in:['SUSPENDED','ARCHIVED']}},
    select:{status:true,unitCode:true}});
   const approvalBlockReason=row.supplier.members.length?'Independent reviewer required.':lockSibling?'Another unit of this product is '+lockSibling.status.toLowerCase()+' ('+lockSibling.unitCode+'); resolve that first.':row.supplier.approval!=='APPROVED'||row.supplier.suspendedAt?'Supplier is not eligible.':!productActive?'Product is not published.':!hasApprovedPhoto?'Master product has no approved photo.':!row.unit.active?'Selling unit is inactive.':!allowedUnit?'Selling unit is not allowed in this category.':row.taxRateBps>0&&!gstVerified(row.supplier)?'Taxable offer needs verified regular GST registration.':!mrpOk?'MRP is below the selling price.':row.unitPrice.lte(0)||!validTiers?'Invalid price or quantity tiers.':null;
   return {...listingDTO(row),productCode:row.product.code,productActive,hasApprovedPhoto,supplierApproval:row.supplier.approval,supplierSuspended:!!row.supplier.suspendedAt,approvalBlockReason,canApprove:['PENDING','SUSPENDED'].includes(row.status)&&!approvalBlockReason,canReject:['PENDING','SUSPENDED'].includes(row.status)&&!row.supplier.members.length,canSuspend:row.status==='APPROVED'&&!row.supplier.members.length};
  })),nextCursor:rows.length>50?rows[49].id:null};
 });
}

// --- Batch 9 master catalog: supplier toggles admin master products on/off.
// The toggle is the publish path: ON upserts the supplier+product+unit
// listing straight to APPROVED/active (no separate review, because the
// product, category and photo are already admin-approved); OFF hides it.
// Commercial fields (price/quantities/tax) stay supplier-owned.
// Invariants (Neo PR145 B1-B7): one customer-visible offer per
// supplier+product across ALL units; OFF turns every unit/duplicate off and
// always works (even suspended supplier / deactivated master); admin
// REJECTED/SUSPENDED/ARCHIVED decisions cannot be sidestepped; the picker
// speaks the vendor app's flat contract; readiness (stock, service area,
// delivery rate, hours, GST) is server truth, never a client guess.
const toggleFields=(x:unknown)=>{
 const o=record(x,['on','unitCode','packSize','minOrderQty','stepQty','maxOrderQty',
  'unitPrice','mrpPaise','taxRateBps','taxInclusive','expectedVersion']);
 const out:Record<string,unknown>={on:boolean(o.on,'on')};
 // Vendor wire: first ON sends expectedVersion:null (no listing yet) and OFF
 // may omit/null the unit. Null means "not provided" for both, never a
 // version-0 compare-and-swap.
 if(o.unitCode!==undefined&&o.unitCode!==null)out.unitCode=code(o.unitCode,'unitCode',20);
 for(const k of ['packSize','minOrderQty','stepQty'] as const)
  if(o[k]!==undefined)out[k]=quantity(o[k],k);
 if(o.maxOrderQty!==undefined)out.maxOrderQty=o.maxOrderQty===null?null:quantity(o.maxOrderQty,'maxOrderQty');
 if(o.unitPrice!==undefined)out.unitPrice=rupeePrice(o.unitPrice);
 if(o.mrpPaise!==undefined)out.mrpPaise=o.mrpPaise===null?null:paise(o.mrpPaise);
 if(o.taxRateBps!==undefined)out.taxRateBps=integer(o.taxRateBps,'taxRateBps',0,10000);
 if(o.taxInclusive!==undefined)out.taxInclusive=boolean(o.taxInclusive,'taxInclusive');
 if(o.expectedVersion!==undefined&&o.expectedVersion!==null)
  out.expectedVersion=integer(o.expectedVersion,'expectedVersion',0,2147483647);
 return out;
};
const isOn=(row:{active:boolean;status:string;publishedAt:Date|null}) =>
 row.active&&row.status==='APPROVED'&&row.publishedAt!==null;
type ListingRow=Prisma.SupplierListingGetPayload<{select:typeof select}>;
type Stock={availableQty:string|null;stockStatus:string};
async function listingStock(tx:Tx,supplierId:string,
 row:{id:string;minOrderQty:Prisma.Decimal}):Promise<Stock&{available:Prisma.Decimal;hasStockRows:boolean}>{
 const balances=await tx.inventoryBalance.findMany({
  where:{listingId:row.id,warehouse:{active:true,supplierId}},
  select:{onHandQty:true,reservedQty:true}});
 const available=balances.reduce(
  (sum,b)=>sum.plus(b.onHandQty.minus(b.reservedQty)),new Prisma.Decimal(0));
 return {available,hasStockRows:balances.length>0,
  // No balance rows means stock was never verified: null, never a fake 0
  // and never a hardcoded null once real balances exist.
  availableQty:balances.length?available.toString():null,
  stockStatus:!balances.length?'UNVERIFIED'
   :available.gte(row.minOrderQty)?'SUFFICIENT':'OUT_OF_STOCK'};
}
function masterListingState(row:ListingRow,stock:Stock,
 base:{gstVerified:boolean;defaultTaxRateBps:number},
 lockStatus:string|null){
 return {id:row.id,on:isOn(row),unitCode:row.unitCode,
  packSize:row.packSize.toString(),minOrderQty:row.minOrderQty.toString(),
  stepQty:row.stepQty.toString(),maxOrderQty:row.maxOrderQty?.toString()??null,
  unitPrice:row.unitPrice.toString(),mrpPaise:row.mrpPaise?.toString()??null,
  taxRateBps:row.taxRateBps,taxInclusive:row.taxInclusive,status:row.status,
  active:row.active,version:row.version,
  availableQty:stock.availableQty,stockStatus:stock.stockStatus,
  gstVerified:base.gstVerified,defaultTaxRateBps:base.defaultTaxRateBps,
  adminLockStatus:lockStatus};
}
// Server-truth readiness: toggling ON publishes the listing, but a customer
// only sees it with stock >= minimum, a configured service area (PIN/geo),
// a flat delivery rate and open hours. Report each blocker instead of
// letting the supplier believe "ON" means "selling".
async function supplierReadiness(tx:Tx,supplierId:string,now:Date){
 const [supplier,areas,rates,hours]=await Promise.all([
  tx.supplier.findUnique({where:{id:supplierId},
   select:{approval:true,suspendedAt:true,gstRegistration:true,gstin:true,verifiedAt:true}}),
  tx.supplierServiceArea.findMany({
   where:{supplierId,active:true,area:{active:true,city:{active:true}}},
   select:{areaId:true,area:{select:{postalCodes:true,centerLat:true,
    centerLng:true,radiusKm:true}}}}),
  tx.supplierDeliveryRate.findMany({where:{supplierId,active:true,
   effectiveFrom:{lte:now},OR:[{effectiveTo:null},{effectiveTo:{gt:now}}],
   vehicleClass:null,weightCapacityKg:null,volumeCapacityM3:null,
   perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
   area:{active:true},freightBrackets:{none:{active:true}}},
   select:{areaId:true}}),
  supplierOperatingHours(tx,supplierId,now),
 ]);
 // City/postal/geo tiers: an area only counts when its city is active,
 // it has postal codes, and its geo tier is coherent (postal-only, or
 // centre+radius together). A partial geo tier can never match a
 // customer address at checkout, so readiness must not claim it.
 const validAreas=areas.filter(a=>a.area.postalCodes.length>0&&(
  (a.area.centerLat===null&&a.area.centerLng===null&&a.area.radiusKm===null)||
  (a.area.centerLat!==null&&a.area.centerLng!==null&&
   a.area.radiusKm!==null&&a.area.radiusKm.gt(0))));
 const serviceAreaIds=new Set(validAreas.map(a=>a.areaId));
 const settings=await readMarketplaceSettings(tx).catch(()=>null);
 return {supplier,serviceAreaCount:serviceAreaIds.size,
  // A rate only counts where it overlaps a configured service area: an
  // area with no rate plus a rate for some other area is not sellable
  // anywhere, and readiness must not claim otherwise.
  deliveryRateCount:new Set(rates.map(r=>r.areaId)
   .filter(areaId=>serviceAreaIds.has(areaId))).size,
  storeStatus:hours.status,nextOpening:hours.nextOpening,
  gstVerified:gstVerified(supplier),
  codEnabled:settings?.codEnabled??false,
  policyVerified:!!settings&&settings.configured&&!settings.corrupt,
  defaultTaxRateBps:gstVerified(supplier)?1800:0};
}
type Readiness= Awaited<ReturnType<typeof supplierReadiness>>;
async function listingReadiness(tx:Tx,supplierId:string,
 row:{id:string;minOrderQty:Prisma.Decimal}|null,on:boolean,
 base:Readiness,extraBlockers:string[]=[],supplierLevel=false){
 const stock=row?await listingStock(tx,supplierId,row):null;
 const blockers=[...extraBlockers];
 if(!supplierLevel&&!on)blockers.push('LISTING_OFF');
 if(base.supplier?.approval!=='APPROVED'||base.supplier.suspendedAt)
  blockers.push('SUPPLIER_NOT_APPROVED');
 if(!supplierLevel){
  if(!stock?.hasStockRows)blockers.push('STOCK_UNVERIFIED');
  else if(stock.available.lt(row!.minOrderQty))blockers.push('OUT_OF_STOCK');
 }
 if(!base.serviceAreaCount)blockers.push('NO_SERVICE_AREA');
 if(!base.deliveryRateCount)blockers.push('NO_DELIVERY_RATE');
 if(base.storeStatus==='CLOSED')blockers.push('STORE_CLOSED');
 if(base.storeStatus==='UNVERIFIED')blockers.push('HOURS_UNVERIFIED');
 if(!base.policyVerified)blockers.push('POLICY_UNVERIFIED');
 else if(!base.codEnabled)blockers.push('COD_DISABLED');
 const taxRate=(row as {taxRateBps?:number}|null)?.taxRateBps;
 if(taxRate!==undefined&&taxRate>0&&!base.gstVerified)
  blockers.push('GST_UNVERIFIED');
 return {customerVisibleNow:!supplierLevel&&on&&blockers.length===0,blockers,
  stockStatus:stock?.stockStatus??'UNVERIFIED',
  availableQty:stock?.availableQty??null,
  serviceAreaCount:base.serviceAreaCount,
  deliveryRateCount:base.deliveryRateCount,
  storeStatus:base.storeStatus,nextOpening:base.nextOpening,
  gstVerified:base.gstVerified,defaultTaxRateBps:base.defaultTaxRateBps};
}
export async function toggleMasterProduct(db:PrismaClient,actorId:string,supplierId:string,productId:string,payload:unknown){
 uuid(supplierId,'supplierId');uuid(productId,'productId');
 const data=toggleFields(payload);
 const on=data.on as boolean;
 const expectedVersion=data.expectedVersion as number|undefined;
 const unitCode=data.unitCode as string|undefined;
 return serial(db,async tx=>{
  // OFF must always work for a member, even when the supplier is suspended
  // or the master was deactivated; ON keeps the strict permission layer.
  const access=on?await seller(tx,actorId,supplierId)
   :await memberAccess(tx,actorId,supplierId,'CATALOG_WRITE');
  if(on&&!unitCode)throw new ApiError(422,'UNIT_REQUIRED','Choose a selling unit.');
  // Every row for this supplier+product, all units, including ARCHIVED:
  // identity/invariant decisions need the full legacy picture.
  const rows=await tx.supplierListing.findMany({
   where:{supplierId,productId,deletedAt:null},
   select,orderBy:[{createdAt:'asc'},{id:'asc'}]});
  const now=new Date();
  const base=await supplierReadiness(tx,supplierId,now);
  if(!on){
   const primary=rows.find(r=>isOn(r)&&(!unitCode||r.unitCode===unitCode))
    ??rows.find(r=>unitCode&&r.unitCode===unitCode)
    ??rows.find(isOn)??rows[0];
   if(expectedVersion!==undefined&&primary&&primary.version!==expectedVersion)
    throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh the product and retry with the current version.');
   if(!primary)return {id:null,productId,supplierId,supplierName:null,sku:null,
    unitCode:unitCode??null,packSize:null,minOrderQty:null,stepQty:null,
    maxOrderQty:null,unitPrice:null,mrpPaise:null,taxRateBps:null,
    taxInclusive:null,status:null,active:false,version:0,productName:null,
    imageUrl:null,publishedAt:null,priceTiers:[],priceTiersTruncated:false,
    on:false,myListing:null,
    readiness:await listingReadiness(tx,supplierId,null,false,base)};
   // OFF is product-level: every unit and every duplicate goes off, so no
   // other-unit/duplicate offer stays customer-visible. Idempotent.
   for(const row of rows)if(row.active||row.publishedAt!==null){
    await casUpdate(tx,row.id,row.version,{active:false,publishedAt:null});
    await audit(tx,actorId,row.id,'MASTER_TOGGLE_OFF','SUPPLIER_'+access.role,supplierId);
   }
   const fresh=await findListing(tx,supplierId,primary.id);
   return {...listingDTO(fresh),on:false,
    myListing:masterListingState(fresh,
     await listingStock(tx,supplierId,fresh),base,adminLockStatus(rows)),
    readiness:await listingReadiness(tx,supplierId,fresh,false,base)};
  }
  const supplier=base.supplier;
  if(supplier?.approval!=='APPROVED'||supplier.suspendedAt)
   throw new ApiError(409,'SUPPLIER_NOT_APPROVED','Only an approved, unsuspended supplier can publish offers.');
  const reusable=rows.filter(r=>r.unitCode===unitCode&&
   ['DRAFT','APPROVED'].includes(r.status));
  assertNoAdminLock(rows,unitCode as string,
   reusable.some(r=>r.status==='APPROVED'));
  // Prefer the currently-on row, then the oldest reusable row; a fresh row
  // is created only when no reusable row for this unit exists.
  const existing=reusable.find(isOn)??reusable[0];
  // CAS claim semantics (vendor wire): expectedVersion is the version
  // of the row the vendor view held -- the ON source row when switching
  // units, or the target row itself on a same-unit save. The picker
  // only holds one myListing, so it cannot claim both; accepting the
  // source claim is what makes switch-back onto an existing OFF unit
  // row possible at all, and a stale source still conflicts. Terms are
  // always explicitly entered in the sheet, never silently carried
  // from the target row being overwritten.
  const source=rows.find(isOn)??rows[0];
  if(expectedVersion!==undefined){
   const claims=[existing,source].filter((r,i,a)=>r&&a.indexOf(r)===i);
   if(claims.length?claims.every(r=>r!.version!==expectedVersion)
     :expectedVersion!==0)
    throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh the product and retry with the current version.');
  }
  if(expectedVersion===undefined&&existing&&
     (isOn(existing)||rows.some(r=>isOn(r)&&r.id!==existing.id)))
   // Repricing the visible row, or switching units onto an existing
   // target row, without claiming any version would overwrite the
   // current offer blind.
   throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh the product and retry with the current version.');
  const product=await assertCatalogReady(tx,productId,unitCode as string,true);
  const unitPrice=(data.unitPrice as Prisma.Decimal|undefined)??existing?.unitPrice;
  if(!unitPrice)throw new ApiError(422,'UNIT_PRICE_REQUIRED','Enter your selling price.');
  if(unitPrice.lte(0))throw new ApiError(422,'INVALID_PUBLIC_PRICE','Unit price must be positive.');
  const minOrderQty=(data.minOrderQty as Prisma.Decimal|undefined)??existing?.minOrderQty??new Prisma.Decimal(1);
  let maxOrderQty=data.maxOrderQty!==undefined?data.maxOrderQty as Prisma.Decimal|null
   :existing?.maxOrderQty??null;
  if(maxOrderQty!==null&&maxOrderQty.lt(minOrderQty)){
   if(data.maxOrderQty!==undefined)
    throw new ApiError(422,'INVALID_QUANTITY_RANGE','Maximum must not be below minimum.');
   maxOrderQty=null; // stale carried maximum must not trap a minimum rise
  }
  if(existing&&existing.priceTiers.some(t=>t.pricePerUnit.gt(unitPrice)||t.minQty.lt(minOrderQty)))
   throw new ApiError(422,'INVALID_PRICE_TIERS','Lower the quantity prices before lowering the selling price.');
  // GST truth: a brand-new toggle defaults to 18% only for a verified
  // regular GST supplier; otherwise 0. A legacy DRAFT row's stored rate
  // is a schema default nobody chose (0, or a stale 18% from before
  // verification lapsed), so an omitted rate re-defaults from current
  // GST truth instead of dropping the default or trapping the supplier
  // on a hidden carried 18%. An APPROVED row's rate was chosen terms and
  // is kept. An explicit taxable rate without verification is rejected,
  // never stored as an offer whose checkout must fail.
  const taxRateBps=(data.taxRateBps as number|undefined)
   ??(existing&&existing.status==='APPROVED'
    ?existing.taxRateBps:base.defaultTaxRateBps);
  await assertTaxableSupplier(tx,supplierId,taxRateBps);
  const values={
   packSize:(data.packSize as Prisma.Decimal|undefined)??existing?.packSize??new Prisma.Decimal(1),
   minOrderQty,
   stepQty:(data.stepQty as Prisma.Decimal|undefined)??existing?.stepQty??new Prisma.Decimal(1),
   maxOrderQty,unitPrice,
   mrpPaise:resolveMrp(data.mrpPaise as bigint|null|undefined,
    existing?.mrpPaise??null,unitPrice),
   taxRateBps,
   taxInclusive:(data.taxInclusive as boolean|undefined)??existing?.taxInclusive??true,
   status:'APPROVED' as const,active:true,publishedAt:now,
  };
  // Collapse every other visible row (duplicate same unit AND other units)
  // BEFORE publishing, with its own audit mapping: the partial unique
  // index (one visible offer per supplier+product) rejects the publish
  // itself while a sibling is still visible. Same transaction, so a
  // failed publish rolls the collapse back too.
  await forceOffListings(tx,{actorId,actorRole:'SUPPLIER_'+access.role,
   reason:'DUPLICATE_COLLAPSED',
   where:{supplierId,productId,...(existing?{id:{not:existing.id}}:{})}});
  let listingId:string;
  if(existing){
   await casUpdate(tx,existing.id,existing.version,values);
   listingId=existing.id;
  }else{
   const created=await tx.supplierListing.create({data:{...values,supplierId,
    productId,unitCode:unitCode as string,
    sku:await freshSku(tx,supplierId,product.name,unitCode as string)},
    select:{id:true}});
   listingId=created.id;
  }
  await tx.supplierPriceTier.updateMany({
   where:{listingId,active:false,effectiveUntil:null},data:{active:true}});
  await audit(tx,actorId,listingId,'MASTER_TOGGLE_ON','SUPPLIER_'+access.role,supplierId);
  const fresh=await findListing(tx,supplierId,listingId);
  return {...listingDTO(fresh),on:true,
   myListing:masterListingState(fresh,
    await listingStock(tx,supplierId,fresh),base,adminLockStatus(rows)),
   readiness:await listingReadiness(tx,supplierId,fresh,true,base)};
 });
}

export type MasterProductsQuery={search?:string;categoryId?:string;cursor?:string;
 limit?:string;selectedOnly?:string};
export async function supplierMasterProducts(db:PrismaClient,actorId:string,supplierId:string,q:MasterProductsQuery){
 uuid(supplierId,'supplierId');
 if(q.categoryId!==undefined)uuid(q.categoryId,'categoryId');
 if(q.selectedOnly!==undefined&&q.selectedOnly!=='true'&&q.selectedOnly!=='false')
  throw new ApiError(400,'INVALID_QUERY','selectedOnly must be true or false.');
 const selectedOnly=q.selectedOnly==='true';
 const search=q.search?.trim()||undefined;
 if(search&&(search.length>80||/[\x00-\x1f\x7f]/.test(search)))
  throw new ApiError(400,'INVALID_SEARCH','Invalid search filter.');
 const {limit,cursor}=parsePageQuery({cursor:q.cursor,limit:q.limit},'Master product',50,100);
 return serial(db,async tx=>{
  // A suspended/unapproved supplier can still see (and switch off) its own
  // selected products; publishing is gated in the toggle itself.
  await memberAccess(tx,actorId,supplierId,'SUPPLIER_READ');
  const now=new Date();
  const base=await supplierReadiness(tx,supplierId,now);
  const ids=await activeCategoryIds(tx,q.categoryId);
  const literal=search?escapeLike(search):undefined;
  const searchWhere:Prisma.ProductWhereInput=literal?{OR:[
   {name:{contains:literal,mode:'insensitive'}},
   {code:{contains:literal,mode:'insensitive'}},
   {brand:{name:{contains:literal,mode:'insensitive'}}}]}:{};
  // selectedOnly = my ON products, even if the master/category/family was
  // since deactivated or its photo revoked: they must not disappear while
  // still on, or the supplier cannot switch them off. Normal browsing only
  // shows currently-visible masters.
  const where:Prisma.ProductWhereInput=selectedOnly
   ?{...searchWhere,
     ...(q.categoryId?{categoryId:q.categoryId}:{}),
     listings:{some:{supplierId,deletedAt:null,active:true,
      status:'APPROVED',publishedAt:{not:null}}}}
   :{...visibleProductWhere(ids),...searchWhere};
  if(!selectedOnly&&!ids.length)
   return {items:[],nextCursor:null,hasMore:false,truncated:false,
    supplierReadiness:await listingReadiness(tx,supplierId,null,false,base,[],true)};
  const anchor=cursor?await tx.product.findFirst({
   where:{AND:[where,{id:uuid(cursor,'cursor')}]},select:{id:true,name:true}}):null;
  if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Master product cursor not found.');
  const rows=await tx.product.findMany({
   where:{AND:[where,keysetWhere('name','asc',anchor)]},
   select:{id:true,code:true,name:true,description:true,active:true,
    category:{select:{id:true,name:true,slug:true,active:true,
     allowedUnits:{where:{active:true,unit:{active:true}},select:{unitCode:true},
      orderBy:{unitCode:'asc'}}}},
    brand:{select:{id:true,name:true,slug:true}},
    family:{select:{active:true}},familyId:true,
    gallery:{where:{image:{reviewStatus:'APPROVED'}},select:{imageId:true},
     orderBy:{position:'asc'},take:1},
    listings:{where:{supplierId,deletedAt:null},
     select:{id:true,unitCode:true,packSize:true,minOrderQty:true,stepQty:true,
      maxOrderQty:true,unitPrice:true,mrpPaise:true,taxRateBps:true,
      taxInclusive:true,status:true,active:true,version:true,publishedAt:true,
      updatedAt:true,
      balances:{where:{warehouse:{active:true,supplierId}},
       select:{onHandQty:true,reservedQty:true}}},
     orderBy:[{createdAt:'asc'},{id:'asc'}]}},
   orderBy:[{name:'asc'},{id:'asc'}],take:limit+1});
  const allUnits=(await tx.unitOfMeasure.findMany({
   where:{active:true},select:{code:true},orderBy:{code:'asc'}})).map(u=>u.code);
  const page=pageResult(rows,limit,row=>{
   const {gallery,listings,category,brand,family,...product}=row;
   const cover=gallery[0]?.imageId??null;
   const coverUrl=cover?'/api/v2/catalog/images/'+cover:null;
   // Prefer the toggled-on listing, then the most recently touched one.
   const mine=[...listings].sort((a,b)=>
    Number(isOn(b))-Number(isOn(a))||b.updatedAt.getTime()-a.updatedAt.getTime())[0];
   const available=mine?mine.balances.reduce(
    (sum,b)=>sum.plus(b.onHandQty.minus(b.reservedQty)),new Prisma.Decimal(0)):null;
   const productActive=row.active&&category.active&&ids.includes(category.id)&&
    (!row.familyId||family?.active===true);
   // Flat vendor contract first (categoryId/categoryName/brandName/imageUrl/
   // hasPhoto); nested category/brand and cover* are kept for admin/other
   // clients. brandName/brandId are null, never a missing key, when the
   // master has no brand.
   return {...product,
    categoryId:category.id,categoryName:category.name,categorySlug:category.slug,
    category:{id:category.id,name:category.name,slug:category.slug},
    brandId:brand?.id??null,brandName:brand?.name??null,brandSlug:brand?.slug??null,
    brand,
    imageUrl:coverUrl,coverImageId:cover,coverImageUrl:coverUrl,
    hasPhoto:cover!==null,hasApprovedPhoto:cover!==null,
    productActive,defaultTaxRateBps:base.defaultTaxRateBps,
    gstVerified:base.gstVerified,
    // No category unit rule means every active unit is allowed, matching
    // assertCategoryUnit; never present an empty choice list as a lock.
    allowedUnitCodes:category.allowedUnits.length
     ?category.allowedUnits.map(u=>u.unitCode):allUnits,
    myListing:mine?{id:mine.id,on:isOn(mine),unitCode:mine.unitCode,
     packSize:mine.packSize.toString(),minOrderQty:mine.minOrderQty.toString(),
     stepQty:mine.stepQty.toString(),
     maxOrderQty:mine.maxOrderQty?.toString()??null,
     unitPrice:mine.unitPrice.toString(),
     mrpPaise:mine.mrpPaise?.toString()??null,taxRateBps:mine.taxRateBps,
     taxInclusive:mine.taxInclusive,status:mine.status,active:mine.active,
     version:mine.version,
     availableQty:mine.balances.length?available?.toString()??null:null,
     stockStatus:!mine.balances.length?'UNVERIFIED'
      :available!.gte(mine.minOrderQty)?'SUFFICIENT':'OUT_OF_STOCK',
     gstVerified:base.gstVerified,defaultTaxRateBps:base.defaultTaxRateBps,
     adminLockStatus:adminLockStatus(listings)}:null};
  });
  return {...page,
   supplierReadiness:await listingReadiness(tx,supplierId,null,false,base,[],true)};
 });
}
