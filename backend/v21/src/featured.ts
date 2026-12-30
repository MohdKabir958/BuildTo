import {Prisma,PrismaClient,type HomeFeaturedPlacement} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,uuid,integer,boolean} from './catalog-validation';
import {requireAdminPermission} from './permissions';
import {serializable} from './transaction';
import {activeCategoryIds,visibleProductWhere,sellableProductWhere} from './catalog-visibility';
import {featuredProductCards,type FeaturedSelection} from './catalog-read';
import {priceableListingSql} from './home-eligibility';
import {containsLiteral,cappedResult,parseChoiceCursor,keysetWhere} from './pagination';
type Tx=Prisma.TransactionClient;
const invalid=(message:string)=>new ApiError(400,'INVALID_FEATURED_PLACEMENT',message);
const conflict=(message:string)=>new ApiError(409,'FEATURED_CONFLICT',message);
function missing():never{throw new ApiError(404,'NOT_FOUND','Featured placement not found.');}
function timestamp(x:unknown):Date{
 if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(x))throw invalid('Use a UTC ISO timestamp.');
 const d=new Date(x);if(!Number.isFinite(d.valueOf())||d.toISOString()!==(x.includes('.')?x:x.replace(/Z$/,'.000Z')))throw invalid('Invalid timestamp.');
 return d;
}
const optionalDate=(x:unknown)=>x===null||x===undefined?null:timestamp(x);
const optionalId=(x:unknown)=>x===null||x===undefined?null:uuid(x,'areaId').toLowerCase();
const keys=['productId','areaId','displayOrder','startsAt','endsAt'] as const;
function configuration(o:Record<string,unknown>){
 const startsAt=optionalDate(o.startsAt),endsAt=optionalDate(o.endsAt);
 if(startsAt&&endsAt&&startsAt>=endsAt)throw invalid('End must follow start.');
 return {productId:uuid(o.productId,'productId').toLowerCase(),areaId:optionalId(o.areaId),
  displayOrder:integer(o.displayOrder,'displayOrder',0,2147483647),startsAt,endsAt};
}
type Configuration=ReturnType<typeof configuration>;
function dto(row:HomeFeaturedPlacement){
 return {id:row.id,productId:row.productId,areaId:row.areaId,displayOrder:row.displayOrder,active:row.active,
  startsAt:row.startsAt?.toISOString()??null,endsAt:row.endsAt?.toISOString()??null,
  reviewedByUserId:row.reviewedByUserId,reviewedAt:row.reviewedAt?.toISOString()??null,updatedAt:row.updatedAt.toISOString()};
}
async function manager(tx:Tx,userId:string){
 await tx.$queryRaw`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${userId}::uuid FOR SHARE`;
 return requireAdminPermission(tx,userId,'PROMOTION_MANAGE');
}
async function eligibleConfiguration(tx:Tx,config:Configuration){
 const ids=await activeCategoryIds(tx);
 if(!await tx.product.findFirst({where:{...visibleProductWhere(ids),id:config.productId},select:{id:true}}))
  throw new ApiError(422,'FEATURED_PRODUCT_INACTIVE','Choose an active catalog product.');
 if(config.areaId&&!await tx.serviceArea.findFirst({where:{id:config.areaId,active:true,city:{active:true}},select:{id:true}}))
  throw new ApiError(422,'FEATURED_AREA_INACTIVE','Choose an active delivery area.');
}
async function uniqueWindow(tx:Tx,c:Configuration,exclude:string){
 const overlapping=await tx.homeFeaturedPlacement.findFirst({where:{id:{not:exclude},productId:c.productId,areaId:c.areaId,active:true,AND:[
  ...(c.endsAt?[{OR:[{startsAt:null},{startsAt:{lt:c.endsAt}}]}]:[]),
  ...(c.startsAt?[{OR:[{endsAt:null},{endsAt:{gt:c.startsAt}}]}]:[])
 ]},select:{id:true}});
 if(overlapping)throw conflict('An active placement already overlaps this product and area.');
}
/** Audit before/after is a strict whitelist of placement terms only:
 * no reviewer identity, timestamps of review, or any future row field can
 * leak into the audit log by adding a column to the DTO/table. */
