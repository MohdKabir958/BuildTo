import {useEffect,useRef,useState} from 'react';
import type {FormEvent} from 'react';
import {FileText,RefreshCw} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';

const policies=[
 {slug:'privacy-policy',title:'Privacy policy'},
 {slug:'return-refund-policy',title:'Return & refund policy'},
] as const;
type Slug=typeof policies[number]['slug'];
type Page={slug:string;title:string;body:string;version:number;published:boolean;updatedAt?:string};
type Draft={title:string;body:string;published:boolean;version:number};
type Phase='loading'|'unsupported'|'ready'|'error';
const input='v21-input mt-1 w-full';
const button='v21-outline-button disabled:opacity-50';
const message=(error:unknown)=>error instanceof V21ApiError?error.message:'Could not complete the request. Reload and retry.';
const path=(slug:Slug)=>'/api/v2/admin/content/'+slug;
function parsePage(value:unknown,slug:Slug):Draft{
 if(value===null)return {title:policies.find(p=>p.slug===slug)!.title,body:'',published:false,version:0};
 if(!value||typeof value!=='object')throw new Error('Invalid content response');
 const p=value as Page;
 if(p.slug!==slug||typeof p.title!=='string'||typeof p.body!=='string'||typeof p.published!=='boolean'||!Number.isSafeInteger(p.version)||p.version<1)throw new Error('Invalid content response');
 return {title:p.title,body:p.body,published:p.published,version:p.version};
}

