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
function validate(input:unknown,stored=false):MarketplaceSettings{
 if(!input||typeof input!=='object'||Array.isArray(input))
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','Expected a settings object.');
 const d=input as Record<string,unknown>;
 const keys=['codEnabled','codLimitPaise','supportPhone','supportWhatsapp','acceptDeadlineMinutes'];
 if(Object.keys(d).some(k=>!keys.includes(k)&&k!=='expectedVersion'&&k!=='reason'&&!(stored&&(k==='schemaVersion'||k==='version'))))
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
 try{return validate(value,true);}catch{
  throw new ApiError(503,'MARKETPLACE_SETTINGS_INVALID','Marketplace settings configuration is invalid.');
 }
}
export async function readMarketplaceSettings(
 db:PrismaClient|Prisma.TransactionClient):Promise<MarketplaceSettings&{configured:boolean;corrupt:boolean;version:number}>{
 const row=await db.appSetting.findUnique({where:{key:MARKETPLACE_SETTINGS_KEY},select:{value:true,version:true}});
 // Absent is honest unconfigured defaults (configured:false). Present but
 // corrupt fails closed with a distinct 503 — never silently defaulted.
 return row?{configured:true,corrupt:false,version:row.version,...decode(row.value)}
  :{configured:false,corrupt:false,version:0,...MARKETPLACE_SETTINGS_DEFAULTS};
}
export type MarketplaceSettingsSnapshot=MarketplaceSettings&{version:number};
export const settingsSnapshot=(s:MarketplaceSettings&{version:number}):MarketplaceSettingsSnapshot=>({
 version:s.version,codEnabled:s.codEnabled,codLimitPaise:s.codLimitPaise,
 supportPhone:s.supportPhone,supportWhatsapp:s.supportWhatsapp,
 acceptDeadlineMinutes:s.acceptDeadlineMinutes});
/** Fail closed: COD, support and accept-deadline terms must be deliberately
 * configured by an admin. Unconfigured/invalid settings never fall back to
 * silent defaults where money or a deadline depends on them. */
export async function requireMarketplaceSettings(
 db:PrismaClient|Prisma.TransactionClient):Promise<MarketplaceSettingsSnapshot>{
 const s=await readMarketplaceSettings(db);
 if(!s.configured)throw new ApiError(409,'MARKETPLACE_SETTINGS_NOT_CONFIGURED',
  'Marketplace settings must be configured by admin before this action.');
 return settingsSnapshot(s);
}
const SNAPSHOT_KEYS=['version','codEnabled','codLimitPaise','supportPhone',
 'supportWhatsapp','acceptDeadlineMinutes'];
export function parseSettingsSnapshot(value:unknown):MarketplaceSettingsSnapshot|null{
 if(!value||typeof value!=='object'||Array.isArray(value))return null;
 const d=value as Record<string,unknown>;
 // Strict shape: a snapshot is written only by settingsSnapshot() above.
 // Missing/extra fields (incl. admin-command fields like reason) are
 // corruption, not a partial snapshot to be completed from defaults.
 if(Object.keys(d).length!==SNAPSHOT_KEYS.length||
    SNAPSHOT_KEYS.some(k=>!(k in d)))return null;
 if(!Number.isInteger(d.version)||(d.version as number)<1)return null;
 if(d.supportPhone===undefined||d.supportWhatsapp===undefined)return null;
 try{return {version:d.version as number,...validate(d,true)};}catch{return null;}
}
export type SettingsSnapshotResolution=
 |{kind:'absent';snapshot:null}
 |{kind:'valid';snapshot:MarketplaceSettingsSnapshot}
 |{kind:'invalid';snapshot:null};
/** Resolve the snapshot embedded in an order addressSnapshot.
 * 'absent' = legacy order placed before snapshots existed (callers may use
 * current settings); 'invalid' = a snapshot is present but corrupt, which
 * must fail closed and never fall back to current/default terms. */
