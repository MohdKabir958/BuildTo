import {useCallback,useEffect,useRef,useState} from 'react';
import {Bell,X} from 'lucide-react';
import {useOptionalV21Api} from '../../lib/ApiProvider';
import {asPage,badgeLabel,mergePage} from '../../lib/pagination';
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
type InboxPage={items:Notice[];nextCursor:string|null;unreadCount:number};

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
 * this notice. Anything else must not flip the UI to read. */
export function parseMarkRead(value:unknown,noticeId:string):void{
 if(!isRecord(value)||value.id!==noticeId||value.read!==true||
  Object.keys(value).some(k=>k!=='id'&&k!=='read'))
  throw new Error('Invalid mark-read response');
}

export function AdminInbox({role,onOpen}:{role:AdminRole;onOpen:(link:AdminDeepLink)=>void}){
 const api=useOptionalV21Api();
 const [unread,setUnread]=useState(0);
 const [open,setOpen]=useState(false);
 const [items,setItems]=useState<Notice[]>([]);
 const [cursor,setCursor]=useState<string|null>(null);
 const [loading,setLoading]=useState(false);
 const [error,setError]=useState('');
 const [permission,setPermission]=useState('');
 const busy=useRef(false);

 const fetchPage=useCallback(async(next?:string)=>{
  if(!api)return null;
  const path='/api/v2/me/notifications'+(next?'?cursor='+encodeURIComponent(next):'');
  const response=await api.get<InboxPage>(path);
  const page=asPage<unknown>(response.data);
  const count=(response.data as InboxPage)?.unreadCount;
  if(!Number.isSafeInteger(count)||count<0)throw new Error('Invalid unread count');
  return{items:page.items.map(parseNotice),nextCursor:page.nextCursor,unreadCount:count};
 },[api]);

 const poll=useCallback(async()=>{
  if(!api||busy.current)return;
  busy.current=true;
  try{const page=await fetchPage();if(page)setUnread(page.unreadCount);}
  catch{/* badge keeps last known count; next poll retries */}
  finally{busy.current=false;}
 },[api,fetchPage]);

 useEffect(()=>{
  if(!api)return;
  void poll();
  const timer=window.setInterval(()=>void poll(),45000);
  return ()=>window.clearInterval(timer);
 },[api,poll]);

 if(!api)return null;

 async function loadFirst(){
  setLoading(true);setError('');setPermission('');
  try{
   const page=await fetchPage();
   if(page){setItems(page.items);setCursor(page.nextCursor);setUnread(page.unreadCount);}
  }catch{setError('Notifications could not be loaded. Try again.');}
  finally{setLoading(false);}
 }
 async function loadMore(){
  if(!cursor||loading)return;
  const requested=cursor;
  setLoading(true);setError('');
  try{
   const page=await fetchPage(requested);
   if(page){
    const merged=mergePage(items,page,requested);
    setItems(merged.items);setCursor(merged.nextCursor);setUnread(page.unreadCount);
   }
  }catch{setError('Earlier notifications could not be loaded. Try again.');}
  finally{setLoading(false);}
 }
 async function openNotice(notice:Notice){
  // Permission + allowlist first: a notice this role cannot open (or with a
  // malformed link) must not be marked read as a side effect of tapping it.
  const link=parseAdminDeepLink(notice.deepLink);
  if(!link){setPermission('This notification link is not a recognised admin record, so nothing was opened.');return;}
  if(!canViewSection(role,link.section)){
   setPermission('Your '+role+' role cannot open the '+link.section+' section. Ask an owner or operations admin to review this.');
   return;
  }
  if(!notice.readAt){
   try{
    const response=await api!.write('POST','/api/v2/me/notifications/'+encodeURIComponent(notice.id)+'/read',{});
    parseMarkRead(response.data,notice.id);
    setItems(old=>old.map(n=>n.id===notice.id?{...n,readAt:new Date().toISOString()}:n));
    setUnread(old=>Math.max(0,old-1));
   }catch{
    // No silent success: stay unread, say so, and do not navigate on a
    // response we could not verify.
    setPermission('This notification could not be marked as read, so it was not opened. Try again.');
    return;
   }
  }
  setPermission('');
  setOpen(false);
  onOpen(link);
 }

 return <>
  <button type="button" aria-label={unread>0?'Notifications: '+unread:'Notifications'}
   onClick={()=>{setOpen(true);void loadFirst();}}
   className="relative inline-flex h-11 w-11 items-center justify-center rounded-xl border border-slate-200 bg-white">
   <Bell size={19} aria-hidden="true"/>
   {unread>0&&<span aria-hidden="true" className="absolute -right-1 -top-1 min-w-5 rounded-full bg-rose-600 px-1 text-center text-[11px] font-bold leading-5 text-white">{badgeLabel(unread)}</span>}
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
     {permission&&<p role="alert" className="mb-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm text-amber-900">{permission}</p>}
     {error&&<p role="alert" className="mb-3 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error} <button type="button" className="font-bold underline" onClick={()=>void loadFirst()}>Retry</button></p>}
     {loading&&items.length===0?<p role="status" className="p-3 text-sm">Loading notifications…</p>
      :items.length===0&&!error?<p className="p-3 text-sm text-slate-500">No notifications yet.</p>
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
          <span className="mt-1 block text-[11px] text-slate-400">{new Date(notice.createdAt).toLocaleString()}{link?(canViewSection(role,link.section)?' · Opens '+link.section:' · '+link.section+' (no access for your role)'):''}</span>
         </button>
        </li>;
       })}</ul>}
     {cursor&&<button type="button" disabled={loading} onClick={()=>void loadMore()}
      className="mt-3 w-full rounded-lg border px-4 py-2 text-sm font-bold disabled:opacity-50">
      {loading?'Loading…':'Load earlier notifications'}</button>}
    </div>
   </section>
  </div>}
 </>;
}