export function featuredAuditState(row:HomeFeaturedPlacement){
 return {id:row.id,productId:row.productId,areaId:row.areaId,
  displayOrder:row.displayOrder,active:row.active,
  startsAt:row.startsAt?.toISOString()??null,
  endsAt:row.endsAt?.toISOString()??null};
}
async function audit(tx:Tx,userId:string,role:string,row:HomeFeaturedPlacement,action:string,before?:HomeFeaturedPlacement){
 await tx.auditEvent.create({data:{actorUserId:userId,actorRole:'ADMIN_'+role,entityType:'HomeFeaturedPlacement',entityId:row.id,action,
  ...(before?{beforeState:featuredAuditState(before)}:{}),afterState:featuredAuditState(row)}});
}
export async function createFeatured(db:PrismaClient,userId:string,input:unknown){
 const data=configuration(record(input,keys));
 return serializable(db,async tx=>{
  const {role}=await manager(tx,userId);await eligibleConfiguration(tx,data);
  const row=await tx.homeFeaturedPlacement.create({data});
  await audit(tx,userId,role,row,'FEATURED_DRAFT_CREATED');return dto(row);
 });
}
export async function updateFeatured(db:PrismaClient,userId:string,id:string,input:unknown){
 uuid(id,'id');
 const o=record(input,[...keys,'active','expectedUpdatedAt']);
 const expected=timestamp(o.expectedUpdatedAt);
 if(Object.keys(o).length===1)throw invalid('Nothing to update.');
 return serializable(db,async tx=>{
  const {role}=await manager(tx,userId);
  const old=await tx.homeFeaturedPlacement.findUnique({where:{id}});if(!old)missing();
  if(old.updatedAt.getTime()!==expected.getTime())throw conflict('Placement changed. Refresh and retry.');
  const data=configuration({...dto(old),...o});
  const active=o.active===undefined?old.active:boolean(o.active,'active');
  // Inactive stale records may always be disabled; any new selection must be valid.
  if(active||data.productId!==old.productId||data.areaId!==old.areaId)await eligibleConfiguration(tx,data);
  if(active)await uniqueWindow(tx,data,id);
  const now=new Date(),updatedAt=new Date(Math.max(now.getTime(),old.updatedAt.getTime()+1));
  const row=await tx.homeFeaturedPlacement.update({where:{id},data:{...data,active,updatedAt,
   ...(active?{reviewedByUserId:userId,reviewedAt:now}:{reviewedByUserId:null,reviewedAt:null})}});
  await audit(tx,userId,role,row,active?'FEATURED_APPROVED_UPDATED':'FEATURED_DISABLED_OR_DRAFT_UPDATED',old);
  return dto(row);
 });
}
export async function listFeatured(db:PrismaClient,userId:string,cursor:unknown,limit:number){
 const after=cursor===undefined?null:uuid(cursor,'cursor');
 return serializable(db,async tx=>{
  await manager(tx,userId);
  const rows=await tx.homeFeaturedPlacement.findMany({where:after?{id:{gt:after}}:{},include:{product:{select:{name:true,code:true}},area:{select:{name:true,city:{select:{name:true}}}}},orderBy:{id:'asc'},take:limit+1});
  return {items:rows.slice(0,limit).map(r=>({...dto(r),productLabel:r.product.name+' · '+r.product.code,areaLabel:r.area?r.area.city.name+' / '+r.area.name:null})),nextCursor:rows.length>limit?rows[limit-1].id:null};
 });
}
type Cursor={order:number;id:string;areaId:string;addressId:string};
function decode(value:unknown,areaId:string,addressId:string):Cursor|null{
 if(value===undefined)return null;
 if(typeof value!=='string'||value.length>300||!/^[A-Za-z0-9_-]+$/.test(value))throw invalid('Invalid feed cursor.');
 try{
  const c=record(JSON.parse(Buffer.from(value,'base64url').toString('utf8')),['order','id','areaId','addressId']);
  if(c.areaId!==areaId||c.addressId!==addressId)throw invalid('Cursor belongs to a different delivery location.');
  return {order:integer(c.order,'order',0,2147483647),id:uuid(c.id,'cursor'),areaId,addressId};
 }catch{throw invalid('Invalid feed cursor.');}
}
export async function featuredFeed(db:PrismaClient,userId:string,areaInput:unknown,addressInput:unknown,cursorInput:unknown,limit:number,now=new Date()){
 const areaId=uuid(areaInput,'areaId').toLowerCase(),addressId=uuid(addressInput,'addressId').toLowerCase();
 const cursor=decode(cursorInput,areaId,addressId);
 return serializable(db,async tx=>{
  if(!await tx.address.findFirst({where:{id:addressId,userId,deletedAt:null},select:{id:true}}))
   throw new ApiError(404,'NOT_FOUND','Delivery address not found.');
  const ids=await activeCategoryIds(tx);
  if(!ids.length)return {areaId,items:[],nextCursor:null};
  // One transactional snapshot. Coverage exactly matches the selected area
  // (PIN plus polygon/radius where configured), not another cheaper area.
  // DB-validated IST schedule windows use the same inclusive/exclusive rules
  // as evaluateOperatingHours. No estimated delivery time or capacity claim.
  const rows=await tx.$queryRaw<FeaturedSelection[]>`
  WITH location AS (
   SELECT sa.id FROM "Address" addr JOIN "City" city ON city.id=addr."cityId" AND city.active
   JOIN "ServiceArea" sa ON sa."cityId"=city.id AND sa.active AND sa.id=${areaId}::uuid
   WHERE addr.id=${addressId}::uuid AND addr."userId"=${userId}::uuid AND addr."deletedAt" IS NULL AND addr."postalCode"=ANY(sa."postalCodes")
    AND CASE WHEN sa."geoBoundary" IS NOT NULL THEN ST_Covers(sa."geoBoundary"::geometry,addr."geoPoint"::geometry)
     WHEN sa."geoCenter" IS NOT NULL AND sa."radiusKm" IS NOT NULL THEN ST_DWithin(sa."geoCenter",addr."geoPoint",sa."radiusKm"::double precision*1000)
     WHEN sa."geoBoundary" IS NULL AND sa."geoCenter" IS NULL AND sa."radiusKm" IS NULL THEN true ELSE false END
  ), local_clock AS (SELECT ${now}::timestamptz AT TIME ZONE 'Asia/Kolkata' AS t),
  eligible_suppliers AS (
   SELECT DISTINCT ON (s.id) s.id,ssa."minimumPaise",
    (rate."baseFeePaise"+rate."handlingFeePaise") AS "deliveryFeePaise",rate."freeAbovePaise"
   FROM location loc JOIN "SupplierServiceArea" ssa ON ssa."areaId"=loc.id AND ssa.active
   JOIN "Supplier" s ON s.id=ssa."supplierId" AND s.approval='APPROVED' AND s."suspendedAt" IS NULL
   JOIN "SupplierDeliveryRate" rate ON rate."supplierId"=s.id AND rate."areaId"=loc.id AND rate.active
    AND rate."effectiveFrom"<=${now} AND (rate."effectiveTo" IS NULL OR rate."effectiveTo">${now})
    -- Only direct-order flat rates qualify for Featured. Quote-only freight
    -- belongs to the separate RFQ flow, not any price, count or feed page.
    AND rate."vehicleClass" IS NULL AND rate."weightCapacityKg" IS NULL AND rate."volumeCapacityM3" IS NULL AND rate."perKmPaise"=0
    AND rate."perTonneKmPaise"=0 AND rate."perCubicMetreKmPaise"=0
    AND NOT EXISTS(SELECT 1 FROM "SupplierFreightBracket" b WHERE b."deliveryRateId"=rate.id AND b.active)
   JOIN LATERAL (SELECT os."weeklyHours",os.exceptions FROM "SupplierOperatingSchedule" os WHERE os."supplierId"=s.id
     AND os."reviewStatus"='APPROVED' AND os."effectiveFrom"<=${now} ORDER BY os."effectiveFrom" DESC LIMIT 1) hours ON true
   CROSS JOIN local_clock clock
   WHERE EXISTS(SELECT 1 FROM jsonb_array_elements(COALESCE(hours.exceptions->to_char(clock.t,'YYYY-MM-DD'),hours."weeklyHours"->(EXTRACT(ISODOW FROM clock.t)::int-1))) w
    WHERE (w->>0)::int<=EXTRACT(HOUR FROM clock.t)*60+EXTRACT(MINUTE FROM clock.t)
      AND (w->>1)::int>EXTRACT(HOUR FROM clock.t)*60+EXTRACT(MINUTE FROM clock.t))
   ORDER BY s.id,rate."baseFeePaise"+rate."handlingFeePaise",rate.id
  ), placements AS (
   SELECT DISTINCT ON (h."productId") h.id,h."productId",h."displayOrder"
   FROM "HomeFeaturedPlacement" h JOIN location loc ON h."areaId" IS NULL OR h."areaId"=loc.id
   WHERE h.active AND h."reviewedByUserId" IS NOT NULL AND h."reviewedAt"<=${now}
    AND (h."startsAt" IS NULL OR h."startsAt"<=${now}) AND (h."endsAt" IS NULL OR h."endsAt">${now})
   ORDER BY h."productId",(h."areaId" IS NOT NULL) DESC,h."displayOrder",h.id
  ), relevant_products AS (
   SELECT p.id,p."familyId" FROM "Product" p LEFT JOIN "ProductFamily" family ON family.id=p."familyId"
   WHERE p.active AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))}) AND (p."familyId" IS NULL OR family.active)
    AND (p.id IN (SELECT "productId" FROM placements) OR p."familyId" IN (SELECT pp."familyId" FROM "Product" pp JOIN placements pl ON pl."productId"=pp.id WHERE pp."familyId" IS NOT NULL))
  ), eligible_offers AS (
   SELECT l.id,l."productId",l."supplierId",sup."displayName" AS "supplierName",
    s."deliveryFeePaise"::text AS "deliveryFeePaise",s."minimumPaise"::text AS "minimumPaise",
    s."freeAbovePaise"::text AS "freeAbovePaise" FROM "SupplierListing" l
   JOIN relevant_products p ON p.id=l."productId" JOIN eligible_suppliers s ON s.id=l."supplierId"
   JOIN "Supplier" sup ON sup.id=l."supplierId"
   JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
   WHERE l.active AND l.status='APPROVED' AND l."publishedAt"<=${now} AND l."deletedAt" IS NULL
    AND l."minOrderQty">0 AND l."minOrderQty"<'Infinity'::numeric AND l."packSize">0 AND l."packSize"<'Infinity'::numeric
    AND l."stepQty">0 AND l."stepQty"<'Infinity'::numeric AND (l."maxOrderQty" IS NULL OR l."maxOrderQty">=l."minOrderQty")
    AND l."unitPrice">0 AND l."unitPrice"<'Infinity'::numeric
    ${priceableListingSql(now)}
    AND (SELECT SUM(b."onHandQty"-b."reservedQty") FROM "InventoryBalance" b JOIN "Warehouse" w ON w.id=b."warehouseId" AND w.active AND w."supplierId"=l."supplierId" WHERE b."listingId"=l.id)>=l."minOrderQty"
  ), page AS (
   SELECT pl.*,p."familyId" FROM placements pl JOIN relevant_products p ON p.id=pl."productId"
   WHERE EXISTS(SELECT 1 FROM eligible_offers e WHERE e."productId"=pl."productId")
    AND (${cursor?.order??null}::int IS NULL OR (pl."displayOrder",pl.id)>(${cursor?.order??null}::int,${cursor?.id??null}::uuid))
   ORDER BY pl."displayOrder",pl.id LIMIT ${limit+1}
  )
  SELECT page.id AS "placementId",page."productId",page."displayOrder",
   ARRAY(SELECT e.id::text FROM eligible_offers e WHERE e."productId"=page."productId" ORDER BY e.id LIMIT 101) AS "offerIds",
   COALESCE((SELECT jsonb_agg(jsonb_build_object('listingId',e.id::text,
     'supplierName',e."supplierName",'deliveryFeePaise',e."deliveryFeePaise",
     'minimumPaise',e."minimumPaise",'freeAbovePaise',e."freeAbovePaise") ORDER BY e.id)
    FROM (SELECT * FROM eligible_offers WHERE "productId"=page."productId"
     ORDER BY id LIMIT 101) e),'[]'::jsonb) AS "offerMeta",
   (SELECT count(*)::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "offerCount",
   (SELECT count(DISTINCT e."supplierId")::int FROM eligible_offers e WHERE e."productId"=page."productId") AS "supplierCount",
   CASE WHEN page."familyId" IS NULL THEN 1 ELSE (SELECT count(DISTINCT p.id)::int FROM relevant_products p JOIN eligible_offers e ON e."productId"=p.id WHERE p."familyId"=page."familyId") END AS "optionCount"
  FROM page ORDER BY page."displayOrder",page.id`;
  const selected=rows.slice(0,limit),last=selected[selected.length-1];
  return {areaId,items:await featuredProductCards(tx,selected,now),nextCursor:rows.length>limit&&last?Buffer.from(JSON.stringify({order:last.displayOrder,id:last.placementId,areaId,addressId})).toString('base64url'):null};
 });
}

