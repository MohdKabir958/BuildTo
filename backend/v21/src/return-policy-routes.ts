import type {Express,RequestHandler,Response} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {createReturnPolicy,listReturnPolicies,reviewReturnPolicy,publicReturnPolicy,returnPolicyChoices} from './return-policy';
function actor(res:Response):string{
 if(typeof res.locals.principal?.id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
 return res.locals.principal.id;
}
function page(x:unknown):number{
 if(x===undefined)return 0;if(typeof x!=='string'||!/^\d{1,6}$/.test(x))throw new ApiError(400,'INVALID_PAGE','Invalid page.');return Number(x);
}
export function registerPublicReturnPolicy(app:Express,db:PrismaClient){
 app.get('/api/v2/catalog/listings/:listingId/return-policy',async(req,res,next)=>{try{res.json({data:await publicReturnPolicy(db,req.params.listingId),requestId:res.locals.requestId});}catch(e){next(e);}});
}
export function registerAdminReturnPolicies(app:Express,db:PrismaClient,auth:RequestHandler){
 const path='/api/v2/admin/return-policies';
 app.get(path+'/choices/:kind',auth,async(req,res,next)=>{try{const search=req.query.search??'';if(typeof search!=='string')throw new ApiError(400,'INVALID_QUERY','Invalid search.');res.json({data:await returnPolicyChoices(db,actor(res),req.params.kind,search,req.query.cursor),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.get(path,auth,async(req,res,next)=>{try{
  const status=req.query.status;if(status!==undefined&&typeof status!=='string')throw new ApiError(400,'INVALID_RETURN_POLICY','Invalid review status.');
  res.json({data:await listReturnPolicies(db,actor(res),page(req.query.page),status),requestId:res.locals.requestId});
 }catch(e){next(e);}});
 app.post(path,auth,async(req,res,next)=>{try{res.status(201).json({data:await createReturnPolicy(db,actor(res),req.body),requestId:res.locals.requestId});}catch(e){next(e);}});
 app.patch(path+'/:id',auth,async(req,res,next)=>{try{res.json({data:await reviewReturnPolicy(db,actor(res),req.params.id,req.body),requestId:res.locals.requestId});}catch(e){next(e);}});
}
