import {serializable} from './transaction';
import {randomUUID} from 'node:crypto';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {listingFields,record,uuid,integer,exactDecimal,boolean,code,quantity,rupeePrice,paise} from './catalog-validation';
import {listingDTO} from './catalog-read';
import {requireAdminPermission,requireSupplierPermission} from './permissions';
import {publishOutbox} from './outbox';
import {executeIdempotently} from './idempotency';
import {activeCategoryIds,visibleProductWhere} from './catalog-visibility';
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
 product:{select:{name:true,imageUrl:true}},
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
  const rows=await tx.supplierListing.findMany({where:{supplierId,deletedAt:null,active:true,status:'APPROVED',publishedAt:{not:null,lte:new Date()},unit:{active:true},product:visibleProductWhere(ids),...(cursor?{id:{gt:cursor}}:{})},select,orderBy:{id:'asc'},take:51});
  return {items:rows.slice(0,50).map(listingDTO),nextCursor:rows.length>50?rows[49].id:null};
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
  ...(data.mrpPaise!==undefined?{mrpPaise:data.mrpPaise as bigint|null}:{}),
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
   const sku=(data.sku as string|undefined)??await freshSku(tx,supplierId,product.name,unitCode);
   const created=await tx.supplierListing.create({data:{
    ...values,productId:product.id,sku,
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
  const min=nextMin??row.minOrderQty,max=nextMax===undefined?row.maxOrderQty:nextMax;
  if(max!==null&&max.lt(min))throw new ApiError(400,'INVALID_QUANTITY_RANGE','Maximum below minimum.');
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
  await assertCatalogReady(tx,row.productId,row.unitCode);
  if(row.unitPrice.lte(0))throw new ApiError(422,'INVALID_PUBLIC_PRICE','Publishable price must be positive.');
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
   await assertCatalogReady(tx,row.productId,row.unitCode);
   if(row.unitPrice.lte(0))throw new ApiError(422,'INVALID_PUBLIC_PRICE','Unit price must be positive.');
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
  }
  await casUpdate(tx,id,version,{
   status:decision==='APPROVE'?'APPROVED':decision==='REJECT'?'REJECTED':'SUSPENDED',
   active:decision==='APPROVE',
   publishedAt:decision==='APPROVE'?new Date():null,
  });
  if(decision!=='APPROVE')await tx.supplierPriceTier.updateMany({
   where:{listingId:id,active:true},data:{active:false}
  });
  await audit(tx,actor,id,'ADMIN_LISTING_'+String(decision==='APPROVE'?'APPROVED':decision==='REJECT'?'REJECTED':'SUSPENDED'),'ADMIN_'+access.role);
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
  const rows=await tx.supplierListing.findMany({where:{deletedAt:null,...(status?{status:status as typeof allowed[number]}:{}),...(cursor?{id:{gt:cursor}}:{})},select:{...select,supplier:{select:{displayName:true,approval:true,suspendedAt:true,members:{where:{userId:actor},select:{userId:true}}}},unit:{select:{active:true}},product:{select:{name:true,code:true,imageUrl:true,active:true,categoryId:true,familyId:true,family:{select:{active:true}}}}},orderBy:{id:'asc'},take:51});
  return {items:await Promise.all(rows.slice(0,50).map(async row=>{
   const productActive=row.product.active&&ids.includes(row.product.categoryId)&&(!row.product.familyId||row.product.family?.active===true);
   const tiers=row.priceTiers;const validTiers=tiers.every((t,i)=>t.minQty.gte(row.minOrderQty)&&t.pricePerUnit.gt(0)&&t.pricePerUnit.lte(row.unitPrice)&&(i===0||(t.minQty.gt(tiers[i-1].minQty)&&t.pricePerUnit.lte(tiers[i-1].pricePerUnit))));
   const categoryUnits=await tx.categoryAllowedUnit.findMany({where:{categoryId:row.product.categoryId,active:true,unit:{active:true}},select:{unitCode:true}});
   const allowedUnit=!categoryUnits.length||categoryUnits.some(x=>x.unitCode===row.unitCode);
   const approvalBlockReason=row.supplier.members.length?'Independent reviewer required.':row.supplier.approval!=='APPROVED'||row.supplier.suspendedAt?'Supplier is not eligible.':!productActive?'Product is not published.':!row.unit.active?'Selling unit is inactive.':!allowedUnit?'Selling unit is not allowed in this category.':row.unitPrice.lte(0)||!validTiers?'Invalid price or quantity tiers.':null;
   return {...listingDTO(row),productCode:row.product.code,productActive,supplierApproval:row.supplier.approval,supplierSuspended:!!row.supplier.suspendedAt,approvalBlockReason,canApprove:['PENDING','SUSPENDED'].includes(row.status)&&!approvalBlockReason,canReject:['PENDING','SUSPENDED'].includes(row.status)&&!row.supplier.members.length,canSuspend:row.status==='APPROVED'&&!row.supplier.members.length};
  })),nextCursor:rows.length>50?rows[49].id:null};
 });
}

