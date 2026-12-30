import {useCallback,useEffect,useState} from 'react';
import type {FormEvent} from 'react';
import {MapPin,TicketPercent} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
import {cappedPage,TruncationBanner} from '../../lib/pagination';
import {AvailabilityReviewPanel} from './AvailabilityReviewPanel';
import {MerchandisingPanel} from './MerchandisingPanel';
import {BestSellingPanel,ReturnPolicyPanel} from './BestSellingReturnPolicyPanel';

type City={id:string;code:string;name:string;stateCode:string;active:boolean};
type Zone={id:string;cityId:string;name:string;postalCodes:string[];active:boolean;centerLat:string|null;centerLng:string|null;radiusKm:string|null};
type Promo={id:string;code:string|null;title:string;type:string;startsAt:string;endsAt:string;active:boolean;amountPaise:string|null;percentageBps:number|null};
const cls='v21-input';
// Convert exact decimal input to the API's integer hundredths without
// floating-point multiplication. Keep the amount as a string for large values.
export function promotionHundredths(value:string,percentage:boolean):string|null{
 const match=/^(\d{1,15})(?:\.(\d{1,2}))?$/.exec(value.trim());
 if(!match)return null;
 const amount=(match[1]+(match[2]??'').padEnd(2,'0')).replace(/^0+(?=\d)/,'');
 if(amount==='0'||(percentage&&(amount.length>5||Number(amount)>10000)))return null;
 return amount;
}
const msg=(e:unknown)=>e instanceof V21ApiError?
 e.status===403?'Operations permission is required.':e.status===409?'A linked area or business state prevents this change. Resolve dependencies first.':e.message:
 'Could not load delivery configuration.';
