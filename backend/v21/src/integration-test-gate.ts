/** Integration suites mutate the database they run against, so the gate
 * requires BOTH conditions, never either alone:
 *  1. a loopback host, and
 *  2. an explicit allowlist entry (BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST,
 *     comma-separated exact "hostname/dbname" or "hostname:port/dbname").
 * A *_test suffix or a loopback host by itself proves nothing: a local
 * production copy is still loopback, and a remote *_test database can be
 * shared staging. */
export const INTEGRATION_ALLOWLIST_ENV='BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST';
const LOOPBACK=['localhost','127.0.0.1','::1','[::1]'];
export function integrationTestDatabaseAllowed(
 raw:string|undefined,allowlist:string|undefined):boolean{
 if(!raw||!allowlist)return false;
 let url:URL;try{url=new URL(raw);}catch{return false;}
 if(!['postgres:','postgresql:'].includes(url.protocol))return false;
 if(!LOOPBACK.includes(url.hostname))return false;
 let name:string;
 try{name=decodeURIComponent(url.pathname.replace(/^\//,''));}catch{return false;}
 if(!name||name.includes('/'))return false;
 const entries=allowlist.split(',').map(x=>x.trim()).filter(Boolean);
 const hostPort=url.port?url.hostname+':'+url.port:url.hostname;
 return entries.includes(url.hostname+'/'+name)||
  entries.includes(hostPort+'/'+name);
}
export function assertIntegrationTestDatabase(
 raw:string|undefined,allowlist:string|undefined):void{
 if(!raw)throw new Error(
  'DATABASE_URL is required for the integration gate; refusing to guess a target.');
 if(!integrationTestDatabaseAllowed(raw,allowlist))throw new Error(
  'Refusing to run integration gate: target must be loopback AND listed in '+
  INTEGRATION_ALLOWLIST_ENV+' as hostname/dbname. A *_test name or a '+
  'loopback host alone is not enough.');
}