// --- Batch 9 master catalog: supplier toggles admin master products on/off.
// The toggle is the publish path: ON upserts the supplier+product+unit
// listing straight to APPROVED/active (no separate review, because the
// product, category and photo are already admin-approved); OFF hides it.
// Commercial fields (price/quantities/tax) stay supplier-owned.
const toggleFields=(x:unknown)=>{
 const o=record(x,['on','unitCode','packSize','minOrderQty','stepQty','maxOrderQty',
  'unitPrice','mrpPaise','taxRateBps','taxInclusive','expectedVersion']);
 const out:Record<string,unknown>={on:boolean(o.on,'on')};
 if(o.unitCode!==undefined)out.unitCode=code(o.unitCode,'unitCode',20);
 for(const k of ['packSize','minOrderQty','stepQty'] as const)
  if(o[k]!==undefined)out[k]=quantity(o[k],k);
 if(o.maxOrderQty!==undefined)out.maxOrderQty=o.maxOrderQty===null?null:quantity(o.maxOrderQty,'maxOrderQty');
 if(o.unitPrice!==undefined)out.unitPrice=rupeePrice(o.unitPrice);
 if(o.mrpPaise!==undefined)out.mrpPaise=o.mrpPaise===null?null:paise(o.mrpPaise);
 if(o.taxRateBps!==undefined)out.taxRateBps=integer(o.taxRateBps,'taxRateBps',0,10000);
 if(o.taxInclusive!==undefined)out.taxInclusive=boolean(o.taxInclusive,'taxInclusive');
 if(o.expectedVersion!==undefined)out.expectedVersion=integer(o.expectedVersion,'expectedVersion',0,2147483647);
 return out;
};
const isOn=(row:{active:boolean;status:string;publishedAt:Date|null}) =>
 row.active&&row.status==='APPROVED'&&row.publishedAt!==null;