export function DeliveryAdminPanel(){
 const api=useV21Api();
 const [tab,setTab]=useState<'cities'|'zones'|'promotions'|'availability'|'merchandising'|'bestSelling'|'returnPolicies'>('cities');
 const [availabilitySupported,setAvailabilitySupported]=useState(false);
 const [merchandisingSupported,setMerchandisingSupported]=useState(false);
 const [rankingSupported,setRankingSupported]=useState(false),[policySupported,setPolicySupported]=useState(false);
 const [cities,setCities]=useState<City[]>([]);
 const [areas,setAreas]=useState<Zone[]>([]);
 const [promos,setPromos]=useState<Promo[]>([]);
 const [promosTruncated,setPromosTruncated]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
 const [citiesTruncated,setCitiesTruncated]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
 const [areasTruncated,setAreasTruncated]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
 const [selectedCity,setSelectedCity]=useState('');
 const [loading,setLoading]=useState(true);
 const [pending,setPending]=useState<string[]>(['cities','promotions','system']);
 const [readErrors,setReadErrors]=useState<Record<string,string>>({});
 const [areasLoading,setAreasLoading]=useState(false);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [name,setName]=useState('');
 const [code,setCode]=useState('');
 const [state,setState]=useState('TG');
 const [pins,setPins]=useState('');
 const [promoType,setPromoType]=useState<'PERCENTAGE'|'FIXED_PAISE'|'FREE_DELIVERY'>('FREE_DELIVERY');
 const [promoValue,setPromoValue]=useState('');
 const [start,setStart]=useState('');
 const [end,setEnd]=useState('');
 const [confirm,setConfirm]=useState<{type:'city'|'area'|'promo';id:string;active:boolean;name:string}|null>(null);
 const load=useCallback(async(signal?:AbortSignal)=>{
  setLoading(true);setPending(['cities','promotions','system']);setError('');setReadErrors(old=>({zones:old.zones||''}));
  const run=async(kind:string,work:()=>Promise<void>)=>{
   try{await work();}catch(e){if(!signal?.aborted)setReadErrors(old=>({...old,[kind]:msg(e)}));}
   finally{if(!signal?.aborted)setPending(old=>old.filter(x=>x!==kind));}
  };
  await Promise.all([
   // Cities/areas/promotions are cursor pages (legacy bare caps tolerated).
   run('cities',async()=>{const c=await api.get<unknown>('/api/v2/admin/delivery/cities',signal);const page=cappedPage<City>(c.data,300);if(!signal?.aborted){setCities(page.items);setCitiesTruncated(page);}}),
   run('promotions',async()=>{const p=await api.get<unknown>('/api/v2/admin/promotions',signal);const page=cappedPage<Promo>(p.data,100);if(!signal?.aborted){setPromos(page.items);setPromosTruncated(page);}}),
   run('system',async()=>{const system=await api.get<{apiVersion?:unknown;capabilities?:unknown}>('/api/v2/system',signal);if(!signal?.aborted){const caps=system.data?.apiVersion==='v2'&&Array.isArray(system.data.capabilities)?system.data.capabilities:[];setAvailabilitySupported(caps.includes('availability.admin-review'));setMerchandisingSupported(caps.includes('home.merchandising-admin'));setRankingSupported(caps.includes('home.best-selling-admin'));setPolicySupported(caps.includes('returns.policy-admin'));}})
  ]);
  if(!signal?.aborted)setLoading(false);
 },[api]);
 const loadAreas=useCallback(async(cityId:string,signal?:AbortSignal)=>{
  setAreas([]);setReadErrors(old=>({...old,zones:''}));setAreasLoading(Boolean(cityId));
  if(!cityId)return;
  try{
   const response=await api.get<unknown>('/api/v2/admin/delivery/areas?cityId='+encodeURIComponent(cityId),signal);
   const page=cappedPage<Zone>(response.data,300);
   if(!signal?.aborted){setAreas(page.items);setAreasTruncated(page);}
  }catch(e){if(!signal?.aborted)setReadErrors(old=>({...old,zones:msg(e)}));}
  finally{if(!signal?.aborted)setAreasLoading(false);}
 },[api]);
 useEffect(()=>{const c=new AbortController();void load(c.signal);return ()=>c.abort();},[load]);
 useEffect(()=>{const c=new AbortController();void loadAreas(selectedCity,c.signal);return ()=>c.abort();},[selectedCity,loadAreas]);
 async function save(fn:()=>Promise<unknown>,noticeText:string){
  if(busy)return;setBusy(true);setError('');setNotice('');
  try{await fn();await load();if(selectedCity)await loadAreas(selectedCity);setNotice(noticeText);}
  catch(e){setError(msg(e));}finally{setBusy(false);}
 }
 function addCity(e:FormEvent<HTMLFormElement>){
  e.preventDefault();
  void save(async()=>{await api.write('POST','/api/v2/admin/delivery/cities',{code:code.trim().toUpperCase(),name:name.trim(),stateCode:state.trim().toUpperCase()});setCode('');setName('');},'City created inactive. Activate before adding delivery zones.');
 }
 function addArea(e:FormEvent<HTMLFormElement>){
  e.preventDefault();
  const postalCodes=pins.split(/[,\s]+/).map(s=>s.trim()).filter(Boolean);
  if(!postalCodes.length||new Set(postalCodes).size!==postalCodes.length||postalCodes.some(x=>!/^[1-9]\d{5}$/.test(x))){setError('Enter unique six-digit Indian PIN codes.');return;}
  void save(async()=>{await api.write('POST','/api/v2/admin/delivery/areas',{cityId:selectedCity,name:name.trim(),postalCodes});setName('');setPins('');},'Delivery area created inactive; enable when ready.');
 }
 function addPromo(e:FormEvent<HTMLFormElement>){
  e.preventDefault();
  const from=new Date(start),until=new Date(end);
  if(!Number.isFinite(from.getTime())||!Number.isFinite(until.getTime())||until<=from){setError('Choose a valid start and end time; the end must be after the start.');return;}
  const startIso=from.toISOString(),endIso=until.toISOString();
  const hundredths=promoType==='FREE_DELIVERY'?null:promotionHundredths(promoValue,promoType==='PERCENTAGE');
  if(promoType!=='FREE_DELIVERY'&&hundredths===null){setError(promoType==='PERCENTAGE'?'Enter a discount from 0.01% to 100%, with at most two decimal places.':'Enter an amount greater than ₹0, with at most two decimal places.');return;}
  const body={
   code:code.trim().toUpperCase(),title:name.trim(),type:promoType,
   startsAt:startIso,endsAt:endIso,
   ...(promoType==='PERCENTAGE'?{percentageBps:Number(hundredths)}:{}),
   ...(promoType==='FIXED_PAISE'?{amountPaise:hundredths}:{}),
  };
  void save(async()=>{await api.write('POST','/api/v2/admin/promotions',body);setName('');setCode('');setPromoValue('');},'Promotion created inactive; it cannot grant an unchecked discount.');
 }
 function applyChange(){
  if(!confirm)return;
  const c=confirm;setConfirm(null);
  const path=c.type==='city'?'/api/v2/admin/delivery/cities/':c.type==='area'?'/api/v2/admin/delivery/areas/':'/api/v2/admin/promotions/';
  void save(()=>api.write('PATCH',path+encodeURIComponent(c.id),{active:!c.active}),c.name+' status updated.');
 }
 return <div className="space-y-5 v21-surface rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
  <div className="flex gap-3"><MapPin size={22} className="text-[#174C86]"/><div><h2 className="text-xl font-extrabold tracking-tight text-[#173251]">Delivery areas and promotions</h2><p className="text-sm text-slate-500">Only configured active cities and PIN zones are eligible for supplier delivery. Supplier-specific fees and freight tariffs stay with suppliers.</p></div></div>
  <div className="flex flex-wrap gap-2" role="tablist" aria-label="Delivery configuration">
   {(['cities','zones','promotions','availability','merchandising','bestSelling','returnPolicies'] as const).filter(t=>(t!=='availability'||availabilitySupported)&&(t!=='merchandising'||merchandisingSupported)&&(t!=='bestSelling'||rankingSupported)&&(t!=='returnPolicies'||policySupported)).map(t=><button type="button" role="tab" aria-selected={tab===t} key={t} onClick={()=>{setTab(t);setName('');setCode('');setError('');}} className={'rounded-lg px-4 py-2 text-sm font-bold '+(tab===t?'bg-[#174C86] text-white':'border')}>{t==='cities'?'Cities':t==='zones'?'PIN zones':t==='availability'?'Supplier availability':t==='merchandising'?'Featured and deals':t==='bestSelling'?'Best selling':t==='returnPolicies'?'Return policies':'Promotions'}</button>)}
  </div>
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
  {notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  {readErrors.system&&<p role="alert">Advanced delivery settings could not be verified. <button type="button" disabled={loading||busy} onClick={()=>void load()} className="underline">Retry</button></p>}
  {(tab==='cities'||tab==='zones'?pending.includes('cities'):tab==='promotions'?pending.includes('promotions'):pending.includes('system'))?<p role="status">Loading selected configuration…</p>:(tab==='cities'||tab==='zones'?readErrors.cities:tab==='promotions'?readErrors.promotions:readErrors.system)?<p role="alert">{tab==='cities'||tab==='zones'?readErrors.cities:tab==='promotions'?readErrors.promotions:readErrors.system} <button type="button" disabled={loading||busy} onClick={()=>void load()} className="underline">Retry</button></p>:<>
   {tab==='cities'&&<>
    <form onSubmit={addCity} className="grid gap-3 rounded-xl bg-slate-50 p-4 sm:grid-cols-4">
     <label className="text-xs font-bold">City name<input required maxLength={120} value={name} onChange={e=>setName(e.target.value)} className={cls+' mt-1'}/></label>
     <label className="text-xs font-bold">Unique code<input required pattern="[A-Za-z0-9_-]{2,32}" value={code} onChange={e=>setCode(e.target.value)} className={cls+' mt-1'}/></label>
     <label className="text-xs font-bold">State code<input required pattern="[A-Za-z]{2}" maxLength={2} value={state} onChange={e=>setState(e.target.value)} className={cls+' mt-1'}/></label>
     <button disabled={busy} type="submit" className="self-end rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Add city</button>
    </form>
    {citiesTruncated.truncated&&<TruncationBanner maybe={citiesTruncated.maybe} shown={cities.length} label="cities"/>}
    <ul className="divide-y">{cities.map(c=><li key={c.id} className="flex flex-wrap items-center justify-between gap-3 py-4 text-sm"><span><b>{c.name}</b> · {c.code} · {c.stateCode}</span><span>{c.active?'Active':'Inactive'} <button type="button" onClick={()=>setConfirm({type:'city',id:c.id,active:c.active,name:c.name})} className="ml-3 rounded-lg border px-3 py-2 font-bold">{c.active?'Deactivate':'Activate'}</button></span></li>)}</ul>
   </>}
   {tab==='zones'&&<>
    <label className="block text-sm font-bold">City<select className={cls+' mt-2'} value={selectedCity} onChange={e=>{setAreas([]);setSelectedCity(e.target.value);}}><option value="">Choose a city</option>{cities.map(c=><option key={c.id} value={c.id}>{c.name} {c.active?'(active)':'(inactive)'}</option>)}</select></label>
    {selectedCity&&!areasLoading&&!readErrors.zones&&<form onSubmit={addArea} className="grid gap-3 rounded-xl bg-slate-50 p-4 sm:grid-cols-3">
     <label className="text-xs font-bold">Zone name<input required value={name} onChange={e=>setName(e.target.value)} className={cls+' mt-1'} maxLength={150}/></label>
     <label className="text-xs font-bold">PIN codes (comma separated)<input required value={pins} onChange={e=>setPins(e.target.value)} placeholder="500001,500002" className={cls+' mt-1'}/></label>
     <button disabled={busy} className="self-end rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Add inactive zone</button>
    </form>}
    {areasTruncated.truncated&&<TruncationBanner maybe={areasTruncated.maybe} shown={areas.length} label="delivery zones for this city"/>}
    {areas.map(a=><div key={a.id} className="flex flex-wrap items-center justify-between gap-3 border-b py-4 text-sm"><div><b>{a.name}</b><p className="text-xs text-slate-500">PIN {a.postalCodes.join(', ')}{a.radiusKm?' · Radius '+a.radiusKm+' km':''}</p></div><div>{a.active?'Active':'Inactive'} <button type="button" className="ml-3 rounded-lg border px-3 py-2 font-semibold" onClick={()=>setConfirm({type:'area',id:a.id,active:a.active,name:a.name})}>{a.active?'Deactivate':'Activate'}</button></div></div>)}
    {areasLoading&&<p role="status">Loading delivery zones…</p>}{readErrors.zones&&<p role="alert">{readErrors.zones} <button type="button" disabled={busy||areasLoading} onClick={()=>void loadAreas(selectedCity)} className="underline">Retry zones</button></p>}{selectedCity&&!areasLoading&&!readErrors.zones&&areas.length===0&&<p className="text-sm text-slate-500">No configured zones for this city yet.</p>}
   </>}
   {tab==='zones'&&<div className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">
     <button type="button" disabled aria-describedby="freight-admin-why" className="rounded-lg border px-3 py-2 text-xs font-bold opacity-50">Edit supplier freight tariff</button>
     <p id="freight-admin-why" className="mt-2">Not available in admin: there is no admin freight endpoint. Freight tariffs are set by the supplier in the supplier app (PUT /api/v2/suppliers/&#123;supplierId&#125;/delivery/areas/&#123;areaId&#125;/freight-rate, supplier DELIVERY_MANAGE permission only), so admin cannot change a supplier's freight price here.</p></div>}
   {tab==='availability'&&availabilitySupported&&<AvailabilityReviewPanel/>}
   {tab==='merchandising'&&merchandisingSupported&&<MerchandisingPanel/>}
   {tab==='bestSelling'&&rankingSupported&&<BestSellingPanel/>}
   {tab==='returnPolicies'&&policySupported&&<ReturnPolicyPanel/>}
   {tab==='promotions'&&<>
    <div className="flex items-center gap-2"><TicketPercent size={18}/><p className="text-sm">Promotions remain inactive until explicitly approved. Enter discounts in rupees or percentages.</p></div>
    <form onSubmit={addPromo} className="grid gap-3 rounded-xl bg-slate-50 p-4 sm:grid-cols-3">
     <label className="text-xs font-bold">Code<input required value={code} onChange={e=>setCode(e.target.value)} pattern="[a-zA-Z0-9_-]{3,60}" className={cls+' mt-1'}/></label>
     <label className="text-xs font-bold">Title<input required value={name} onChange={e=>setName(e.target.value)} className={cls+' mt-1'}/></label>
     <label className="text-xs font-bold">Type<select value={promoType} onChange={e=>{setPromoType(e.target.value as typeof promoType);setPromoValue('');}} className={cls+' mt-1'}><option value="FREE_DELIVERY">Free delivery</option><option value="FIXED_PAISE">Fixed amount (₹)</option><option value="PERCENTAGE">Percentage (%)</option></select></label>
     {promoType!=='FREE_DELIVERY'&&<label className="text-xs font-bold">{promoType==='PERCENTAGE'?'Discount percentage (%)':'Discount amount (₹)'}<input required inputMode="decimal" pattern="[0-9]+([.][0-9]{1,2})?" placeholder={promoType==='PERCENTAGE'?'10.5':'250.00'} value={promoValue} onChange={e=>setPromoValue(e.target.value)} className={cls+' mt-1'}/></label>}
     <label className="text-xs font-bold">Start (local time)<input required type="datetime-local" value={start} onChange={e=>setStart(e.target.value)} className={cls+' mt-1'}/></label>
     <label className="text-xs font-bold">End (local time)<input required type="datetime-local" value={end} onChange={e=>setEnd(e.target.value)} className={cls+' mt-1'}/></label>
     <button disabled={busy} className="self-end rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Create inactive promotion</button>
    </form>
    {promosTruncated.truncated&&<TruncationBanner maybe={promosTruncated.maybe} shown={promos.length} label="promotions"/>}
    <ul className="divide-y">{promos.map(p=><li key={p.id} className="flex flex-wrap items-center justify-between gap-3 py-4 text-sm"><div><b>{p.title}</b> · {p.code}<p className="text-xs text-slate-500">{humanEnumLabel(p.type)} · {p.startsAt.slice(0,10)} – {p.endsAt.slice(0,10)} · {p.active?'Active':'Inactive'}</p></div><button type="button" className="rounded-lg border px-3 py-2 font-semibold" onClick={()=>setConfirm({type:'promo',id:p.id,active:p.active,name:p.title})}>{p.active?'Deactivate':'Activate'}</button></li>)}</ul>
   </>}
  </>}
  {confirm&&<div role="dialog" aria-label="Confirm delivery configuration change" aria-modal="true" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4"><div className="w-full max-w-sm rounded-xl bg-white p-6 shadow-lg"><h3 className="text-lg font-bold">Confirm change</h3><p className="my-4 text-sm">Update {confirm.name}? A change can affect customer delivery eligibility or discounts.</p><div className="flex gap-3"><button disabled={busy} onClick={applyChange} className="rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white">Confirm</button><button onClick={()=>setConfirm(null)} className="rounded-lg border px-4 py-2 text-sm font-semibold">Cancel</button></div></div></div>}
 </div>;
}
