import {Prisma,PrismaClient} from '../../generated/buildto-v21';
import {ApiError} from './errors';
import {serializable} from './transaction';
import {requireAdminPermission} from './permissions';

// Dynamic marketplace settings: admin-configurable, never hard-coded per city/PIN.
// Commission stays in commission-policy.ts (finance-owned, explicit 0% allowed).
export const MARKETPLACE_SETTINGS_KEY='marketplace.settings.v1';
export type MarketplaceSettings={
 codEnabled:boolean;codLimitPaise:number|null;
 supportPhone:string|null;supportWhatsapp:string|null;
 acceptDeadlineMinutes:number;
};
export const MARKETPLACE_SETTINGS_DEFAULTS:MarketplaceSettings={
 codEnabled:true,codLimitPaise:null,supportPhone:null,supportWhatsapp:null,
 acceptDeadlineMinutes:120,
};
const phone=(v:unknown):string|null=>{
 if(v===null||v===undefined||v==='')return null;
 if(typeof v!=='string'||!/^\+[1-9]\d{7,14}$/.test(v.trim()))
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','Support number must use +91 style format.');
 return v.trim();
};
function validate(input:unknown):MarketplaceSettings{
 if(!input||typeof input!=='object'||Array.isArray(input))
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','Expected a settings object.');
 const d=input as Record<string,unknown>;
 const keys=['codEnabled','codLimitPaise','supportPhone','supportWhatsapp','acceptDeadlineMinutes'];
 if(Object.keys(d).some(k=>!keys.includes(k)&&k!=='expectedVersion'&&k!=='reason'))
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','Unexpected settings field.');
 if(typeof d.codEnabled!=='boolean')
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','COD on/off is required.');
 if(!(d.codLimitPaise===null||(Number.isInteger(d.codLimitPaise)&&
    (d.codLimitPaise as number)>=0&&(d.codLimitPaise as number)<=1000000000)))
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','COD limit must be empty or a valid amount.');
 if(!Number.isInteger(d.acceptDeadlineMinutes)||
    (d.acceptDeadlineMinutes as number)<5||(d.acceptDeadlineMinutes as number)>1440)
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','Accept deadline must be 5 to 1440 minutes.');
 return {
  codEnabled:d.codEnabled,
  codLimitPaise:d.codLimitPaise as number|null,
  supportPhone:phone(d.supportPhone),
  supportWhatsapp:phone(d.supportWhatsapp),
  acceptDeadlineMinutes:d.acceptDeadlineMinutes as number,
 };
}
function decode(value:Prisma.JsonValue):MarketplaceSettings{
 if(!value||typeof value!=='object'||Array.isArray(value)||value.schemaVersion!==1)
  throw new ApiError(503,'MARKETPLACE_SETTINGS_INVALID','Marketplace settings configuration is invalid.');
 try{return validate(value);}catch{
  throw new ApiError(503,'MARKETPLACE_SETTINGS_INVALID','Marketplace settings configuration is invalid.');
 }
}
export async function readMarketplaceSettings(
 db:PrismaClient|Prisma.TransactionClient):Promise<MarketplaceSettings&{configured:boolean;version:number}>{
 const row=await db.appSetting.findUnique({where:{key:MARKETPLACE_SETTINGS_KEY},select:{value:true,version:true}});
 return row?{configured:true,version:row.version,...decode(row.value)}
  :{configured:false,version:0,...MARKETPLACE_SETTINGS_DEFAULTS};
}
export async function getMarketplaceSettings(db:PrismaClient,actorId:string){
 await requireAdminPermission(db,actorId,'ADMIN_READ');
 return readMarketplaceSettings(db);
}
export async function setMarketplaceSettings(db:PrismaClient,actorId:string,input:unknown){
 const settings=validate(input);
 const d=input as Record<string,unknown>;
 if(!Number.isInteger(d.expectedVersion)||(d.expectedVersion as number)<0||
    typeof d.reason!=='string'||d.reason.trim().length<8||d.reason.trim().length>300)
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','Expected version and audit reason are required.');
 const expectedVersion=d.expectedVersion as number;
 return serializable(db,async tx=>{
  await requireAdminPermission(tx,actorId,'TEAM_MANAGE');
  const old=await tx.appSetting.findUnique({where:{key:MARKETPLACE_SETTINGS_KEY}});
  if((old?.version??0)!==expectedVersion)
   throw new ApiError(409,'MARKETPLACE_SETTINGS_VERSION_CONFLICT','Settings changed. Reload and retry.');
  if(old)decode(old.value);
  const value={schemaVersion:1,...settings};
  if(old){
   const updated=await tx.appSetting.updateMany({
    where:{key:MARKETPLACE_SETTINGS_KEY,version:expectedVersion},
    data:{value,version:expectedVersion+1,updatedBy:actorId}});
   if(updated.count!==1)throw new ApiError(409,'MARKETPLACE_SETTINGS_VERSION_CONFLICT','Settings changed.');
  }else{
   await tx.appSetting.create({data:{key:MARKETPLACE_SETTINGS_KEY,value,version:1,updatedBy:actorId}});
  }
  await tx.auditEvent.create({data:{
   actorUserId:actorId,actorRole:'ADMIN_OWNER',action:'MARKETPLACE_SETTINGS_UPDATED',
   entityType:'AppSetting',entityId:MARKETPLACE_SETTINGS_KEY,
   beforeState:{version:old?.version??0},
   afterState:{version:expectedVersion+1,...settings,reason:(d.reason as string).trim()}}});
  return {configured:true,version:expectedVersion+1,...settings};
 });
}