export function resolveSettingsSnapshot(addressSnapshot:unknown):SettingsSnapshotResolution{
 // A non-object addressSnapshot is corruption, not a legacy order: legacy
 // orders carry an address object without marketplaceSettings (absent
 // below), while every writer stores an object. Fail closed.
 if(!addressSnapshot||typeof addressSnapshot!=='object'||Array.isArray(addressSnapshot))
  return {kind:'invalid',snapshot:null};
 const raw=(addressSnapshot as Record<string,unknown>).marketplaceSettings;
 // Only a missing key is legacy-absent: every writer stores a snapshot
 // object or omits the key (undefined), never null, so a present null is
 // corruption and falls through to 'invalid' (fail closed).
 if(raw===undefined)return {kind:'absent',snapshot:null};
 const snapshot=parseSettingsSnapshot(raw);
 return snapshot?{kind:'valid',snapshot}:{kind:'invalid',snapshot:null};
}
export function requireValidSettingsSnapshot(addressSnapshot:unknown):
 MarketplaceSettingsSnapshot|null{
 const resolved=resolveSettingsSnapshot(addressSnapshot);
 if(resolved.kind==='invalid')
  throw new ApiError(409,'MARKETPLACE_SETTINGS_SNAPSHOT_INVALID',
   'Order settings snapshot is invalid. Contact support.');
 return resolved.snapshot;
}
export async function publicSupportContact(db:PrismaClient){
 const s=await readMarketplaceSettings(db);
 if(!s.configured)return {configured:false,supportPhone:null,supportWhatsapp:null};
 return {configured:true,supportPhone:s.supportPhone,supportWhatsapp:s.supportWhatsapp};
}
export async function getMarketplaceSettings(db:PrismaClient,actorId:string){
 await requireAdminPermission(db,actorId,'ADMIN_READ');
 try{return await readMarketplaceSettings(db);}catch(e){
  if(!(e instanceof ApiError)||e.code!=='MARKETPLACE_SETTINGS_INVALID')throw e;
  // Admin view of corrupt settings: flag + version only, never echo the
  // raw stored value, and never present defaults as if configured. The
  // version lets the admin repair via PUT with expectedVersion.
  const row=await db.appSetting.findUnique({where:{key:MARKETPLACE_SETTINGS_KEY},
   select:{version:true}});
  return {configured:true,corrupt:true,version:row?.version??0,
   codEnabled:null,codLimitPaise:null,supportPhone:null,
   supportWhatsapp:null,acceptDeadlineMinutes:null};
 }
}
export async function setMarketplaceSettings(db:PrismaClient,actorId:string,input:unknown){
 const settings=validate(input);
 const d=input as Record<string,unknown>;
 if(!Number.isInteger(d.expectedVersion)||(d.expectedVersion as number)<0||
    typeof d.reason!=='string'||d.reason.trim().length<8||d.reason.trim().length>300)
  throw new ApiError(400,'INVALID_MARKETPLACE_SETTINGS','Expected version and audit reason are required.');
 const expectedVersion=d.expectedVersion as number;
 return serializable(db,async tx=>{
  const access=await requireAdminPermission(tx,actorId,'TEAM_MANAGE');
  const old=await tx.appSetting.findUnique({where:{key:MARKETPLACE_SETTINGS_KEY}});
  if((old?.version??0)!==expectedVersion)
   throw new ApiError(409,'MARKETPLACE_SETTINGS_VERSION_CONFLICT','Settings changed. Reload and retry.');
  let before:MarketplaceSettings|null=null,beforeCorrupt=false;
  if(old){try{before=decode(old.value);}catch{beforeCorrupt=true;}}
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
   actorUserId:actorId,actorRole:'ADMIN_'+access.role,action:'MARKETPLACE_SETTINGS_UPDATED',
   entityType:'AppSetting',entityId:MARKETPLACE_SETTINGS_KEY,
   beforeState:beforeCorrupt?{configured:true,corrupt:true,version:old!.version}:before?{configured:true,corrupt:false,version:old!.version,...before}:{configured:false,corrupt:false,version:0},
   afterState:{configured:true,version:expectedVersion+1,...settings,reason:(d.reason as string).trim()}}});
  return {configured:true,corrupt:false,version:expectedVersion+1,...settings};
 });
}
