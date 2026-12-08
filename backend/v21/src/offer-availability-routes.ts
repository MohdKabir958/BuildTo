import type {Express,RequestHandler} from 'express';
import type {PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {offerAvailability} from './offer-availability';
export function registerOfferAvailability(app:Express,db:PrismaClient,auth:RequestHandler){
 app.get('/api/v2/me/offers/:listingId/availability',auth,async(req,res,next)=>{
  try{
   const id=res.locals.principal?.id;
   if(typeof id!=='string')throw new ApiError(401,'INVALID_SESSION','Sign in required.');
   if(typeof req.query.addressId!=='string'||typeof req.query.quantity!=='string')
    throw new ApiError(400,'INVALID_QUERY','Address and exact quantity are required.');
   if(req.query.areaId!==undefined&&typeof req.query.areaId!=='string')throw new ApiError(400,'INVALID_QUERY','Choose one delivery area.');
   res.json({data:await offerAvailability(db,id,req.params.listingId,req.query.addressId,req.query.quantity,req.query.areaId),requestId:res.locals.requestId});
  }catch(e){next(e);}
 });
}
