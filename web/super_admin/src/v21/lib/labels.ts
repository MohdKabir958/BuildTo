import type {AdminRole} from '../auth/adminSession';

/** Human admin role labels. Raw role values stay in payloads/queries;
 * only what the operator reads goes through here. */
export const ROLE_LABELS:Record<AdminRole,string>={
 OWNER:'Owner',OPERATIONS:'Operations',CATALOG:'Catalog',
 FINANCE:'Finance',SUPPORT:'Support',AUDITOR:'Auditor',
};

const ACRONYMS=new Set(['COD','UPI','GST','KYC','PIN','ID','IST','INR','SKU','HSN']);

/** Sentence-case label for a raw enum/code value, e.g. MANUAL_REVIEW ->
 * "Manual review", AdminMembership -> "Admin membership", COD -> "COD".
 * Display only: never send the result back to the API. */
export function humanEnumLabel(value:string):string{
 const words=value
  .replace(/([a-z0-9])([A-Z])/g,'$1 $2')
  .replace(/([A-Z]+)([A-Z][a-z])/g,'$1 $2')
  .split(/[\s_-]+/).filter(Boolean);
 if(!words.length)return value;
 return words.map((word,index)=>{
  const upper=word.toUpperCase();
  if(ACRONYMS.has(upper))return upper;
  const lower=word.toLowerCase();
  return index===0?lower.charAt(0).toUpperCase()+lower.slice(1):lower;
 }).join(' ');
}

/** Role label for admin roles and audit actor roles. Audit rows carry
 * prefixed values (ADMIN_OWNER, SUPPLIER_MANAGER, CLERK_SIGNED_WEBHOOK)
 * and some services record the bare role; unknown values are humanised,
 * never shown raw. */
export function roleLabel(role:string):string{
 const bare=role.startsWith('ADMIN_')?role.slice('ADMIN_'.length):role;
 return ROLE_LABELS[bare as AdminRole]??humanEnumLabel(role);
}
