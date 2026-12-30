/** Integration suites mutate the database they run against, so the gate
 * requires ALL conditions, never any subset:
 *  1. a loopback host,
 *  2. a database name that is explicitly a test database (a `test`
 *     segment, e.g. buildto_v21_test), and
 *  3. an explicit allowlist entry (BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST,
 *     comma-separated exact "hostname/dbname" or "hostname:port/dbname")
 *     set by the operator/CI job for its disposable database. Nothing
 *     sets it implicitly: package.json test:v21:api carries no allowlist,
 *     so a plain local run against a loopback database named *_test
 *     fails closed instead of auto-opting itself in.
 * A *_test suffix or a loopback host by itself proves nothing: a local
 * production copy is still loopback, and a remote *_test database can be
 * shared staging. An allowlist entry naming a non-test database (e.g. a
 * loopback production copy) is likewise refused. */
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
 if(!/(^|_)test($|_)/i.test(name))return false; // non-test DB: fail closed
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
  'Refusing to run integration gate: target must be a loopback *_test '+
  'database explicitly listed in '+INTEGRATION_ALLOWLIST_ENV+
  ' as hostname/dbname. A *_test name, a loopback host, or an allowlist '+
  'entry alone is not enough, and nothing opts in implicitly.');
}
