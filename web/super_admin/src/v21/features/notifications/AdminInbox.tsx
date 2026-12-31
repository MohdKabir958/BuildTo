import {useCallback,useEffect,useRef,useState} from 'react';
import {Bell,X} from 'lucide-react';
import {useOptionalV21Api} from '../../lib/ApiProvider';
import {asPage,assertFreshCursor,badgeLabel,mergePage} from '../../lib/pagination';
import {humanEnumLabel,roleLabel} from '../../lib/labels';
import type {SectionId} from '../../navigation';
import {canViewSection} from '../../auth/roles';
import type {AdminRole} from '../../auth/adminSession';

export type AdminDeepLink={section:SectionId;id:string;kind:'supplier'|'support'|'order'|'refund'|'cod'};
const UUID=/^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;
const ROUTES:readonly (readonly [string,SectionId,AdminDeepLink['kind']])[]=[
 ['/admin/support/cases/','support','support'],
 ['/admin/finance/refunds/','finance','refund'],
 ['/admin/finance/cod/','finance','cod'],
 ['/admin/orders/','orders','order'],
 ['/supplier-applications/','suppliers','supplier'],
 ['/admin/suppliers/','suppliers','supplier'],
];
/** Strict: exact known prefix + single UUID segment. Malformed links
 * (extra segments, query, traversal, non-UUID) navigate nowhere. */
export const MAX_DEEP_LINK_LENGTH=160;
export function parseAdminDeepLink(deepLink:unknown):AdminDeepLink|null{
 if(typeof deepLink!=='string'||deepLink.length>MAX_DEEP_LINK_LENGTH)return null;
 for(const [prefix,section,kind] of ROUTES){
  if(!deepLink.startsWith(prefix))continue;
  const id=deepLink.slice(prefix.length);
  return UUID.test(id)?{section,id,kind}:null;
 }
 return null;
}

type Notice={id:string;title:string;body:string;deepLink:string;readAt:string|null;createdAt:string};
type InboxPage={items:Notice[];nextCursor:string|null;unreadCount:number;hasMore?:boolean;truncated?:boolean};

const isRecord=(v:unknown):v is Record<string,unknown>=>
 typeof v==='object'&&v!==null&&!Array.isArray(v);
const validDate=(v:unknown):v is string=>
 typeof v==='string'&&v.length<=40&&Number.isFinite(Date.parse(v));
/** Strict notice shape: a malformed row is a contract break, never rendered
 * with invented fields. deepLink stays raw here; navigation allowlists it. */
export function parseNotice(value:unknown):Notice{
 if(!isRecord(value)||typeof value.id!=='string'||!UUID.test(value.id)||
  typeof value.title!=='string'||typeof value.body!=='string'||
  typeof value.deepLink!=='string'||
  !(value.readAt===null||validDate(value.readAt))||!validDate(value.createdAt))
  throw new Error('Invalid notification response');
 // Overlong link: keep the row, drop the link (navigates nowhere).
 return {id:value.id,title:value.title,body:value.body,
  deepLink:value.deepLink.length>MAX_DEEP_LINK_LENGTH?'':value.deepLink,
  readAt:value.readAt as string|null,createdAt:value.createdAt};
}
/** Mark-read succeeds only on the exact backend shape {id,read:true} for
 * this notice, optionally carrying the server's unreadCount. Anything
 * else must not flip the UI to read. Returns the server unread count
 * when the API provides one. */
export function parseMarkRead(value:unknown,noticeId:string):number|undefined{
 if(!isRecord(value)||value.id!==noticeId||value.read!==true||
  Object.keys(value).some(k=>k!=='id'&&k!=='read'&&k!=='unreadCount')||
  (value.unreadCount!==undefined&&
   (!Number.isSafeInteger(value.unreadCount)||(value.unreadCount as number)<0)))
  throw new Error('Invalid mark-read response');
 return value.unreadCount as number|undefined;
}

// Identity is the verified administrator (internal id + role), not
// the API client object: the Clerk client is memoised on the token
// callback and can survive an account swap, so keying by client
// alone let the previous admin's items/cursor/unread/drawer/error/
// read-overrides/marking state be shown to, or paged/marked by, the
// next admin while its first poll was in flight. Keying the inner
// inbox by administrator id + role (and client identity, so a new
// client for the same admin also starts clean) remounts it on any
// identity change. The previous fix only invalidated the poll
// generation; the state itself, the load-more cursor and an
// in-flight mark-read survived.
const identityIds=new WeakMap<object,number>();
let nextIdentityId=1;
function identityKey(api:object){let id=identityIds.get(api);
 if(id===undefined){id=nextIdentityId++;identityIds.set(api,id);}
 return id;}
