import {serializable} from './transaction';
import {randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {listingFields,record,uuid,integer,exactDecimal,boolean,code,quantity,rupeePrice,paise} from './catalog-validation';
import {listingDTO} from './catalog-read';
import {requireAdminPermission,requireSupplierPermission,SUPPLIER_PERMISSIONS,type SupplierAction,type SupplierRole} from './permissions';
import {publishOutbox} from './outbox';
import {executeIdempotently} from './idempotency';
import {activeCategoryIds,categorySubtreeIds,visibleProductWhere,serviceAreaCoherentSql,sellableListingSql,flatRateSql,tierWindowWhere,approvedPhotoImageWhere} from './catalog-visibility';
import {forceOffListings} from './catalog-forced-off';
import {supplierOperatingHours} from './offer-availability';
import {readMarketplaceSettings} from './marketplace-settings';
import {parsePageQuery,pageResult,keysetWhere,escapeLike,type PageQuery} from './pagination';

type Tx=Prisma.TransactionClient;
const serial=serializable;
const selectFor=(now:Date=new Date())=>({
 id:true,productId:true,supplierId:true,sku:true,unitCode:true,packSize:true,
 minOrderQty:true,stepQty:true,maxOrderQty:true,unitPrice:true,mrpPaise:true,
 taxRateBps:true,taxInclusive:true,status:true,active:true,version:true,publishedAt:true,deletedAt:true,updatedAt:true,
 // Tier window (until null or future): the set pricing can select.
 priceTiers:{where:tierWindowWhere(now),select:{
   minQty:true,pricePerUnit:true,effectiveFrom:true,effectiveUntil:true,active:true
 },orderBy:[{minQty:'asc' as const},{effectiveFrom:'desc' as const},{id:'asc' as const}],take:13}, // 12 valid + 1 overflow proof
 product:{select:{name:true,
  gallery:{where:{image:approvedPhotoImageWhere},select:{imageId:true,position:true},
   orderBy:{position:'asc' as const},take:1}}},
} satisfies Prisma.SupplierListingSelect);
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
 // Bounded existence checks, never the whole allowed-unit list: a legacy
 // category may carry arbitrarily many allowed-unit rows.
 const [anyAllowed,match]=await Promise.all([
  tx.categoryAllowedUnit.findFirst({where:{categoryId,active:true,
   unit:{active:true}},select:{unitCode:true}}),
  tx.categoryAllowedUnit.findFirst({where:{categoryId,unitCode,active:true,
   unit:{active:true}},select:{unitCode:true}}),
 ]);
 if(anyAllowed&&!match)throw new ApiError(422,'CATEGORY_UNIT_NOT_ALLOWED','Choose a selling unit allowed for this category.');
}
async function categoryUnitAllowed(tx:Tx,categoryId:string,unitCode:string){
 const [anyAllowed,match]=await Promise.all([
  tx.categoryAllowedUnit.findFirst({where:{categoryId,active:true,
   unit:{active:true}},select:{unitCode:true}}),
  tx.categoryAllowedUnit.findFirst({where:{categoryId,unitCode,active:true,
   unit:{active:true}},select:{unitCode:true}}),
 ]);
 return !anyAllowed||!!match;
}
// Exact (category,unit) allowed pairs for a bounded page, queried as
// VALUES pairs: a capped category x unit scan silently dropped pairs
// past the cap and marked allowed units as not allowed.
async function allowedUnitPairs(tx:Tx,
 pairs:{categoryId:string;unitCode:string}[]):Promise<Set<string>>{
 const distinct=[...new Map(pairs.map(x=>
  [x.categoryId+'|'+x.unitCode,x])).values()];
 if(!distinct.length)return new Set();
 const rows=await tx.$queryRaw<{categoryId:string;unitCode:string}[]>(
  Prisma.sql`SELECT au."categoryId",au."unitCode"
   FROM "CategoryAllowedUnit" au
   JOIN "UnitOfMeasure" u ON u.code=au."unitCode" AND u.active
   WHERE au.active AND (au."categoryId",au."unitCode") IN
    (${Prisma.join(distinct.map(x=>
      Prisma.sql`(${x.categoryId}::uuid,${x.unitCode})`))})`);
 return new Set(rows.map(r=>r.categoryId+'|'+r.unitCode));
}
// Sibling existence by (status,unit) only: lock decisions never need the
// unbounded duplicate rows themselves.
type SiblingRow={status:string;unitCode:string};
async function siblingRows(tx:Tx,supplierId:string,productId:string,
 excludeId?:string):Promise<SiblingRow[]>{
 const groups=await tx.supplierListing.groupBy({
  by:['status','unitCode'],
  where:{supplierId,productId,deletedAt:null,
   ...(excludeId?{id:{not:excludeId}}:{})},
  _count:{_all:true}});
 return groups.map(g=>({status:g.status,unitCode:g.unitCode}));
}
async function assertCatalogReady(tx:Tx,productId:string,unitCode:string,requirePhoto=false) {
 const ids=await activeCategoryIds(tx);
 const [product,unit]=await Promise.all([
  tx.product.findFirst({where:{...visibleProductWhere(ids),id:productId},
   select:{id:true,categoryId:true,name:true,
    gallery:{where:{image:approvedPhotoImageWhere},select:{imageId:true},orderBy:{position:'asc'},take:1}}}),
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
 // A PENDING duplicate blocks instant approval and repricing in any
 // unit until admin review finishes (readiness still reports the live
 // approved row as selling: the lock is on writes, not visibility).
 if(rows.some(r=>r.status==='PENDING'))
  throw new ApiError(409,'LISTING_PENDING_REVIEW',
   'This product offer is waiting for admin review and cannot be toggled on in any unit yet.');
}
// One tier-set validity rule for every publish/reprice path (toggle,
// update, submit, admin approve, readiness, migration): at most 12 current
// tiers, strictly increasing quantities at/above the listing minimum,
// positive prices at/below the base price, never rising with quantity.
// A path that checks only price (or only quantity) lets a legacy tier set
// resurrect through the sibling path that forgot the other half.
export type TierRow={minQty:Prisma.Decimal;pricePerUnit:Prisma.Decimal;
 active?:boolean;effectiveFrom?:Date;effectiveUntil?:Date|null};
export function validTierSet(
 tiers:TierRow[],
 unitPrice:Prisma.Decimal,minOrderQty:Prisma.Decimal,
 now:Date=new Date()):boolean{
 // Active window = effectiveUntil IS NULL OR > now: exactly the
 // tiers pricing can select. Already-ended tiers are history and do
 // not count; a future-until tier is priced today, so it is checked
 // today. Staged (inactive) window tiers are offer terms too: a
 // future-dated window tier or invalid staged price must not lurk
 // behind the active set and activate unseen on a publish path.
 const windowTiers=tiers.filter(t=>t.effectiveUntil===undefined||
  t.effectiveUntil===null||t.effectiveUntil>now);
 if(windowTiers.length>12)return false;
 if(windowTiers.some(t=>(t.effectiveFrom!==undefined&&t.effectiveFrom>now)||
  (t.effectiveUntil!==undefined&&t.effectiveUntil!==null&&
   t.effectiveFrom!==undefined&&t.effectiveUntil<=t.effectiveFrom)))
  return false;
 const sorted=[...windowTiers].sort((a,b)=>a.minQty.cmp(b.minQty));
 return sorted.every((t,i)=>t.minQty.isFinite()&&t.minQty.gt(0)&&
  t.minQty.gte(minOrderQty)&&
  t.pricePerUnit.isFinite()&&t.pricePerUnit.gt(0)&&
  t.pricePerUnit.lte(unitPrice)&&
  (i===0||(t.minQty.gt(sorted[i-1].minQty)&&
   t.pricePerUnit.lte(sorted[i-1].pricePerUnit))));
}
export type ListingTerms={packSize:Prisma.Decimal;minOrderQty:Prisma.Decimal;
 stepQty:Prisma.Decimal;maxOrderQty:Prisma.Decimal|null;
 unitPrice:Prisma.Decimal;mrpPaise:bigint|null;taxRateBps:number};
/**
 * The one publish-terms predicate, shared by readiness, create, edit,
 * tier replace, submit, admin approve/canApprove and toggle ON (SQL twin:
 * listingTermsSql + priceableListingSql; migration block d mirrors it).
 * Legacy rows can carry non-positive pack/step, max below min, an
 * out-of-range tax rate or invalid staged tiers; every publish path must
 * reject the same row for the same reason instead of each checking a
 * different subset.
 */
export function listingTermsBlockers(terms:ListingTerms,
 tiers:TierRow[]=[],now:Date=new Date()):string[]{
 const blockers:string[]=[];
 const positive=(v:Prisma.Decimal)=>v.isFinite()&&v.gt(0);
 if(!positive(terms.packSize))blockers.push('INVALID_PACK_SIZE');
 if(!positive(terms.minOrderQty)||
  (terms.maxOrderQty!==null&&(!terms.maxOrderQty.isFinite()||
   terms.maxOrderQty.lt(terms.minOrderQty))))
  blockers.push('INVALID_QUANTITY_RANGE');
 if(!positive(terms.stepQty))blockers.push('INVALID_STEP_QTY');
 if(!positive(terms.unitPrice))blockers.push('INVALID_PRICE');
 else if(!mrpOk(terms.mrpPaise,terms.unitPrice))
  blockers.push('MRP_BELOW_PRICE');
 if(!Number.isInteger(terms.taxRateBps)||terms.taxRateBps<0||
  terms.taxRateBps>10000)blockers.push('INVALID_TAX_RATE');
 if(!validTierSet(tiers,terms.unitPrice,terms.minOrderQty,now))
  blockers.push('INVALID_PRICE_TIERS');
 return blockers;
}
const TERMS_MESSAGES:Record<string,string>={
 INVALID_PACK_SIZE:'Pack size must be positive. Fix the pack size first.',
 INVALID_QUANTITY_RANGE:'Order quantities are invalid. Fix the minimum/maximum first.',
 INVALID_STEP_QTY:'Step quantity must be positive. Fix the step quantity first.',
 INVALID_PRICE:'Unit price must be positive.',
 MRP_BELOW_PRICE:'MRP must be at least the selling price.',
 INVALID_TAX_RATE:'Tax rate is outside the permitted range.',
 INVALID_PRICE_TIERS:'Quantity tiers must match the selling price and minimum order. Replace the quantity prices first.',
};
export function assertListingTerms(terms:ListingTerms,tiers:TierRow[]=[]){
 const [first]=listingTermsBlockers(terms,tiers);
 if(first)throw new ApiError(422,first,TERMS_MESSAGES[first]);
}
function assertTierSet(
 tiers:{minQty:Prisma.Decimal;pricePerUnit:Prisma.Decimal}[],
 unitPrice:Prisma.Decimal,minOrderQty:Prisma.Decimal){
 if(!validTierSet(tiers,unitPrice,minOrderQty))
  throw new ApiError(422,'INVALID_PRICE_TIERS',
   'Quantity tiers must match the selling price and minimum order. Replace the quantity prices first.');
}
// The admin lock is product-level, so every supplier write path asserts it
// against the siblings, not just toggle/create/submit: repricing (update)
// or replacing tiers on an APPROVED row while a PENDING/SUSPENDED sibling
// exists is the same sidestep toggle already rejects. An APPROVED row may
// still be repriced past a REJECTED sibling (admin already approved this
// unit); DRAFT/REJECTED/PENDING rows may not move past any locked sibling.
async function assertSiblingLock(tx:Tx,row:{id:string;supplierId:string;
 productId:string;unitCode:string;status:string}){
 const siblings=await siblingRows(tx,row.supplierId,row.productId,row.id);
 // An APPROVED sibling means this product already has its one offer:
 // a DRAFT/REJECTED row may not be edited/tiered toward a duplicate
 // review. The PENDING row itself may still be edited for the review
 // already in flight (its version bump invalidates any admin claim),
 // and an APPROVED row may be repriced past a REJECTED sibling.
 if((row.status==='DRAFT'||row.status==='REJECTED'||row.status==='PENDING')&&
  siblings.some(r=>r.status==='APPROVED'))
  throw new ApiError(409,'LISTING_ALREADY_APPROVED',
   'This product already has an approved offer. Edit or toggle that offer instead.');
 assertNoAdminLock(siblings,row.unitCode,row.status==='APPROVED');
}
export function mrpOk(mrpPaise:bigint|null,unitPrice:Prisma.Decimal):boolean{
 return mrpPaise===null||(mrpPaise>0n&&
  !new Prisma.Decimal(mrpPaise.toString()).lt(unitPrice.mul(100)));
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
 const row=await tx.supplierListing.findFirst({where:{id,supplierId,deletedAt:null},select:selectFor()});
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
  select:selectFor(),orderBy:[{createdAt:'desc'},{id:'desc'}],take:limit+1});
 return pageResult(rows,limit,listingDTO);
}
export async function ownApprovedListings(db:PrismaClient,actorId:string,supplierId:string,cursor?:string){
 uuid(supplierId,'supplierId');if(cursor)uuid(cursor,'cursor');
 return serial(db,async tx=>{
  await requireSupplierPermission(tx,actorId,supplierId,'SUPPLIER_READ');
  const ids=await activeCategoryIds(tx);
  if(!ids.length)return {items:[],nextCursor:null};
  // Canonical dedupe in SQL, before the cap and cursor: one visible
  // offer per product (oldest eligible row), so legacy duplicates can
  // neither consume the page nor make the cursor skip unseen products.
  const canonical=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
   SELECT id FROM (
    SELECT DISTINCT ON (l."productId") l.id,l."createdAt"
    FROM "SupplierListing" l
    JOIN "Product" p ON p.id=l."productId" AND p.active
     AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))})
     AND (p."familyId" IS NULL OR EXISTS (SELECT 1 FROM "ProductFamily" f
      WHERE f.id=p."familyId" AND f.active))
    JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
    WHERE l."supplierId"=${supplierId}::uuid AND l."deletedAt" IS NULL
     AND l.active AND l.status='APPROVED'
     AND l."publishedAt" IS NOT NULL AND l."publishedAt"<=NOW()
     AND ${sellableListingSql('l')}
    ORDER BY l."productId",l."createdAt",l.id
   ) canonical
   WHERE (${cursor??null}::uuid IS NULL OR canonical.id>${cursor??null}::uuid)
   ORDER BY canonical.id LIMIT 51`);
  const pageIds=canonical.slice(0,50).map(r=>r.id);
  const rows=pageIds.length?await tx.supplierListing.findMany({
   where:{id:{in:pageIds}},select:selectFor(),orderBy:{id:'asc'}}):[];
  return {items:rows.map(listingDTO),
   nextCursor:canonical.length>50?pageIds[pageIds.length-1]:null};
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
 assertListingTerms({...values,
  maxOrderQty:values.maxOrderQty??null});
 const saved=await executeIdempotently(db,{
  actorId,scope:'supplier-listing:'+supplierId,requestKey:key,requestPayload:payload,
  expiresAt:new Date(Date.now()+86_400_000),
  execute:async tx=>{
   const access=await seller(tx,actorId,supplierId);
   const product=await assertCatalogReady(tx,productId as string,unitCode);
   // One offer per supplier+product, in every state: a fresh PENDING
   // row must not sidestep an admin REJECTED/SUSPENDED/ARCHIVED
   // decision, duplicate a PENDING review, compete with the APPROVED
   // offer, or shadow a DRAFT, in ANY unit. The way back is always the
   // existing row (edit/submit REJECTED, toggle/edit APPROVED, finish
   // the PENDING review), never a second row.
   const siblings=await siblingRows(tx,supplierId,productId);
   if(siblings.some(r=>r.status==='APPROVED'))
    throw new ApiError(409,'LISTING_ALREADY_APPROVED',
     'This product already has an approved offer. Edit or toggle that offer instead.');
   if(siblings.some(r=>r.status==='DRAFT'))
    throw new ApiError(409,'LISTING_DRAFT_EXISTS',
     'This product already has a draft offer. Submit or edit that draft instead.');
   assertNoAdminLock(siblings,unitCode,false);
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
 const row=await db.supplierListing.findFirst({where:{id:saved.resultRef,supplierId,deletedAt:null},select:selectFor()});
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
  await assertSiblingLock(tx,row);
  const nextPrice=(data.unitPrice as Prisma.Decimal|undefined)??row.unitPrice;
  // Full tier set against the NEXT price and NEXT minimum: raising the
  // minimum above a tier quantity strands that tier exactly like lowering
  // the price below a tier price does.
  assertTierSet(row.priceTiers,nextPrice,
   (data.minOrderQty as Prisma.Decimal|undefined)??row.minOrderQty);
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
  // Merged terms (carried legacy pack/step/tax included) must pass the
  // shared predicate in every state: editing one field must not store
  // or keep publishable terms no publish path can accept. A stale
  // carried maximum/MRP overtaken by a rise was cleared above, so it
  // never traps the supplier here.
  assertListingTerms({
   packSize:(data.packSize as Prisma.Decimal|undefined)??row.packSize,
   minOrderQty:min,
   stepQty:(data.stepQty as Prisma.Decimal|undefined)??row.stepQty,
   maxOrderQty:max,unitPrice:nextPrice,
   mrpPaise:normalized.mrpPaise as bigint|null,
   taxRateBps:(data.taxRateBps as number|undefined)??row.taxRateBps},
   row.priceTiers);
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
  const siblings=await siblingRows(tx,supplierId,row.productId,id);
  if(siblings.some(r=>r.status==='APPROVED'))
   throw new ApiError(409,'LISTING_ALREADY_APPROVED',
    'This product already has an approved offer. Edit or toggle that offer instead.');
  assertNoAdminLock(siblings,row.unitCode,false);
  await assertCatalogReady(tx,row.productId,row.unitCode,true);
  assertListingTerms(row,row.priceTiers);
  await assertTaxableSupplier(tx,supplierId,row.taxRateBps);
  await casUpdate(tx,id,version,{status:'PENDING',active:false,publishedAt:null});
  await audit(tx,actorId,id,'SUPPLIER_LISTING_SUBMITTED','SUPPLIER_'+access.role);
  return listingDTO(await findListing(tx,supplierId,id));
 });
}

/**
 * Retire the whole tier window (until null or future): already-ended
 * tiers are history. A never-effective future tier cannot be ended
 * with until<=now (DB check until>from), so it is deleted; the rest
 * end now. Returns rows retired (ended + deleted).
 */
async function retireTierWindow(tx:Tx,listingId:string):Promise<number>{
 const deleted=await tx.supplierPriceTier.deleteMany({where:{listingId,
  effectiveFrom:{gt:new Date()},
  OR:[{effectiveUntil:null},{effectiveUntil:{gt:new Date()}}]}});
 const ended=await tx.$executeRaw(Prisma.sql`
  UPDATE "SupplierPriceTier" SET "active"=false,
    "effectiveUntil"=GREATEST(NOW(), "effectiveFrom" + INTERVAL '1 millisecond')
  WHERE "listingId"=${listingId}::uuid
   AND ("effectiveUntil" IS NULL OR "effectiveUntil">NOW())`);
 return deleted.count+ended;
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
  await assertSiblingLock(tx,row);
  // Publishing new active tiers on a visible offer is a publish path:
  // same photo/product/category/unit + GST gates as toggle/update.
  if(row.status==='APPROVED'&&row.active&&row.publishedAt!==null){
   await assertCatalogReady(tx,row.productId,row.unitCode,true);
   await assertTaxableSupplier(tx,supplierId,row.taxRateBps);
  }
  // New tier set plus carried terms, one shared predicate, every state:
  // staged tiers on a PENDING/REJECTED/DRAFT row are exactly what admin
  // approval will activate, so they are validated now, not at approval.
  assertListingTerms(row,tiers);
  await casUpdate(tx,id,version,{});
  // Keep both staged and formerly published tiers as history. Only an already
  // public approved listing may publish new active tiers without another review.
  const publish=row.status==='APPROVED'&&row.active&&row.publishedAt!==null;
  await retireTierWindow(tx,id);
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
  select:selectFor(),orderBy:[{updatedAt:'asc'},{id:'asc'}],take:limit+1});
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
  const row=await tx.supplierListing.findUnique({where:{id},select:selectFor()});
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
   assertListingTerms(row,row.priceTiers);
   const siblings=await siblingRows(tx,row.supplierId,row.productId,id);
   // Approving a duplicate must never collapse the live approved offer
   // as a side effect: one offer per supplier+product means the admin
   // rejects/keeps the existing approved row first, explicitly.
   if(siblings.some(r=>r.status==='APPROVED'))
    throw new ApiError(409,'LISTING_ALREADY_APPROVED',
     'This product already has an approved offer. Reject this duplicate or stop the approved offer first.');
   assertNoAdminLock(siblings,row.unitCode,true);
   // Activate the staged window set (until null or future), exactly
   // the set validity checked; ended tiers stay history.
   await tx.supplierPriceTier.updateMany({where:{listingId:id,active:false,
     ...tierWindowWhere()},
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
  return listingDTO((await tx.supplierListing.findUniqueOrThrow({where:{id},select:selectFor()})));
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
  const rows=await tx.supplierListing.findMany({where:{deletedAt:null,...(status?{status:status as typeof allowed[number]}:{}),...(cursor?{id:{gt:cursor}}:{})},select:{...selectFor(),supplier:{select:{displayName:true,approval:true,suspendedAt:true,gstRegistration:true,gstin:true,verifiedAt:true,members:{where:{userId:actor},select:{userId:true}}}},unit:{select:{active:true}},product:{select:{name:true,code:true,active:true,categoryId:true,familyId:true,family:{select:{active:true}},gallery:{where:{image:approvedPhotoImageWhere},select:{imageId:true,position:true},orderBy:{position:'asc'},take:1}}}},orderBy:{id:'asc'},take:51});
  const page=rows.slice(0,50);
  // Batched, bounded canApprove inputs for the whole page: category-unit
  // existence/match and sibling locks are two queries total, never a
  // per-row unbounded allowed-unit list or sibling scan (N+1).
  const categoryIds=[...new Set(page.map(r=>r.product.categoryId))];
  const [anyAllowedGroups,matchingUnits,lockSiblings]=await Promise.all([
   categoryIds.length?tx.categoryAllowedUnit.groupBy({
    by:['categoryId'],
    where:{categoryId:{in:categoryIds},active:true,unit:{active:true}},
    _count:{_all:true}}):Promise.resolve([]),
   allowedUnitPairs(tx,page.map(r=>({categoryId:r.product.categoryId,
    unitCode:r.unitCode}))),
   // Aggregate lock truth per (supplier,product,status): at most
   // 50 page rows x 4 statuses, so no LIMIT can silently truncate
   // a lock sibling away (unit is only a representative label).
   page.length?tx.$queryRaw<{supplierId:string;productId:string;
     status:string;unitCode:string;n:number;firstId:string}[]>(Prisma.sql`
    SELECT l."supplierId",l."productId",l.status,
     (ARRAY_AGG(l."unitCode" ORDER BY l."createdAt",l.id))[1] AS "unitCode",
     COUNT(*)::int AS n,
     (ARRAY_AGG(l.id ORDER BY l."createdAt",l.id))[1]::text AS "firstId"
    FROM "SupplierListing" l
    WHERE l."deletedAt" IS NULL
     AND l.status IN ('SUSPENDED','ARCHIVED','PENDING','APPROVED')
     AND (l."supplierId",l."productId") IN
      (${Prisma.join(page.map(r=>Prisma.sql`(${r.supplierId}::uuid,${r.productId}::uuid)`))})
    GROUP BY l."supplierId",l."productId",l.status`):Promise.resolve([]),
  ]);
  const categoriesWithUnits=new Set(anyAllowedGroups.map(g=>g.categoryId));
  const allowedPairs=matchingUnits;
  void access;
  return {items:page.map(row=>{
   const productActive=row.product.active&&ids.includes(row.product.categoryId)&&(!row.product.familyId||row.product.family?.active===true);
   const hasApprovedPhoto=row.product.gallery.length>0;
   const allowedUnit=!categoriesWithUnits.has(row.product.categoryId)||
    allowedPairs.has(row.product.categoryId+'|'+row.unitCode);
   const termsBlockers=listingTermsBlockers(row,row.priceTiers);
   // Product-level admin lock, matching reviewListing enforcement: a
   // SUSPENDED/ARCHIVED sibling in any unit, or another PENDING review
   // for the same product, blocks approving this row.
   const siblings=lockSiblings.filter(x=>x.supplierId===row.supplierId&&
    x.productId===row.productId&&(x.n>1||x.firstId!==row.id));
   const lockSibling=siblings.find(x=>x.status==='SUSPENDED'||x.status==='ARCHIVED')
    ??(row.status==='PENDING'||row.status==='SUSPENDED'
     ?siblings.find(x=>x.status==='APPROVED')
      ??siblings.find(x=>x.status==='PENDING'):undefined);
   const approvalBlockReason=row.supplier.members.length?'Independent reviewer required.':lockSibling?(lockSibling.status==='APPROVED'?'This product already has an approved offer ('+lockSibling.unitCode+'); reject this duplicate or stop the approved offer first.':'Another unit of this product is '+lockSibling.status.toLowerCase()+' ('+lockSibling.unitCode+'); resolve that first.'):row.supplier.approval!=='APPROVED'||row.supplier.suspendedAt?'Supplier is not eligible.':!productActive?'Product is not published.':!hasApprovedPhoto?'Master product has no approved photo.':!row.unit.active?'Selling unit is inactive.':!allowedUnit?'Selling unit is not allowed in this category.':row.taxRateBps>0&&!gstVerified(row.supplier)?'Taxable offer needs verified regular GST registration.':termsBlockers.length?TERMS_MESSAGES[termsBlockers[0]]:null;
   return {...listingDTO(row),productCode:row.product.code,productActive,hasApprovedPhoto,supplierApproval:row.supplier.approval,supplierSuspended:!!row.supplier.suspendedAt,approvalBlockReason,canApprove:['PENDING','SUSPENDED'].includes(row.status)&&!approvalBlockReason,canReject:['PENDING','SUSPENDED'].includes(row.status)&&!row.supplier.members.length,canSuspend:row.status==='APPROVED'&&!row.supplier.members.length};
  }),nextCursor:rows.length>50?rows[49].id:null};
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
  'unitPrice','mrpPaise','taxRateBps','taxInclusive','expectedVersion',
  'expectedListingId']);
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
 // Exact CAS claim: a bare version number collides across rows (every
 // row starts at version 0/1; BAG v3 vs KG v3), so current clients
 // claim the held row's id+version pair together. An id without its
 // version is never a claim.
 if(o.expectedListingId!==undefined&&o.expectedListingId!==null){
  if(out.expectedVersion===undefined)
   throw new ApiError(400,'EXPECTED_VERSION_REQUIRED',
    'expectedListingId must be sent with its expectedVersion.');
  out.expectedListingId=uuid(o.expectedListingId,'expectedListingId');
 }
 return out;
};
const isOn=(row:{active:boolean;status:string;publishedAt:Date|null}) =>
 row.active&&row.status==='APPROVED'&&row.publishedAt!==null;
type ListingRow=Prisma.SupplierListingGetPayload<{select:ReturnType<typeof selectFor>}>;
type Stock={availableQty:string|null;stockStatus:string};
async function listingStock(tx:Tx,supplierId:string,
 row:{id:string;minOrderQty:Prisma.Decimal}):Promise<Stock&{available:Prisma.Decimal;hasStockRows:boolean}>{
 const agg=await tx.inventoryBalance.aggregate({
  where:{listingId:row.id,warehouse:{active:true,supplierId}},
  _count:{_all:true},_sum:{onHandQty:true,reservedQty:true}});
 const available=(agg._sum.onHandQty??new Prisma.Decimal(0))
  .minus(agg._sum.reservedQty??new Prisma.Decimal(0));
 const hasStockRows=agg._count._all>0;
 return {available,hasStockRows,
  // No balance rows means stock was never verified: null, never a fake 0
  // and never a hardcoded null once real balances exist.
  availableQty:hasStockRows?available.toString():null,
  stockStatus:!hasStockRows?'UNVERIFIED'
   :available.gte(row.minOrderQty)?'SUFFICIENT':'OUT_OF_STOCK'};
}
type MasterStateRow={id:string;unitCode:string;packSize:Prisma.Decimal;
 minOrderQty:Prisma.Decimal;stepQty:Prisma.Decimal;
 maxOrderQty:Prisma.Decimal|null;unitPrice:Prisma.Decimal;
 mrpPaise:bigint|null;taxRateBps:number;taxInclusive:boolean;status:string;
 active:boolean;version:number;publishedAt:Date|null};
function masterListingState(row:MasterStateRow,stock:Stock,
 base:{gstVerified:boolean;defaultTaxRateBps:number},
 lockStatus:string|null,readiness:unknown=null){
 return {id:row.id,on:isOn(row),unitCode:row.unitCode,
  packSize:row.packSize.toString(),minOrderQty:row.minOrderQty.toString(),
  stepQty:row.stepQty.toString(),maxOrderQty:row.maxOrderQty?.toString()??null,
  unitPrice:row.unitPrice.toString(),mrpPaise:row.mrpPaise?.toString()??null,
  taxRateBps:row.taxRateBps,taxInclusive:row.taxInclusive,status:row.status,
  active:row.active,version:row.version,
  availableQty:stock.availableQty,stockStatus:stock.stockStatus,
  gstVerified:base.gstVerified,defaultTaxRateBps:base.defaultTaxRateBps,
  adminLockStatus:lockStatus,readiness};
}
// Catalog-truth readiness blockers for one listing row: photo, product,
// category, family, unit, price, MRP, tiers and the product-level admin
// lock. The vendor fallback used to guess a subset of these client-side
// (and could not see MRP/tiers at all); the server now reports all of
// them, in the picker and in the toggle reply, so "Selling" is never a
// client inference.
function catalogBlockers(input:{
 row:MasterStateRow&{priceTiers:TierRow[]};
 hasPhoto:boolean;productActive:boolean;categoryActive:boolean;
 familyActive:boolean;unitActive:boolean;unitAllowed:boolean;
 lockStatus:string|null;now:Date}):string[]{
 const {row}=input;const blockers:string[]=[];
 if(!input.hasPhoto)blockers.push('NO_APPROVED_PHOTO');
 if(!input.productActive)blockers.push('PRODUCT_INACTIVE');
 if(!input.categoryActive)blockers.push('CATEGORY_INACTIVE');
 if(!input.familyActive)blockers.push('FAMILY_INACTIVE');
 if(!input.unitActive)blockers.push('UNIT_INACTIVE');
 else if(!input.unitAllowed)blockers.push('UNIT_NOT_ALLOWED');
 blockers.push(...listingTermsBlockers(row,row.priceTiers,input.now));
 if(input.lockStatus==='SUSPENDED'||input.lockStatus==='ARCHIVED')
  blockers.push('ADMIN_LOCKED');
 // A PENDING/REJECTED duplicate beside the live approved row does not
 // stop that row selling (customer dedupe never shows the duplicate);
 // it blocks only turning a non-approved row on.
 else if(input.lockStatus==='PENDING'&&!isOn(row))
  blockers.push('LISTING_PENDING_REVIEW');
 else if(input.lockStatus==='REJECTED'&&!isOn(row))
  blockers.push('LISTING_REJECTED_LOCKED');
 else if(row.status!=='APPROVED')blockers.push('LISTING_NOT_APPROVED');
 if(row.publishedAt!==null&&row.publishedAt>input.now)
  blockers.push('LISTING_NOT_YET_PUBLISHED');
 return blockers;
}
async function productCatalogBlockers(tx:Tx,productId:string,
 row:ListingRow,rows:{status:string}[],now:Date):Promise<string[]>{
 const ids=await activeCategoryIds(tx);
 const [product,unit]=await Promise.all([
  tx.product.findUnique({where:{id:productId},select:{active:true,
   categoryId:true,familyId:true,category:{select:{active:true}},
   family:{select:{active:true}},
   gallery:{where:{image:approvedPhotoImageWhere},
    select:{imageId:true},take:1}}}),
  tx.unitOfMeasure.findUnique({where:{code:row.unitCode},
   select:{active:true}}),
 ]);
 if(!product)return ['PRODUCT_INACTIVE'];
 return catalogBlockers({row,hasPhoto:product.gallery.length>0,
  productActive:product.active,
  categoryActive:product.category.active&&ids.includes(product.categoryId),
  familyActive:!product.familyId||product.family?.active===true,
  unitActive:unit?.active===true,
  unitAllowed:await categoryUnitAllowed(tx,product.categoryId,row.unitCode),
  lockStatus:adminLockStatus(rows),now});
}
// Server-truth readiness: toggling ON publishes the listing, but a customer
// only sees it with stock >= minimum, a configured service area (PIN/geo),
// a flat delivery rate and open hours. Report each blocker instead of
// letting the supplier believe "ON" means "selling".
async function supplierReadiness(tx:Tx,supplierId:string,now:Date){
 const [supplier,counts,hours]=await Promise.all([
  tx.supplier.findUnique({where:{id:supplierId},
   select:{approval:true,suspendedAt:true,gstRegistration:true,gstin:true,verifiedAt:true}}),
  // One aggregate over the shared geo/postal coherence predicate
  // (serviceAreaCoherentSql, also used by checkout/address matching):
  // readiness counts exactly the areas a customer address can match,
  // and a flat rate only counts where it overlaps such an area with
  // sane money fields. Bounded: counts, never area/rate row lists.
  tx.$queryRaw<{serviceAreaCount:number;deliveryRateCount:number}[]>(
   Prisma.sql`
   WITH coherent AS (
    SELECT sa.id,ssa."minimumPaise"
    FROM "SupplierServiceArea" ssa
    JOIN "ServiceArea" sa ON sa.id=ssa."areaId" AND sa.active
    JOIN "City" city ON city.id=sa."cityId" AND city.active
    WHERE ssa."supplierId"=${supplierId}::uuid AND ssa.active
     AND ssa."minimumPaise">=0
     AND ${serviceAreaCoherentSql('sa')}
   )
   SELECT (SELECT COUNT(*)::int FROM coherent) AS "serviceAreaCount",
    (SELECT COUNT(DISTINCT r."areaId")::int
     FROM "SupplierDeliveryRate" r
     JOIN coherent c ON c.id=r."areaId"
     WHERE r."supplierId"=${supplierId}::uuid AND r.active
      AND r."effectiveFrom"<=${now}
      AND (r."effectiveTo" IS NULL OR r."effectiveTo">${now})
      AND ${flatRateSql('r','c')}
    ) AS "deliveryRateCount"`),
  supplierOperatingHours(tx,supplierId,now),
 ]);
 const settings=await readMarketplaceSettings(tx).catch(()=>null);
 return {supplier,
  serviceAreaCount:counts[0]?.serviceAreaCount??0,
  deliveryRateCount:counts[0]?.deliveryRateCount??0,
  storeStatus:hours.status,nextOpening:hours.nextOpening,
  gstVerified:gstVerified(supplier),
  codEnabled:settings?.codEnabled??false,
  policyVerified:!!settings&&settings.configured&&!settings.corrupt,
  defaultTaxRateBps:gstVerified(supplier)?1800:0};
}
type Readiness= Awaited<ReturnType<typeof supplierReadiness>>;
type StockTruth=Stock&{available:Prisma.Decimal;hasStockRows:boolean};
function listingReadiness(
 row:{minOrderQty:Prisma.Decimal;taxRateBps?:number}|null,on:boolean,
 base:Readiness,stock:StockTruth|null,extraBlockers:string[] =[],
 supplierLevel=false){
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
 if(taxRate!==undefined&&taxRate>0&&taxRate<=10000&&!base.gstVerified)
  blockers.push('GST_UNVERIFIED');
 const unique=[...new Set(blockers)];
 return {customerVisibleNow:!supplierLevel&&on&&unique.length===0,
  blockers:unique,
  stockStatus:stock?.stockStatus??'UNVERIFIED',
  availableQty:stock?.availableQty??null,
  serviceAreaCount:base.serviceAreaCount,
  deliveryRateCount:base.deliveryRateCount,
  storeStatus:base.storeStatus,nextOpening:base.nextOpening,
  gstVerified:base.gstVerified,defaultTaxRateBps:base.defaultTaxRateBps};
}
async function listingReadinessDb(tx:Tx,supplierId:string,
 row:(ListingRow)|null,on:boolean,base:Readiness,
 extraBlockers:string[]=[],supplierLevel=false){
 const stock=row?await listingStock(tx,supplierId,row):null;
 return listingReadiness(row,on,base,stock,extraBlockers,supplierLevel);
}
// Per-unit wire state, bounded: at most MAX_MY_LISTINGS rows in the
// aligned duplicate ordering (ON/APPROVED/sellable/createdAt,id), each with its own
// id+version/terms/stock/readiness, so a unit switch claims the exact
// TARGET row instead of a bare version that collides across rows.
// Legacy duplicates past the cap are reported via myListingsTruncated,
// never loaded unbounded.
export const MAX_MY_LISTINGS=50;
async function boundedListingRows(tx:Tx,supplierId:string,productId:string){
 const [rows,total]=await Promise.all([
  tx.$queryRaw<{id:string}[]>(Prisma.sql`
   SELECT id FROM "SupplierListing"
   WHERE "supplierId"=${supplierId}::uuid
    AND "productId"=${productId}::uuid AND "deletedAt" IS NULL
   ORDER BY (active AND status='APPROVED' AND "publishedAt" IS NOT NULL)
     DESC,(status='APPROVED') DESC,
    ${sellableListingSql('SupplierListing')} DESC,"createdAt",id
   LIMIT ${MAX_MY_LISTINGS+1}`),
  tx.supplierListing.count({where:{supplierId,productId,deletedAt:null}}),
 ]);
 const pageIds=rows.slice(0,MAX_MY_LISTINGS).map(r=>r.id);
 const listings=pageIds.length?await tx.supplierListing.findMany({
  where:{id:{in:pageIds}},select:selectFor()}):[];
 const byId=new Map(listings.map(r=>[r.id,r]));
 return {rows:pageIds.map(id=>byId.get(id)!).filter(Boolean),
  truncated:total>MAX_MY_LISTINGS,total};
}
async function perUnitStates(tx:Tx,supplierId:string,productId:string,
 rows:ListingRow[],siblings:SiblingRow[],base:Readiness,now:Date){
 const lock=adminLockStatus(siblings);
 return Promise.all(rows.map(async row=>{
  const stock=await listingStock(tx,supplierId,row);
  const readiness=listingReadiness(row,isOn(row),base,stock,
   await productCatalogBlockers(tx,productId,row,siblings,now));
  return masterListingState(row,stock,base,lock,readiness);
 }));
}
const versionConflict=()=>new ApiError(409,'LISTING_VERSION_CONFLICT',
 'Refresh the product and retry with the current listing id and version.');
export async function toggleMasterProduct(db:PrismaClient,actorId:string,supplierId:string,productId:string,payload:unknown){
 uuid(supplierId,'supplierId');uuid(productId,'productId');
 const data=toggleFields(payload);
 const on=data.on as boolean;
 const expectedVersion=data.expectedVersion as number|undefined;
 const expectedListingId=data.expectedListingId as string|undefined;
 const unitCode=data.unitCode as string|undefined;
 return serial(db,async tx=>{
  // OFF must always work for a member, even when the supplier is suspended
  // or the master was deactivated; ON keeps the strict permission layer.
  const access=on?await seller(tx,actorId,supplierId)
   :await memberAccess(tx,actorId,supplierId,'CATALOG_WRITE');
  if(on&&!unitCode)throw new ApiError(422,'UNIT_REQUIRED','Choose a selling unit.');
  const now=new Date();
  const base=await supplierReadiness(tx,supplierId,now);
  const siblings=await siblingRows(tx,supplierId,productId);
  const total=await tx.supplierListing.count({
   where:{supplierId,productId,deletedAt:null}});
  // The exact claimed row, when the client sends id+version.
  const claimed=expectedListingId?await tx.supplierListing.findFirst({
   where:{id:expectedListingId,supplierId,productId,deletedAt:null},
   select:selectFor()}):null;
  if(expectedListingId&&(!claimed||claimed.version!==expectedVersion))
   throw versionConflict();
  if(!on){
   if(total===0){
    // A claim against a row that does not exist is a conflict, never a
    // silent never-listed success.
    if(expectedListingId||(expectedVersion!==undefined&&expectedVersion>0))
     throw versionConflict();
    return {id:null,productId,supplierId,supplierName:null,sku:null,
     unitCode:unitCode??null,packSize:null,minOrderQty:null,stepQty:null,
     maxOrderQty:null,unitPrice:null,mrpPaise:null,taxRateBps:null,
     taxInclusive:null,status:null,active:false,version:0,productName:null,
     imageUrl:null,publishedAt:null,priceTiers:[],priceTiersTruncated:false,
     on:false,myListing:null,myListings:[],myListingsTruncated:false,
     // Always present (0 here and on OFF) so every toggle reply has
     // the one documented MasterToggleData shape.
     priceTiersRetired:0,
     readiness:await listingReadinessDb(tx,supplierId,null,false,base)};
   }
   // Primary = the exact claimed row (expectedListingId, already
   // existence+version checked above), else the ON row for the
   // requested unit, else that unit's row, else any ON row, else the
   // oldest row. The response myListing is this row; OFF itself is
   // product-level.
   let primary=claimed;
   if(!primary){
    const found=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
     SELECT id FROM "SupplierListing"
     WHERE "supplierId"=${supplierId}::uuid
      AND "productId"=${productId}::uuid AND "deletedAt" IS NULL
     ORDER BY
      (active AND status='APPROVED' AND "publishedAt" IS NOT NULL
       AND (${unitCode??null}::text IS NULL
        OR "unitCode"=${unitCode??null})) DESC,
      (${unitCode??null}::text IS NOT NULL
       AND "unitCode"=${unitCode??null}) DESC,
      (active AND status='APPROVED' AND "publishedAt" IS NOT NULL) DESC,
      "createdAt",id
     LIMIT 1`);
    primary=await findListing(tx,supplierId,found[0].id);
   }
   if(!claimed&&expectedVersion!==undefined){
    if(primary.version!==expectedVersion)throw versionConflict();
    // Bare-version collision: the same version number on another row
    // makes the claim ambiguous (which row did the client hold?). Fail
    // closed; the client must claim the exact id+version.
    const collisions=await tx.supplierListing.count({
     where:{supplierId,productId,deletedAt:null,
      version:expectedVersion,id:{not:primary.id}}});
    if(collisions>0)throw versionConflict();
   }
   // OFF is product-level: every unit and every duplicate goes off, so
   // no other-unit/duplicate offer stays customer-visible. Idempotent,
   // batched, audited per row.
   await forceOffListings(tx,{actorId,actorRole:'SUPPLIER_'+access.role,
    reason:'SUPPLIER_TOGGLE_OFF',action:'MASTER_TOGGLE_OFF',
    where:{supplierId,productId}});
   const fresh=await findListing(tx,supplierId,primary.id);
   const freshSiblings=await siblingRows(tx,supplierId,productId);
   const bounded=await boundedListingRows(tx,supplierId,productId);
   const readiness=await listingReadinessDb(tx,supplierId,fresh,false,base,
    await productCatalogBlockers(tx,productId,fresh,freshSiblings,now));
   return {...listingDTO(fresh),on:false,
    myListing:masterListingState(fresh,
     await listingStock(tx,supplierId,fresh),base,
     adminLockStatus(freshSiblings),readiness),
    myListings:await perUnitStates(tx,supplierId,productId,bounded.rows,
     freshSiblings,base,now),
    myListingsTruncated:bounded.truncated,priceTiersRetired:0,
    readiness};
  }
  const supplier=base.supplier;
  if(supplier?.approval!=='APPROVED'||supplier.suspendedAt)
   throw new ApiError(409,'SUPPLIER_NOT_APPROVED','Only an approved, unsuspended supplier can publish offers.');
  const reusableApproved=siblings.some(r=>r.unitCode===unitCode&&
   r.status==='APPROVED');
  assertNoAdminLock(siblings,unitCode as string,reusableApproved);
  // Target = currently-on reusable row for this unit, else oldest
  // reusable row; a fresh row is created only when none exists.
  const targetFound=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
   SELECT id FROM "SupplierListing"
   WHERE "supplierId"=${supplierId}::uuid
    AND "productId"=${productId}::uuid AND "deletedAt" IS NULL
    AND "unitCode"=${unitCode} AND status IN ('DRAFT','APPROVED')
   ORDER BY (active AND status='APPROVED'
     AND "publishedAt" IS NOT NULL) DESC,(status='APPROVED') DESC,
    ${sellableListingSql('SupplierListing',now)} DESC,"createdAt",id
   LIMIT 1`);
  const existing=targetFound.length
   ?await findListing(tx,supplierId,targetFound[0].id):undefined;
  // Source = the row the vendor view holds as myListing, in the one
  // aligned duplicate ordering (ON, APPROVED, sellable, createdAt,id)
  // shared by picker/bounded/source/target.
  const sourceFound=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
   SELECT id FROM "SupplierListing"
   WHERE "supplierId"=${supplierId}::uuid
    AND "productId"=${productId}::uuid AND "deletedAt" IS NULL
   ORDER BY (active AND status='APPROVED'
     AND "publishedAt" IS NOT NULL) DESC,(status='APPROVED') DESC,
    ${sellableListingSql('SupplierListing',now)} DESC,"createdAt",id
   LIMIT 1`);
  const source=sourceFound.length
   ?await findListing(tx,supplierId,sourceFound[0].id):undefined;
  // Exact CAS. Null/omitted version is only a first-ON claim: with any
  // existing row it would blind-overwrite terms (the vendor sheet sends
  // null on a unit switch), so it is a 409. The claim must match the
  // TARGET unit row (per-unit wire state: myListings) or the SOURCE row
  // the vendor view held as myListing -- accepting only the target made
  // the conflict retry resend the source version forever, and accepting
  // only the source would reject the correct per-unit claim. When the
  // client sends expectedListingId, the id must name that same row, so
  // id+version is one exact claim (claimed existence+version was
  // already checked above). A bare version is accepted only when it
  // matches exactly one of source/target: matching both distinct rows
  // is a collision (every row starts at the same version numbers) and
  // matching neither is a genuine concurrent change -- both 409, never
  // a guessed claim.
  let sourceClaimSwitch=false;
  if(total===0){
   if(expectedListingId||(expectedVersion!==undefined&&expectedVersion>0))
    throw versionConflict();
  }else{
   if(expectedVersion===undefined)throw versionConflict();
   const matchesTarget=existing!==undefined&&
    expectedVersion===existing.version&&
    (expectedListingId===undefined||expectedListingId===existing.id);
   const matchesSource=source!==undefined&&
    expectedVersion===source.version&&
    (expectedListingId===undefined||expectedListingId===source.id);
   // An exact id+version claim on a relevant duplicate row is also a
   // valid CAS: with legacy duplicates the vendor legitimately holds
   // the ON row for the chosen unit while source (most recent ON, any
   // unit) and target (oldest reusable) are two other rows, and
   // rejecting that exact claim looped 409 forever -- refresh returned
   // the same rows and the same claim. Relevant means the claimed row
   // is ON or in the requested unit; an unrelated sibling claim still
   // conflicts. Claimed existence+version was checked above.
   const matchesClaimed=!!claimed&&(isOn(claimed)||
    claimed.unitCode===unitCode);
   if(!matchesTarget&&!matchesSource&&!matchesClaimed)
    throw versionConflict();
   if(!claimed&&matchesTarget&&matchesSource&&existing!.id!==source!.id)
    throw versionConflict();
   sourceClaimSwitch=claimed?claimed.id!==existing?.id
    :matchesSource&&!matchesTarget;
  }
  // A source claim switching onto an existing target row replaces that
  // row's terms with the explicitly entered sheet terms; carried target
  // terms the sheet never showed (MRP/max) must not ride along blind,
  // and its staged tiers must not activate unseen.
  const product=await assertCatalogReady(tx,productId,unitCode as string,true);
  const unitPrice=(data.unitPrice as Prisma.Decimal|undefined)
   ??(sourceClaimSwitch?undefined:existing?.unitPrice);
  if(!unitPrice)throw new ApiError(422,'UNIT_PRICE_REQUIRED','Enter your selling price.');
  const minOrderQty=(data.minOrderQty as Prisma.Decimal|undefined)
   ??(sourceClaimSwitch?undefined:existing?.minOrderQty)??new Prisma.Decimal(1);
  let maxOrderQty=data.maxOrderQty!==undefined?data.maxOrderQty as Prisma.Decimal|null
   :sourceClaimSwitch?null:existing?.maxOrderQty??null;
  if(maxOrderQty!==null&&maxOrderQty.lt(minOrderQty)){
   if(data.maxOrderQty!==undefined)
    throw new ApiError(422,'INVALID_QUANTITY_RANGE','Maximum must not be below minimum.');
   maxOrderQty=null; // stale carried maximum must not trap a minimum rise
  }
  // GST truth: a brand-new toggle defaults to 18% only for a verified
  // regular GST supplier; otherwise 0. A legacy DRAFT row's stored rate
  // is a schema default nobody chose (0, or a stale 18% from before
  // verification lapsed), so an omitted rate re-defaults from current
  // GST truth instead of dropping the default or trapping the supplier
  // on a hidden carried 18%. An APPROVED row's rate was chosen terms and
  // is kept. An explicit taxable rate without verification is rejected,
  // never stored as an offer whose checkout must fail.
  const taxRateBps=(data.taxRateBps as number|undefined)
   ??(existing&&existing.status==='APPROVED'&&!sourceClaimSwitch
    ?existing.taxRateBps:base.defaultTaxRateBps);
  await assertTaxableSupplier(tx,supplierId,taxRateBps);
  const values={
   packSize:(data.packSize as Prisma.Decimal|undefined)
    ??(sourceClaimSwitch?undefined:existing?.packSize)??new Prisma.Decimal(1),
   minOrderQty,
   stepQty:(data.stepQty as Prisma.Decimal|undefined)
    ??(sourceClaimSwitch?undefined:existing?.stepQty)??new Prisma.Decimal(1),
   maxOrderQty,unitPrice,
   mrpPaise:resolveMrp(data.mrpPaise as bigint|null|undefined,
    sourceClaimSwitch?null:existing?.mrpPaise??null,unitPrice),
   taxRateBps,
   taxInclusive:(data.taxInclusive as boolean|undefined)
    ??(sourceClaimSwitch?undefined:existing?.taxInclusive)??true,
   status:'APPROVED' as const,active:true,publishedAt:now,
  };
  // Shared publish-terms predicate over the exact values being
  // published. The toggle sheet shows base terms only and has no tier
  // editor, so a legacy tier set that is invalid under the entered
  // price/minimum (or staged/future/NaN) must not trap the supplier
  // forever behind a duplicate row they cannot see or fix here: those
  // tiers are retired in this transaction (audited, count disclosed
  // in the reply) instead of publishing or blocking. A tier set still
  // valid under the new terms is kept untouched.
  const tiersValid=!existing||validTierSet(existing.priceTiers,
   values.unitPrice,values.minOrderQty,now);
  assertListingTerms(values,tiersValid?existing?.priceTiers??[]:[]);
  let priceTiersRetired=0;
  if(existing&&!tiersValid){
   priceTiersRetired=await retireTierWindow(tx,existing.id);
   await audit(tx,actorId,existing.id,'SUPPLIER_LISTING_TIERS_RETIRED',
    'SUPPLIER_'+access.role,supplierId);
  }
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
  // Staged tiers never activate on toggle: the sheet shows base terms,
  // not quantity tiers, so activating staged tiers here would publish
  // prices the supplier did not confirm in this action. Replace tiers
  // while ON to publish them, or let admin approval activate them.
  await audit(tx,actorId,listingId,'MASTER_TOGGLE_ON','SUPPLIER_'+access.role,supplierId);
  const fresh=await findListing(tx,supplierId,listingId);
  const freshSiblings=await siblingRows(tx,supplierId,productId);
  const bounded=await boundedListingRows(tx,supplierId,productId);
  const readiness=await listingReadinessDb(tx,supplierId,fresh,true,base,
   await productCatalogBlockers(tx,productId,fresh,freshSiblings,now));
  return {...listingDTO(fresh),on:true,
   myListing:masterListingState(fresh,
    await listingStock(tx,supplierId,fresh),base,
    adminLockStatus(freshSiblings),readiness),
   myListings:await perUnitStates(tx,supplierId,productId,bounded.rows,
    freshSiblings,base,now),
   myListingsTruncated:bounded.truncated,priceTiersRetired,
   readiness};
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
  // selectedOnly filters by the whole category subtree (child
  // categories included, deactivated branches included) so ON products
  // never disappear from My Products; normal browsing uses the active
  // subtree only. `ids` still decides productActive truthfully.
  const subtreeIds=selectedOnly&&q.categoryId
   ?await categorySubtreeIds(tx,q.categoryId):null;
  const literal=search?escapeLike(search):undefined;
  const searchWhere:Prisma.ProductWhereInput=literal?{OR:[
   {name:{contains:literal,mode:'insensitive'}},
   {code:{contains:literal,mode:'insensitive'}},
   {brand:{name:{contains:literal,mode:'insensitive'}}}]}:{};
  const where:Prisma.ProductWhereInput=selectedOnly
   ?{...searchWhere,
     ...(subtreeIds?{categoryId:{in:subtreeIds}}:{}),
     listings:{some:{supplierId,deletedAt:null,active:true,
      status:'APPROVED',publishedAt:{not:null}}}}
   :{...visibleProductWhere(ids),...searchWhere};
  if((!selectedOnly&&!ids.length)||(subtreeIds&&!subtreeIds.length))
   return {items:[],nextCursor:null,hasMore:false,truncated:false,
    supplierReadiness:await listingReadinessDb(tx,supplierId,null,false,base,[],true)};
  const anchor=cursor?await tx.product.findFirst({
   where:{AND:[where,{id:uuid(cursor,'cursor')}]},select:{id:true,name:true}}):null;
  if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Master product cursor not found.');
  const rows=await tx.product.findMany({
   where:{AND:[where,keysetWhere('name','asc',anchor)]},
   select:{id:true,code:true,name:true,description:true,active:true,
    category:{select:{id:true,name:true,slug:true,active:true,
     allowedUnits:{where:{active:true,unit:{active:true}},select:{unitCode:true},
      orderBy:{unitCode:'asc'},take:101}}},
    brand:{select:{id:true,name:true,slug:true}},
    family:{select:{active:true}},familyId:true,
    gallery:{where:{image:approvedPhotoImageWhere},select:{imageId:true},
     orderBy:{position:'asc'},take:1}},
   orderBy:[{name:'asc'},{id:'asc'}],take:limit+1});
  const pageRows=rows.slice(0,limit);
  const productIds=pageRows.map(r=>r.id);
  // Bounded myListings for the whole page in SQL: at most
  // MAX_MY_LISTINGS rows per product (aligned ON/APPROVED/sellable/
  // createdAt ordering) plus a true count, so legacy duplicates can neither load
  // unbounded nor hide behind a JS slice. Stock is aggregated, tiers
  // capped at 12+1, sibling locks grouped — no per-row list loads.
  const [boundedIds,siblingGroups,allUnits]=await Promise.all([
   productIds.length?tx.$queryRaw<{id:string;productId:string;
     total:number}[]>(Prisma.sql`
    SELECT id,"productId",total FROM (
     SELECT l.id,l."productId",
      ROW_NUMBER() OVER (PARTITION BY l."productId"
       ORDER BY (l.active AND l.status='APPROVED'
        AND l."publishedAt" IS NOT NULL) DESC,
        (l.status='APPROVED') DESC,
        ${sellableListingSql('l',now)} DESC,l."createdAt",l.id) AS rn,
      COUNT(*) OVER (PARTITION BY l."productId")::int AS total
     FROM "SupplierListing" l
     WHERE l."supplierId"=${supplierId}::uuid AND l."deletedAt" IS NULL
      AND l."productId" IN
       (${Prisma.join(productIds.map(id=>Prisma.sql`${id}::uuid`))})
    ) ranked WHERE rn<=${MAX_MY_LISTINGS}
    ORDER BY "productId",rn`):Promise.resolve([]),
   productIds.length?tx.supplierListing.groupBy({
    by:['productId','status','unitCode'],
    where:{supplierId,deletedAt:null,productId:{in:productIds}},
    _count:{_all:true}}):Promise.resolve([]),
   tx.unitOfMeasure.findMany({
    where:{active:true},select:{code:true},orderBy:{code:'asc'},
    take:101}),
  ]);
  const listingIds=boundedIds.map(r=>r.id);
  const [listingRows,stockGroups]=await Promise.all([
   listingIds.length?tx.supplierListing.findMany({
    where:{id:{in:listingIds}},
    select:{id:true,productId:true,unitCode:true,packSize:true,
     minOrderQty:true,stepQty:true,maxOrderQty:true,unitPrice:true,
     mrpPaise:true,taxRateBps:true,taxInclusive:true,status:true,
     active:true,version:true,publishedAt:true,updatedAt:true,
     unit:{select:{active:true}},
     priceTiers:{where:tierWindowWhere(now),select:{
      minQty:true,pricePerUnit:true,effectiveFrom:true,
      effectiveUntil:true,active:true},
      orderBy:[{minQty:'asc'},{effectiveFrom:'desc'},{id:'asc'}],
      take:13}}}):Promise.resolve([]),
   listingIds.length?tx.inventoryBalance.groupBy({
    by:['listingId'],
    where:{listingId:{in:listingIds},
     warehouse:{active:true,supplierId}},
    _count:{_all:true},_sum:{onHandQty:true,reservedQty:true}})
    :Promise.resolve([]),
  ]);
  const listingById=new Map(listingRows.map(r=>[r.id,r]));
  const stockByListing=new Map(stockGroups.map(g=>[g.listingId,g]));
  const listingsByProduct=new Map<string,typeof listingRows>();
  const totalByProduct=new Map<string,number>();
  for(const entry of boundedIds){
   totalByProduct.set(entry.productId,entry.total);
   const row=listingById.get(entry.id);
   if(!row)continue;
   const list=listingsByProduct.get(entry.productId)??[];
   list.push(row);listingsByProduct.set(entry.productId,list);
  }
  const siblingsByProduct=new Map<string,SiblingRow[]>();
  for(const g of siblingGroups){
   const list=siblingsByProduct.get(g.productId)??[];
   list.push({status:g.status,unitCode:g.unitCode});
   siblingsByProduct.set(g.productId,list);
  }
  // Category-unit truth for the page's listing units, batched: the
  // capped allowedUnitCodes list alone must not mark a unit beyond the
  // cap as not allowed.
  const categoryByProduct=new Map(pageRows.map(r=>[r.id,r.category.id]));
  const allowedPairs=await allowedUnitPairs(tx,listingRows.map(r=>({
   categoryId:categoryByProduct.get(r.productId)!,unitCode:r.unitCode})));
  const allUnitCodes=allUnits.slice(0,100).map(u=>u.code);
  const page=pageResult(rows,limit,row=>{
   const {gallery,category,brand,family,...product}=row;
   const listings=listingsByProduct.get(row.id)??[];
   const cover=gallery[0]?.imageId??null;
   const coverUrl=cover?'/api/v2/catalog/images/'+cover:null;
   // Bounded rows arrive ON-first, then most recently touched: the
   // first is exactly the myListing the vendor holds.
   const mine=listings[0];
   const productActive=row.active&&category.active&&ids.includes(category.id)&&
    (!row.familyId||family?.active===true);
   const categoryUnits=category.allowedUnits.slice(0,100)
    .map(u=>u.unitCode);
   const allowedUnitCodes=category.allowedUnits.length
    ?categoryUnits:allUnitCodes;
   const allowedUnitCodesTruncated=category.allowedUnits.length>100||
    (!category.allowedUnits.length&&allUnits.length>100);
   const lock=adminLockStatus(siblingsByProduct.get(row.id)??[]);
   const stateFor=(listing:typeof listings[number])=>{
    const agg=stockByListing.get(listing.id);
    const available=(agg?._sum.onHandQty??new Prisma.Decimal(0))
     .minus(agg?._sum.reservedQty??new Prisma.Decimal(0));
    const hasStockRows=(agg?._count._all??0)>0;
    const stock:StockTruth={available,hasStockRows,
     availableQty:hasStockRows?available.toString():null,
     stockStatus:!hasStockRows?'UNVERIFIED'
      :available.gte(listing.minOrderQty)?'SUFFICIENT':'OUT_OF_STOCK'};
    const readiness=listingReadiness(listing,isOn(listing),base,stock,
     catalogBlockers({row:listing,hasPhoto:cover!==null,
      productActive:row.active,
      categoryActive:category.active&&ids.includes(category.id),
      familyActive:!row.familyId||family?.active===true,
      unitActive:listing.unit.active,
      unitAllowed:!category.allowedUnits.length||
       allowedPairs.has(category.id+'|'+listing.unitCode),
      lockStatus:lock,now}));
    return masterListingState(listing,stock,base,lock,readiness);
   };
   const myListings=listings.map(stateFor);
   const myListing=mine?myListings[0]:null;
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
    allowedUnitCodes,allowedUnitCodesTruncated,
    myListing,myListings,
    myListingsTruncated:(totalByProduct.get(row.id)??0)>MAX_MY_LISTINGS,
    readiness:myListing?.readiness??null};
  });
  return {...page,
   supplierReadiness:await listingReadinessDb(tx,supplierId,null,false,base,[],true)};
 });
}