export async function merchandisingChoices(db:PrismaClient,userId:string,kind:string,search:string,cursorInput?:unknown){
 if(search.length>100)throw invalid('Search must be at most 100 characters.');
 const cursor=parseChoiceCursor(cursorInput);
 return serializable(db,async tx=>{
  await manager(tx,userId);
  const contains=containsLiteral(search),ids=await activeCategoryIds(tx);
  if(kind==='products'){
   const scope={AND:[visibleProductWhere(ids),{OR:[{name:contains},{code:contains}]}]};
   const anchor=cursor?await tx.product.findFirst({where:{AND:[scope,{id:cursor}]},select:{id:true,name:true}}):null;
   if(cursor&&!anchor)throw invalid('Choice cursor not found.');
   const rows=await tx.product.findMany({where:{AND:[scope,keysetWhere('name','asc',anchor)]},select:{id:true,name:true,code:true},orderBy:[{name:'asc'},{id:'asc'}],take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.name+' · '+x.code}));
  }
  if(kind==='areas'){
   const scope={active:true,city:{active:true},OR:[{name:contains},{city:{name:contains}}]};
   if(cursor&&!await tx.serviceArea.findFirst({where:{...scope,id:cursor},select:{id:true}}))throw invalid('Choice cursor not found.');
   const rows=await tx.serviceArea.findMany({where:{...scope,...(cursor?{id:{gt:cursor}}:{})},select:{id:true,name:true,city:{select:{name:true}}},orderBy:{id:'asc'},take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.city.name+' / '+x.name}));
  }
  if(kind==='listings'){
   const scope={active:true,status:'APPROVED' as const,deletedAt:null,publishedAt:{not:null,lte:new Date()},supplier:{approval:'APPROVED' as const,suspendedAt:null},unit:{active:true},product:sellableProductWhere(ids),OR:[{sku:contains},{supplier:{displayName:contains}},{product:{name:contains}}]};
   if(cursor&&!await tx.supplierListing.findFirst({where:{...scope,id:cursor},select:{id:true}}))throw invalid('Choice cursor not found.');
   const rows=await tx.supplierListing.findMany({where:{...scope,...(cursor?{id:{gt:cursor}}:{})},select:{id:true,sku:true,unitPrice:true,unitCode:true,product:{select:{name:true}},supplier:{select:{displayName:true}}},orderBy:{id:'asc'},take:51});
   return cappedResult(rows,50,x=>({id:x.id,label:x.product.name+' · '+x.supplier.displayName+' · '+x.sku+' · INR '+x.unitPrice.toString()+'/'+x.unitCode}));
  }
  throw invalid('Unknown merchandising choice.');
 });
}
