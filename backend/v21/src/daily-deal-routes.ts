import type {Express,RequestHandler,Response} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {createDailyDeal,reviewDailyDeal,listDailyDeals,dailyDealFeed} from './daily-deals';
function actor(res:Response):string{
 if(typeof res.locals.principal?.id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
 return res.locals.principal.id;
}
function limit(x:unknown,fallback:number){
 if(x===undefined)return fallback;
 if(typeof x!=='string'||!/^([1-9]|[1-4][0-9]|50)$/.test(x))throw new ApiError(400,'INVALID_LIMIT','Limit must be 1–50.');
 return Number(x);
}
export function registerDailyDeals(app:Express,db:PrismaClient,auth:RequestHandler){
 const path='/api/v2/admin/home/deals';
 app.get(path,auth,async(req,res,next)=>{try{res.json({data:await listDailyDeals(db,actor(res),req.query.cursor,limit(req.query.limit,50),req.query.status),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.post(path,auth,async(req,res,next)=>{try{res.status(201).json({data:await createDailyDeal(db,actor(res),req.body),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.patch(path+'/:id',auth,async(req,res,next)=>{try{res.json({data:await reviewDailyDeal(db,actor(res),req.params.id,req.body),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get('/api/v2/me/home/deals',auth,async(req,res,next)=>{try{res.json({data:await dailyDealFeed(db,actor(res),req.query.addressId,req.query.areaId,req.query.cursor,limit(req.query.limit,12)),requestId:res.locals.requestId});}catch(e){next(e);}});
}
