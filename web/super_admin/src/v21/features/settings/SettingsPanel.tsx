import {useCallback,useEffect,useState} from 'react';
import {useV21Api} from '../../lib/ApiProvider';

// Simple settings screen. All values dynamic/admin-configurable, nothing hard-coded per city/PIN.
type Commission={configured:boolean;rateBps:number|null;version:number};
type Settings={configured:boolean;version:number;codEnabled:boolean;codLimitPaise:number|null;
 supportPhone:string|null;supportWhatsapp:string|null;acceptDeadlineMinutes:number};

// Exact decimal parsing: no NaN, no negative, no silent rounding, hard caps
// matching backend (COD limit <= 1,000,000,000 paise; commission <= 50%).
export function parseRupeesToPaise(text:string):number|null|undefined{
 const t=text.trim();if(t==='')return null;
 if(!/^\d+(\.\d{1,2})?$/.test(t))return undefined;
 const [rupees,paise='']=t.split('.');
 const total=Number(rupees)*100+Number(paise.padEnd(2,'0'));
 return Number.isSafeInteger(total)&&total<=1000000000?total:undefined;
}
export function parsePercentToBps(text:string):number|undefined{
 const t=text.trim();
 if(!/^\d+(\.\d{1,2})?$/.test(t))return undefined;
 const [whole,frac='']=t.split('.');
 const bps=Number(whole)*100+Number(frac.padEnd(2,'0'));
 return bps<=5000?bps:undefined;
}
// Commission edit = FINANCE_MANAGE (Owner/Finance); COD/support/accept edit =
// TEAM_MANAGE (Owner only). UI mirrors backend permissions exactly.
export function SettingsPanel({canEditCommission,canEditSettings}:
 {canEditCommission:boolean;canEditSettings:boolean}){
 const api=useV21Api();
 const [commission,setCommission]=useState<Commission|null>(null);
 const [settings,setSettings]=useState<Settings|null>(null);
 const [percent,setPercent]=useState('0');
 const [codLimitText,setCodLimitText]=useState('');
 const [acceptText,setAcceptText]=useState('120');
 const [reason,setReason]=useState('');
 const [error,setError]=useState('');const [info,setInfo]=useState('');const [busy,setBusy]=useState(false);
 const load=useCallback(async()=>{
  setError('');
  try{
   const [c,s]=await Promise.all([
    api.get<Commission>('/api/v2/admin/finance/commission-policy'),
    api.get<Settings>('/api/v2/admin/marketplace-settings')]);
   setCommission(c.data);setSettings(s.data);
   setPercent(c.data.rateBps===null?'0':String(c.data.rateBps/100));
   setCodLimitText(s.data.codLimitPaise===null?'':String(s.data.codLimitPaise/100));
   setAcceptText(String(s.data.acceptDeadlineMinutes));
  }catch(e){setError(e instanceof Error?e.message:'Could not load settings. Please try again.');}
 },[api]);
 useEffect(()=>{void load();},[load]);
 async function saveCommission(){
  if(!commission||busy)return;
  const rateBps=parsePercentToBps(percent);
  if(rateBps===undefined){setError('Enter a commission between 0% and 50% (numbers only, e.g. 2.5).');return;}
  if(reason.trim().length<12){setError('Enter an audit reason (at least 12 characters).');return;}
  setBusy(true);setError('');setInfo('');
  try{
   const r=await api.write<Commission>('PUT','/api/v2/admin/finance/commission-policy',
    {rateBps,expectedVersion:commission.version,reason:reason.trim()});
   setCommission(r.data);setInfo('Commission saved: '+(rateBps/100)+'%');
  }catch(e){setError(e instanceof Error?e.message:'Could not save commission.');}
  finally{setBusy(false);}
 }
 async function saveSettings(){
  if(!settings||busy)return;
  const codLimitPaise=parseRupeesToPaise(codLimitText);
  if(codLimitPaise===undefined){setError('Enter a valid COD limit (no negatives, at most 2 decimals, maximum ₹1,00,00,000). Leave blank for no limit.');return;}
  if(!/^\d+$/.test(acceptText.trim())||Number(acceptText)<5||Number(acceptText)>1440){
   setError('Enter a whole number between 5 and 1440 minutes for accept time.');return;}
  if(reason.trim().length<8){setError('Enter an audit reason (at least 8 characters).');return;}
  setBusy(true);setError('');setInfo('');
  try{
   const r=await api.write<Settings>('PUT','/api/v2/admin/marketplace-settings',
    {codEnabled:settings.codEnabled,codLimitPaise,
     supportPhone:settings.supportPhone,supportWhatsapp:settings.supportWhatsapp,
     acceptDeadlineMinutes:Number(acceptText),
     expectedVersion:settings.version,reason:reason.trim()});
   setSettings(r.data);setInfo('Settings saved.');
  }catch(e){setError(e instanceof Error?e.message:'Could not save settings.');}
  finally{setBusy(false);}
 }
 if(!commission||!settings)return <section className="rounded-2xl border bg-white p-6">
  {error?<p role="alert" className="text-rose-800">{error} <button type="button" className="underline" onClick={()=>void load()}>Retry</button></p>
   :<p role="status">Loading settings…</p>}</section>;
 return <section className="space-y-6 rounded-2xl border border-slate-200 bg-white p-6 sm:p-8">
  <div><h2 className="text-2xl font-extrabold">Marketplace settings</h2>
  <p className="mt-1 text-sm text-slate-600">Configure commission, Cash on Delivery, support contacts, and supplier accept deadline without a code change.</p></div>
  {error&&<p role="alert" className="rounded-xl bg-rose-50 p-4 text-sm text-rose-900">{error}</p>}
  {info&&<p role="status" className="rounded-xl bg-emerald-50 p-4 text-sm text-emerald-900">{info}</p>}
  <div className="grid gap-6 lg:grid-cols-2">
   <div className="rounded-2xl border p-5">
    <h3 className="font-extrabold">Commission (%)</h3>
    <p className="mt-1 text-sm text-slate-600">{commission.configured
      ?'Current commission: '+((commission.rateBps??0)/100)+'%'
      :'Commission is not configured yet. Orders cannot be placed until a rate (e.g. 0%) is saved.'}</p>
    <label className="mt-4 block text-sm font-semibold" htmlFor="commission-percent">New commission %</label>
    <input id="commission-percent" inputMode="decimal" value={percent} disabled={!canEditCommission}
     onChange={e=>setPercent(e.target.value)} className="v21-input mt-2"/>
    <button type="button" disabled={!canEditCommission||busy} onClick={()=>void saveCommission()}
     className="v21-primary-button mt-4 disabled:opacity-50">Save commission</button>
   </div>
   <div className="rounded-2xl border p-5">
    <h3 className="font-extrabold">COD, support and accept time</h3>
    <label className="mt-4 flex min-h-11 items-center gap-3 text-sm font-semibold">
     <input type="checkbox" checked={settings.codEnabled} disabled={!canEditSettings}
      onChange={e=>setSettings({...settings,codEnabled:e.target.checked})}/>
     Enable Cash on Delivery (COD)</label>
    <label className="mt-3 block text-sm font-semibold" htmlFor="cod-limit">COD limit (₹, blank = no limit)</label>
    <input id="cod-limit" inputMode="decimal" disabled={!canEditSettings}
     value={codLimitText}
     onChange={e=>setCodLimitText(e.target.value)}
     className="v21-input mt-2"/>
    <label className="mt-3 block text-sm font-semibold" htmlFor="support-phone">Support phone (+91…)</label>
    <input id="support-phone" disabled={!canEditSettings} value={settings.supportPhone??''}
     onChange={e=>setSettings({...settings,supportPhone:e.target.value||null})} className="v21-input mt-2"/>
    <label className="mt-3 block text-sm font-semibold" htmlFor="support-wa">Support WhatsApp (+91…)</label>
    <input id="support-wa" disabled={!canEditSettings} value={settings.supportWhatsapp??''}
     onChange={e=>setSettings({...settings,supportWhatsapp:e.target.value||null})} className="v21-input mt-2"/>
    <label className="mt-3 block text-sm font-semibold" htmlFor="accept-min">Supplier accept time (minutes)</label>
    <input id="accept-min" inputMode="numeric" disabled={!canEditSettings} value={acceptText}
     onChange={e=>setAcceptText(e.target.value)} className="v21-input mt-2"/>
    <button type="button" disabled={!canEditSettings||busy} onClick={()=>void saveSettings()}
     className="v21-primary-button mt-4 disabled:opacity-50">Save settings</button>
   </div>
  </div>
  <div>
   <label className="block text-sm font-semibold" htmlFor="settings-reason">Audit reason</label>
   <input id="settings-reason" value={reason} onChange={e=>setReason(e.target.value)}
    placeholder="Example: Set launch commission to 0%" className="v21-input mt-2"/>
   {!canEditSettings&&<p className="mt-2 text-sm text-amber-800">Only an Owner can change COD, support, and accept time.{canEditCommission?' You can update the commission rate.':''}</p>}
  </div>
 </section>;
}