export async function toggleMasterProduct(db:PrismaClient,actorId:string,supplierId:string,productId:string,payload:unknown){
 uuid(supplierId,'supplierId');uuid(productId,'productId');
 const data=toggleFields(payload);
 const on=data.on as boolean;
 const expectedVersion=data.expectedVersion as number|undefined;
 return serial(db,async tx=>{
  const access=await seller(tx,actorId,supplierId);
  const unitCode=data.unitCode as string|undefined;
  if(on&&!unitCode)throw new ApiError(422,'UNIT_REQUIRED','Choose a selling unit.');
  // Identity is supplier+product+unit. Legacy duplicates for the same unit
  // collapse onto the oldest row; the rest are switched off below so only
  // one toggled offer per unit can ever be customer-visible.
  const rows=await tx.supplierListing.findMany({
   where:{supplierId,productId,deletedAt:null,status:{not:'ARCHIVED'},
    ...(unitCode?{unitCode}:{})},
   select,orderBy:[{createdAt:'asc'},{id:'asc'}]});
  const existing=on?rows[0]:rows.find(isOn)??rows[0];
  if(expectedVersion!==undefined&&existing&&existing.version!==expectedVersion)
   throw new ApiError(409,'LISTING_VERSION_CONFLICT','Refresh the product and retry with the current version.');
  if(!on){
   if(!existing)return {id:null,productId,supplierId,supplierName:null,sku:null,
    unitCode:unitCode??null,packSize:null,minOrderQty:null,stepQty:null,
    maxOrderQty:null,unitPrice:null,mrpPaise:null,taxRateBps:null,
    taxInclusive:null,status:null,active:false,version:0,productName:null,
    imageUrl:null,publishedAt:null,priceTiers:[],priceTiersTruncated:false,on:false};
   // OFF always works, even if the supplier/product was since suspended or
   // deactivated: hiding an offer must never be blocked. Idempotent.
   if(existing.active||existing.publishedAt!==null){
    await casUpdate(tx,existing.id,existing.version,{active:false,publishedAt:null});
    await audit(tx,actorId,existing.id,'MASTER_TOGGLE_OFF','SUPPLIER_'+access.role,supplierId);
   }
   return {...listingDTO(await findListing(tx,supplierId,existing.id)),on:false};
  }
  const supplier=await tx.supplier.findUnique({where:{id:supplierId},
   select:{approval:true,suspendedAt:true}});
  if(supplier?.approval!=='APPROVED'||supplier.suspendedAt)
   throw new ApiError(409,'SUPPLIER_NOT_APPROVED','Only an approved, unsuspended supplier can publish offers.');
  if(existing?.status==='SUSPENDED')
   throw new ApiError(409,'LISTING_SUSPENDED','This offer was suspended by admin and cannot be toggled on.');
  const product=await assertCatalogReady(tx,productId,unitCode as string,true);
  const unitPrice=(data.unitPrice as Prisma.Decimal|undefined)??existing?.unitPrice;
  if(!unitPrice)throw new ApiError(422,'UNIT_PRICE_REQUIRED','Enter your selling price.');
  if(unitPrice.lte(0))throw new ApiError(422,'INVALID_PUBLIC_PRICE','Unit price must be positive.');
  const minOrderQty=(data.minOrderQty as Prisma.Decimal|undefined)??existing?.minOrderQty??new Prisma.Decimal(1);
  const maxOrderQty=data.maxOrderQty!==undefined?data.maxOrderQty as Prisma.Decimal|null
   :existing?.maxOrderQty??null;
  if(maxOrderQty!==null&&maxOrderQty.lt(minOrderQty))
   throw new ApiError(422,'INVALID_QUANTITY_RANGE','Maximum must not be below minimum.');
  if(existing&&existing.priceTiers.some(t=>t.pricePerUnit.gt(unitPrice)||t.minQty.lt(minOrderQty)))
   throw new ApiError(422,'INVALID_PRICE_TIERS','Lower the quantity prices before lowering the selling price.');
  const values={
   packSize:(data.packSize as Prisma.Decimal|undefined)??existing?.packSize??new Prisma.Decimal(1),
   minOrderQty,
   stepQty:(data.stepQty as Prisma.Decimal|undefined)??existing?.stepQty??new Prisma.Decimal(1),
   maxOrderQty,unitPrice,
   mrpPaise:data.mrpPaise!==undefined?data.mrpPaise as bigint|null:existing?.mrpPaise??null,
   taxRateBps:(data.taxRateBps as number|undefined)??existing?.taxRateBps??0,
   taxInclusive:(data.taxInclusive as boolean|undefined)??existing?.taxInclusive??true,
   status:'APPROVED' as const,active:true,publishedAt:new Date(),
  };
  let listingId:string;
  if(existing){
   await casUpdate(tx,existing.id,existing.version,values);
   listingId=existing.id;
   for(const dup of rows.slice(1))if(dup.active||dup.publishedAt!==null)
    await casUpdate(tx,dup.id,dup.version,{active:false,publishedAt:null});
   await tx.supplierPriceTier.updateMany({
    where:{listingId,active:false,effectiveUntil:null},data:{active:true}});
  }else{
   const created=await tx.supplierListing.create({data:{...values,supplierId,
    productId,unitCode:unitCode as string,
    sku:await freshSku(tx,supplierId,product.name,unitCode as string)},
    select:{id:true}});
   listingId=created.id;
  }
  await audit(tx,actorId,listingId,'MASTER_TOGGLE_ON','SUPPLIER_'+access.role,supplierId);
  return {...listingDTO(await findListing(tx,supplierId,listingId)),on:true};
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
  await requireSupplierPermission(tx,actorId,supplierId,'SUPPLIER_READ');
  const ids=await activeCategoryIds(tx,q.categoryId);
  if(!ids.length)return {items:[],nextCursor:null,hasMore:false,truncated:false};
  const literal=search?escapeLike(search):undefined;
  const where:Prisma.ProductWhereInput={...visibleProductWhere(ids),
   ...(literal?{OR:[{name:{contains:literal,mode:'insensitive'}},
    {code:{contains:literal,mode:'insensitive'}},
    {brand:{name:{contains:literal,mode:'insensitive'}}}]}:{}),
   ...(selectedOnly?{listings:{some:{supplierId,deletedAt:null,active:true,
    status:'APPROVED',publishedAt:{not:null}}}}:{})};
  const anchor=cursor?await tx.product.findFirst({
   where:{AND:[where,{id:uuid(cursor,'cursor')}]},select:{id:true,name:true}}):null;
  if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Master product cursor not found.');
  const rows=await tx.product.findMany({
   where:{AND:[where,keysetWhere('name','asc',anchor)]},
   select:{id:true,code:true,name:true,description:true,imageUrl:true,
    category:{select:{id:true,name:true,slug:true,
     allowedUnits:{where:{active:true,unit:{active:true}},select:{unitCode:true},
      orderBy:{unitCode:'asc'}}}},
    brand:{select:{id:true,name:true,slug:true}},
    gallery:{where:{image:{reviewStatus:'APPROVED'}},select:{imageId:true},
     orderBy:{position:'asc'},take:1},
    listings:{where:{supplierId,deletedAt:null,status:{not:'ARCHIVED'}},
     select:{id:true,unitCode:true,packSize:true,minOrderQty:true,stepQty:true,
      maxOrderQty:true,unitPrice:true,mrpPaise:true,taxRateBps:true,
      taxInclusive:true,status:true,active:true,version:true,publishedAt:true,
      updatedAt:true},
     orderBy:[{createdAt:'asc'},{id:'asc'}]}},
   orderBy:[{name:'asc'},{id:'asc'}],take:limit+1});
  const allUnits=(await tx.unitOfMeasure.findMany({
   where:{active:true},select:{code:true},orderBy:{code:'asc'}})).map(u=>u.code);
  return pageResult(rows,limit,row=>{
   const {gallery,listings,category,imageUrl,...product}=row;
   const cover=gallery[0]?.imageId??null;
   // Prefer the toggled-on listing, then the most recently touched one.
   const mine=[...listings].sort((a,b)=>
    Number(isOn(b))-Number(isOn(a))||b.updatedAt.getTime()-a.updatedAt.getTime())[0];
   return {...product,
    category:{id:category.id,name:category.name,slug:category.slug},
    coverImageId:cover,
    coverImageUrl:cover?'/api/v2/catalog/images/'+cover:imageUrl,
    hasApprovedPhoto:cover!==null,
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
     version:mine.version}:null};
  });
 });
}
