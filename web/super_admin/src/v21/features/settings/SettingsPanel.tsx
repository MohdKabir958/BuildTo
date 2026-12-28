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
  }catch(e){setError(e instanceof Error?e.message:'Settings load nahi hui. Dobara try karo.');}
 },[api]);
 useEffect(()=>{void load();},[load]);
 async function saveCommission(){
  if(!commission||busy)return;
  const rateBps=parsePercentToBps(percent);
  if(rateBps===undefined){setError('Commission 0% se 50% ke beech rakho. Sirf number likho, jaise 2.5');return;}
  if(reason.trim().length<12){setError('Wajah likho (kam se kam 12 akshar).');return;}
  setBusy(true);setError('');setInfo('');
  try{
   const r=await api.write<Commission>('PUT','/api/v2/admin/finance/commission-policy',
    {rateBps,expectedVersion:commission.version,reason:reason.trim()});
   setCommission(r.data);setInfo('Commission save ho gaya: '+(rateBps/100)+'%');
  }catch(e){setError(e instanceof Error?e.message:'Save nahi hua.');}
  finally{setBusy(false);}
 }
 async function saveSettings(){
  if(!settings||busy)return;
  const codLimitPaise=parseRupeesToPaise(codLimitText);
  if(codLimitPaise===undefined){setError('COD limit sahi amount likho. Minus ya zyada decimal nahi. Zyada se zyada ₹1,00,00,000. Khaali chhodo to koi limit nahi.');return;}
  if(!/^\d+$/.test(acceptText.trim())||Number(acceptText)<5||Number(acceptText)>1440){
   setError('Accept time 5 se 1440 minute ke beech poora number likho.');return;}
  if(reason.trim().length<8){setError('Wajah likho (kam se kam 8 akshar).');return;}
  setBusy(true);setError('');setInfo('');
  try{
   const r=await api.write<Settings>('PUT','/api/v2/admin/marketplace-settings',
    {codEnabled:settings.codEnabled,codLimitPaise,
     supportPhone:settings.supportPhone,supportWhatsapp:settings.supportWhatsapp,
     acceptDeadlineMinutes:Number(acceptText),
     expectedVersion:settings.version,reason:reason.trim()});
   setSettings(r.data);setInfo('Settings save ho gayi.');
  }catch(e){setError(e instanceof Error?e.message:'Save nahi hua.');}
  finally{setBusy(false);}
 }
 if(!commission||!settings)return <section className="rounded-2xl border bg-white p-6">
  {error?<p role="alert" className="text-rose-800">{error} <button type="button" className="underline" onClick={()=>void load()}>Dobara try karo</button></p>
   :<p role="status">Settings load ho rahi hain…</p>}</section>;
 return <section className="space-y-6 rounded-2xl border border-slate-200 bg-white p-6 sm:p-8">
  <div><h2 className="text-2xl font-extrabold">Settings — asaan control</h2>
  <p className="mt-1 text-sm text-slate-600">Yahan se commission, COD, support number aur order accept time badlo. Code change nahi chahiye.</p></div>
  {error&&<p role="alert" className="rounded-xl bg-rose-50 p-4 text-sm text-rose-900">{error}</p>}
  {info&&<p role="status" className="rounded-xl bg-emerald-50 p-4 text-sm text-emerald-900">{info}</p>}
  <div className="grid gap-6 lg:grid-cols-2">
   <div className="rounded-2xl border p-5">
    <h3 className="font-extrabold">Commission (%)</h3>
    <p className="mt-1 text-sm text-slate-600">{commission.configured
      ?'Abhi commission: '+((commission.rateBps??0)/100)+'%'
      :'Abhi commission set nahi hai. Order nahi hoga. Pehle 0% set karo.'}</p>
    <label className="mt-4 block text-sm font-semibold" htmlFor="commission-percent">Naya commission %</label>
    <input id="commission-percent" inputMode="decimal" value={percent} disabled={!canEditCommission}
     onChange={e=>setPercent(e.target.value)} className="v21-input mt-2"/>
    <button type="button" disabled={!canEditCommission||busy} onClick={()=>void saveCommission()}
     className="v21-primary-button mt-4 disabled:opacity-50">Commission save karo</button>
   </div>
   <div className="rounded-2xl border p-5">
    <h3 className="font-extrabold">COD, support aur accept time</h3>
    <label className="mt-4 flex min-h-11 items-center gap-3 text-sm font-semibold">
     <input type="checkbox" checked={settings.codEnabled} disabled={!canEditSettings}
      onChange={e=>setSettings({...settings,codEnabled:e.target.checked})}/>
     Cash on Delivery (COD) chalu</label>
    <label className="mt-3 block text-sm font-semibold" htmlFor="cod-limit">COD limit (₹, khaali = koi limit nahi)</label>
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
    <label className="mt-3 block text-sm font-semibold" htmlFor="accept-min">Supplier accept time (minute)</label>
    <input id="accept-min" inputMode="numeric" disabled={!canEditSettings} value={acceptText}
     onChange={e=>setAcceptText(e.target.value)} className="v21-input mt-2"/>
    <button type="button" disabled={!canEditSettings||busy} onClick={()=>void saveSettings()}
     className="v21-primary-button mt-4 disabled:opacity-50">Settings save karo</button>
   </div>
  </div>
  <div>
   <label className="block text-sm font-semibold" htmlFor="settings-reason">Wajah likho (audit ke liye)</label>
   <input id="settings-reason" value={reason} onChange={e=>setReason(e.target.value)}
    placeholder="Example: Launch ke liye commission 0% rakha" className="v21-input mt-2"/>
   {!canEditSettings&&<p className="mt-2 text-sm text-amber-800">COD, support aur accept time sirf Owner badal sakta hai.{canEditCommission?' Commission aap badal sakte hain.':''}</p>}
  </div>
 </section>;
}
