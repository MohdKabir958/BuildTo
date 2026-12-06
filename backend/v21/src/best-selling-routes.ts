import type {Express,RequestHandler} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {bestSellingFeed} from './best-selling';
export function registerBestSelling(app:Express,db:PrismaClient,auth:RequestHandler){
 app.get('/api/v2/me/home/best-selling',auth,async(req,res,next)=>{
  try{
   const actor=res.locals.principal?.id;if(typeof actor!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
   const raw=req.query.limit;if(raw!==undefined&&(typeof raw!=='string'||!/^([1-9]|[1-4][0-9]|50)$/.test(raw)))throw new ApiError(400,'INVALID_LIMIT','Limit must be 1–50.');
   res.json({data:await bestSellingFeed(db,actor,req.query.addressId,req.query.areaId,req.query.cursor,raw===undefined?12:Number(raw)),requestId:res.locals.requestId});
  }catch(e){next(e);}
 });
}
