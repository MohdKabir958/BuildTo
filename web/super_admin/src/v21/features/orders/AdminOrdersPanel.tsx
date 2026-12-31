import {useCallback,useEffect,useState,useRef} from 'react';
import {ClipboardList,RefreshCw,Search,ShieldCheck} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {assertFreshCursor,cappedPage,mergePage,TruncationBanner} from '../../lib/pagination';
import {humanEnumLabel} from '../../lib/labels';

type Order={id:string;publicNumber:string;status:string;currency:string;totalPaise:string;placedAt:string;
 supplierOrders:{id:string;supplierId:string;supplierName:string;status:string}[]};
type Detail=Omit<Order,'supplierOrders'>&{
 subtotalPaise:string;discountPaise:string;taxPaise:string;deliveryPaise:string;executionAllowed:false;
 privacy:string;payments:{id:string;status:string;paymentMethod:string;amountPaise:string;capturedPaise:string;verifiedAt:string|null;createdAt:string}[];
 supplierOrders:{
  id:string;supplierId:string;supplierName:string;status:string;totalPaise:string;deliveryPaise?:string;
  items:{id:string;sku:string;name:string;quantity:string;unitCode:string;unitPrice:string;lineTotalPaise:string}[];
  shipments:{id:string;number:string;status:string;deliveredAt:string|null;handoverMethod:string|null;exceptionApproved:boolean}[];
 }[];
};
const STATES=['ALL','PLACED','CONFIRMED','PARTIALLY_FULFILLED','PARTIALLY_CANCELLED','FULFILLED','CANCELLED','CLOSED'] as const;
const msg=(error:unknown)=>error instanceof V21ApiError?
 error.status===403?'Your admin role cannot browse platform orders.':error.status===404?'This order is unavailable.':
 error.message:'Failed to fetch orders. Refresh after checking your connection.';
const rupees=(paise:string)=>{
 if(!/^-?(0|[1-9]\d*)$/.test(paise))return '—';
 const n=BigInt(paise);const abs=n<0n?-n:n;
 return (n<0n?'-':'')+'₹'+(abs/100n).toLocaleString('en-IN')+'.'+(abs%100n).toString().padStart(2,'0');
};
const time=(value:string|null)=>value?new Date(value).toLocaleString():'—';

