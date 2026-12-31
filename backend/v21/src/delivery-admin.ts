import {serializable} from './transaction';
import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {requireAdminPermission,requireSupplierPermission} from './permissions';
import {parsePageQuery,pageResult,keysetWhere,type PageQuery} from './pagination';
import {record,requiredString,uuid,integer,boolean,cityCode,stateCode,pins,
 centerCoordinates,radiusKm,assertAreaShape,minimumPaise,feePaise} from './delivery-validation';

type Tx=Prisma.TransactionClient;
const serial=serializable;
async function admin(tx:Tx,userId:string) {
 await tx.$queryRaw(Prisma.sql`SELECT "userId" FROM "AdminMembership" WHERE "userId"=${userId}::uuid FOR SHARE`);
 return requireAdminPermission(tx,userId,'SERVICE_AREA_MANAGE');
}
async function supplierManager(tx:Tx,userId:string,supplierId:string) {
 await tx.$queryRaw(Prisma.sql`SELECT "supplierId" FROM "SupplierMember" WHERE "supplierId"=${supplierId}::uuid AND "userId"=${userId}::uuid FOR SHARE`);
 await tx.$queryRaw(Prisma.sql`SELECT id FROM "Supplier" WHERE id=${supplierId}::uuid FOR SHARE`);
 return requireSupplierPermission(tx,userId,supplierId,'DELIVERY_MANAGE');
}
async function logAudit(tx:Tx,userId:string,entityType:string,entityId:string,action:string,actorRole:string) {
 await tx.auditEvent.create({data:{actorUserId:userId,actorRole,action,entityType,entityId}});
}
export async function listCities(db:PrismaClient,q?:PageQuery) {
 const {limit,cursor}=parsePageQuery(q,'City',100);
 const anchor=cursor?await db.city.findFirst({where:{active:true,id:uuid(cursor,'cursor')},
  select:{id:true,name:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','City cursor not found.');
 const rows=await db.city.findMany({where:{active:true,...keysetWhere('name','asc',anchor)},
  select:{id:true,code:true,name:true,stateCode:true,countryCode:true},
  orderBy:[{name:'asc'},{id:'asc'}],take:limit+1});
 return pageResult(rows,limit,x=>x);
}
export async function listAreas(db:PrismaClient,cityId:string,q?:PageQuery) {
 uuid(cityId,'cityId');
 const {limit,cursor}=parsePageQuery(q,'Delivery area',100);
 const scope={cityId,active:true,city:{active:true}};
 const anchor=cursor?await db.serviceArea.findFirst({where:{...scope,id:uuid(cursor,'cursor')},
  select:{id:true,name:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','Area cursor not found.');
 const rows=await db.serviceArea.findMany({
  where:{...scope,...keysetWhere('name','asc',anchor)},
  select:{id:true,cityId:true,name:true,postalCodes:true,centerLat:true,centerLng:true,radiusKm:true},
  orderBy:[{name:'asc'},{id:'asc'}],take:limit+1});
 return pageResult(rows,limit,x=>({...x,
  centerLat:x.centerLat?.toString()??null,centerLng:x.centerLng?.toString()??null,
  radiusKm:x.radiusKm?.toString()??null}));
}
export async function createCity(db:PrismaClient,userId:string,input:unknown) {
 const o=record(input,['code','name','stateCode']);
 const data={code:cityCode(o.code),name:requiredString(o.name,'name',120),
  stateCode:stateCode(o.stateCode),countryCode:'IN',active:false};
 return serial(db,async tx=>{
  const access=await admin(tx,userId);
  const row=await tx.city.create({data,select:{id:true,code:true,name:true,stateCode:true,active:true}});
  await logAudit(tx,userId,'City',row.id,'CITY_CREATED','ADMIN_'+access.role);
  return row;
 });
}
export async function setCityActive(db:PrismaClient,userId:string,cityId:string,input:unknown) {
 uuid(cityId,'cityId');
 const o=record(input,['active']);
 const active=boolean(o.active,'active');
 return serial(db,async tx=>{
  const access=await admin(tx,userId);
  if(!await tx.city.findUnique({where:{id:cityId}}))throw new ApiError(404,'NOT_FOUND','City not found.');
  if(!active && (await tx.serviceArea.count({where:{cityId,active:true}}))>0)
   throw new ApiError(409,'CITY_HAS_ACTIVE_AREAS','Deactivate delivery areas first.');
  const row=await tx.city.update({where:{id:cityId},data:{active},
    select:{id:true,code:true,name:true,active:true}});
  await logAudit(tx,userId,'City',cityId,'CITY_STATUS_CHANGED','ADMIN_'+access.role);
  return row;
 });
}
export async function createArea(db:PrismaClient,userId:string,input:unknown) {
 const o=record(input,['cityId','name','postalCodes','centerLat','centerLng','radiusKm']);
 const point=centerCoordinates(o.centerLat,o.centerLng);
 const data={
  cityId:uuid(o.cityId,'cityId'),name:requiredString(o.name,'name',150),
  postalCodes:pins(o.postalCodes),
  centerLat:point.centerLat??null,centerLng:point.centerLng??null,
  radiusKm:o.radiusKm===undefined?null:radiusKm(o.radiusKm),
  active:false,
 };
 assertAreaShape(data);
 return serial(db,async tx=>{
  const access=await admin(tx,userId);
  const city=await tx.city.findUnique({where:{id:data.cityId},select:{active:true}});
  if(!city?.active)throw new ApiError(422,'CITY_INACTIVE','Choose an active city.');
  const row=await tx.serviceArea.create({data,select:{id:true,cityId:true,name:true,postalCodes:true,active:true}});
  await logAudit(tx,userId,'ServiceArea',row.id,'DELIVERY_AREA_CREATED','ADMIN_'+access.role);
  return row;
 });
}
export async function updateArea(db:PrismaClient,userId:string,areaId:string,input:unknown) {
 uuid(areaId,'areaId');
 const o=record(input,['name','postalCodes','centerLat','centerLng','radiusKm','active']);
 if(!Object.keys(o).length)throw new ApiError(400,'EMPTY_PATCH','Provide fields to change.');
 if((o.centerLat===undefined)!==(o.centerLng===undefined))
   throw new ApiError(400,'COORDINATE_PAIR_REQUIRED','Supply both center coordinates.');
 const point=o.centerLat!==undefined?centerCoordinates(o.centerLat,o.centerLng):{};
 return serial(db,async tx=>{
  const access=await admin(tx,userId);
  const old=await tx.serviceArea.findUnique({
   where:{id:areaId},select:{id:true,cityId:true,active:true,name:true,postalCodes:true,
    centerLat:true,centerLng:true,radiusKm:true,city:{select:{active:true}}},
  });
  if(!old)throw new ApiError(404,'NOT_FOUND','Area not found.');
  const active=o.active!==undefined?boolean(o.active,'active'):old.active;
  if(active&&!old.city.active)throw new ApiError(409,'CITY_INACTIVE','City must be active.');
  const changingShape=['postalCodes','centerLat','centerLng','radiusKm'].some(k=>o[k]!==undefined);
  if(old.active&&active&&changingShape)
   throw new ApiError(409,'DEACTIVATE_AREA_FIRST','Deactivate the area before changing coverage.');
  const data={
   name:o.name===undefined?old.name:requiredString(o.name,'name',150),
   postalCodes:o.postalCodes===undefined?old.postalCodes:pins(o.postalCodes),
   centerLat:point.centerLat===undefined?old.centerLat:point.centerLat,
   centerLng:point.centerLng===undefined?old.centerLng:point.centerLng,
   radiusKm:o.radiusKm===undefined?old.radiusKm:radiusKm(o.radiusKm),
   active,
  };
  assertAreaShape(data);
  const row=await tx.serviceArea.update({where:{id:areaId},data,
   select:{id:true,cityId:true,name:true,postalCodes:true,active:true}});
  await logAudit(tx,userId,'ServiceArea',areaId,'DELIVERY_AREA_UPDATED','ADMIN_'+access.role);
  return row;
 });
}
export async function configureSupplierArea(db:PrismaClient,userId:string,supplierId:string,areaId:string,input:unknown) {
 uuid(supplierId,'supplierId');uuid(areaId,'areaId');
 const o=record(input,['active','minimumPaise']);
 const active=boolean(o.active,'active');
 const min=o.minimumPaise===undefined?0n:minimumPaise(o.minimumPaise);
 return serial(db,async tx=>{
  const access=await supplierManager(tx,userId,supplierId);
  const area=await tx.serviceArea.findUnique({where:{id:areaId},select:{active:true,city:{select:{active:true}}}});
  if(!area||!area.active||!area.city.active)
   throw new ApiError(422,'AREA_UNAVAILABLE','Only approved active delivery areas can be selected.');
  const row=await tx.supplierServiceArea.upsert({
    where:{supplierId_areaId:{supplierId,areaId}},
    create:{supplierId,areaId,active,minimumPaise:min},
    update:{active,minimumPaise:min},
    select:{supplierId:true,areaId:true,active:true,minimumPaise:true},
  });
  await logAudit(tx,userId,'SupplierServiceArea',areaId,'SUPPLIER_AREA_CONFIGURED','SUPPLIER_'+access.role);
  return {...row,minimumPaise:row.minimumPaise.toString()};
 });
}
export async function configureFlatDeliveryFee(db:PrismaClient,userId:string,supplierId:string,areaId:string,input:unknown) {
 uuid(supplierId,'supplierId');uuid(areaId,'areaId');
 const o=record(input,['baseFeePaise','handlingFeePaise','freeAbovePaise']);
 const base=feePaise(o.baseFeePaise,'baseFeePaise');
 const handling=feePaise(o.handlingFeePaise,'handlingFeePaise');
 const freeAbove=o.freeAbovePaise===undefined||o.freeAbovePaise===null?null:minimumPaise(o.freeAbovePaise);
 if(base+handling>100000000000n)throw new ApiError(400,'AMOUNT_TOO_LARGE','Total delivery fee is too high.');
 return serial(db,async tx=>{
  const access=await supplierManager(tx,userId,supplierId);
  // Lock the association: concurrent reconfiguration cannot publish two live rates.
  await tx.$queryRaw(Prisma.sql`SELECT "supplierId" FROM "SupplierServiceArea"
   WHERE "supplierId"=${supplierId}::uuid AND "areaId"=${areaId}::uuid FOR UPDATE`);
  const association=await tx.supplierServiceArea.findUnique({
    where:{supplierId_areaId:{supplierId,areaId}},
    select:{active:true,area:{select:{active:true,city:{select:{active:true}}}}},
  });
  if(!association?.active||!association.area.active||!association.area.city.active)
   throw new ApiError(409,'COVERAGE_NOT_ACTIVE','Enable supplier coverage before configuring the delivery fee.');
  const current=await tx.supplierDeliveryRate.findMany({
    where:{supplierId,areaId,active:true,effectiveTo:null},
    select:{id:true,supplierId:true,areaId:true,active:true,baseFeePaise:true,
      handlingFeePaise:true,freeAbovePaise:true,effectiveFrom:true,
      perKmPaise:true,perTonneKmPaise:true,perCubicMetreKmPaise:true,
      vehicleClass:true,weightCapacityKg:true,volumeCapacityM3:true},
    take:3,
  });
  if(current.length===1) {
    const old=current[0];
    const brackets=await tx.supplierFreightBracket.count({where:{deliveryRateId:old.id,active:true}});
    if(!brackets&&old.baseFeePaise===base&&old.handlingFeePaise===handling&&
       old.freeAbovePaise===freeAbove&&old.perKmPaise===0n&&
       old.perTonneKmPaise===0n&&old.perCubicMetreKmPaise===0n&&
       old.vehicleClass===null&&old.weightCapacityKg===null&&
       old.volumeCapacityM3===null){
      // PUT is repeatable: a retry of the same settings does not create a new rate row.
      return {id:old.id,supplierId,areaId,active:true,
        baseFeePaise:base.toString(),handlingFeePaise:handling.toString(),
        freeAbovePaise:freeAbove?.toString()??null,effectiveFrom:old.effectiveFrom};
    }
  }
  const now=new Date();
  await tx.$executeRaw(Prisma.sql`
    UPDATE "SupplierDeliveryRate"
       SET active=false,
           "effectiveTo"=GREATEST(NOW(), "effectiveFrom"+INTERVAL '1 millisecond')
     WHERE "supplierId"=${supplierId}::uuid AND "areaId"=${areaId}::uuid AND active=true
  `);
  const row=await tx.supplierDeliveryRate.create({data:{
    supplierId,areaId,active:true,baseFeePaise:base,handlingFeePaise:handling,
    freeAbovePaise:freeAbove,perKmPaise:0n,perTonneKmPaise:0n,perCubicMetreKmPaise:0n,
    effectiveFrom:now,
  },select:{id:true,supplierId:true,areaId:true,active:true,baseFeePaise:true,
    handlingFeePaise:true,freeAbovePaise:true,effectiveFrom:true}});
  await logAudit(tx,userId,'SupplierDeliveryRate',row.id,'DELIVERY_FLAT_RATE_CONFIGURED','SUPPLIER_'+access.role);
  return {...row,baseFeePaise:row.baseFeePaise.toString(),handlingFeePaise:row.handlingFeePaise.toString(),
    freeAbovePaise:row.freeAbovePaise?.toString()??null};
 });
}
export async function listSupplierCoverage(db:PrismaClient,userId:string,supplierId:string,q?:PageQuery) {
 uuid(supplierId,'supplierId');
 await requireSupplierPermission(db,userId,supplierId,'SUPPLIER_READ');
 const {limit,cursor}=parsePageQuery(q,'Supplier coverage',100);
 if(cursor){
  uuid(cursor,'cursor');
  // Anchor-check inside this supplier's scope, like every other Batch 8
  // cursor: a foreign/bogus cursor fails closed instead of silently
  // returning a partial page that looks complete.
  const anchor=await db.supplierServiceArea.findFirst({
   where:{supplierId,areaId:cursor},select:{areaId:true}});
  if(!anchor)throw new ApiError(404,'NOT_FOUND','Supplier coverage cursor not found.');
 }
 const areaRows=await db.supplierServiceArea.findMany({
  where:{supplierId,...(cursor?{areaId:{gt:cursor}}:{})},
  select:{areaId:true,active:true,minimumPaise:true,area:{select:{name:true,cityId:true,active:true}}},
  orderBy:{areaId:'asc'},take:limit+1});
 const areas=areaRows.slice(0,limit),hasMore=areaRows.length>limit;
 const now=new Date();
 const rateRows=await db.supplierDeliveryRate.findMany({
  // Only rates effective right now (PR 143): future-dated or already-ended
  // active rows must not be shown as the supplier's live coverage fee.
  where:{supplierId,active:true,effectiveFrom:{lte:now},
   OR:[{effectiveTo:null},{effectiveTo:{gt:now}}],
   areaId:{in:areas.map(x=>x.areaId)}},
  select:{id:true,areaId:true,baseFeePaise:true,handlingFeePaise:true,freeAbovePaise:true,perKmPaise:true,perTonneKmPaise:true,perCubicMetreKmPaise:true,weightCapacityKg:true,volumeCapacityM3:true,vehicleClass:true,freightBrackets:{where:{active:true},select:{id:true},take:2}},
  orderBy:{id:'asc'}}); // complete rates for the page's areas
 // Complete for the areas on this page (areas themselves paginate by
 // cursor): no 1000-rate disclosure cap. ratesTruncated stays in the
 // DTO for compatibility and is always false.
 const rates=rateRows;
 const page={items:areas.map(x=>({
  areaId:x.areaId,areaName:x.area.name,cityId:x.area.cityId,
  active:x.active&&x.area.active,minimumPaise:x.minimumPaise.toString(),
  rates:rates.filter(r=>r.areaId===x.areaId).map(r=>({
   id:r.id,baseFeePaise:r.baseFeePaise.toString(),
   quoteRequired:r.vehicleClass!==null||r.perKmPaise>0n||r.perTonneKmPaise>0n||r.perCubicMetreKmPaise>0n||r.weightCapacityKg!==null||r.volumeCapacityM3!==null||r.freightBrackets.length>0,
   vehicleClass:r.vehicleClass,perKmPaise:r.perKmPaise.toString(),perTonneKmPaise:r.perTonneKmPaise.toString(),perCubicMetreKmPaise:r.perCubicMetreKmPaise.toString(),
   weightCapacityKg:r.weightCapacityKg?.toString()??null,volumeCapacityM3:r.volumeCapacityM3?.toString()??null,
   handlingFeePaise:r.handlingFeePaise.toString(),
   freeAbovePaise:r.freeAbovePaise?.toString()??null,
  })),
 })),
  nextCursor:hasMore&&areas.length?areas[areas.length-1].areaId:null,
  hasMore,truncated:hasMore,ratesTruncated:false};
 return page;
}
