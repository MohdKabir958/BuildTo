import {useCallback,useEffect,useRef,useState} from 'react';
import type {FormEvent} from 'react';
import {Headphones,RefreshCw,ShieldAlert} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {ContentAdminPanel} from './ContentAdminPanel';
import {asPage,assertFreshCursor,cappedPage,mergePage,TruncationBanner} from '../../lib/pagination';
import {decimalsEqual} from '../../lib/precision';
import {humanEnumLabel as human} from '../../lib/labels';
type Case={id:string;publicNumber:string;orderId:string|null;subject:string;priority:string;status:string;createdAt:string;resolvedAt:string|null};
type Message={id:string;authorId:string;body:string;internal:boolean;createdAt:string};
type ReplacementLine={orderItemId:string;sku:string;name:string;unitCode:string;quantity:string;minSellableQty:string;maxSellableQty:string;sellableQty?:string;segregatedQty?:string};
type Replacement={id:string;shipmentNumber:string;status:string;warehouseId:string;warehouseName:string|null;canCancel:boolean;items:ReplacementLine[]};
type ShipmentReview={shipmentId:string;warehouseId:string|null;disposition:'PENDING'|'REPLACE'|'LEAVE_UNDELIVERED';replacementShipmentId?:string|null;replacement?:Replacement|null;note?:string;custody?:string;items:{orderItemId:string;quantity:string}[]};
type CaseDetail=Case&{messages:Message[];shipmentReview?:ShipmentReview|null};
type Return={id:string;supplierOrderId:string;reason:string;status:string;financialStatus:string;resolutionNote:string|null;items:{orderItemId:string;quantity:string;receivedQuantity?:string|null;receiptCondition?:string|null}[];createdAt:string};
type Review={id:string;supplierId:string;supplierOrderId:string;rating:number;comment:string|null;status:string;createdAt:string};
type Tab='cases'|'returns'|'reviews';
type Pending={kind:Tab|'shipment';id:string;decision:string;note:string;custody?:string};
type Cancellation={caseId:string;replacement:Replacement;quantities:Record<string,string>;note:string;custody:string;confirmed:boolean;uncertain:boolean};
const decimal=(v:string):bigint|null=>{if(!/^[0-9]{1,14}(?:\.[0-9]{1,3})?$/.test(v))return null;const [whole,fraction='']=v.split('.');return BigInt(whole)*1000n+BigInt(fraction.padEnd(3,'0'));};
const canCancelReplacement=(r:Replacement|null|undefined):r is Replacement=>Boolean(r&&r.canCancel===true&&['PLANNED','PACKED'].includes(r.status)&&r.id&&r.warehouseId&&Array.isArray(r.items)&&r.items.length&&r.items.every(i=>typeof i.minSellableQty==='string'&&typeof i.maxSellableQty==='string'&&decimal(i.minSellableQty)!==null&&decimal(i.maxSellableQty)!==null));
const validCancellation=(c:Cancellation)=>c.confirmed&&c.note.trim().length>=12&&c.custody.trim().length>=12&&c.replacement.items.every(i=>{const q=decimal(c.quantities[i.orderItemId]??''),min=decimal(i.minSellableQty),max=decimal(i.maxSellableQty);return q!==null&&min!==null&&max!==null&&q>=min&&q<=max;});
const asDate=(s:string)=>new Date(s).toLocaleString();
const show=(e:unknown)=>e instanceof V21ApiError?
 e.code==='REPLACEMENT_STOCK_UNAVAILABLE'?'Fresh eligible warehouse stock is insufficient or unavailable. Verify stock before authorizing replacement, or record the reviewed undelivered outcome.':e.status===403?'Support management permission is required.':e.status===409?'The item changed or cannot transition from its current state. Reload the queue.':e.message:
 'Support data is unavailable. Check the connection.';
