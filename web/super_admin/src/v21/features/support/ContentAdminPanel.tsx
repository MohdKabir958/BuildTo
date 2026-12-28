import {useEffect,useRef,useState} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';

const pages=[
 {slug:'privacy-policy',label:'Privacy policy'},
 {slug:'return-refund-policy',label:'Return & refund policy'},
 {slug:'terms-and-conditions',label:'Terms and conditions'},
 {slug:'home-promotion-banner',label:'Homepage announcement'},
] as const;
type PageSlug=typeof pages[number]['slug'];
type Page={slug:string;title:string;body:string;version:number;published:boolean;updatedAt?:string};
const valid=(value:unknown,slug:string):value is Page=>{
 if(!value||typeof value!=='object')return false;
 const p=value as Partial<Page>;
 return p.slug===slug&&typeof p.title==='string'&&typeof p.body==='string'&&
  typeof p.published==='boolean'&&Number.isSafeInteger(p.version)&&p.version!>0;
};
const path=(slug:PageSlug)=>'/api/v2/admin/content/'+slug;
export function ContentAdminPanel(){
 const api=useV21Api();
 const [slug,setSlug]=useState<PageSlug>(pages[0].slug);
 const [revision,setRevision]=useState(0);
 const [loaded,setLoaded]=useState(false);
 const [saved,setSaved]=useState<Page|null>(null);
 const [title,setTitle]=useState('');
 const [body,setBody]=useState('');
 const [published,setPublished]=useState(false);
 const [reason,setReason]=useState('');
 const [confirmed,setConfirmed]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const [mustReload,setMustReload]=useState(false);
 const lock=useRef(false);
 useEffect(()=>{
  const controller=new AbortController();
  setLoaded(false);setSaved(null);setTitle('');setBody('');setPublished(false);setReason('');setConfirmed(false);setError('');setNotice('');setMustReload(false);
  void api.get<Page|null>(path(slug),controller.signal).then(({data})=>{
   if(controller.signal.aborted)return;
   if(data!==null&&!valid(data,slug))throw new Error('Invalid content');
   setSaved(data);setTitle(data?.title??'');setBody(data?.body??'');setPublished(data?.published??false);setLoaded(true);
  }).catch(e=>{
   if(controller.signal.aborted)return;
   setError(e instanceof V21ApiError&&e.status===403?'Support management permission is required.':
    e instanceof V21ApiError&&e.status===404?'This backend does not support the content editor yet. Update the service and retry.':
    'Could not load the current content. No changes have been made.');
  });
  return ()=>controller.abort();
 },[api,slug,revision]);
 const dirty=title!==(saved?.title??'')||body!==(saved?.body??'')||published!==(saved?.published??false)||reason.trim().length>0;
 function reload(){if(lock.current)return;if(dirty&&!window.confirm('Discard unsaved edits and reload the current server version?'))return;setRevision(v=>v+1);}
 const eligible=loaded&&!busy&&!mustReload&&title.trim().length>0&&body.trim().length>0&&reason.trim().length>=8&&confirmed;
 async function save(){
  if(!eligible||lock.current)return;
  lock.current=true;setBusy(true);setError('');setNotice('');
  try{
   const {data}=await api.write<Page>('PUT',path(slug),{title:title.trim(),body,published,expectedVersion:saved?.version??0,reason:reason.trim()});
   if(!valid(data,slug)||data.version!==(saved?.version??0)+1||data.published!==published)throw new Error('Unverified response');
   setSaved(data);setTitle(data.title);setBody(data.body);setPublished(data.published);setReason('');setConfirmed(false);
   setNotice(data.published?'Published. Customers can now read this version.':'Saved as unpublished. Customers cannot see this content.');
  }catch(e){
   // A rejected or interrupted update may have a different current server
   // version. Keep the draft visible but require an explicit reload.
   setMustReload(true);setConfirmed(false);
   setError(e instanceof V21ApiError&&e.status===409?'The server version changed. Reload before making another update.':
    'The update was not confirmed. Reload the current version before retrying.');
  }finally{lock.current=false;setBusy(false);}
 }
 return <section aria-label="Customer content editor" className="v21-surface rounded-[24px] border border-slate-200 bg-white p-5 shadow-sm sm:p-8 space-y-4">
  <div><h3 className="text-xl font-extrabold text-[#173251]">Customer content</h3><p className="text-sm text-slate-500">Publish reviewed policy documents and homepage announcements. Never publish draft legal terms or unapproved promotional claims.</p></div>
  <label className="block text-sm font-semibold">Document <select className="mt-1 block w-full rounded-lg border p-3" disabled={busy} value={slug} onChange={e=>{if(lock.current)return;if(dirty&&!window.confirm('Discard unsaved edits and open another document?'))return;setSlug(e.target.value as PageSlug);}}>{pages.map(p=><option key={p.slug} value={p.slug}>{p.label}</option>)}</select></label>
  <button type="button" disabled={busy} onClick={reload} className="v21-outline-button">Reload current version</button>
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
  {notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  {!loaded&&!error&&<p role="status">Loading content…</p>}
  {loaded&&<form className="space-y-4" onSubmit={e=>{e.preventDefault();void save();}}>
   <div className="rounded-lg bg-slate-50 p-3 text-sm font-semibold">{saved?'Version '+saved.version+' · '+(saved.published?'Published':'Unpublished'):'Not created yet · No public content'}</div>
   <fieldset disabled={busy||mustReload} className="space-y-4">
    <label className="block text-sm font-semibold">Title<input required maxLength={200} className="mt-1 block w-full rounded-lg border p-3" value={title} onChange={e=>{setTitle(e.target.value);setConfirmed(false);}}/></label>
    <label className="block text-sm font-semibold">Plain-text content<textarea required rows={10} maxLength={30000} className="mt-1 block w-full rounded-lg border p-3" value={body} onChange={e=>{setBody(e.target.value);setConfirmed(false);}}/></label>
    {slug==='home-promotion-banner'&&<p className="text-xs text-slate-600">This displays a reviewed announcement, not an automatic discount. Manage actual discount eligibility and prices in Promotions.</p>}
    <label className="flex gap-2 text-sm font-semibold"><input type="checkbox" checked={published} onChange={e=>{setPublished(e.target.checked);setConfirmed(false);}}/>Make this version public</label>
    <label className="block text-sm font-semibold">Audit reason<textarea required minLength={8} maxLength={400} rows={2} className="mt-1 block w-full rounded-lg border p-3" value={reason} onChange={e=>{setReason(e.target.value);setConfirmed(false);}}/></label>
    <label className="flex gap-2 text-sm"><input type="checkbox" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/>I confirm the reviewed text and the selected publication status.</label>
    <button type="submit" disabled={!eligible} className="rounded-lg bg-[#174C86] px-4 py-3 text-sm font-bold text-white disabled:opacity-50">{busy?'Saving…':published?'Publish content':'Save unpublished content'}</button>
   </fieldset>
  </form>}
 </section>;
}
