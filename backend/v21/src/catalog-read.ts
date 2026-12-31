import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {uuid} from './catalog-validation';
import {serializable} from './transaction';
import {activeCategoryIds,visibleProductWhere,approvedPhotoImageWhere,sellableListingSql,fullSellableListingSql} from './catalog-visibility';
import {parsePageQuery,pageResult,keysetWhere,escapeLike,type PageQuery} from './pagination';
type Tx=Prisma.TransactionClient;
const missing=()=>new ApiError(404,'NOT_FOUND','Catalog product not found.');
const MAX_OFFERS=100;
// Shaping fetch only: which listings exist/are counted is decided by
// fullSellableListingSql existence queries and hydrateCanonical's
// sellable dedupe, never by this weak product-only where. It only
// bounds the preview rows attached to an already-selected product.
function previewListingWhere(now:Date,supplierId?:string):Prisma.SupplierListingWhereInput{
 return {status:'APPROVED',active:true,deletedAt:null,publishedAt:{not:null,lte:now},
  supplier:{approval:'APPROVED',suspendedAt:null},unit:{active:true},
  ...(supplierId?{supplierId}:{})};
}
/**
 * One page of visible product ids that have at least one FULL-sellable
 * listing (optionally one supplier's), with the caller's extra SQL
 * filter on alias p. Existence is decided in SQL before cap/cursor:
 * filtering a weak-discovered page afterwards would both leak invalid
 * offers and break pagination.
 */
