import {Prisma,PrismaClient,type CheckoutDeliveryConfirmation} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {record,uuid} from './catalog-validation';
import {requireSupplierPermission} from './permissions';
import {serializable} from './transaction';
import {evaluateOfferAvailability} from './offer-availability';
import {publishOutbox} from './outbox';
import type {PricedCheckout} from './checkout-pricing';
type Tx=Prisma.TransactionClient;
const missing=()=>new ApiError(404,'NOT_FOUND','Checkout delivery request not found.');
const conflict=(message:string)=>new ApiError(409,'DELIVERY_CONFIRMATION_REQUIRED',message);
export function confirmationDTO(c:CheckoutDeliveryConfirmation){
 return {id:c.id,supplierId:c.supplierId,confirmedAt:c.confirmedAt.toISOString(),deliveryFrom:c.deliveryFrom.toISOString(),deliveryUntil:c.deliveryUntil.toISOString(),revokedAt:c.revokedAt?.toISOString()??null};
}
function date(x:unknown){
 if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(x))throw new ApiError(400,'INVALID_DELIVERY_WINDOW','Use UTC ISO timestamps.');
 const d=new Date(x);if(!Number.isFinite(d.getTime())||d.toISOString()!==(x.includes('.')?x:x.replace(/Z$/,'.000Z')))throw new ApiError(400,'INVALID_DELIVERY_WINDOW','Invalid delivery window.');
 return d;
}
async function permission(tx:Tx,userId:string,supplierId:string){
 uuid(supplierId,'supplierId');
 await tx.$queryRaw`SELECT "userId" FROM "SupplierMember" WHERE "supplierId"=${supplierId}::uuid AND "userId"=${userId}::uuid FOR SHARE`;
 return requireSupplierPermission(tx,userId,supplierId,'DELIVERY_MANAGE');
}
function scope(snapshot:unknown,supplierId:string){
 const p=snapshot as PricedCheckout;
 if(!p||typeof p!=='object'||Array.isArray(p)||
    (p.deliveryConfirmationRequired!==true&&p.deliveryConfirmationRequired!==false)||
    !Array.isArray(p.items)||!Array.isArray(p.suppliers)||
    !p.addressSnapshot||typeof p.addressSnapshot!=='object'||Array.isArray(p.addressSnapshot))
  throw new ApiError(409,'CHECKOUT_SNAPSHOT_INVALID','Checkout snapshot is invalid. Request a new quote. / Checkout jaankari kharab hai. Naya quote mangayein.');
 if(p.deliveryConfirmationRequired!==true)return null;
 const supplier=p.suppliers.find(x=>x.supplierId===supplierId),items=p.items.filter(x=>x.supplierId===supplierId);
 return supplier&&items.length?{supplier,items,location:{city:p.addressSnapshot.city??null,locality:p.addressSnapshot.locality??null,postalCode:p.addressSnapshot.postalCode??null}}:null;
}
async function lockedQuote(tx:Tx,quoteId:string,supplierId:string){
 uuid(quoteId,'quoteId');await tx.$queryRaw`SELECT id FROM "CheckoutQuote" WHERE id=${quoteId}::uuid FOR UPDATE`;
 const q=await tx.checkoutQuote.findUnique({where:{id:quoteId}});
 const scoped=q?scope(q.quoteSnapshot,supplierId):null;
 if(!q||!scoped)throw missing();
 if(q.status!=='OPEN'||q.expiresAt<=new Date())throw conflict('Checkout has expired. Request a new quote.');
 return {q,scoped};
}
export async function listDeliveryRequests(db:PrismaClient,userId:string,supplierId:string,cursor:unknown){
 const after=cursor===undefined?null:uuid(cursor,'cursor');
 return serializable(db,async tx=>{
  await permission(tx,userId,supplierId);
  const rows=await tx.$queryRaw<{id:string}[]>`SELECT id FROM "CheckoutQuote" WHERE status='OPEN' AND "expiresAt">now() AND "quoteSnapshot"->>'deliveryConfirmationRequired'='true' AND "quoteSnapshot"->'suppliers' @> jsonb_build_array(jsonb_build_object('supplierId',${supplierId}::text)) AND (${after}::uuid IS NULL OR id>${after}::uuid) ORDER BY id LIMIT 51`;
  const selected=rows.slice(0,50).map(x=>x.id);
  const quotes=await tx.checkoutQuote.findMany({where:{id:{in:selected}},include:{deliveryConfirmations:{where:{supplierId}}},orderBy:{id:'asc'}});
  return {items:quotes.flatMap(q=>{const s=scope(q.quoteSnapshot,supplierId);return s?[{quoteId:q.id,expiresAt:q.expiresAt.toISOString(),location:s.location,rateId:s.supplier.rateId,deliveryPaise:s.supplier.deliveryPaise,items:s.items.map(x=>({listingId:x.listingId,name:x.productName,quantity:x.quantity,unitCode:x.unitCode,packSize:x.packSize})),confirmation:q.deliveryConfirmations[0]?confirmationDTO(q.deliveryConfirmations[0]):null}]:[]}),nextCursor:rows.length>50?rows[49].id:null};
 });
}
export async function confirmCheckoutDelivery(db:PrismaClient,userId:string,supplierId:string,quoteId:string,input:unknown){
 const o=record(input,['deliveryFrom','deliveryUntil']);const deliveryFrom=date(o.deliveryFrom),deliveryUntil=date(o.deliveryUntil);
 return serializable(db,async tx=>{
  const access=await permission(tx,userId,supplierId);const {q,scoped}=await lockedQuote(tx,quoteId,supplierId);
  const now=new Date();
  if(deliveryFrom<=now||deliveryUntil<=deliveryFrom)throw new ApiError(422,'INVALID_DELIVERY_WINDOW','Confirm a future delivery window.');
  const prior=await tx.checkoutDeliveryConfirmation.findUnique({where:{quoteId_supplierId:{quoteId,supplierId}}});
  if(prior){
   if(!prior.revokedAt&&prior.deliveryFrom.getTime()===deliveryFrom.getTime()&&prior.deliveryUntil.getTime()===deliveryUntil.getTime())return confirmationDTO(prior);
   throw conflict('Delivery terms already recorded. Revoke and create a new quote.');
  }
  for(const item of scoped.items){
   const result=await evaluateOfferAvailability(tx,q.customerId,item.listingId,q.addressId,new Prisma.Decimal(item.quantity),now);
   if(result.supplierId!==supplierId||result.listingVersion!==item.listingVersion||result.storeStatus!=='OPEN'||result.stockStatus!=='SUFFICIENT'||result.serviceability!=='SERVICEABLE'||result.deliveryMode!=='FLAT'||result.rateId!==scoped.supplier.rateId)throw conflict('Offer, opening hours, stock or coverage changed. Request a new quote.');
  }
  const row=await tx.checkoutDeliveryConfirmation.create({data:{quoteId,supplierId,confirmedByUserId:userId,confirmedAt:now,deliveryFrom,deliveryUntil}});
  await tx.auditEvent.create({data:{actorUserId:userId,actorSupplierId:supplierId,actorRole:'SUPPLIER_'+access.role,action:'CHECKOUT_DELIVERY_CONFIRMED',entityType:'CheckoutDeliveryConfirmation',entityId:row.id}});
  await publishOutbox(tx,{eventKey:'checkout-delivery-confirmed:'+row.id,
   eventType:'CHECKOUT_DELIVERY_CONFIRMED',aggregateType:'CheckoutDeliveryConfirmation',
   aggregateId:row.id,payload:{confirmationId:row.id,quoteId,supplierId}});
  return confirmationDTO(row);
 });
}
export async function revokeCheckoutDelivery(db:PrismaClient,userId:string,supplierId:string,quoteId:string){
 return serializable(db,async tx=>{
  const access=await permission(tx,userId,supplierId);await lockedQuote(tx,quoteId,supplierId);
  const row=await tx.checkoutDeliveryConfirmation.findUnique({where:{quoteId_supplierId:{quoteId,supplierId}}});if(!row)throw missing();
  if(row.revokedAt)return confirmationDTO(row);
  const saved=await tx.checkoutDeliveryConfirmation.update({where:{id:row.id},data:{revokedAt:new Date(),revokedByUserId:userId}});
  await tx.auditEvent.create({data:{actorUserId:userId,actorSupplierId:supplierId,actorRole:'SUPPLIER_'+access.role,action:'CHECKOUT_DELIVERY_REVOKED',entityType:'CheckoutDeliveryConfirmation',entityId:row.id}});
  await publishOutbox(tx,{eventKey:'checkout-delivery-revoked:'+row.id,
   eventType:'CHECKOUT_DELIVERY_REVOKED',aggregateType:'CheckoutDeliveryConfirmation',
   aggregateId:row.id,payload:{confirmationId:row.id,quoteId,supplierId}});
  return confirmationDTO(saved);
 });
}
export async function requireAcceptedDelivery(tx:Tx,quoteId:string,supplierIds:string[],acceptedIds:string[],at:Date){
 const rows=await tx.checkoutDeliveryConfirmation.findMany({where:{quoteId},orderBy:{supplierId:'asc'}});
 const eligible=rows.filter(x=>!x.revokedAt&&x.confirmedAt<=at&&x.deliveryFrom>=at);
 if(eligible.length!==supplierIds.length||acceptedIds.length!==supplierIds.length||supplierIds.some(id=>!eligible.some(x=>x.supplierId===id&&acceptedIds.includes(x.id))))throw conflict('Every supplier must confirm delivery and you must accept the current delivery windows before placing this order.');
 for(const c of eligible){
  const member=await tx.supplierMember.findUnique({where:{supplierId_userId:{supplierId:c.supplierId,userId:c.confirmedByUserId}},select:{active:true,revokedAt:true,role:true,user:{select:{status:true,deletedAt:true}}}});
  if(!member?.active||member.revokedAt||!['OWNER','MANAGER','FULFILLMENT'].includes(member.role)||member.user.status!=='ACTIVE'||member.user.deletedAt)throw conflict('Supplier delivery confirmation is no longer authorized.');
 }
 return new Map(eligible.map(c=>[c.supplierId,c.id]));
}
