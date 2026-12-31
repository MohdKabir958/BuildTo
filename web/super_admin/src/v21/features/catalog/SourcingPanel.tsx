import {useEffect,useRef,useState} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
import {assertFreshCursor,cappedPage,mergePage,TruncationBanner} from '../../lib/pagination';
type Choice={id:string;label:string};
// Exact backend DTO (no guessed aliases): origin is originType plus
// originSupplierId/Name for SUPPLIER, customerId/customerName for
// CUSTOMER, and neither identity for UNKNOWN (older rows).
type OriginType='SUPPLIER'|'CUSTOMER'|'UNKNOWN';
type RequestRow={id:string;publicNumber:string;materialName:string;brandText:string|null;sizeText:string|null;quantityText:string|null;notes:string|null;status:string;version:number;assignedAdminId:string|null;assignedSupplierId:string|null;sourcedProductId:string|null;duplicateOfId:string|null;resolutionNote:string|null;searchContext:string|null;createdAt:string;originType:OriginType;originSupplierId:string|null;originSupplierName:string|null;customerId:string|null;customerName:string|null;history?:{version:number;status:string;createdAt:string;actorId:string;assignedAdminId:string|null;assignedSupplierId:string|null}[];historyTruncated?:boolean};
// Who asked is part of the decision: a supplier asking for a master product
// is not a customer. Older rows may carry no requester identity at all;
// say so instead of guessing "customer".
export function requesterLabel(r:RequestRow):string{
 if(r.originType==='SUPPLIER')
  return 'Supplier: '+(r.originSupplierName??'name not recorded');
 if(r.originType==='CUSTOMER')
  return 'Customer: '+(r.customerName??'name not recorded');
 return 'Requester not recorded (older request)';
}
// A row that breaks the exact DTO is a contract break, not a row to
// guess at: origin/status/identity must agree before it is shown.
export function validateRequestRow(r:unknown):RequestRow{
 const row=r as RequestRow;
 const text=(v:unknown)=>typeof v==='string'&&v.length>0;
 const nullableText=(v:unknown)=>v===null||text(v);
 if(!row||typeof row!=='object'||!text(row.id)||!text(row.publicNumber)||
  !text(row.materialName)||!statuses.includes(row.status)||
  !Number.isInteger(row.version)||row.version<0||!text(row.createdAt)||
  !nullableText(row.brandText)||!nullableText(row.sizeText)||
  !nullableText(row.quantityText)||!nullableText(row.notes)||
  !nullableText(row.assignedAdminId)||!nullableText(row.assignedSupplierId)||
  !nullableText(row.sourcedProductId)||!nullableText(row.duplicateOfId)||
  !nullableText(row.resolutionNote)||!nullableText(row.searchContext)||
  !nullableText(row.originSupplierId)||!nullableText(row.originSupplierName)||
  !nullableText(row.customerId)||!nullableText(row.customerName)||
  (row.history!==undefined&&!Array.isArray(row.history))||
  (row.historyTruncated!==undefined&&typeof row.historyTruncated!=='boolean'))
  throw new Error('Invalid sourcing request');
 if(row.originType==='SUPPLIER'){
  if(!row.originSupplierId||row.customerId!==null)throw new Error('Invalid sourcing origin');
 }else if(row.originType==='CUSTOMER'){
  if(!row.customerId||row.originSupplierId!==null)throw new Error('Invalid sourcing origin');
 }else if(row.originType==='UNKNOWN'){
  if(row.originSupplierId!==null||row.customerId!==null)throw new Error('Invalid sourcing origin');
 }else throw new Error('Invalid sourcing origin');
 return row;
}
const detailLine=(r:RequestRow)=>[r.brandText?'Brand: '+r.brandText:null,r.sizeText?'Size: '+r.sizeText:null,r.quantityText?'Quantity: '+r.quantityText:null].filter(Boolean).join(' · ');
const root='/api/v2/admin/catalog/sourcing',btn='v21-outline-button disabled:opacity-50',field='v21-input mt-1 w-full';
const statuses=['NEW','UNDER_REVIEW','SOURCED','DECLINED','DUPLICATE'];
const message=(e:unknown)=>e instanceof V21ApiError?e.message:'Sourcing request failed. Reload and retry.';
export function SourcingChoice({kind,label,value,onChange,disabled=false,base=root+'/choices/',emptyLabel='Choose / none',allowEmpty=true}:{kind:string;label:string;value:string;onChange:(v:string)=>void;disabled?:boolean;base?:string;emptyLabel?:string;allowEmpty?:boolean}){
 const api=useV21Api(),[search,setSearch]=useState(''),[items,setItems]=useState<Choice[]>([]),[cursor,setCursor]=useState<string|null>(null),[truncated,setTruncated]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false}),[loading,setLoading]=useState(true),[loadingMore,setLoadingMore]=useState(false),[error,setError]=useState('');
 const seenCursors=useRef(new Set<string>()),moreLock=useRef(false);
 const url=(cur:string|null)=>{const q=new URLSearchParams({...(search.trim()?{search:search.trim()}:{}),...(cur?{cursor:cur}:{})}).toString();return base+kind+(q?'?'+q:'');};
 const validChoices=(page:{items:Choice[]})=>{if(page.items.some(x=>!x||typeof x.id!=='string'||!x.id||typeof x.label!=='string'))throw new Error('Invalid choices');};
 useEffect(()=>{const c=new AbortController();setLoading(true);setError('');seenCursors.current.clear();setCursor(null);const timer=setTimeout(()=>{api.get<unknown>(url(null),c.signal).then(r=>{if(c.signal.aborted)return;
  const page=cappedPage<Choice>(r.data,50);validChoices(page);
  const deduped=[...new Map(page.items.map(x=>[x.id,x])).values()];
  setItems(deduped);setCursor(page.nextCursor);
  setTruncated(page.nextCursor?{truncated:false,maybe:false}:page);
 }).catch(e=>{if(!c.signal.aborted){setItems([]);setCursor(null);setTruncated({truncated:false,maybe:false});setError(message(e));}}).finally(()=>{if(!c.signal.aborted)setLoading(false);});},250);return()=>{clearTimeout(timer);c.abort();};},[api,base,kind,search]);
 async function more(){if(!cursor||moreLock.current)return;const requested=cursor;moreLock.current=true;setLoadingMore(true);setError('');
  try{const r=await api.get<unknown>(url(requested));const page=cappedPage<Choice>(r.data,50);validChoices(page);
   // Pre-assert outside the updater: a repeated/A-B-A cursor errors
   // and keeps the loaded choices instead of looping or truncating.
   assertFreshCursor(page.nextCursor,seenCursors.current,requested);
   setItems(old=>{const merged=mergePage(old,page,requested);setCursor(merged.nextCursor);setTruncated({truncated:merged.truncated&&!merged.nextCursor,maybe:false});return merged.items;});
  }catch(e){setError(message(e));}finally{moreLock.current=false;setLoadingMore(false);}}
 return <div className="space-y-1"><label className="block text-sm font-semibold">Search {label}<input aria-label={'Search '+label} className={field} maxLength={100} value={search} disabled={disabled} onChange={e=>setSearch(e.target.value)}/></label><label className="block text-sm font-semibold">{label}<select aria-label={label} className={field} disabled={disabled||loading||!!error} value={value} onChange={e=>onChange(e.target.value)}><option value="" disabled={!allowEmpty}>{emptyLabel}</option>{value&&!items.some(x=>x.id===value)&&<option value={value}>Current selection (not in this list)</option>}{items.map(x=><option key={x.id} value={x.id}>{x.label}</option>)}</select></label>{error&&<p role="alert">{error}</p>}{!loading&&!error&&!items.length&&<p className="text-xs">No matches.</p>}{cursor&&<button type="button" className={btn} disabled={disabled||loadingMore} onClick={()=>void more()}>Load more {label} choices</button>}{truncated.truncated&&!cursor&&<p role="status" className="text-xs font-semibold text-amber-900">Showing the first {items.length} matches. {truncated.maybe?'More may exist beyond this list':'More exist beyond this list'} — refine the search to reach them.</p>}</div>;
}
export function SourcingPanel({onCreateProduct}:{onCreateProduct?:(materialName:string,brandText?:string|null)=>void}={}){
 const api=useV21Api(),lock=useRef(false),seenCursors=useRef(new Set<string>());
 const [filter,setFilter]=useState('NEW'),[rows,setRows]=useState<RequestRow[]>([]),[cursor,setCursor]=useState<string|null>(null),[selected,setSelected]=useState(''),[detailRetry,setDetailRetry]=useState(0),[detailError,setDetailError]=useState(''),[detail,setDetail]=useState<RequestRow|null>(null),[revision,setRevision]=useState(0),[loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState(''),[capped,setCapped]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
 const [status,setStatus]=useState('UNDER_REVIEW'),[admin,setAdmin]=useState(''),[supplier,setSupplier]=useState(''),[product,setProduct]=useState(''),[duplicate,setDuplicate]=useState(''),[note,setNote]=useState('');
 const path=root+(filter?'?status='+filter:'');
 useEffect(()=>{const c=new AbortController();setLoading(true);setRows([]);setCursor(null);seenCursors.current.clear();setCapped({truncated:false,maybe:false});api.get<unknown>(path,c.signal).then(r=>{if(!c.signal.aborted){const page=cappedPage<RequestRow>(r.data,50);page.items.forEach(validateRequestRow);setRows(page.items);setCursor(page.nextCursor);setCapped(page.nextCursor?{truncated:false,maybe:false}:page);}}).catch(e=>{if(!c.signal.aborted)setError(message(e));}).finally(()=>{if(!c.signal.aborted)setLoading(false);});return()=>c.abort();},[api,path,revision]);
 function apply(r:RequestRow){setDetail(r);setStatus(r.status==='NEW'?'UNDER_REVIEW':r.status);setAdmin(r.assignedAdminId??'');setSupplier(r.assignedSupplierId??'');setProduct(r.sourcedProductId??'');setDuplicate(r.duplicateOfId??'');setNote(r.resolutionNote??'');}
 useEffect(()=>{const c=new AbortController();setDetail(null);setDetailError('');if(selected)api.get<unknown>(root+'/'+encodeURIComponent(selected),c.signal).then(r=>{if(!c.signal.aborted)apply(validateRequestRow(r.data));}).catch(e=>{if(!c.signal.aborted)setDetailError(message(e));});return()=>c.abort();},[api,selected,detailRetry]);
 async function more(){if(!cursor||lock.current)return;const requested=cursor;lock.current=true;setBusy(true);try{const r=await api.get<unknown>(path+(filter?'&':'?')+'cursor='+encodeURIComponent(requested));const page=cappedPage<RequestRow>(r.data,50);page.items.forEach(validateRequestRow);assertFreshCursor(page.nextCursor,seenCursors.current,requested);setRows(old=>{const merged=mergePage(old,page,requested);setCursor(merged.nextCursor);setCapped({truncated:merged.truncated&&!merged.nextCursor,maybe:false});return merged.items;});}catch(e){setError(message(e));}finally{lock.current=false;setBusy(false);}}
 async function save(){if(!detail||lock.current)return;lock.current=true;setBusy(true);setError('');setNotice('');try{const body={expectedVersion:detail.version,status,...(admin?{assignedAdminId:admin}:{}),...(status==='UNDER_REVIEW'?{assignedSupplierId:supplier||null}:{}),...(status==='SOURCED'?{sourcedProductId:product}:{}),...(status==='DUPLICATE'?{duplicateOfId:duplicate}:{}),...(status!=='UNDER_REVIEW'&&note.trim()?{resolutionNote:note.trim()}: {})};const r=await api.write<unknown>('PATCH',root+'/'+encodeURIComponent(detail.id),body);apply(validateRequestRow(r.data));setNotice('Sourcing review saved.');setRevision(x=>x+1);}catch(e){setError(message(e));}finally{lock.current=false;setBusy(false);}}
 const editable=detail&&['NEW','UNDER_REVIEW'].includes(detail.status);
 return <section aria-label="Product sourcing queue" className="mt-5 space-y-4 rounded-xl border p-4"><h3 className="text-lg font-bold">Missing-product requests</h3><p className="text-sm text-slate-500">Customers and suppliers ask for these materials; each request says who asked, or that the requester was not recorded for older requests. If the product is not in the master catalog yet, create it in Products, add its gallery photo, publish it, then mark the request as sourced with that exact product.</p>
 <label className="block text-sm font-semibold">Sourcing queue status<select aria-label="Sourcing queue status" className={field} value={filter} disabled={busy} onChange={e=>{setFilter(e.target.value);setSelected('');setError('');setNotice('');}}>{[...statuses,''].map(s=><option key={s} value={s}>{s?humanEnumLabel(s):'All requests'}</option>)}</select></label><button className={btn} type="button" disabled={loading||busy} onClick={()=>{setSelected('');setRevision(x=>x+1);setError('');}}>Reload sourcing queue</button>
 {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-rose-700">{error}</p>}{notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-emerald-700">{notice}</p>}
 {loading?<p role="status">Loading suggestions…</p>:!rows.length?<p>No suggestions in this status.</p>:<div className="grid gap-2 sm:grid-cols-2">{rows.map(r=><button key={r.id} type="button" disabled={busy} onClick={()=>{setSelected(r.id);setError('');}} className="rounded-lg border p-3 text-left"><b>{r.materialName}</b><span className="block text-xs">{r.publicNumber} · {humanEnumLabel(r.status)} · {requesterLabel(r)}</span>{detailLine(r)&&<span className="block text-xs">{detailLine(r)}</span>}{r.notes&&<span className="block truncate text-xs text-slate-500">Note: {r.notes}</span>}</button>)}</div>}
 {capped.truncated&&!cursor&&<TruncationBanner maybe={capped.maybe} shown={rows.length} label="sourcing suggestions"/>}{cursor&&<button type="button" className={btn} disabled={busy||loading} onClick={()=>void more()}>Load more suggestions</button>}
 {selected&&!detail&&(detailError?<div role="alert"><p>{detailError}</p><button type="button" className={btn} onClick={()=>setDetailRetry(x=>x+1)}>Retry request details</button></div>:<p>Loading request details…</p>)}{detail&&<article className="space-y-3 rounded-lg border p-4"><h4 className="font-bold">{detail.materialName} · {humanEnumLabel(detail.status)}</h4><p className="text-sm">{detail.publicNumber} · Version {detail.version}</p><p className="text-sm">Requested by: {requesterLabel(detail)}</p><p className="text-sm">Brand: {detail.brandText??'Not specified'} · Size: {detail.sizeText??'Not specified'} · Quantity: {detail.quantityText??'Not specified'}</p>{detail.searchContext&&<p className="text-sm">Search: {detail.searchContext}</p>}{detail.notes?<p className="whitespace-pre-wrap break-words text-sm">Note: {detail.notes}</p>:<p className="text-sm text-slate-500">Note: none</p>}
 {editable&&onCreateProduct&&<button type="button" className={btn} disabled={busy} onClick={()=>onCreateProduct(detail.materialName,detail.brandText)}>Create master product for “{detail.materialName}”</button>}{editable?<form className="space-y-3" onSubmit={e=>{e.preventDefault();void save();}}><label className="block text-sm font-semibold">Sourcing status<select aria-label="Sourcing status" value={status} className={field} disabled={busy} onChange={e=>setStatus(e.target.value)}>{(detail.status==='NEW'?['UNDER_REVIEW']:statuses.slice(1)).map(s=><option key={s} value={s}>{humanEnumLabel(s)}</option>)}</select></label><SourcingChoice kind="admins" label="Assigned admin" value={admin} onChange={setAdmin} disabled={busy} emptyLabel={detail.assignedAdminId?'Keep assigned admin':'Assign to me (default)'} allowEmpty={!detail.assignedAdminId}/>{status==='UNDER_REVIEW'&&<SourcingChoice kind="suppliers" label="Assigned supplier" value={supplier} onChange={setSupplier} disabled={busy}/>}
 {status==='SOURCED'&&<SourcingChoice kind="products" label="Sourced product" value={product} onChange={setProduct} disabled={busy}/>}
 {status==='DUPLICATE'&&<SourcingChoice kind="duplicates" label="Canonical request" value={duplicate} onChange={setDuplicate} disabled={busy}/>}
 {status!=='UNDER_REVIEW'&&<label className="block text-sm font-semibold">Resolution note<textarea aria-label="Resolution note" className={field} maxLength={1000} required={status==='DECLINED'} value={note} onChange={e=>setNote(e.target.value)}/></label>}<button type="submit" className={btn} disabled={busy||(status==='SOURCED'&&!product)||(status==='DUPLICATE'&&!duplicate)||(status==='DECLINED'&&!note.trim())}>Save sourcing review</button></form>:<><p>{detail.resolutionNote??'No resolution note.'}</p>{detail.sourcedProductId&&<p>Linked product: {detail.sourcedProductId}</p>}{detail.duplicateOfId&&<p>Canonical request: {detail.duplicateOfId}</p>}</>}
 {detail.historyTruncated&&<p role="status" className="text-xs font-semibold text-amber-900">Status history is truncated — older updates exist beyond this list.</p>}<h5 className="font-semibold">Status history</h5><ol className="space-y-1">{detail.history?.map(h=><li key={h.version} className="text-sm">Version {h.version} · {humanEnumLabel(h.status)} · {new Date(h.createdAt).toLocaleString('en-IN',{timeZone:'Asia/Kolkata'})} IST</li>)}</ol></article>}
 </section>;
}
