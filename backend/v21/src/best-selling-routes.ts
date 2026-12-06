import type {Express,RequestHandler} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {bestSellingFeed} from './best-selling';
import {requireAdminPermission} from './permissions';
export function registerBestSelling(app:Express,db:PrismaClient,auth:RequestHandler){
 app.get('/api/v2/admin/home/best-selling/addresses',auth,async(req,res,next)=>{try{const id=res.locals.principal?.id;if(typeof id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');await requireAdminPermission(db,id,'PROMOTION_MANAGE');const rows=await db.address.findMany({where:{userId:id,deletedAt:null,city:{active:true}},select:{id:true,label:true,locality:true,postalCode:true,city:{select:{name:true}}},orderBy:[{isDefault:'desc'},{id:'asc'}],take:100});res.json({data:rows.map(r=>({id:r.id,label:r.label+' · '+r.locality+' · '+r.city.name+' '+r.postalCode})),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get('/api/v2/admin/home/best-selling',auth,async(req,res,next)=>{try{const id=res.locals.principal?.id;if(typeof id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');await requireAdminPermission(db,id,'PROMOTION_MANAGE');res.json({data:await bestSellingFeed(db,id,req.query.addressId,req.query.areaId,req.query.cursor,50),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get('/api/v2/me/home/best-selling',auth,async(req,res,next)=>{
  try{
   const actor=res.locals.principal?.id;if(typeof actor!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
   const raw=req.query.limit;if(raw!==undefined&&(typeof raw!=='string'||!/^([1-9]|[1-4][0-9]|50)$/.test(raw)))throw new ApiError(400,'INVALID_LIMIT','Limit must be 1–50.');
   res.json({data:await bestSellingFeed(db,actor,req.query.addressId,req.query.areaId,req.query.cursor,raw===undefined?12:Number(raw)),requestId:res.locals.requestId});
  }catch(e){next(e);}
 });
}
