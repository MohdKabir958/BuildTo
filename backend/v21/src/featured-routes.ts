import type {Express,RequestHandler,Response} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {createFeatured,updateFeatured,listFeatured,featuredFeed,merchandisingChoices} from './featured';
function actor(res:Response):string{
 if(typeof res.locals.principal?.id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
 return res.locals.principal.id;
}
function limit(x:unknown,fallback:number){
 if(x===undefined)return fallback;
 if(typeof x!=='string'||!/^[1-9][0-9]?$/.test(x)||Number(x)>50)throw new ApiError(400,'INVALID_LIMIT','Limit must be 1–50.');
 return Number(x);
}
export function registerFeatured(app:Express,db:PrismaClient,auth:RequestHandler){
 const admin='/api/v2/admin/home/featured';
 app.get('/api/v2/admin/home/choices/:kind',auth,async(req,res,next)=>{try{const search=req.query.search??'';if(typeof search!=='string')throw new ApiError(400,'INVALID_QUERY','Invalid search.');res.json({data:await merchandisingChoices(db,actor(res),req.params.kind,search,req.query.cursor),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get(admin,auth,async(req,res,next)=>{try{res.json({data:await listFeatured(db,actor(res),req.query.cursor,limit(req.query.limit,50)),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.post(admin,auth,async(req,res,next)=>{try{res.status(201).json({data:await createFeatured(db,actor(res),req.body),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.patch(admin+'/:id',auth,async(req,res,next)=>{try{res.json({data:await updateFeatured(db,actor(res),req.params.id,req.body),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get('/api/v2/me/home/featured',auth,async(req,res,next)=>{try{res.json({data:await featuredFeed(db,actor(res),req.query.areaId,req.query.addressId,req.query.cursor,limit(req.query.limit,12)),requestId:res.locals.requestId});}catch(e){next(e);}});
}
