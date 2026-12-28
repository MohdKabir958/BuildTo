import type {Express,Response,RequestHandler} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {getMarketplaceSettings,setMarketplaceSettings,publicSupportContact} from './marketplace-settings';
const actor=(res:Response):string=>{
 const id=(res.locals.principal as {id?:unknown}|undefined)?.id;
 if(typeof id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
 return id;
};
export function registerMarketplaceSettings(app:Express,db:PrismaClient,auth:RequestHandler){
 const url='/api/v2/admin/marketplace-settings';
 app.get(url,auth,async(_req,res,next)=>{
  try{res.json({data:await getMarketplaceSettings(db,actor(res)),requestId:res.locals.requestId});}
  catch(e){next(e);}
 });
 app.put(url,auth,async(req,res,next)=>{
  try{res.json({data:await setMarketplaceSettings(db,actor(res),req.body),requestId:res.locals.requestId});}
  catch(e){next(e);}
 });
}

/** Public support contact: only the admin-configured phone/WhatsApp, or null
 * when unconfigured. Invalid stored settings fail closed (503), never a
 * hard-coded fallback number. */
export function registerPublicSupportContact(app:Express,db:PrismaClient){
 app.get('/api/v2/support/contact',async(_req,res,next)=>{
  try{res.json({data:await publicSupportContact(db),requestId:res.locals.requestId});}
  catch(e){next(e);}
 });
}
