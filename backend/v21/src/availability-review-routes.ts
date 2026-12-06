import type {Express,RequestHandler} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {submitAvailability,listAvailability,reviewAvailability,adminAvailabilityPage} from './availability-review';
export function registerAvailabilityReview(app:Express,db:PrismaClient,auth:RequestHandler){
 const actor=(res:any):string=>{if(typeof res.locals.principal?.id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');return res.locals.principal.id;};
 const page=(x:unknown)=>{if(x===undefined)return 0;if(typeof x!=='string'||!/^\d{1,6}$/.test(x))throw new ApiError(400,'INVALID_PAGE','Invalid page.');return Number(x);};
 const s='/api/v2/suppliers/:supplierId/availability/:kind',a='/api/v2/admin/availability/:kind';
 app.get(s,auth,async(req,res,next)=>{try{res.json({data:await listAvailability(db,actor(res),req.params.kind,req.params.supplierId,page(req.query.page)),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.post(s,auth,async(req,res,next)=>{try{res.status(201).json({data:await submitAvailability(db,actor(res),req.params.supplierId,req.params.kind,req.body,req.get('Idempotency-Key')),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get('/api/v2/admin/availability-review/:kind',auth,async(req,res,next)=>{try{const {status='DRAFT',cursor}=req.query;if(typeof status!=='string'||(cursor!==undefined&&typeof cursor!=='string'))throw new ApiError(400,'INVALID_QUERY','Invalid status or cursor.');res.json({data:await adminAvailabilityPage(db,actor(res),req.params.kind,status,cursor),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get(a,auth,async(req,res,next)=>{try{res.json({data:await listAvailability(db,actor(res),req.params.kind,undefined,page(req.query.page)),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.patch(a+'/:id',auth,async(req,res,next)=>{try{res.json({data:await reviewAvailability(db,actor(res),req.params.kind,req.params.id,req.body),requestId:res.locals.requestId});}catch(e){next(e);}});
}