export function PolicyContentPanel(){
 const api=useV21Api();
 const [slug,setSlug]=useState<Slug>('privacy-policy');
 const [revision,setRevision]=useState(0);
 const [phase,setPhase]=useState<Phase>('loading');
 const [draft,setDraft]=useState<Draft|null>(null);
 const [reason,setReason]=useState('');
 const [confirmed,setConfirmed]=useState(false);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [dirty,setDirty]=useState(false);
 const lock=useRef(false);
 const generation=useRef(0);
 useEffect(()=>{
  const controller=new AbortController();
  const current=++generation.current;
  setPhase('loading');setDraft(null);setError('');setNotice('');setReason('');setConfirmed(false);setDirty(false);
  async function load(){
   try{
    const system=await api.get<{apiVersion?:unknown;capabilities?:unknown}>('/api/v2/system',controller.signal);
    if(controller.signal.aborted)return;
    if(system.data?.apiVersion!=='v2'||!Array.isArray(system.data.capabilities)||!system.data.capabilities.includes('content.admin-editor')){
     setPhase('unsupported');return;
    }
    const result=await api.get<Page|null>(path(slug),controller.signal);
    if(controller.signal.aborted||generation.current!==current)return;
    setDraft(parsePage(result.data,slug));setPhase('ready');
   }catch(e){if(!controller.signal.aborted){setError(message(e));setPhase('error');}}
  }
  void load();
  return()=>{controller.abort();generation.current++;};
 },[api,slug,revision]);
 function edit(change:Partial<Draft>){
  setDraft(old=>old?{...old,...change}:null);setDirty(true);setConfirmed(false);setNotice('');
 }
 function reload(){
  if(busy)return;
  if(dirty&&!window.confirm('Discard unsaved policy edits and load the latest version?'))return;
  setRevision(n=>n+1);
 }
 function choose(next:Slug){
  if(next===slug||busy)return;
  if(dirty&&!window.confirm('Discard unsaved policy edits?'))return;
  setSlug(next);
 }
 const valid=phase==='ready'&&draft!==null&&dirty&&draft.title.trim().length>0&&draft.body.trim().length>0&&reason.trim().length>=8&&(!draft.published||confirmed);
 async function save(event:FormEvent<HTMLFormElement>){
  event.preventDefault();
  if(!valid||!draft||lock.current)return;
  const current=generation.current;
  lock.current=true;setBusy(true);setError('');setNotice('');
  try{
   const result=await api.write<Page>('PUT',path(slug),{title:draft.title.trim(),body:draft.body,published:draft.published,expectedVersion:draft.version,reason:reason.trim()});
   if(generation.current!==current)return;
   const saved=parsePage(result.data,slug);
   if(saved.version!==draft.version+1||saved.published!==draft.published)throw new Error('Unverified write response');
   setDraft(saved);setDirty(false);setReason('');setConfirmed(false);
   setNotice(saved.published?'Published successfully. The customer app can read this policy.':'Draft saved. It is not visible to customers.');
  }catch(e){
   if(generation.current!==current)return;
   setError((e instanceof V21ApiError&&e.status===409?'Another administrator changed this policy. Reload before editing again.':message(e)+' Reload to verify the current version before another write.'));
   setPhase('error');setConfirmed(false);
  }finally{lock.current=false;setBusy(false);}
 }
 return <section aria-label="Customer policy publishing" className="v21-surface rounded-[24px] border border-slate-200 bg-white p-5 shadow-sm sm:p-7">
  <div className="flex flex-wrap items-start justify-between gap-4">
   <div className="flex gap-3"><FileText size={25} className="mt-1 shrink-0 text-[#174C86]"/><div>
    <h2 className="text-xl font-extrabold text-[#173251]">Customer policies</h2>
    <p className="mt-1 text-sm text-slate-600">Manage the approved documents displayed in the customer app. Product-specific return terms are managed separately in Delivery.</p>
   </div></div>
   <button type="button" className={button} disabled={busy||phase==='loading'} onClick={reload}><RefreshCw className="mr-2 inline" size={16}/>Reload policy</button>
  </div>
  <div className="mt-5 flex flex-wrap gap-2" role="group" aria-label="Policy document">
   {policies.map(p=><button key={p.slug} type="button" aria-pressed={slug===p.slug} disabled={busy} className={'rounded-xl px-4 py-2 text-sm font-semibold '+(slug===p.slug?'bg-[#174C86] text-white':'border border-slate-200')} onClick={()=>choose(p.slug)}>{p.title}</button>)}
  </div>
  {phase==='loading'&&<p className="mt-5 text-sm text-slate-500" role="status">Loading policy…</p>}
  {phase==='unsupported'&&<p className="mt-5 rounded-xl bg-slate-50 p-4 text-sm text-slate-600">Policy editing is not supported by the connected backend. Update the service, then reload.</p>}
  {error&&<p className="mt-4 rounded-xl bg-rose-50 p-4 text-sm text-rose-800" role="alert">{error}</p>}
  {notice&&<p className="mt-4 text-sm font-semibold text-emerald-700" role="status">{notice}</p>}
  {draft&&<form onSubmit={save} className="mt-5 space-y-4">
   <div className="flex flex-wrap gap-2 text-sm font-semibold">
    <span className="rounded-full bg-slate-100 px-3 py-1">{draft.version===0?'Not created':'Version '+draft.version}</span>
    <span className="rounded-full bg-slate-100 px-3 py-1">{draft.published?'Publish on save':'Draft on save'}</span>
   </div>
   <fieldset disabled={busy||phase!=='ready'} className="space-y-4 disabled:opacity-70">
    <label className="block text-sm font-semibold">Policy title<input className={input} maxLength={200} required value={draft.title} onChange={e=>edit({title:e.target.value})}/></label>
    <label className="block text-sm font-semibold">Approved policy text<textarea className={input+' min-h-[240px] resize-y'} maxLength={30000} required value={draft.body} onChange={e=>edit({body:e.target.value})} placeholder="Enter the approved plain-text policy. No policy is generated automatically."/></label>
    <p className="text-right text-xs text-slate-500">{draft.body.length.toLocaleString()} / 30,000 characters</p>
    <label className="flex items-start gap-3 rounded-xl border p-3 text-sm"><input type="checkbox" className="mt-1" checked={draft.published} onChange={e=>edit({published:e.target.checked})}/><span><strong>Publish to customers on save</strong><br/>Turning this off saves a draft or removes the current policy from public view.</span></label>
    {draft.published&&<label className="flex items-start gap-3 text-sm"><input type="checkbox" className="mt-1" checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}/><span>I confirm that this exact wording has been approved for public use.</span></label>}
    <label className="block text-sm font-semibold">Audit reason<input className={input} minLength={8} maxLength={400} required value={reason} onChange={e=>{setReason(e.target.value);}} placeholder="Explain the approved policy update"/></label>
    <button type="submit" disabled={!valid||busy} className="rounded-xl bg-[#174C86] px-5 py-3 text-sm font-bold text-white disabled:opacity-50">{busy?'Saving…':draft.published?'Publish approved policy':'Save draft'}</button>
   </fieldset>
  </form>}
 </section>;
}
