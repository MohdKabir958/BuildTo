import type {Express,Request,Response,RequestHandler} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import type {RateLimiter} from './rateLimit';
import {ApiError} from './errors';
import {submitSuggestion,customerSuggestions,getCustomerSuggestion,adminSuggestions,getAdminSuggestion,reviewSuggestion,supplierSuggestions,getSupplierSuggestion,sourcingChoices,submitSupplierSuggestion} from './sourcing-service';
function actor(res:Response){
 const id=res.locals.principal?.id;
 if(typeof id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
 return id;
}
function q(value:unknown,name:string){
 if(value===undefined)return undefined;
 if(typeof value!=='string'||!value)throw new ApiError(400,'INVALID_QUERY','Invalid '+name+'.');
 return value;
}
const listQuery=(req:Request)=>({cursor:q(req.query.cursor,'cursor'),status:q(req.query.status,'status')});
const result=(fn:(req:Request,res:Response)=>Promise<unknown>):RequestHandler=>async(req,res,next)=>{
 try{res.json({data:await fn(req,res),requestId:res.locals.requestId});}catch(e){next(e);}
};
export function registerSourcing(app:Express,db:PrismaClient,auth:RequestHandler,limiter:RateLimiter){
 const c='/api/v2/me/product-suggestions',a='/api/v2/admin/catalog/sourcing',s='/api/v2/suppliers/:supplierId/sourcing';
 app.post(c,auth,async(req,res,next)=>{
  try{
   const userId=actor(res),key=req.header('Idempotency-Key');
   if(!key)throw new ApiError(428,'IDEMPOTENCY_REQUIRED','Idempotency-Key required.');
   const rate=await limiter.check('sourcing-submit:'+userId,10,60);
   res.setHeader('X-RateLimit-Remaining',String(rate.remaining));
   const x=await submitSuggestion(db,userId,key,req.body);
   res.status(x.replayed?200:201).json({data:x.value,replayed:x.replayed,requestId:res.locals.requestId});
  }catch(e){next(e);}
 });
 app.get(c,auth,result((req,res)=>customerSuggestions(db,actor(res),listQuery(req))));
 app.get(c+'/:id',auth,result((req,res)=>getCustomerSuggestion(db,actor(res),req.params.id,req.query.historyCursor)));
 app.get(a,auth,result((req,res)=>adminSuggestions(db,actor(res),listQuery(req))));
 app.get(a+'/choices/:kind',auth,result((req,res)=>sourcingChoices(db,actor(res),req.params.kind,q(req.query.search,'search')??'',req.query.cursor)));
 app.get(a+'/:id',auth,result((req,res)=>getAdminSuggestion(db,actor(res),req.params.id,req.query.historyCursor)));
 app.patch(a+'/:id',auth,result((req,res)=>reviewSuggestion(db,actor(res),req.params.id,req.body)));
 app.post(s,auth,async(req,res,next)=>{
  try{
   const userId=actor(res),key=req.header('Idempotency-Key');
   if(!key)throw new ApiError(428,'IDEMPOTENCY_REQUIRED','Idempotency-Key required.');
   const rate=await limiter.check('sourcing-submit:'+userId,10,60);
   res.setHeader('X-RateLimit-Remaining',String(rate.remaining));
   const x=await submitSupplierSuggestion(db,userId,req.params.supplierId,key,req.body);
   res.status(x.replayed?200:201).json({data:x.value,replayed:x.replayed,requestId:res.locals.requestId});
  }catch(e){next(e);}
 });
 app.get(s,auth,result((req,res)=>supplierSuggestions(db,actor(res),req.params.supplierId,q(req.query.cursor,'cursor'))));
 app.get(s+'/:id',auth,result((req,res)=>getSupplierSuggestion(db,actor(res),req.params.supplierId,req.params.id)));
}
