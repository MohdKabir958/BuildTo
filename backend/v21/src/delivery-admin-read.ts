import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {requireAdminPermission,isUuid} from './permissions';
import {parsePageQuery,pageResult,keysetWhere,type PageQuery} from './pagination';

export async function adminCities(db:PrismaClient,actor:string,q?:PageQuery) {
 await requireAdminPermission(db,actor,'SERVICE_AREA_MANAGE');
 const {limit,cursor}=parsePageQuery(q,'City',100);
 const anchor=cursor?await db.city.findFirst({where:{id:isUuid(cursor)?cursor:''},
  select:{id:true,name:true}}):null;
 if(cursor&&!anchor)throw new ApiError(404,'NOT_FOUND','City cursor not found.');
 const rows=await db.city.findMany({where:keysetWhere('name','asc',anchor),
  select:{id:true,code:true,name:true,stateCode:true,countryCode:true,active:true},
  orderBy:[{name:'asc'},{id:'asc'}],take:limit+1});
 return pageResult(rows,limit,x=>x);
}
export async function adminAreas(db:PrismaClient,actor:string,cityId:string,q?:PageQuery) {
 await requireAdminPermission(db,actor,'SERVICE_AREA_MANAGE');
 if(!isUuid(cityId))throw new ApiError(400,'INVALID_CITY','Invalid city.');
 if(!await db.city.findUnique({where:{id:cityId},select:{id:true}}))
  throw new ApiError(404,'NOT_FOUND','Delivery city not found.');
 const {limit,cursor}=parsePageQuery(q,'Delivery area',100);
 if(cursor&&!isUuid(cursor))throw new ApiError(400,'INVALID_CURSOR','Invalid area cursor.');
 const rows=await db.serviceArea.findMany({where:{cityId,...(cursor?{id:{gt:cursor}}:{})},
  select:{id:true,cityId:true,name:true,postalCodes:true,centerLat:true,centerLng:true,radiusKm:true,active:true},
  orderBy:{id:'asc'},take:limit+1});
 return pageResult(rows,limit,x=>({...x,
  centerLat:x.centerLat?.toString()??null,centerLng:x.centerLng?.toString()??null,
  radiusKm:x.radiusKm?.toString()??null}));
}