export function SupportAdminPanel({initialId}:{initialId?:string}={}){
 const api=useV21Api();
 const [tab,setTab]=useState<Tab>('cases');
 const [showContent,setShowContent]=useState(false);
 const [cases,setCases]=useState<Case[]>([]);
 const [returns,setReturns]=useState<Return[]>([]);
 const [reviews,setReviews]=useState<Review[]>([]);
 const [reviewStatus,setReviewStatus]=useState<'PENDING'|'PUBLISHED'|'HIDDEN'|'REJECTED'>('PENDING');
 const [detailId,setDetailId]=useState(initialId??'');
 const selectedCase=useRef(initialId??'');
 const saveLock=useRef(false);
 const seenCaseCursors=useRef(new Set<string>());
 function selectCase(id:string){if(saveLock.current)return;selectedCase.current=id;setDetailId(id);setDetail(null);setResponseText('');setInternal(false);setPending(null);setCancellation(null);setError('');}
 const [detail,setDetail]=useState<CaseDetail|null>(null);
 const [loading,setLoading]=useState(true);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [pending,setPending]=useState<Pending|null>(null);
 const [cancellation,setCancellation]=useState<Cancellation|null>(null);
 const [lockedAttempts,setLockedAttempts]=useState<Record<string,Cancellation>>({});
 const attemptKey=(caseId:string,replacementId:string)=>caseId+':'+replacementId;
 const [responseText,setResponseText]=useState('');
 const [internal,setInternal]=useState(false);
 const [queueLoading,setQueueLoading]=useState<Record<Tab,boolean>>({cases:true,returns:true,reviews:true});
 const [queueErrors,setQueueErrors]=useState<Partial<Record<Tab,string>>>({});
 const [caseCursor,setCaseCursor]=useState<string|null>(null);
 type Cap={truncated:boolean;maybe:boolean};
 const [truncated,setTruncated]=useState<{cases:Cap;returns:Cap;reviews:Cap}>({cases:{truncated:false,maybe:false},returns:{truncated:false,maybe:false},reviews:{truncated:false,maybe:false}});
 const [paging,setPaging]=useState(false);
 const load=useCallback(async(signal?:AbortSignal)=>{
  setLoading(true);setError('');seenCaseCursors.current.clear();setQueueErrors({});setQueueLoading({cases:true,returns:true,reviews:true});
  const run=async(kind:Tab,work:()=>Promise<void>)=>{
   try{await work();}catch(e){if(!signal?.aborted)setQueueErrors(old=>({...old,[kind]:show(e)}));}
   finally{if(!signal?.aborted)setQueueLoading(old=>({...old,[kind]:false}));}
  };
  await Promise.all([
   run('cases',async()=>{
    const response=await api.get<unknown>('/api/v2/admin/support/cases?page=true',signal);
    const page=cappedPage<Case>(response.data,100);
    // Banner only when no cursor can page further; a cursor means
    // "Load more" is the honest path, not a truncation warning.
    if(!signal?.aborted){setCases(page.items);setCaseCursor(page.nextCursor);
     setTruncated(old=>({...old,cases:page.nextCursor?{truncated:false,maybe:false}:page}));}
   }),
   run('returns',async()=>{
    const response=await api.get<unknown>('/api/v2/admin/returns',signal);
    const page=cappedPage<Return>(response.data,100);
    if(!signal?.aborted){setReturns(page.items);setTruncated(old=>({...old,returns:page}));}
   }),
   run('reviews',async()=>{
    const response=await api.get<unknown>('/api/v2/admin/reviews?status='+reviewStatus,signal);
    const page=cappedPage<Review>(response.data,100);
    if(!signal?.aborted){setReviews(page.items);setTruncated(old=>({...old,reviews:page}));}
   })
  ]);
  if(!signal?.aborted)setLoading(false);
 },[api,reviewStatus]);
 async function moreCases(){
  if(!caseCursor||paging||loading||busy)return;
  setPaging(true);setError('');
  try{
   const response=await api.get<{items:Case[];nextCursor:string|null;truncated?:boolean;hasMore?:boolean}>('/api/v2/admin/support/cases?page=true&cursor='+encodeURIComponent(caseCursor));
   if(!Array.isArray(response.data.items)||!(typeof response.data.nextCursor==='string'||response.data.nextCursor===null))
    throw new Error('Invalid case page');
   // Repeated/A-B-A cursor = contract break, pre-asserted outside
   // the updater (no silent cap, loaded cases retained).
   assertFreshCursor(response.data.nextCursor,seenCaseCursors.current,caseCursor);
   setCases(old=>{const merged=mergePage(old,asPage(response.data),caseCursor);setCaseCursor(merged.nextCursor);
    setTruncated(prev=>({...prev,cases:{truncated:merged.truncated&&!merged.nextCursor,maybe:false}}));
    return merged.items;});
  }catch(e){setError(show(e));}finally{setPaging(false);}
 }
 const loadDetail=useCallback(async(id:string,signal?:AbortSignal)=>{
  try{
   const response=await api.get<CaseDetail>('/api/v2/admin/support/cases/'+encodeURIComponent(id),signal);
   if(!Array.isArray(response.data.messages))throw new Error('Invalid support detail');
   if(!signal?.aborted&&selectedCase.current===id&&response.data.id===id){
    setDetail(response.data);
    const r=response.data.shipmentReview?.replacement;
    if(r&&['CANCELLED','DISPATCHED','OUT_FOR_DELIVERY','DELIVERED','PARTIALLY_DELIVERED','FAILED'].includes(r.status)){
     const key=id+':'+r.id;
     setLockedAttempts(old=>{if(!old[key])return old;const next={...old};delete next[key];return next;});
     setCancellation(old=>old?.caseId===id&&old.replacement.id===r.id?null:old);
    }
    return response.data;
   }
  }catch(e){if(!signal?.aborted&&selectedCase.current===id){setDetail(null);setError(show(e));}}
 },[api]);
 useEffect(()=>{const c=new AbortController();void load(c.signal);return ()=>c.abort();},[load]);
 useEffect(()=>{
  if(!detailId)return;
  const c=new AbortController();setDetail(null);void loadDetail(detailId,c.signal);
  return ()=>c.abort();
 },[detailId,loadDetail]);
 async function save(fn:()=>Promise<unknown>,success:string){
  if(saveLock.current)return;
  saveLock.current=true;
  setBusy(true);setError('');setNotice('');
  try{
   await fn();setPending(null);setResponseText('');setInternal(false);await load();
   if(selectedCase.current)await loadDetail(selectedCase.current);
   setNotice(success);
  }catch(e){setError(show(e));}
  finally{saveLock.current=false;setBusy(false);}
 }
 async function submitCancellation(e:FormEvent<HTMLFormElement>){
  e.preventDefault();
  const c=cancellation;
  if(!c||!validCancellation(c)||saveLock.current||selectedCase.current!==c.caseId)return;
  const current=detail?.shipmentReview?.replacement;
  const key=attemptKey(c.caseId,c.replacement.id);
  if(!c.uncertain&&(!canCancelReplacement(current)||current.id!==c.replacement.id||lockedAttempts[key]))return;
  if(c.uncertain&&lockedAttempts[key]!==c)return;
  saveLock.current=true;setBusy(true);setError('');setNotice('');
  try{
   await api.write('POST','/api/v2/admin/support/cases/'+encodeURIComponent(c.caseId)+'/replacements/'+encodeURIComponent(c.replacement.id)+'/cancel',
    {warehouseId:c.replacement.warehouseId,lines:c.replacement.items.map(i=>({orderItemId:i.orderItemId,sellableQty:c.quantities[i.orderItemId]})),note:c.note.trim(),custody:c.custody.trim()});
   setCancellation(null);
   setLockedAttempts(old=>{const next={...old};delete next[key];return next;});
   await load();await loadDetail(c.caseId);
   setNotice('Replacement cancellation recorded. Review the current shipment status.');
  }catch(e){
   const uncertain=!(e instanceof V21ApiError)||e.status===0||e.status>=500||e.code==='INVALID_RESPONSE';
   const locked=c.uncertain?c:{...c,uncertain:true};
   if(uncertain||c.uncertain){setLockedAttempts(old=>({...old,[key]:locked}));setCancellation(locked);}
   else setCancellation(null);
   const refreshed=await loadDetail(c.caseId);
   const replacement=refreshed?.shipmentReview?.replacement;
   if(replacement?.id===c.replacement.id&&['CANCELLED','DISPATCHED','OUT_FOR_DELIVERY','DELIVERED','PARTIALLY_DELIVERED','FAILED'].includes(replacement.status)){
    setCancellation(null);
    setNotice('Shipment state refreshed. Review the current status before taking further action.');
   }else setError(uncertain||c.uncertain?'Cancellation outcome uncertain. Retry the exact confirmed decision or close and check later.':show(e));
  }finally{saveLock.current=false;setBusy(false);}
 }
 async function refreshConversation(){
  if(saveLock.current)return;
  saveLock.current=true;setBusy(true);setError('');
  try{
   await load();
   if(selectedCase.current){
    const refreshed=await loadDetail(selectedCase.current);
    const replacement=refreshed?.shipmentReview?.replacement;
    if(refreshed&&cancellation&&!cancellation.uncertain&&(!canCancelReplacement(replacement)||replacement.id!==cancellation.replacement.id))setCancellation(null);
   }
  }finally{saveLock.current=false;setBusy(false);}
 }
 function confirm(e:FormEvent<HTMLFormElement>){
  e.preventDefault();if(!pending)return;
  const p=pending;
  if(p.kind==='shipment')void save(
    ()=>api.write('POST','/api/v2/admin/support/cases/'+encodeURIComponent(p.id)+'/shipment-disposition',
     {disposition:p.decision,note:p.note.trim(),custody:p.custody?.trim()}),
    'Shipment disposition recorded. No financial adjustment was issued.');
   if(p.kind==='cases')void save(
   ()=>api.write('PATCH','/api/v2/admin/support/cases/'+encodeURIComponent(p.id),
    {status:p.decision,...(p.note.trim()?{note:p.note.trim()}:{})}),
   'Support case status updated. Resolution notes are public to the customer.');
  if(p.kind==='returns')void save(
   ()=>api.write('POST','/api/v2/admin/returns/'+encodeURIComponent(p.id)+'/review',
    {decision:p.decision,note:p.note.trim()}),
   'Return claim reviewed. This does not initiate a refund, credit note or restock.');
  if(p.kind==='reviews')void save(
   ()=>api.write('POST','/api/v2/admin/reviews/'+encodeURIComponent(p.id)+'/moderate',{decision:p.decision}),
   'Supplier review moderation completed.');
 }
 function sendMessage(e:FormEvent<HTMLFormElement>){
  e.preventDefault();if(!detail||detail.id!==detailId||detail.id!==selectedCase.current||responseText.trim().length<2)return;
  void save(()=>api.write('POST','/api/v2/admin/support/cases/'+encodeURIComponent(detailId)+'/messages',
   {message:responseText.trim(),internal}),internal?'Private internal note saved.':'Customer-visible response saved.');
 }
 return <div className="space-y-5">
  <button type="button" className="v21-outline-button" disabled={busy} aria-expanded={showContent} onClick={()=>{if(showContent&&!window.confirm("Close the content editor? Unsaved edits will be lost."))return;setShowContent(v=>!v);}}>Customer policies & announcements</button>
  {showContent&&<ContentAdminPanel/>}
  <div className="v21-surface rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
   <div className="flex flex-wrap justify-between gap-3"><div className="flex items-center gap-3"><Headphones size={23} className="text-[#174C86]"/><div><h2 className="text-xl font-extrabold tracking-tight text-[#173251]">Customer care and trust</h2>
    <p className="text-sm text-slate-500">Support cases, return decisions and independent supplier review moderation.</p></div></div><button disabled={loading||paging||busy} type="button" onClick={()=>void refreshConversation()} className="rounded-lg border px-4 py-2 text-sm font-bold disabled:opacity-50"><RefreshCw size={16} className="mr-1 inline"/>Refresh</button></div>
   <div role="tablist" aria-label="Support queues" className="mt-5 flex flex-wrap gap-2">
    {(['cases','returns','reviews'] as const).map(t=><button type="button" role="tab" key={t} aria-selected={tab===t} disabled={busy||Boolean(cancellation)} onClick={()=>{setTab(t);setPending(null);setError('');}} className={'rounded-lg px-4 py-2 text-sm font-bold '+(tab===t?'bg-[#174C86] text-white':'border')}>{t==='cases'?'Support cases':t==='returns'?'Return claims':'Supplier reviews'} ({t==='cases'?cases.length:t==='returns'?returns.length:reviews.length})</button>)}
   </div>
   {error&&<p role="alert" className="mt-4 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
   {notice&&<p role="status" className="mt-4 rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
   {queueLoading[tab]?<p role="status" className="mt-5 text-sm">Loading selected queue…</p>:queueErrors[tab]?<p role="alert" className="mt-5 text-sm">{queueErrors[tab]} <button type="button" disabled={loading||paging} onClick={()=>void load()} className="underline">Retry</button></p>:<>
    {tab==='cases'&&<div className="mt-4 space-y-3">{truncated.cases.truncated&&<TruncationBanner maybe={truncated.cases.maybe} shown={cases.length} label="support cases"/>}{cases.map(c=><article key={c.id} className="rounded-xl border border-slate-200 p-4"><div className="flex flex-wrap justify-between gap-2">
     <div><b className="text-sm">{c.publicNumber} · {c.subject}</b><p className="mt-1 text-xs text-slate-500">{human(c.priority)} · {human(c.status)} · {asDate(c.createdAt)}</p></div>
     <button type="button" className="rounded-lg border px-3 py-2 text-xs font-bold" disabled={busy} onClick={()=>selectCase(c.id)}>Open conversation</button>
    </div></article>)}{cases.length===0&&<p className="py-5 text-sm text-slate-500">No open support cases.</p>}{caseCursor&&<button type="button" disabled={paging||loading||busy} className="v21-outline-button" onClick={()=>void moreCases()}>Load more support cases</button>}</div>}
    {tab==='returns'&&<div className="mt-4 space-y-3">{truncated.returns.truncated&&<TruncationBanner maybe={truncated.returns.maybe} shown={returns.length} label="return claims"/>}{returns.map(r=><article key={r.id} className="rounded-xl border border-slate-200 p-4">
     <div className="flex flex-wrap justify-between gap-3"><div><b className="text-sm">Return {r.id.slice(0,8)}… · {human(r.status)}</b><p className="mt-2 text-sm">{r.reason}</p><p className="mt-1 text-xs text-slate-500">Received / requested: {r.items.map(i=>(i.receivedQuantity??'unverified')+' / '+i.quantity).join(', ')} · {human(r.financialStatus)}</p></div>
      <div className="flex flex-wrap gap-2">{['REQUESTED','UNDER_REVIEW'].includes(r.status)&&(['REVIEW','APPROVE','REJECT'] as const).map(decision=><button key={decision} type="button" className="rounded-lg border px-3 py-2 text-xs font-bold" onClick={()=>setPending({kind:'returns',id:r.id,decision,note:''})}>{human(decision)}</button>)}{r.status==='RECEIVED'&&r.items.some(i=>i.receivedQuantity==null||!decimalsEqual(i.receivedQuantity,i.quantity)||!i.receiptCondition?.trim())&&<button type="button" disabled={busy} className="rounded-lg border px-3 py-2 text-sm font-bold" onClick={()=>setPending({kind:'returns',id:r.id,decision:'RECOVER_RECEIPT',note:''})}>Reopen incomplete receipt</button>}</div>
     </div></article>)}{returns.length===0&&<p className="py-5 text-sm text-slate-500">No return claims awaiting support.</p>}</div>}
    {tab==='reviews'&&<div className="mt-4 space-y-3"><label className="text-sm font-semibold">Review status <select disabled={busy||loading} value={reviewStatus} onChange={e=>{setReviews([]);setPending(null);setReviewStatus(e.target.value as typeof reviewStatus);}} className="rounded-lg border p-2"><option value="PENDING">Pending</option><option value="PUBLISHED">Published</option><option value="HIDDEN">Hidden</option><option value="REJECTED">Rejected</option></select></label>{truncated.reviews.truncated&&<TruncationBanner maybe={truncated.reviews.maybe} shown={reviews.length} label="supplier reviews"/>}{reviews.map(r=><article key={r.id} className="rounded-xl border border-slate-200 p-4">
     <p className="text-sm font-bold">{r.rating} / 5 · Supplier {r.supplierId.slice(0,8)}…</p>
     <p className="mt-2 whitespace-pre-wrap text-sm">{r.comment||'No written comment.'}</p>
      <div className="mt-3 flex flex-wrap gap-2">{(r.status==='PUBLISHED'?['HIDE']:r.status==='HIDDEN'?['PUBLISH']:r.status==='REJECTED'?[]:['PUBLISH','REJECT']).map(decision=><button type="button" key={decision} onClick={()=>setPending({kind:'reviews',id:r.id,decision,note:''})} className="rounded-lg border px-3 py-2 text-xs font-bold">{decision==='PUBLISH'?'Publish review':decision==='HIDE'?'Hide review':'Reject review'}</button>)}</div>
    </article>)}{reviews.length===0&&<p className="py-5 text-sm text-slate-500">No reviews in this status.</p>}</div>}
   </>}
   <p className="mt-4 text-xs text-slate-500">Support cases load in pages of 100. Returns and reviews show up to 100 entries. Counts refer to loaded records, not platform-wide totals.</p>
  </div>
  {detailId&&tab==='cases'&&<section aria-label="Support conversation" className="v21-surface rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
   <div className="flex justify-between gap-2"><h3 className="font-extrabold">{detail?.publicNumber||'Loading conversation…'}</h3><button type="button" className="text-sm font-bold text-[#174C86]" disabled={busy} onClick={()=>selectCase('')}>Close</button></div>
   {detail&&detail.id===detailId&&<>
    <h4 className="mt-3 text-sm font-bold">{detail.subject} · {human(detail.status)}</h4>
    {detail.publicNumber.startsWith('SUP-SH-')&&<p role="status" className="mt-3 rounded-lg border border-amber-300 bg-amber-50 p-3 text-sm">All-rejected handover review: verify carrier custody and physical stock disposition, and record the authorized next step. Generic case status changes never authorize shipment allocation. Only explicit shipment disposition can allocate fresh replacement stock; neither action issues a refund or settlement.</p>}
    {detail.shipmentReview&&<section aria-label="Shipment disposition" className="mt-3 space-y-2 rounded-xl border p-3 text-sm">
      <p className="font-bold">Shipment disposition: {human(detail.shipmentReview.disposition)}</p>
      <p className="break-all">Shipment: {detail.shipmentReview.shipmentId}</p>
      <p className="break-all">Original warehouse: {detail.shipmentReview.warehouseId??'Unavailable'}</p>
      {detail.shipmentReview.items.map(i=><p key={i.orderItemId} className="break-all">Rejected item {i.orderItemId}: {i.quantity}</p>)}
      {detail.shipmentReview.disposition==='PENDING'?<div className="flex flex-wrap gap-2">
       <button type="button" disabled={busy||!detail.shipmentReview.warehouseId} onClick={()=>setPending({kind:'shipment',id:detail.id,decision:'REPLACE',note:'',custody:''})} className="rounded-lg border px-3 py-2 font-bold">Authorize exact replacement</button>
       <button type="button" disabled={busy} onClick={()=>setPending({kind:'shipment',id:detail.id,decision:'LEAVE_UNDELIVERED',note:'',custody:''})} className="rounded-lg border px-3 py-2 font-bold">Record reviewed undelivered outcome</button>
      </div>:<><p>{detail.shipmentReview.note}</p><p>Custody: {detail.shipmentReview.custody}</p>{detail.shipmentReview.replacementShipmentId&&<p className="break-all">Allocated replacement: {detail.shipmentReview.replacementShipmentId}</p>}</>}
     </section>}
     {detail.shipmentReview?.replacement&&<section aria-label="Authorized replacement" className="mt-3 space-y-3 rounded-xl border p-4 text-sm">
      <h4 className="font-bold">Authorized replacement shipment</h4>
      <p>Shipment number: {detail.shipmentReview.replacement.shipmentNumber}</p>
      <p>Warehouse: {detail.shipmentReview.replacement.warehouseName??'Name unavailable'}</p>
      <p>Current status: {human(detail.shipmentReview.replacement.status)}</p>
      {detail.shipmentReview.replacement.items.map(i=><div key={i.orderItemId} className="rounded-lg bg-slate-50 p-3">
       <p className="font-semibold break-words">{i.name} ({i.sku})</p><p>Replacement quantity: {i.quantity} {i.unitCode}</p>
       {canCancelReplacement(detail.shipmentReview?.replacement)&&<p>Allowed sellable quantity: {i.minSellableQty} to {i.maxSellableQty} {i.unitCode}</p>}
       {i.sellableQty!==undefined&&<p>Verified sellable: {i.sellableQty} {i.unitCode} · Segregated: {i.segregatedQty} {i.unitCode}</p>}
      </div>)}
      {canCancelReplacement(detail.shipmentReview.replacement)&&detail.shipmentReview.disposition==='REPLACE'&&detail.shipmentReview.replacementShipmentId===detail.shipmentReview.replacement.id&&!lockedAttempts[attemptKey(detail.id,detail.shipmentReview.replacement.id)]&&<button type="button" disabled={busy||Boolean(cancellation)} className="rounded-lg border border-rose-300 px-3 py-2 font-bold text-rose-700 disabled:opacity-50" onClick={()=>{
       const r=detail.shipmentReview?.replacement;
       if(!canCancelReplacement(r))return;
       setPending(null);setCancellation({caseId:detail.id,replacement:r,quantities:{},note:'',custody:'',confirmed:false,uncertain:false});
      }}>Cancel replacement</button>}
     </section>}
     <div className="mt-4 max-h-96 space-y-3 overflow-y-auto">{detail.messages.map(m=><article key={m.id} className={'rounded-xl border p-4 text-sm '+(m.internal?'border-amber-300 bg-amber-50':'border-slate-200 bg-slate-50')}>
     <p className="text-xs font-bold">{m.internal?'INTERNAL — not visible to customer':'Public conversation'} · {asDate(m.createdAt)}</p><p className="mt-2 whitespace-pre-wrap">{m.body}</p>
    </article>)}</div>
    {detail.status!=='CLOSED'&&<>
     <form className="mt-5 space-y-3" onSubmit={sendMessage}><label htmlFor="support-message" className="block text-sm font-bold">Reply or private note</label>
      <textarea id="support-message" rows={3} maxLength={3000} minLength={2} required disabled={busy} value={responseText} onChange={e=>setResponseText(e.target.value)} className="w-full rounded-lg border p-3 text-sm"/>
      <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={internal} disabled={busy} onChange={e=>setInternal(e.target.checked)}/>Internal note only (never shown to the customer)</label>
      <button type="submit" disabled={busy||responseText.trim().length<2} className="rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Save {internal?'internal note':'public reply'}</button></form>
     <div className="mt-4 flex flex-wrap gap-2">{(['ASSIGNED','IN_PROGRESS','WAITING_CUSTOMER','RESOLVED','CLOSED'] as const).filter(s=>s!==detail.status&&(s!=='CLOSED'||detail.status==='RESOLVED')&&(detail.status!=='RESOLVED'||s==='CLOSED'||s==='IN_PROGRESS')).map(status=><button type="button" key={status} onClick={()=>setPending({kind:'cases',id:detail.id,decision:status,note:''})} className="rounded-lg border px-3 py-2 text-xs font-semibold">{human(status)}</button>)}</div>
    </>}
   </>}
   {Object.values(lockedAttempts).filter(a=>a.caseId===detailId).map(a=><div key={a.replacement.id} className="mt-3 rounded-lg border border-amber-300 p-3 text-sm"><p>Cancellation outcome uncertain for {a.replacement.shipmentNumber}. The confirmed decision remains locked in this session.</p><button type="button" disabled={busy||Boolean(cancellation)} onClick={()=>{setPending(null);setCancellation(a);}} className="mt-2 rounded-lg border px-3 py-2 font-bold">Reopen exact cancellation attempt</button></div>)}
  </section>}
  {cancellation&&<div role="dialog" aria-modal="true" aria-label="Confirm replacement cancellation" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
   <form onSubmit={submitCancellation} className="max-h-[90vh] w-full max-w-lg space-y-3 overflow-y-auto rounded-xl bg-white p-6 shadow-xl">
    <h3 className="font-extrabold">Cancel replacement {cancellation.replacement.shipmentNumber}</h3>
    <p className="text-sm">Verify physical stock at {cancellation.replacement.warehouseName??'the recorded warehouse'}. Enter zero for stock not verified as sellable. Unverified stock remains segregated. This decision cannot be changed and does not issue a refund or authorize another replacement.</p>
    {cancellation.uncertain&&<p role="alert" className="text-sm text-amber-800">Outcome uncertain. The original confirmed quantities and notes are locked for an exact retry.</p>}
    {error&&<p role="alert" className="text-sm text-rose-700">{error}</p>}
    <fieldset disabled={busy||cancellation.uncertain} className="space-y-3">
     {cancellation.replacement.items.map(i=><label key={i.orderItemId} className="block text-sm font-semibold">Verified sellable quantity — {i.name} ({i.sku})<span className="block font-normal">{i.minSellableQty} to {i.maxSellableQty} {i.unitCode}</span><input type="text" inputMode="decimal" required value={cancellation.quantities[i.orderItemId]??''} onChange={e=>setCancellation({...cancellation,quantities:{...cancellation.quantities,[i.orderItemId]:e.target.value}})} className="mt-1 w-full rounded-lg border p-2"/></label>)}
     <label className="block text-sm font-semibold">Custody verification (internal)<textarea required minLength={12} maxLength={500} rows={3} value={cancellation.custody} onChange={e=>setCancellation({...cancellation,custody:e.target.value})} className="mt-1 w-full rounded-lg border p-2"/></label>
     <label className="block text-sm font-semibold">Cancellation reason (internal)<textarea required minLength={12} maxLength={500} rows={3} value={cancellation.note} onChange={e=>setCancellation({...cancellation,note:e.target.value})} className="mt-1 w-full rounded-lg border p-2"/></label>
     <label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={cancellation.confirmed} onChange={e=>setCancellation({...cancellation,confirmed:e.target.checked})}/>I confirm the exact quantities, warehouse and custody decision.</label>
    </fieldset>
    <div className="flex flex-wrap gap-2"><button type="submit" disabled={busy||!validCancellation(cancellation)} className="rounded-lg bg-rose-700 px-4 py-2 font-bold text-white disabled:opacity-50">{cancellation.uncertain?'Retry exact cancellation':'Confirm replacement cancellation'}</button>
     <button type="button" disabled={busy} onClick={()=>void refreshConversation()} className="rounded-lg border px-3 py-2">Refresh conversation</button>
     <button type="button" disabled={busy} onClick={()=>setCancellation(null)} className="rounded-lg border px-3 py-2">{cancellation.uncertain?'Close / check later':'Back'}</button></div>
   </form>
  </div>}
  {pending&&<div role="dialog" aria-modal="true" aria-label="Confirm support decision" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
   <form onSubmit={confirm} className="w-full max-w-lg rounded-xl bg-white p-6 shadow-xl">
    <div className="flex items-center gap-2"><ShieldAlert size={18} className="text-[#174C86]"/><h3 className="font-extrabold">Confirm {human(pending.decision)}</h3></div>
    <p className="mt-3 text-sm text-slate-600">{pending.kind==='shipment'?'Confirm physical custody and exact rejected quantities. Replacement consumes fresh eligible stock in the original warehouse; an undelivered outcome does not move stock or money. This decision is immutable.':pending.kind==='returns'?(pending.decision==='RECOVER_RECEIPT'?'Reopen only after reviewing the missing physical evidence. The supplier must record actual quantities and condition. Existing refunds and credit notes block recovery. No stock or money is changed.':'Return approval is NOT a refund, credit note, payment or stock adjustment.'):pending.kind==='reviews'?'Review moderation is recorded and independent of the supplier.':'A resolution note is customer-visible; internal notes belong in the conversation.'}</p>
    {pending.kind!=='reviews'&&<label className="mt-4 block text-sm font-semibold">Reason / customer-visible note
     <textarea value={pending.note} onChange={e=>setPending({...pending,note:e.target.value})} rows={3} minLength={pending.kind==='returns'||pending.kind==='shipment'?12:8} maxLength={pending.kind==='returns'||pending.kind==='shipment'?500:3000}
      required={pending.kind==='returns'||pending.kind==='shipment'||['RESOLVED','CLOSED'].includes(pending.decision)} className="mt-2 w-full rounded-lg border border-slate-300 p-3 text-sm"/>
    </label>}
    {pending.kind==='shipment'&&<label className="mt-3 block text-sm font-semibold">Verified custody / physical stock disposition<textarea required minLength={12} maxLength={500} rows={3} value={pending.custody??''} onChange={e=>setPending({...pending,custody:e.target.value})} className="mt-2 w-full rounded-lg border p-3"/></label>}
     <div className="mt-4 flex gap-3"><button type="submit" disabled={busy||(pending.kind==='shipment'&&(pending.note.trim().length<12||(pending.custody??'').trim().length<12))||(pending.kind==='returns'&&pending.note.trim().length<12)||(['RESOLVED','CLOSED'].includes(pending.decision)&&pending.note.trim().length<8)} className="rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Confirm</button>
     <button type="button" onClick={()=>setPending(null)} className="rounded-lg border px-4 py-2 text-sm">Cancel</button></div>
   </form>
  </div>}
 </div>;
}