export function AdminOrdersPanel({initialId}:{initialId?:string}={}){
 const api=useV21Api();
 const [status,setStatus]=useState<string>('ALL');
 const [number,setNumber]=useState('');
 const [search,setSearch]=useState('');
 const [items,setItems]=useState<Order[]>([]);
 const [cursor,setCursor]=useState<string|null>(null);
 const seenCursors=useRef(new Set<string>());
 const [capped,setCapped]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
 const [loading,setLoading]=useState(true);
 const [detailId,setDetailId]=useState(initialId??'');
 const [detail,setDetail]=useState<Detail|null>(null);
 const [detailLoading,setDetailLoading]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [cancelTarget,setCancelTarget]=useState<{id:string;supplierName:string}|null>(null);
 const [cancelReason,setCancelReason]=useState('');
 const [cancelling,setCancelling]=useState(false);
 const load=useCallback(async(reset:boolean,next?:string,signal?:AbortSignal)=>{
  setLoading(true);setError('');
  const q=new URLSearchParams({limit:'25'});
  if(status!=='ALL')q.set('status',status);
  if(search)q.set('number',search);
  if(next)q.set('cursor',next);
  try{
   const response=await api.get<unknown>('/api/v2/admin/orders?'+q,signal);
   const page=cappedPage<Order>(response.data,25);
   if(!signal?.aborted){
    if(reset){seenCursors.current.clear();setItems(page.items);setCursor(page.nextCursor);
     setCapped(page.nextCursor?{truncated:false,maybe:false}:page);}
    else{assertFreshCursor(page.nextCursor,seenCursors.current,next??null);setItems(old=>{const merged=mergePage(old,page,next??null);setCursor(merged.nextCursor);setCapped({truncated:merged.truncated&&!merged.nextCursor,maybe:false});return merged.items;});}
   }
  }catch(e){if(!signal?.aborted)setError(msg(e));}
  finally{if(!signal?.aborted)setLoading(false);}
 },[api,status,search]);
 useEffect(()=>{const c=new AbortController();void load(true,undefined,c.signal);return ()=>c.abort();},[load]);
 useEffect(()=>{
  if(!detailId)return;
  const c=new AbortController();setDetailLoading(true);setDetail(null);
  api.get<Detail>('/api/v2/admin/orders/'+encodeURIComponent(detailId),c.signal).then(x=>{
   if(!c.signal.aborted){if(!Array.isArray(x.data.supplierOrders)||!Array.isArray(x.data.payments))throw new Error('Invalid order detail');setDetail(x.data);}
  }).catch(e=>{if(!c.signal.aborted)setError(msg(e));}).finally(()=>{if(!c.signal.aborted)setDetailLoading(false);});
  return ()=>c.abort();
 },[api,detailId]);
 async function cancelSupplierOrder(){
  if(!cancelTarget||!detail||cancelling)return;
  const reason=cancelReason.trim();
  if(reason.length<12||reason.length>200){setError('Give a clear cancellation reason (12–200 characters).');return;}
  setCancelling(true);setError('');setNotice('');
  try{
   const r=await api.write<{status:string;parentStatus:string;refundRequestId:string|null;refundAmountPaise:string|null;reassign?:string;
    codCollectionVoided?:boolean;codVoidedAmountPaise?:string|null;codCollectionStatus?:string|null}>(
    'POST','/api/v2/admin/orders/'+encodeURIComponent(detail.id)+'/supplier-orders/'+encodeURIComponent(cancelTarget.id)+'/cancel',{reason});
   setCancelTarget(null);setCancelReason('');
   setNotice('Supplier order cancelled. '+(r.data.codCollectionVoided
    ?'COD collection voided'+(r.data.codVoidedAmountPaise?' ('+rupees(r.data.codVoidedAmountPaise)+')':'')+': do not collect cash for this order. '
    :'')+(r.data.refundRequestId
    ?'Captured money reserved as refund request for independent finance approval ('+rupees(r.data.refundAmountPaise??'0')+'); no automatic refund was sent. '
    :'No captured payment, so no refund request was created. ')
    +(r.data.reassign??'Customer must place a new order with another supplier.'));
   const fresh=await api.get<Detail>('/api/v2/admin/orders/'+encodeURIComponent(detail.id));
   setDetail(fresh.data);await load(true);
  }catch(e){setError(e instanceof V21ApiError&&e.status===403
   ?'Only owner or operations admin can cancel a supplier order.':msg(e));}
  finally{setCancelling(false);}
 }
 return <div className="space-y-5">
  <section className="v21-surface rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
   <div className="flex flex-wrap items-center justify-between gap-3"><div className="flex items-center gap-3"><ClipboardList size={23} className="text-[#174C86]"/><div>
    <h2 className="text-xl font-extrabold tracking-tight text-[#173251]">Platform orders</h2><p className="text-sm text-slate-500">Cross-supplier oversight. Only owner/operations can cancel a supplier order still waiting for acceptance (backend-enforced). Customer contacts, shipping addresses and provider secrets stay hidden.</p>
   </div></div><button type="button" onClick={()=>void load(true)} disabled={loading} className="rounded-lg border px-4 py-2 text-sm font-bold disabled:opacity-50"><RefreshCw size={16} className="mr-2 inline"/>Refresh</button></div>
   <div className="mt-5 grid gap-3 sm:grid-cols-3">
    <label className="text-sm font-bold">Order status<select value={status} onChange={e=>setStatus(e.target.value)} className="mt-1 w-full rounded-lg border border-slate-300 p-2 text-sm">{STATES.map(x=><option key={x} value={x}>{x==='ALL'?'All':humanEnumLabel(x)}</option>)}</select></label>
    <form className="sm:col-span-2" onSubmit={e=>{e.preventDefault();setSearch(number.trim());}}>
     <label htmlFor="order-number" className="block text-sm font-bold">Exact public order number</label>
     <div className="mt-1 flex gap-2"><input id="order-number" value={number} onChange={e=>setNumber(e.target.value)} className="min-w-0 flex-1 rounded-lg border border-slate-300 p-2 text-sm" placeholder="Order reference" maxLength={40}/>
      <button type="submit" className="rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white"><Search size={16} className="mr-1 inline"/>Find</button>
      <button type="button" className="rounded-lg border px-3 py-2 text-sm" onClick={()=>{setNumber('');setSearch('');}}>Clear</button></div>
    </form>
   </div>
   {error&&<p role="alert" className="mt-4 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
   {notice&&<p role="status" className="mt-4 rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800">{notice}</p>}
   {loading&&items.length===0?<p role="status" className="mt-5 text-sm">Loading orders…</p>:
    <div className="mt-6 overflow-x-auto"><table className="w-full min-w-[650px] text-left text-sm"><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-3">Order</th><th>Placed</th><th>State</th><th>Amount (not payment confirmation)</th><th className="text-right">Details</th></tr></thead><tbody>
     {items.map(o=><tr key={o.id} className="border-b border-slate-100"><td className="py-4 font-bold">{o.publicNumber}<p className="text-xs font-normal text-slate-500">{o.supplierOrders.length} supplier group(s) shown</p></td>
      <td>{time(o.placedAt)}</td><td>{humanEnumLabel(o.status)}</td><td className="font-semibold">{rupees(o.totalPaise)}</td>
      <td className="text-right"><button className="rounded-lg border px-3 py-2 font-bold" type="button" onClick={()=>setDetailId(o.id)}>Inspect</button></td>
     </tr>)}</tbody></table>
     {items.length===0&&!loading&&<p className="py-7 text-sm text-slate-500">No orders match the current filters.</p>}
     {capped.truncated&&!cursor&&<TruncationBanner maybe={capped.maybe} shown={items.length} label="orders"/>}{cursor&&<button type="button" disabled={loading} onClick={()=>void load(false,cursor)} className="mt-3 rounded-lg border px-4 py-2 text-sm font-bold disabled:opacity-50">Load older orders</button>}
    </div>}
  </section>
  {detailId&&<section aria-label="Order detail" className="v21-surface rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
   <div className="flex justify-between gap-3"><h3 className="text-xl font-extrabold tracking-tight text-[#173251]">Order details</h3><button type="button" className="text-sm font-semibold text-[#174C86]" onClick={()=>{setDetailId('');setDetail(null);}}>Close</button></div>
   {detailLoading?<p role="status" className="mt-4">Loading order record…</p>:detail&&<>
    <div className="mt-4 flex flex-wrap gap-4 text-sm"><p><b>{detail.publicNumber}</b> · {humanEnumLabel(detail.status)}</p><p>Quoted total: <b>{rupees(detail.totalPaise)}</b></p></div>
    <p className="mt-3 flex items-center gap-2 rounded-lg bg-slate-50 p-3 text-xs text-slate-600"><ShieldCheck size={16}/>Totals are order commitments, not bank deposits. No impersonation is available; the only order change here is cancelling a supplier order still waiting for acceptance.</p>
    <h4 className="mt-6 font-bold">Payment attempts and captured funds</h4>
    {detail.payments.length===0?<p className="mt-2 text-sm text-slate-500">No payment attempts recorded.</p>:
     <div className="mt-3 space-y-3">{detail.payments.map(p=><div key={p.id} className="rounded-xl border border-slate-200 p-4 text-sm"><b>{humanEnumLabel(p.paymentMethod)} · {humanEnumLabel(p.status)}</b>
      <p className="mt-1 text-xs text-slate-600">Attempted {rupees(p.amountPaise)} · Captured {rupees(p.capturedPaise)} · Verified {time(p.verifiedAt)}</p></div>)}</div>}
    <h4 className="mt-6 font-bold">Supplier fulfillment</h4>
    {detail.supplierOrders.map(s=><article key={s.id} className="mt-3 rounded-xl border border-slate-200 p-4">
     <div className="flex justify-between gap-2 text-sm"><b>{s.supplierName}</b><span>{humanEnumLabel(s.status)}</span></div>
     <p className="mt-1 text-xs text-slate-500">Supplier order amount: {rupees(s.totalPaise)}{s.deliveryPaise!==undefined?' · Delivery/freight in this order: '+rupees(s.deliveryPaise):''}</p>
     {s.status==='PENDING_ACCEPTANCE'&&s.shipments.length===0
      ?<button type="button" disabled={cancelling} onClick={()=>{setCancelTarget({id:s.id,supplierName:s.supplierName});setCancelReason('');setError('');}} className="mt-3 rounded-lg border border-rose-300 px-3 py-2 text-xs font-bold text-rose-700 disabled:opacity-50">Cancel this supplier order</button>
      :<><button type="button" disabled aria-describedby={'cancel-why-'+s.id} className="mt-3 rounded-lg border px-3 py-2 text-xs font-bold opacity-50">Cancel this supplier order</button>
        <p id={'cancel-why-'+s.id} className="mt-1 text-xs text-slate-500">Admin cancel is only available while the supplier order is waiting for acceptance and nothing is shipped (current: {humanEnumLabel(s.status)}). Accepted/shipped orders use the return/refund flow.</p></>}
     <ul className="mt-3 divide-y">{s.items.map(item=><li key={item.id} className="py-2 text-sm"><span className="font-semibold">{item.name}</span><span className="ml-2 text-slate-500">{item.quantity} {item.unitCode} · {rupees(item.lineTotalPaise)}</span></li>)}</ul>
     <h5 className="mt-3 text-sm font-bold">Shipments</h5>
     {s.shipments.length===0?<p className="text-xs text-slate-500">No shipment planned.</p>:s.shipments.map(sh=><p key={sh.id} className="mt-2 text-xs text-slate-600">{sh.number} · {humanEnumLabel(sh.status)} · Delivered {time(sh.deliveredAt)}{sh.exceptionApproved?' · independently approved exception':''}</p>)}
    </article>)}
   </>}
  </section>}
   {cancelTarget&&<div role="dialog" aria-modal="true" aria-label="Confirm supplier order cancellation" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
   <form className="w-full max-w-md rounded-2xl bg-white p-6" onSubmit={e=>{e.preventDefault();void cancelSupplierOrder();}}>
    <h3 className="text-lg font-bold">Cancel supplier order — {cancelTarget.supplierName}?</h3>
    <p className="mt-2 text-sm text-slate-600">Stock holds are released. If payment was captured, a refund request is reserved for independent finance approval — money is not sent automatically. The supplier cannot be swapped on this order; the customer reorders with another supplier.</p>
    <label className="mt-4 block text-sm font-bold">Reason (12–200 characters, customer-visible in audit)
     <textarea required minLength={12} maxLength={200} value={cancelReason} onChange={e=>setCancelReason(e.target.value)} className="mt-1 w-full rounded-lg border border-slate-300 p-2 text-sm" rows={3}/></label>
    <div className="mt-5 flex gap-3"><button type="submit" disabled={cancelling||cancelReason.trim().length<12} className="rounded-lg bg-rose-700 px-4 py-2 text-sm font-bold text-white disabled:opacity-50">{cancelling?'Cancelling…':'Confirm cancellation'}</button>
     <button type="button" disabled={cancelling} onClick={()=>setCancelTarget(null)} className="rounded-lg border px-4 py-2 text-sm">Keep order</button></div>
   </form></div>}
 </div>;
}