async function sellableProductPageIds(tx:Tx,categoryIds:string[],now:Date,
 extra:Prisma.Sql,limit:number,supplierId?:string):Promise<string[]>{
 if(!categoryIds.length)return [];
 const rows=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
  SELECT p.id FROM "Product" p
  LEFT JOIN "Brand" b ON b.id=p."brandId"
  WHERE p.active
   AND p."categoryId" IN (${Prisma.join(categoryIds.map(id=>Prisma.sql`${id}::uuid`))})
   AND (p."familyId" IS NULL OR EXISTS(SELECT 1 FROM "ProductFamily" f
     WHERE f.id=p."familyId" AND f.active))
   AND ${extra}
   AND EXISTS(SELECT 1 FROM "SupplierListing" l
    WHERE l."productId"=p.id
     AND (${supplierId??null}::uuid IS NULL
      OR l."supplierId"=${supplierId??null}::uuid)
     AND ${fullSellableListingSql(categoryIds,now)})
  ORDER BY p.id LIMIT ${limit}`);
 return rows.map(r=>r.id);
}
async function productsByIds(tx:Tx,pageIds:string[],now:Date,
 supplierId?:string):Promise<ProductRow[]>{
 if(!pageIds.length)return [];
 const rows=await tx.product.findMany({where:{id:{in:pageIds}},
  select:productSelect(now,supplierId,[])});
 const byId=new Map(rows.map(r=>[r.id,r]));
 return pageIds.map(id=>byId.get(id)).filter(Boolean) as ProductRow[];
}
const stockSelect={where:{warehouse:{active:true}},select:{onHandQty:true,reservedQty:true,warehouse:{select:{supplierId:true}}},take:501} as const; // bounded; >500 balances read UNVERIFIED unless already sufficient
function tiersSelect(now:Date){
 return {where:{active:true,effectiveFrom:{lte:now},OR:[{effectiveUntil:null},{effectiveUntil:{gt:now}}]},
 select:{minQty:true,pricePerUnit:true,effectiveFrom:true,effectiveUntil:true},
 orderBy:[{minQty:'asc' as const},{effectiveFrom:'desc' as const},{id:'asc' as const}],take:13}; // tier cap 12 + overflow proof
}
function previewSelect(now:Date){
 return {id:true,supplierId:true,unitCode:true,packSize:true,minOrderQty:true,maxOrderQty:true,stepQty:true,version:true,unitPrice:true,taxRateBps:true,taxInclusive:true,
  balances:stockSelect,priceTiers:tiersSelect(now)} satisfies Prisma.SupplierListingSelect;
}
function productSelect(now:Date,supplierId?:string,listingIds?:string[]){
 const listingWhere={...previewListingWhere(now,supplierId),...(listingIds?{id:{in:listingIds}}:{})};
 return {id:true,code:true,name:true,description:true,hsnCode:true,specification:true,familyId:true,optionKey:true,optionLabel:true,netWeightKg:true,
  gallery:{where:{image:approvedPhotoImageWhere},select:{imageId:true,position:true},orderBy:{position:'asc' as const},take:13}, // gallery cap 12 + overflow proof
  category:{select:{id:true,name:true,slug:true}},brand:{select:{id:true,name:true,slug:true}},
  listings:{where:listingWhere,select:previewSelect(now),orderBy:[{createdAt:'asc' as const},{id:'asc' as const}],take:MAX_OFFERS+1},
  _count:{select:{listings:{where:listingWhere}}}
 } satisfies Prisma.ProductSelect;
}
type ProductRow=Prisma.ProductGetPayload<{select:ReturnType<typeof productSelect>}>
 &{canonicalCount?:number};
type OfferPreview=Prisma.SupplierListingGetPayload<{select:ReturnType<typeof previewSelect>}>;
function stockStatus(row:Pick<OfferPreview,'supplierId'|'balances'|'minOrderQty'>){
 const owned=row.balances.filter(b=>b.warehouse.supplierId===row.supplierId);
 if(!owned.length)return 'UNVERIFIED' as const;
 const available=owned.reduce((sum,b)=>sum.plus(new Prisma.Decimal(b.onHandQty).minus(b.reservedQty)),new Prisma.Decimal(0));
 if(available.gte(row.minOrderQty))return 'SUFFICIENT' as const;
 // A truncated balance list cannot prove out-of-stock.
 return row.balances.length>500?'UNVERIFIED' as const:'OUT_OF_STOCK' as const;
}
function comparablePrice(row:OfferPreview):Prisma.Decimal|null{
 const eligible=row.priceTiers.filter(t=>new Prisma.Decimal(t.minQty).lte(row.minOrderQty));
 // Tier order is minQty ascending, latest effective date first. Do not select
 // a future or older same-quantity tier if historical data overlap.
 const tier=eligible.reduce<typeof eligible[number]|undefined>((best,t)=>!best||new Prisma.Decimal(t.minQty).gt(best.minQty)?t:best,undefined);
 const price=new Prisma.Decimal(tier?.pricePerUnit??row.unitPrice);
 return price.isFinite()&&price.gt(0)?price:null;
}
// No-address (global/public) surfaces never show price or ADD: price is
// supplier/PIN-specific and only address-scoped cards may carry it.
function summarize(row:ProductRow,priced=false){
 // row.listings is already the canonical set (one offer per
 // supplier+product, deduped in SQL before the cap) and canonicalCount
 // is the true deduped total. No JS dedupe/slice may re-derive counts
 // from a capped duplicate list.
 const uniqueListings=row.listings;
 const canonicalCount=row.canonicalCount??row._count.listings;
 const evaluated=uniqueListings.map(l=>({listing:l,stock:stockStatus(l)}));
 const sufficient=evaluated.filter(x=>x.stock==='SUFFICIENT').map(x=>x.listing);
 const truncated=canonicalCount>MAX_OFFERS;
 const stock= sufficient.length?'SUFFICIENT':truncated||evaluated.some(x=>x.stock==='UNVERIFIED')?'UNVERIFIED':evaluated.length?'OUT_OF_STOCK':'NO_OFFER';
 const bases=new Set(sufficient.map(l=>[l.unitCode,l.packSize.toString(),l.minOrderQty.toString(),l.taxInclusive,l.taxRateBps].join('|')));
 let best:{listing:OfferPreview;price:Prisma.Decimal}|null=null;
 if(!truncated&&bases.size===1){
  const pricedOffers=sufficient.map(listing=>({listing,price:comparablePrice(listing)}));
  if(pricedOffers.every(x=>x.price!==null)){
   for(const candidate of pricedOffers)if(candidate.price&&(!best||candidate.price.lt(best.price)))best={listing:candidate.listing,price:candidate.price};
  }
 }
 const common={stockStatus:stock,availabilityScope:'STOCK_ONLY' as const,
  offerCount:canonicalCount,
  // One canonical offer per supplier: supplier count is the same truth,
  // never null just because the offer list itself is capped.
  supplierCount:canonicalCount};
 if(!priced)return {...common,
  priceStatus:'ADDRESS_REQUIRED',canAdd:false,requiresAddress:true,
  fromListingId:null,fromPrice:null,fromUnit:null,fromPackSize:null,
  fromMinimumQuantity:null,fromPriceTaxInclusive:null,fromPriceTaxRateBps:null};
 return {...common,
  priceStatus:best?'COMPARABLE_MINIMUM_PRICE':stock==='SUFFICIENT'?'CHOOSE_OFFER':stock,
  canAdd:false,requiresAddress:false,
  fromListingId:best?.listing.id??null,fromPrice:best?.price.toString()??null,fromUnit:best?.listing.unitCode??null,
  fromPackSize:best?.listing.packSize.toString()??null,fromMinimumQuantity:best?.listing.minOrderQty.toString()??null,
  fromPriceTaxInclusive:best?.listing.taxInclusive??null,fromPriceTaxRateBps:best?.listing.taxRateBps??null};
}
/**
 * Canonical offers for a page of products, deduped in SQL
 * (DISTINCT ON supplier+product, oldest discovered-eligible row) before
 * the per-product cap, with the true deduped count per product.
 * Replaces row.listings/_count with canonical truth.
 */
async function hydrateCanonical(tx:Tx,rows:ProductRow[],now:Date,
 supplierId?:string){
 if(!rows.length)return;
 const productIds=rows.map(r=>r.id);
 const canonical=await tx.$queryRaw<{id:string;productId:string;
   total:number}[]>(Prisma.sql`
  SELECT id,"productId",total FROM (
   SELECT c.id,c."productId",
    ROW_NUMBER() OVER (PARTITION BY c."productId"
     ORDER BY c."createdAt",c.id) AS rn,
    COUNT(*) OVER (PARTITION BY c."productId")::int AS total
   FROM (
    SELECT DISTINCT ON (l."supplierId",l."productId")
     l.id,l."productId",l."createdAt"
    FROM "SupplierListing" l
    JOIN "Supplier" s ON s.id=l."supplierId"
     AND s.approval='APPROVED' AND s."suspendedAt" IS NULL
    JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
    WHERE l."productId" IN
      (${Prisma.join(productIds.map(id=>Prisma.sql`${id}::uuid`))})
     AND l.status='APPROVED' AND l.active AND l."deletedAt" IS NULL
     AND l."publishedAt" IS NOT NULL AND l."publishedAt"<=${now}
     AND (${supplierId??null}::uuid IS NULL
      OR l."supplierId"=${supplierId??null}::uuid)
     AND ${sellableListingSql('l',now)}
    ORDER BY l."supplierId",l."productId",l."createdAt",l.id
   ) c
  ) ranked WHERE rn<=${MAX_OFFERS+1}
  ORDER BY "productId",rn`);
 const ids=canonical.map(c=>c.id);
 const listings=ids.length?await tx.supplierListing.findMany({
  where:{id:{in:ids}},select:{...previewSelect(now),productId:true},
  orderBy:[{createdAt:'asc'},{id:'asc'}]}):[];
 const byProduct=new Map<string,typeof listings>();
 for(const listing of listings){
  const list=byProduct.get(listing.productId)??[];
  list.push(listing);byProduct.set(listing.productId,list);
 }
 const totals=new Map<string,number>();
 for(const c of canonical)totals.set(c.productId,c.total);
 for(const row of rows){
  row.listings=(byProduct.get(row.id)??[]) as ProductRow['listings'];
  row.canonicalCount=totals.get(row.id)??0;
  row._count.listings=row.canonicalCount;
 }
}
async function optionCounts(tx:Tx,rows:ProductRow[],_ids:string[],now:Date){
 // Family option count is unfiltered by search/category/supplier (Batch 7):
 // filtering to one sibling or one supplier must not collapse optionCount
 // to 1 and let ADD bypass the option choice. All active categories count.
 const families=[...new Set(rows.map(x=>x.familyId).filter((x):x is string=>x!==null&&x!==undefined))];
 const result=new Map<string,number>();
 if(families.length){
  const allIds=await activeCategoryIds(tx);
  if(!allIds.length)return result;
  // Count only family options with a full-sellable listing: a weak
  // discovered row (invalid terms/tier/GST/unit, corrupt photo) must
  // not inflate optionCount and force a dead option choice.
  const groups=await tx.$queryRaw<{familyId:string;n:number}[]>(Prisma.sql`
   SELECT p."familyId",COUNT(DISTINCT p.id)::int AS n
   FROM "Product" p
   JOIN "ProductFamily" f ON f.id=p."familyId" AND f.active
   WHERE p.active AND p."familyId" IN
     (${Prisma.join(families.map(id=>Prisma.sql`${id}::uuid`))})
    AND p."categoryId" IN
     (${Prisma.join(allIds.map(id=>Prisma.sql`${id}::uuid`))})
    AND EXISTS(SELECT 1 FROM "SupplierListing" l
     WHERE l."productId"=p.id
      AND ${fullSellableListingSql(allIds,now)})
   GROUP BY p."familyId"`);
  for(const g of groups)result.set(g.familyId,g.n);
 }
 return result;
}
function card(row:ProductRow,counts:Map<string,number>,priced=false){
 const {listings,gallery,_count,netWeightKg,...product}=row;
 // Customer photo proof is the admin gallery ONLY (Batch 9 master
 // catalog): legacy CATALOG_IMAGE media and the legacy product.imageUrl
 // are never mixed into the card, so a legacy-linked image can neither
 // become the cover nor pad the gallery admin actually approved.
 const images=gallery.slice(0,12).map(x=>({id:x.imageId,position:x.position}));
 const canonicalCount=row.canonicalCount??row._count.listings;
 const optionCount=row.familyId?counts.get(row.familyId)??0:canonicalCount>0?1:0;
 const summary=summarize(row,priced);
 return {...product,netWeightKg:netWeightKg?.toString()??null,images,imagesTruncated:gallery.length>12,imageUrl:images.length?'/api/v2/catalog/images/'+images[0].id:null,
  optionCount,offersTruncated:canonicalCount>MAX_OFFERS,
  requiresOfferSelection:optionCount>1||summary.offerCount>1,...summary};
}
function checkCursor(cursor?:string){if(cursor!==undefined)uuid(cursor,'cursor');}
const categorySelect={id:true,parentId:true,slug:true,name:true,displayOrder:true,popularOrder:true,attributeDefinitions:{where:{active:true},orderBy:[{displayOrder:'asc'},{key:'asc'}],select:{key:true,label:true,valueType:true,unitLabel:true,choices:true,required:true},take:101},allowedUnits:{where:{active:true,unit:{active:true}},select:{unitCode:true},orderBy:{unitCode:'asc' as const},take:101},image:{select:{id:true,reviewStatus:true,decodeVerifiedAt:true,uploadedBySupplierId:true,proposedProductId:true}}} satisfies Prisma.CategorySelect;
function categoryDTO(row:Prisma.CategoryGetPayload<{select:typeof categorySelect}>){
 const {image,allowedUnits,attributeDefinitions,...rest}=row;const adminCover=image?.reviewStatus==='APPROVED'&&!!image.decodeVerifiedAt&&!image.uploadedBySupplierId&&!image.proposedProductId;return {...rest,attributeDefinitions:attributeDefinitions.slice(0,100),attributeDefinitionsTruncated:attributeDefinitions.length>100,allowedUnitCodes:allowedUnits.slice(0,100).map(x=>x.unitCode),allowedUnitCodesTruncated:allowedUnits.length>100,imageUrl:adminCover?'/api/v2/catalog/images/'+image.id:null};
}
function listingDTO(listing:any) {
 // A strict allowlist: no supplier contacts, private business data, stock, or ORM rows.
 const tiers=(listing.priceTiers||[]).slice(0,12).map((tier:any)=>({
   minQty:tier.minQty.toString(),pricePerUnit:tier.pricePerUnit.toString(),
   effectiveFrom:tier.effectiveFrom.toISOString(),
   effectiveUntil:tier.effectiveUntil?.toISOString()??null,
 }));
 return {
   id:listing.id,productId:listing.productId,supplierId:listing.supplierId,
   supplierName:listing.supplier?.displayName??null,
   sku:listing.sku,unitCode:listing.unitCode,
   packSize:listing.packSize.toString(),minOrderQty:listing.minOrderQty.toString(),
   stepQty:listing.stepQty.toString(),maxOrderQty:listing.maxOrderQty?.toString()??null,
   unitPrice:listing.unitPrice.toString(),mrpPaise:listing.mrpPaise?.toString()??null,
   taxRateBps:listing.taxRateBps,taxInclusive:listing.taxInclusive,
   status:listing.status,active:listing.active,version:listing.version,
   productName:listing.product?.name??null,
   // Approved gallery cover only; a legacy product.imageUrl may point at a
   // revoked/draft/legacy-linked photo and must never be presented as the
   // master photo, including when the caller did not select the gallery.
   imageUrl:listing.product?.gallery?.length
    ?'/api/v2/catalog/images/'+[...listing.product.gallery]
      .sort((a:any,b:any)=>(a.position??0)-(b.position??0))[0].imageId
    :null,
   publishedAt:listing.publishedAt?.toISOString()??null,
   priceTiers:tiers,priceTiersTruncated:(listing.priceTiers||[]).length>12,
 };
}
export {listingDTO};

export async function publicCategories(db:PrismaClient,q?:PageQuery){
 const {limit,cursor}=parsePageQuery(q,'Category',100);
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx);
  const anchorRow=cursor?await tx.category.findFirst({
   where:{AND:[{id:{in:ids}},{id:uuid(cursor,'cursor')}]},
   select:{id:true,displayOrder:true,slug:true}}):null;
  if(cursor&&!anchorRow)throw new ApiError(404,'NOT_FOUND','Category cursor not found.');
  const rows=await tx.category.findMany({where:{id:{in:ids},
   ...(anchorRow?{OR:[{displayOrder:{gt:anchorRow.displayOrder}},
    {displayOrder:anchorRow.displayOrder,slug:{gt:anchorRow.slug}},
    {displayOrder:anchorRow.displayOrder,slug:anchorRow.slug,id:{gt:anchorRow.id}}]}:{})},
   orderBy:[{displayOrder:'asc'},{slug:'asc'},{id:'asc'}],select:categorySelect,take:limit+1});
  return pageResult(rows,limit,categoryDTO);
 });
}
export async function publicCategoryPage(db:PrismaClient,cursor?:string){
 checkCursor(cursor);return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx);
  const rows=await tx.category.findMany({where:{id:{in:ids,...(cursor?{gt:cursor}:{})}},orderBy:{id:'asc'},select:categorySelect,take:51});
  return {items:rows.slice(0,50).map(categoryDTO),nextCursor:rows.length>50?rows[49].id:null};
 });
}
export async function publicBrands(db:PrismaClient,q?:PageQuery){
 const {limit,cursor}=parsePageQuery(q,'Brand',100);
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx);
  const scope={products:{some:visibleProductWhere(ids)}};
  const anchor=cursor?await tx.brand.findFirst({where:{...scope,id:uuid(cursor,'cursor')},
   select:{id:true,name:true}}):null;
  if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Brand cursor not found.');
  const rows=await tx.brand.findMany({where:{...scope,...keysetWhere('name','asc',anchor)},
   select:{id:true,slug:true,name:true},orderBy:[{name:'asc'},{id:'asc'}],take:limit+1});
  return pageResult(rows,limit,x=>x);
 });
}
export async function publicUnits(db:PrismaClient,q?:PageQuery){
 const {limit,cursor}=parsePageQuery(q,'Unit',100);
 const rows=await db.unitOfMeasure.findMany({
  where:{active:true,...(cursor?{code:{gt:cursor}}:{})},
  select:{code:true,name:true,dimension:true,scale:true},orderBy:{code:'asc'},take:limit+1});
 return pageResult(rows,limit,x=>x,x=>x.code);
}
type ProductQuery={categoryId?:string;cursor?:string;search?:string;supplierId?:string;brandId?:string};
export async function publicProducts(db:PrismaClient,params:ProductQuery){
 for(const field of ['supplierId','categoryId','brandId'] as const)if(params[field]!==undefined)uuid(params[field],field);
 checkCursor(params.cursor);
 if(params.search!==undefined&&(params.search.length>80||/[\x00-\x1f\x7f]/.test(params.search)))throw new ApiError(400,'INVALID_SEARCH','Invalid search filter.');
 const search=params.search?.trim();
 const weight=search?.match(/^(?:(.*?)\s+)?(\d{1,10}(?:\.\d{1,3})?)\s*(?:kg|kilograms?)$/i);
 const label=weight?.[1]?.trim();
 // Prisma contains becomes LIKE '%term%': escape LIKE wildcards so a search
 // for "100%" or "a_b" matches literally, never as a pattern.
 const searchable=(term:string)=>{const literal=escapeLike(term);
  return [{name:{contains:literal,mode:'insensitive' as const}},{code:{contains:literal,mode:'insensitive' as const}},{optionLabel:{contains:literal,mode:'insensitive' as const}},{optionKey:{contains:literal,mode:'insensitive' as const}},{brand:{name:{contains:literal,mode:'insensitive' as const}}}];};
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx,params.categoryId);
  const now=new Date();
  // Supplier-scoped discovery requires a full-sellable listing from
  // that supplier (SQL existence before cap/cursor); unscoped
  // browsing still lists visible masters with no offer.
  let pageIds:string[]|null=null;
  if(params.supplierId){
   const like=(term:string)=>'%'+escapeLike(term)+'%';
   const textSql=(term:string)=>Prisma.sql`(p.name ILIKE ${like(term)} ESCAPE '\\'
     OR p.code ILIKE ${like(term)} ESCAPE '\\'
     OR p."optionLabel" ILIKE ${like(term)} ESCAPE '\\'
     OR p."optionKey" ILIKE ${like(term)} ESCAPE '\\'
     OR b.name ILIKE ${like(term)} ESCAPE '\\')`;
   const extra=Prisma.sql`(${params.brandId??null}::uuid IS NULL
      OR p."brandId"=${params.brandId??null}::uuid)
     AND (${params.cursor??null}::uuid IS NULL
      OR p.id>${params.cursor??null}::uuid)
     ${search?Prisma.sql`AND (${textSql(search)}
      ${weight?Prisma.sql`OR (p."netWeightKg"=${new Prisma.Decimal(weight[2])}
       ${label?Prisma.sql`AND ${textSql(label)}`:Prisma.empty})`:Prisma.empty})`
      :Prisma.empty}`;
   pageIds=await sellableProductPageIds(tx,ids,now,extra,26,params.supplierId);
  }
  const products=pageIds
   ?await productsByIds(tx,pageIds,now,params.supplierId)
   :await tx.product.findMany({where:{...visibleProductWhere(ids),
   ...(params.brandId?{brandId:params.brandId}:{}),
   ...(search?{AND:[{OR:[
    ...searchable(search),
    ...(weight?[{netWeightKg:new Prisma.Decimal(weight[2]),...(label?{OR:searchable(label)}:{})}]:[])
   ]}]}:{}),
   ...(params.cursor?{id:{gt:params.cursor}}:{})},
   select:productSelect(now,params.supplierId,[]),orderBy:{id:'asc'},take:26});
  const page=products.slice(0,25) as ProductRow[];
  await hydrateCanonical(tx,page,now,params.supplierId);
  const counts=await optionCounts(tx,page,ids,now);
  return {items:page.map(row=>card(row,counts)),nextCursor:(pageIds?pageIds.length:products.length)>25?page[24].id:null};
 });
}
async function exactProduct(tx:Tx,id:string,ids:string[],now:Date){
 const product=await tx.product.findFirst({where:{...visibleProductWhere(ids),id},select:productSelect(now,undefined,[])});
 if(!product)throw missing();
 const row=product as ProductRow;
 await hydrateCanonical(tx,[row],now);
 return row;
}
export async function publicProductDetail(db:PrismaClient,id:string){
 uuid(id,'productId');return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx),now=new Date(),row=await exactProduct(tx,id,ids,now);
  const counts=await optionCounts(tx,[row],ids,now);
  const definitions=await tx.categoryAttributeDefinition.findMany({where:{categoryId:row.category.id,active:true},orderBy:[{displayOrder:'asc'},{key:'asc'}],select:{key:true,label:true,valueType:true,unitLabel:true,required:true,choices:true},take:101});
  return {...card(row,counts),attributeDefinitions:definitions.slice(0,100),attributeDefinitionsTruncated:definitions.length>100};
 });
}
export async function publicProductOptions(db:PrismaClient,id:string,cursor?:string){
 uuid(id,'productId');checkCursor(cursor);
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx),now=new Date(),row=await exactProduct(tx,id,ids,now);
  const pageIds=await sellableProductPageIds(tx,ids,now,Prisma.sql`
   (${row.familyId??null}::uuid IS NULL AND p.id=${id}::uuid
    OR p."familyId"=${row.familyId??null}::uuid)
   AND (${cursor??null}::uuid IS NULL OR p.id>${cursor??null}::uuid)`,51);
  const rows=await productsByIds(tx,pageIds,now);
  const page=rows.slice(0,50);
  await hydrateCanonical(tx,page,now);
  const counts=await optionCounts(tx,page,ids,now);
  return {items:page.map(x=>card(x,counts)),nextCursor:pageIds.length>50?page[49].id:null};
 });
}
function listingSelect(now:Date){
 return {id:true,productId:true,supplierId:true,supplier:{select:{displayName:true}},sku:true,unitCode:true,packSize:true,minOrderQty:true,
  stepQty:true,maxOrderQty:true,unitPrice:true,mrpPaise:true,taxRateBps:true,taxInclusive:true,status:true,active:true,version:true,publishedAt:true,
  balances:stockSelect,priceTiers:tiersSelect(now)} satisfies Prisma.SupplierListingSelect;
}
export async function publicOfferPage(db:PrismaClient,productId:string,cursor?:string,limit=50){
 uuid(productId,'productId');checkCursor(cursor);
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx),now=new Date();
  if(!ids.length)return {items:[],nextCursor:null};
  // Canonical dedupe in SQL before cap/cursor, ordered by the cursor
  // key itself: duplicates cannot consume the page, and the cursor can
  // neither skip nor repeat a supplier.
  const canonical=await tx.$queryRaw<{id:string}[]>(Prisma.sql`
   SELECT id FROM (
    SELECT DISTINCT ON (l."supplierId") l.id
    FROM "SupplierListing" l
    JOIN "Product" p ON p.id=l."productId" AND p.active
     AND p."categoryId" IN (${Prisma.join(ids.map(id=>Prisma.sql`${id}::uuid`))})
     AND (p."familyId" IS NULL OR EXISTS (SELECT 1 FROM "ProductFamily" f
      WHERE f.id=p."familyId" AND f.active))
    JOIN "Supplier" s ON s.id=l."supplierId"
     AND s.approval='APPROVED' AND s."suspendedAt" IS NULL
    JOIN "UnitOfMeasure" u ON u.code=l."unitCode" AND u.active
    WHERE l."productId"=${productId}::uuid
     AND l.status='APPROVED' AND l.active AND l."deletedAt" IS NULL
     AND l."publishedAt" IS NOT NULL AND l."publishedAt"<=${now}
     AND ${sellableListingSql('l',now)}
    ORDER BY l."supplierId",l."createdAt",l.id
   ) canonical
   WHERE (${cursor??null}::uuid IS NULL OR canonical.id>${cursor??null}::uuid)
   ORDER BY canonical.id LIMIT ${limit+1}`);
  const pageIds=canonical.slice(0,limit).map(r=>r.id);
  const rows=pageIds.length?await tx.supplierListing.findMany({
   where:{id:{in:pageIds}},select:listingSelect(now),
   orderBy:{id:'asc'}}):[];
  return {items:rows.map(row=>({...listingDTO(row),
   unitPrice:null,mrpPaise:null,priceTiers:[],canAdd:false,requiresAddress:true,
   priceStatus:'ADDRESS_REQUIRED',
   stockStatus:stockStatus(row),availabilityScope:'STOCK_ONLY'})),
   nextCursor:canonical.length>limit?pageIds[pageIds.length-1]:null};
 });
}
export async function publicListings(db:PrismaClient,productId:string,q?:PageQuery){
 const {limit,cursor}=parsePageQuery(q,'Offer',100);
 const page=await publicOfferPage(db,productId,cursor,limit);
 return {...page,hasMore:page.nextCursor!==null,truncated:page.nextCursor!==null};
}
/** Similar catalog candidates. Address/schedule eligibility must still be checked. */
export async function publicSimilarProducts(db:PrismaClient,id:string,cursor?:string){
 uuid(id,'productId');checkCursor(cursor);
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx),now=new Date(),row=await exactProduct(tx,id,ids,now);
  const pageIds=await sellableProductPageIds(tx,ids,now,Prisma.sql`
   p."categoryId"=${row.category.id}::uuid AND p.id<>${id}::uuid
   AND (${cursor??null}::uuid IS NULL OR p.id>${cursor??null}::uuid)
   AND (${row.familyId??null}::uuid IS NULL OR p."familyId" IS NULL
    OR p."familyId"<>${row.familyId??null}::uuid)`,26);
  const rows=await productsByIds(tx,pageIds,now);
  const page=rows.slice(0,25);
  await hydrateCanonical(tx,page,now);
  const counts=await optionCounts(tx,page,ids,now);
  return {items:page.map(x=>card(x,counts)),nextCursor:pageIds.length>25?page[24].id:null};
 });
}
export async function publicSuppliers(db:PrismaClient,cursor?:string){
 checkCursor(cursor);
 return serializable(db,async tx=>{
  const ids=await activeCategoryIds(tx),now=new Date();
  // A public supplier must have a full-sellable listing, not merely
  // a weak discovered row.
  const rows=ids.length?await tx.$queryRaw<{id:string;displayName:string}[]>(Prisma.sql`
   SELECT s.id,s."displayName" FROM "Supplier" s
   WHERE s.approval='APPROVED' AND s."suspendedAt" IS NULL
    AND (${cursor??null}::uuid IS NULL OR s.id>${cursor??null}::uuid)
    AND EXISTS(SELECT 1 FROM "SupplierListing" l
     WHERE l."supplierId"=s.id
      AND ${fullSellableListingSql(ids,now)})
   ORDER BY s.id LIMIT 21`):[];
  return {items:rows.slice(0,20),nextCursor:rows.length>20?rows[19].id:null};
 });
}

export type AreaOfferMeta={listingId:string;supplierName:string|null;
 deliveryFeePaise:string|null;minimumPaise:string|null;freeAbovePaise?:string|null};
export type AreaProductSelection={productId:string;offerIds:string[];offerCount:number;supplierCount:number;optionCount:number;offerMeta?:AreaOfferMeta[]};
export type FeaturedSelection=AreaProductSelection&{placementId:string;displayOrder:number};
// Use exactly the area-filtered offers, never the ordinary global catalog price.
export async function areaProductCards(tx:Tx,selection:AreaProductSelection[],now:Date){
 if(!selection.length)return [];
 const rows=await tx.product.findMany({where:{id:{in:selection.map(x=>x.productId)}},select:productSelect(now,undefined,selection.flatMap(x=>x.offerIds))});
 const byId=new Map(rows.map(row=>[row.id,row]));
 return selection.map(s=>{
  const row=byId.get(s.productId);
  if(!row||row.listings.length===0)throw new ApiError(503,'HOME_CATALOG_UNAVAILABLE','Home catalog changed. Retry.');
  const counts=new Map<string,number>();if(row.familyId)counts.set(row.familyId,s.optionCount);
  // Selection ids/counts are canonical in SQL (one offer per
  // supplier+product, deduped before the 101 cap); no JS dedupe here
  // may re-derive offerCount from a capped list.
  const summary=card({...row,canonicalCount:s.offerCount,
   _count:{listings:s.offerCount}},counts,true);
  const meta=new Map((s.offerMeta??[]).map(m=>[m.listingId,m]));
  const offers=row.listings.slice(0,MAX_OFFERS).map(l=>({
   listingId:l.id,supplierId:l.supplierId,
   supplierName:meta.get(l.id)?.supplierName??null,
   deliveryFeePaise:meta.get(l.id)?.deliveryFeePaise??null,
   minimumPaise:meta.get(l.id)?.minimumPaise??null,
   freeAbovePaise:meta.get(l.id)?.freeAbovePaise??null,
   listingVersion:l.version,unitCode:l.unitCode,packSize:l.packSize.toString(),
   minOrderQty:l.minOrderQty.toString(),maxOrderQty:l.maxOrderQty?.toString()??null,stepQty:l.stepQty.toString(),
   unitPrice:comparablePrice(l)?.toString()??null,taxInclusive:l.taxInclusive,taxRateBps:l.taxRateBps,
   priceTiers:listingDTO(l).priceTiers,priceTiersTruncated:listingDTO(l).priceTiersTruncated,
   deliveryMode:'FLAT' as const,stockStatus:'SUFFICIENT' as const
  }));
  return {...summary,availabilityScope:'DELIVERY_AREA' as const,
   offerCount:s.offerCount,
   supplierCount:s.supplierCount,optionCount:s.optionCount,eligibleOffers:offers,offersTruncated:s.offerCount>MAX_OFFERS,
   requiresOfferSelection:s.optionCount>1||s.offerCount>1,
   canAdd:s.optionCount===1&&s.offerCount===1&&offers[0]?.unitPrice!==null,
   storeStatus:'OPEN' as const,serviceability:'SERVICEABLE' as const,eta:null,requiresDeliveryConfirmation:true};
 });
}

export type AddressOfferSelection={listingId:string;supplierName:string|null;
 deliveryFeePaise:string;minimumPaise:string;freeAbovePaise:string|null;areaId:string};
// Address-scoped product offers: eligibility (service area, cheapest flat
// rate, open hours, stock >= minimum, approved listing) is already proven by
// the caller's orderableAddressCtes query; this only shapes the allowlisted
// DTO. unitPrice is the comparable tier price at minOrderQty, identical to
// eligibleOffers on address catalog cards. Strict allowlist: no supplier
// contact phone, legal name, or stock quantity ever leaves here.
export async function addressOfferDTOs(tx:Tx,selection:AddressOfferSelection[],now:Date){
 if(!selection.length)return [];
 const rows=await tx.supplierListing.findMany({where:{id:{in:selection.map(x=>x.listingId)}},select:listingSelect(now)});
 const byId=new Map(rows.map(row=>[row.id,row]));
 // Selection is canonical in SQL before the page cap/cursor.
 return selection.map(s=>{
  const l=byId.get(s.listingId);
  if(!l)throw new ApiError(503,'HOME_CATALOG_UNAVAILABLE','Catalog changed. Retry.');
  const price=comparablePrice(l);
  return {id:l.id,listingId:l.id,productId:l.productId,supplierId:l.supplierId,
   supplierName:s.supplierName,unitPrice:price?.toString()??null,
   mrpPaise:l.mrpPaise?.toString()??null,priceTiers:listingDTO(l).priceTiers,priceTiersTruncated:listingDTO(l).priceTiersTruncated,
   taxRateBps:l.taxRateBps,taxInclusive:l.taxInclusive,
   unitCode:l.unitCode,packSize:l.packSize.toString(),
   minOrderQty:l.minOrderQty.toString(),stepQty:l.stepQty.toString(),
   maxOrderQty:l.maxOrderQty?.toString()??null,
   deliveryFeePaise:s.deliveryFeePaise,minimumPaise:s.minimumPaise,
   freeAbovePaise:s.freeAbovePaise,
   deliveryMode:'FLAT' as const,areaId:s.areaId,
   stockStatus:'SUFFICIENT' as const,storeStatus:'OPEN' as const,
   serviceability:'SERVICEABLE' as const,availabilityScope:'DELIVERY_AREA' as const,
   canAdd:price!==null,eta:null,requiresDeliveryConfirmation:true,
   version:l.version,listingVersion:l.version};
 });
}

export async function featuredProductCards(tx:Tx,selection:FeaturedSelection[],now:Date){
 try{return (await areaProductCards(tx,selection,now)).map((card,i)=>({...card,placementId:selection[i].placementId,displayOrder:selection[i].displayOrder}));}
 catch(e){if(e instanceof ApiError&&e.code==='HOME_CATALOG_UNAVAILABLE')throw new ApiError(503,'FEATURED_UNAVAILABLE','Featured catalog changed. Retry.');throw e;}
}
