import {useCallback,useEffect,useRef,useState} from 'react';
import type {FormEvent} from 'react';
import {FileClock,RefreshCw} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {assertFreshCursor,cappedPage,mergePage,TruncationBanner} from '../../lib/pagination';
import {humanEnumLabel,roleLabel} from '../../lib/labels';

type AuditRow={
  id:string;createdAt:string;actorRole:string|null;actorUserId:string|null;
  action:string;entityType:string;entityId:string;
};
const input='rounded-lg border border-slate-300 px-3 py-2 text-sm';
const message=(e:unknown)=>e instanceof V21ApiError
  ?e.status===403?'Only platform owners and auditors may inspect the audit trail.':e.message
  :'Audit history could not be loaded. No data was changed.';

export function AuditPanel(){
  const api=useV21Api();
  const [items,setItems]=useState<AuditRow[]>([]);
  const [cursor,setCursor]=useState<string|null>(null);
  const [capped,setCapped]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
  const [entityType,setEntityType]=useState('');
  const [action,setAction]=useState('');
  const [applied,setApplied]=useState({entityType:'',action:''});
  const [loading,setLoading]=useState(true);
  const seenCursors=useRef(new Set<string>());
  const [error,setError]=useState('');
  const load=useCallback(async(reset:boolean,next?:string,signal?:AbortSignal)=>{
    setLoading(true);setError('');
    const q=new URLSearchParams({limit:'25'});
    if(applied.entityType)q.set('entityType',applied.entityType);
    if(applied.action)q.set('action',applied.action);
    if(next)q.set('cursor',next);
    try{
      const response=await api.get<unknown>('/api/v2/admin/audit?'+q.toString(),signal);
      // Exact DTO: hasMore/truncated are booleans and hasMore agrees
      // with nextCursor; a contradiction is a contract break.
      const raw=response.data as {hasMore?:unknown;truncated?:unknown;nextCursor?:unknown};
      if(!raw||typeof raw!=='object'||typeof raw.hasMore!=='boolean'||
       typeof raw.truncated!=='boolean'||
       raw.hasMore!==(raw.nextCursor!==null&&raw.nextCursor!==undefined))
       throw new Error('Invalid audit page');
      const page=cappedPage<AuditRow>(response.data,25);
      if(!signal?.aborted){
        if(reset){
          seenCursors.current.clear();
          setItems(page.items);
          setCursor(page.nextCursor);
          setCapped(page.nextCursor?{truncated:false,maybe:false}:page);
        }else{
          // Repeated cursor: error and retain rows/cursor, never silently
          // present a truncated trail as complete.
          assertFreshCursor(page.nextCursor,seenCursors.current,next??null);
          setItems(old=>{const merged=mergePage(old,page,next??null);
            setCursor(merged.nextCursor);
            setCapped({truncated:merged.truncated&&!merged.nextCursor,maybe:false});
            return merged.items;});
        }
      }
    }catch(e){if(!signal?.aborted)setError(message(e));}
    finally{if(!signal?.aborted)setLoading(false);}
  },[api,applied]);
  useEffect(()=>{
    const c=new AbortController();
    void load(true,undefined,c.signal);
    return ()=>c.abort();
  },[load]);
  function submit(event:FormEvent<HTMLFormElement>){
    event.preventDefault();
    setApplied({entityType:entityType.trim(),action:action.trim()});
  }
  return <section className="v21-surface rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div className="flex items-center gap-2"><FileClock aria-hidden="true" className="text-[#174C86]"/>
        <div><h2 className="text-xl font-extrabold tracking-tight text-[#173251]">Audit trail</h2>
          <p className="mt-1 text-sm text-slate-500">Owner / auditor only. Read-only; private before/after snapshots and IP hashes are never sent to the browser.</p>
        </div>
      </div>
      <button type="button" aria-label="Refresh audit history" onClick={()=>void load(true)}
        className="inline-flex items-center gap-2 rounded-lg border border-slate-300 px-3 py-2 text-sm font-semibold"><RefreshCw size={16}/>Refresh</button>
    </header>
    <form onSubmit={submit} className="my-6 flex flex-wrap items-end gap-3">
      <label className="flex flex-col gap-1 text-xs font-semibold">Entity type
        <input className={input} maxLength={100} value={entityType} onChange={e=>setEntityType(e.target.value)} placeholder="e.g. Supplier" pattern="[A-Za-z][A-Za-z0-9_-]*"/>
      </label>
      <label className="flex flex-col gap-1 text-xs font-semibold">Action
        <input className={input} maxLength={120} value={action} onChange={e=>setAction(e.target.value)} placeholder="e.g. ADMIN_ACCESS_GRANTED" pattern="[A-Z][A-Z0-9_]*"/>
      </label>
      <button className="rounded-lg bg-[#174C86] px-4 py-2.5 text-sm font-semibold text-white" type="submit">Apply filters</button>
    </form>
    {error&&<p role="alert" className="mb-4 rounded-lg bg-rose-50 p-3 text-sm text-rose-800">{error}</p>}
    {loading&&<p role="status" className="text-sm text-slate-500">Loading verified audit events…</p>}
    {!loading&&items.length===0&&<p className="py-12 text-center text-sm text-slate-500">No matching audit events.</p>}
    {items.length>0&&<div className="overflow-x-auto">
      <table className="min-w-[800px] w-full text-left text-sm">
        <thead><tr className="border-b border-slate-200 text-xs uppercase text-slate-500">
          <th scope="col" className="py-3">Recorded</th><th scope="col">Action</th>
          <th scope="col">Entity</th><th scope="col">Actor</th></tr></thead>
        <tbody>{items.map(item=><tr key={item.id} className="border-b border-slate-100 align-top">
          <td className="py-3 pr-4 whitespace-nowrap">{new Date(item.createdAt).toLocaleString('en-IN')}</td>
          <td className="py-3 pr-4 font-semibold">{humanEnumLabel(item.action)}</td>
          <td className="py-3 pr-4">{humanEnumLabel(item.entityType)}<span className="block break-all font-mono text-xs text-slate-500">{item.entityId}</span></td>
          <td className="py-3">{item.actorRole?roleLabel(item.actorRole):'System'}<span className="block break-all font-mono text-xs text-slate-500">{item.actorUserId||'No staff actor'}</span></td>
        </tr>)}</tbody>
      </table>
    </div>}
    {capped.truncated&&!cursor&&<TruncationBanner maybe={capped.maybe} shown={items.length} label="audit events"/>}{cursor&&<div className="mt-5 flex justify-center">
      <button type="button" disabled={loading} onClick={()=>void load(false,cursor)}
        className="rounded-lg border border-slate-300 px-4 py-2 text-sm font-semibold disabled:opacity-50">Load older events</button>
    </div>}
  </section>;
}