export function AdminInbox({administratorId,role,onOpen}:
 {administratorId:string;role:AdminRole;onOpen:(link:AdminDeepLink)=>void}){
 const api=useOptionalV21Api();
 if(!api)return null;
 return <AdminInboxInner
  key={identityKey(api)+':'+administratorId+':'+role}
  api={api} role={role} onOpen={onOpen}/>;
}

function AdminInboxInner({api,role,onOpen}:
 {api:NonNullable<ReturnType<typeof useOptionalV21Api>>;
  role:AdminRole;onOpen:(link:AdminDeepLink)=>void}){
 const [unread,setUnread]=useState(0);
 const [open,setOpen]=useState(false);
 const [items,setItems]=useState<Notice[]>([]);
 const [cursor,setCursor]=useState<string|null>(null);
 const [loading,setLoading]=useState(false);
 const [capped,setCapped]=useState(false);
 const [stale,setStale]=useState(false);
 const [error,setError]=useState('');
 const [permission,setPermission]=useState('');
 const busy=useRef(false);
 // Poll ownership token: only the poll that set busy may clear it, so a
 // superseded poll (identity change/unmount) cannot unlock a newer one.
 const pollToken=useRef(0);
 // Generation guard: every fetch/mark intent bumps this; an async result
 // applies only while its generation is still current, so a slow page-1
 // (poll, drawer load, mark-read refetch) or load-more can never overwrite
 // a newer list, and a pre-mark snapshot can never resurrect unread state.
 const generation=useRef(0);
 const loadingGen=useRef(0);
 const loadingRef=useRef(false);
 const marking=useRef(new Set<string>());
 // False after unmount/identity change: an in-flight mark-read from
 // the previous identity must not navigate or write state afterwards.
 const alive=useRef(true);
 useEffect(()=>{alive.current=true;
  return ()=>{alive.current=false;};},[]);
 const readOverrides=useRef(new Map<string,string>());
 const itemsRef=useRef<Notice[]>([]);
 const seenCursors=useRef(new Set<string>());
 const setItemsBoth=(next:Notice[])=>{itemsRef.current=next;setItems(next);};
 const withOverrides=(list:Notice[])=>list.map(n=>{
  const readAt=readOverrides.current.get(n.id);
  return readAt&&!n.readAt?{...n,readAt}:n;});
 const applyFirstPage=(page:NonNullable<Awaited<ReturnType<typeof fetchPage>>>)=>{
  setItemsBoth(withOverrides(page.items));setCursor(page.nextCursor);
  setUnread(page.unreadCount);
  setCapped(page.truncated&&!page.nextCursor);setStale(false);};

 const fetchPage=useCallback(async(next?:string)=>{
  const path='/api/v2/me/notifications'+(next?'?cursor='+encodeURIComponent(next):'');
  const response=await api.get<InboxPage>(path);
  const page=asPage<unknown>(response.data);
  // Repeated/A-B-A cursor is a contract break, not end-of-list.
  // A first-page fetch starts a new paging sequence.
  if(!next)seenCursors.current.clear();
  assertFreshCursor(page.nextCursor,seenCursors.current,next??null);
  const count=(response.data as InboxPage)?.unreadCount;
  if(!Number.isSafeInteger(count)||count<0)throw new Error('Invalid unread count');
  // Surface truncated/hasMore even when nextCursor is null (capped page
  // that cannot page further) instead of presenting it as complete.
  return{items:page.items.map(parseNotice),nextCursor:page.nextCursor,
   unreadCount:count,truncated:page.truncated,hasMore:page.hasMore};
 },[api]);

 const poll=useCallback(async()=>{
  // Skip while a user load or mark-read is in flight: that intent is newer
  // and the next poll retries. A poll already in flight is superseded by
  // any newer intent through the generation guard instead.
  // Hidden tab: do not burn requests; visibilitychange refreshes on return.
  if(busy.current||loadingRef.current||marking.current.size||
   document.hidden)return;
  busy.current=true;
  const token=++pollToken.current;
  const gen=++generation.current;
  try{const page=await fetchPage();
   // Refresh items/cursor/capped too: clearing stale on a count-only
   // update would present an old list as current.
   if(page&&gen===generation.current)applyFirstPage(page);}
  catch{/* keep last known list and count, marked stale; next poll retries.
    A superseded failure must not re-mark fresh data stale. */
   if(gen===generation.current)setStale(true);}
  finally{if(pollToken.current===token)busy.current=false;}
  // applyFirstPage/withOverrides read only refs and stable setters.
  // eslint-disable-next-line react-hooks/exhaustive-deps
 },[api,fetchPage]);

 useEffect(()=>{
  void poll();
  const timer=window.setInterval(()=>void poll(),45000);
  const onVisible=()=>{if(!document.hidden)void poll();};
  document.addEventListener('visibilitychange',onVisible);
  return ()=>{
   window.clearInterval(timer);
   document.removeEventListener('visibilitychange',onVisible);
   // Identity change/unmount: invalidate every in-flight fetch/mark
   // snapshot from the old identity and unlock polling for the new one.
   // Without this a slow poll from the previous admin could land after
   // the switch (and its busy flag blocked the new identity's poll).
   ++generation.current;++pollToken.current;busy.current=false;
  };
 },[api,poll]);

 async function loadFirst(){
  const gen=++generation.current;
  loadingGen.current=gen;loadingRef.current=true;
  setLoading(true);setError('');setPermission('');
  try{
   const page=await fetchPage();
   if(page&&gen===generation.current)applyFirstPage(page);
  }catch{if(gen===generation.current){
   setStale(true);setError('Notifications could not be loaded. Try again.');}}
  finally{if(loadingGen.current===gen){loadingRef.current=false;setLoading(false);}}
 }
 async function loadMore(){
  if(!cursor||loadingRef.current)return;
  const requested=cursor;
  const gen=++generation.current;
  loadingGen.current=gen;loadingRef.current=true;
  setLoading(true);setError('');
  try{
   const page=await fetchPage(requested);
   if(page&&gen===generation.current){
    // Merge against the current list, never the click-time closure, and
    // never clear stale: page 1 may still be the last known list even
    // when an older page loads fine. Only a page-1 success clears stale.
    const merged=mergePage(itemsRef.current,page,requested);
    setItemsBoth(withOverrides(merged.items));setCursor(merged.nextCursor);
    setUnread(page.unreadCount);
    setCapped(merged.truncated&&!merged.nextCursor);
   }
  }catch{if(gen===generation.current){
   setStale(true);setError('Earlier notifications could not be loaded. Try again.');}}
  finally{if(loadingGen.current===gen){loadingRef.current=false;setLoading(false);}}
 }
 async function openNotice(notice:Notice){
  // Permission + allowlist first: a notice this role cannot open (or with a
  // malformed link) must not be marked read as a side effect of tapping it.
  const link=parseAdminDeepLink(notice.deepLink);
  if(!link){setPermission('This notification link is not a recognised admin record, so nothing was opened.');return;}
  if(!canViewSection(role,link.section)){
   setPermission('Your '+roleLabel(role)+' role cannot open the '+humanEnumLabel(link.section)+' section. Ask an owner or operations admin to review this.');
   return;
  }
  if(!notice.readAt){
   // Double-tap guard: one mark-read request and one navigation per notice.
   if(marking.current.has(notice.id))return;
   marking.current.add(notice.id);
   // Invalidate any page-1/load-more snapshot taken before the mark.
   ++generation.current;
   try{
    const response=await api.write('POST','/api/v2/me/notifications/'+encodeURIComponent(notice.id)+'/read',{});
    if(!alive.current)return;
    const serverUnread=parseMarkRead(response.data,notice.id);
    // Invalidate fetches started while the mark was in flight too: their
    // snapshot may predate the server commit and resurrect unread state.
    ++generation.current;
    const readAt=new Date().toISOString();
    readOverrides.current.set(notice.id,readAt);
    setItemsBoth(itemsRef.current.map(n=>n.id===notice.id?{...n,readAt}:n));
    // Unread count comes from the server, never a local decrement: use
    // the mark-read response count when provided, otherwise refetch it.
    // A failed refetch marks the badge stale instead of guessing.
    if(serverUnread!==undefined){setUnread(serverUnread);}
    else{
     const gen=++generation.current;
     void fetchPage().then(page=>{
      if(page&&gen===generation.current)applyFirstPage(page);
     }).catch(()=>{if(gen===generation.current)setStale(true);});
    }
   }catch{
    if(!alive.current)return;
    // No silent success: stay unread, say so, and do not navigate on a
    // response we could not verify. The retained list is last known.
    setStale(true);
    setPermission('This notification could not be marked as read, so it was not opened. Try again.');
    return;
   }finally{marking.current.delete(notice.id);}
  }
  setPermission('');
  setOpen(false);
  onOpen(link);
 }

 return <>
  <button type="button" aria-label={(unread>0?'Notifications: '+unread:'Notifications')+(stale?', may be out of date':'')}
   title={stale?'Notifications may be out of date — the last update failed':undefined}
   onClick={()=>{setOpen(true);void loadFirst();}}
   className="relative inline-flex h-11 w-11 items-center justify-center rounded-xl border border-slate-200 bg-white">
   <Bell size={19} aria-hidden="true"/>
   {unread>0&&<span aria-hidden="true" className="absolute -right-1 -top-1 min-w-5 rounded-full bg-rose-600 px-1 text-center text-[11px] font-bold leading-5 text-white">{badgeLabel(unread)}</span>}
   {stale&&<span aria-hidden="true" className="absolute -bottom-1 -right-1 h-3 w-3 rounded-full border-2 border-white bg-amber-500"/>}
  </button>
  {open&&<div className="fixed inset-0 z-50">
   <div className="absolute inset-0 bg-[#10213D]/60" aria-hidden="true" onClick={()=>setOpen(false)}/>
   <section role="dialog" aria-modal="true" aria-label="Notifications"
    className="absolute inset-y-0 right-0 flex w-[min(92vw,400px)] flex-col bg-white shadow-2xl">
    <div className="flex items-center justify-between border-b border-slate-200 px-5 py-4">
     <h2 className="text-base font-extrabold">Notifications{unread>0?' ('+unread+' unread)':''}</h2>
     <button type="button" aria-label="Close notifications" onClick={()=>setOpen(false)}
      className="flex h-11 w-11 items-center justify-center rounded-full hover:bg-slate-100"><X size={19}/></button>
    </div>
    <div className="flex-1 overflow-y-auto px-4 py-3">
     {stale&&<p role="status" className="mb-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm font-semibold text-amber-900">Notifications may be out of date — the last update failed. Showing the last known list and count.</p>}
     {permission&&<p role="alert" className="mb-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm text-amber-900">{permission}</p>}
     {error&&<p role="alert" className="mb-3 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error} <button type="button" className="font-bold underline" onClick={()=>void loadFirst()}>Retry</button></p>}
     {loading&&items.length===0?<p role="status" className="p-3 text-sm">Loading notifications…</p>
      :items.length===0?<p className="p-3 text-sm text-slate-500">{stale
        ?'No notifications in the last known list. The latest update failed, so newer notifications may be missing.'
        :'No notifications yet.'}</p>
      :<ul className="space-y-2">{items.map(notice=>{
        const link=parseAdminDeepLink(notice.deepLink);
        return <li key={notice.id}>
         <button type="button" onClick={()=>void openNotice(notice)}
          className={'block w-full rounded-xl border p-3 text-left '+(notice.readAt?'border-slate-200':'border-[#b9cdea] bg-[#f2f7ff]')}>
          <span className="flex items-start justify-between gap-2">
           <b className="text-sm">{notice.title}</b>
           {!notice.readAt&&<span className="shrink-0 rounded-full bg-[#174C86] px-2 py-0.5 text-[11px] font-bold text-white">New</span>}
          </span>
          <span className="mt-1 block text-xs leading-5 text-slate-600">{notice.body}</span>
          <span className="mt-1 block text-[11px] text-slate-400">{new Date(notice.createdAt).toLocaleString()}{link?(canViewSection(role,link.section)?' · Opens '+humanEnumLabel(link.section):' · '+humanEnumLabel(link.section)+' (no access for your role)'):''}</span>
         </button>
        </li>;
       })}</ul>}
     {capped&&!cursor&&<p role="status" className="mt-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-xs font-semibold text-amber-900">Showing the first {items.length} notifications. More exist beyond this list — the unread count above is the server total.</p>}
     {cursor&&<button type="button" disabled={loading} onClick={()=>void loadMore()}
      className="mt-3 w-full rounded-lg border px-4 py-2 text-sm font-bold disabled:opacity-50">
      {loading?'Loading…':'Load earlier notifications'}</button>}
    </div>
   </section>
  </div>}
 </>;
}
