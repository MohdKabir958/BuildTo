import {useCallback,useEffect,useState} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {HelpTip} from '../../lib/listTemplate';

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
 return Number.isSafeInteger(bps)&&bps<=5000?bps:undefined;
}

// Server payloads are parsed strictly before anything is echoed into an
// input. Three distinct states: unconfigured (admin must set it first),
// configured (valid values), corrupt (stored data is invalid — raw values
// are never shown; the backend corrupt view {corrupt:true, fields null,
// version} lets an authorized admin repair by PUTting fresh values with
// expectedVersion, while a corrupt-shaped payload without that exact view
// stays support-only with saving disabled).
export type SettingsState='unconfigured'|'configured'|'corrupt';
const isRecord=(v:unknown):v is Record<string,unknown>=>
 typeof v==='object'&&v!==null&&!Array.isArray(v);
const isIntIn=(v:unknown,min:number,max:number):v is number=>
 typeof v==='number'&&Number.isSafeInteger(v)&&v>=min&&v<=max;
const PHONE=/^\+[1-9]\d{7,14}$/;

export function parseCommission(value:unknown):{state:SettingsState;commission:Commission|null}{
 if(!isRecord(value)||typeof value.configured!=='boolean'||
  !isIntIn(value.version,0,1000000000)||
  (value.corrupt!==undefined&&typeof value.corrupt!=='boolean')||
  (value.basis!==undefined&&value.basis!=='NET_MATERIALS'))
  return {state:'corrupt',commission:null};
 if(value.corrupt===true)
  // Exact backend corrupt view: repairable with fresh input + version.
  return value.configured&&value.rateBps===null&&value.version>=1
   ?{state:'corrupt',commission:{configured:true,rateBps:null,version:value.version}}
   :{state:'corrupt',commission:null};
 if(!value.configured)
  return value.rateBps===null&&value.version===0
   ?{state:'unconfigured',commission:{configured:false,rateBps:null,version:0}}
   :{state:'corrupt',commission:null};
 if(!isIntIn(value.rateBps,0,5000)||value.version<1)
  return {state:'corrupt',commission:null};
 return {state:'configured',
  commission:{configured:true,rateBps:value.rateBps,version:value.version}};
}

export function parseSettings(value:unknown):{state:SettingsState;settings:Settings|null}{
 if(isRecord(value)&&value.corrupt===true){
  // Exact backend corrupt view: every value null, version present. The
  // blank repair form carries only the version; nothing corrupt is echoed
  // and accept time must be typed fresh before saving.
  return value.configured===true&&isIntIn(value.version,1,1000000000)&&
   value.codEnabled===null&&value.codLimitPaise===null&&
   value.supportPhone===null&&value.supportWhatsapp===null&&
   value.acceptDeadlineMinutes===null
   ?{state:'corrupt',settings:{configured:true,version:value.version,
     codEnabled:false,codLimitPaise:null,supportPhone:null,
     supportWhatsapp:null,acceptDeadlineMinutes:0}}
   :{state:'corrupt',settings:null};
 }
 if(!isRecord(value)||typeof value.configured!=='boolean'||
  (value.corrupt!==undefined&&value.corrupt!==false)||
  !isIntIn(value.version,0,1000000000)||typeof value.codEnabled!=='boolean'||
  !(value.codLimitPaise===null||isIntIn(value.codLimitPaise,0,1000000000))||
  !(value.supportPhone===null||(typeof value.supportPhone==='string'&&PHONE.test(value.supportPhone)))||
  !(value.supportWhatsapp===null||(typeof value.supportWhatsapp==='string'&&PHONE.test(value.supportWhatsapp)))||
  !isIntIn(value.acceptDeadlineMinutes,5,1440))
  return {state:'corrupt',settings:null};
 const settings:Settings={configured:value.configured,version:value.version,
  codEnabled:value.codEnabled,codLimitPaise:value.codLimitPaise as number|null,
  supportPhone:value.supportPhone as string|null,
  supportWhatsapp:value.supportWhatsapp as string|null,
  acceptDeadlineMinutes:value.acceptDeadlineMinutes};
 if(!value.configured)
  return value.version===0?{state:'unconfigured',settings}:{state:'corrupt',settings:null};
 return value.version>=1?{state:'configured',settings}:{state:'corrupt',settings:null};
}

// Commission edit = FINANCE_MANAGE (Owner/Finance); COD/support/accept edit =
// TEAM_MANAGE (Owner only). UI mirrors backend permissions exactly.
export function SettingsPanel({canEditCommission,canEditSettings}:
 {canEditCommission:boolean;canEditSettings:boolean}){
 const api=useV21Api();
 const [commission,setCommission]=useState<Commission|null>(null);
 const [settings,setSettings]=useState<Settings|null>(null);
 const [commissionState,setCommissionState]=useState<SettingsState|'loading'|'error'>('loading');
 const [settingsState,setSettingsState]=useState<SettingsState|'loading'|'error'>('loading');
 const [percent,setPercent]=useState('');
 const [codLimitText,setCodLimitText]=useState('');
 const [acceptText,setAcceptText]=useState('');
 const [reason,setReason]=useState('');
 const [error,setError]=useState('');const [info,setInfo]=useState('');
 const [busyKind,setBusyKind]=useState<'commission'|'settings'|null>(null);
 const busy=busyKind!==null;
 const applyCommission=useCallback((data:unknown)=>{
  const parsed=parseCommission(data);
  setCommissionState(parsed.state);setCommission(parsed.commission);
  // Corrupt values are never echoed: the input stays blank and disabled.
  setPercent(parsed.commission?.rateBps==null
   ?(parsed.state==='unconfigured'?'0':''):String(parsed.commission.rateBps/100));
 },[]);
 const applySettings=useCallback((data:unknown)=>{
  const parsed=parseSettings(data);
  setSettingsState(parsed.state);setSettings(parsed.settings);
  setCodLimitText(parsed.settings?.codLimitPaise==null?'':String(parsed.settings.codLimitPaise/100));
  setAcceptText(parsed.settings&&parsed.settings.acceptDeadlineMinutes>0?String(parsed.settings.acceptDeadlineMinutes):'');
 },[]);
 const load=useCallback(async(only?:'commission'|'settings')=>{
  setError('');
  // Retry shows loading only in the retried section; the other
  // section stays visible and usable.
  if(only==='commission')setCommissionState('loading');
  if(only==='settings')setSettingsState('loading');
  // Load each section separately: one corrupt record must not hide the other.
  // Each section applies as soon as it settles: a slow settings
  // request must not keep a loaded commission card blank (and a
  // section retry refetches only that section, so unsaved edits in
  // the other card are never overwritten).
  const jobs:Promise<void>[]=[];
  if(only!=='settings')jobs.push(api.get<unknown>('/api/v2/admin/finance/commission-policy')
   .then(r=>applyCommission(r.data))
   .catch(e=>{if(e instanceof V21ApiError&&e.code==='COMMISSION_POLICY_INVALID'){
     setCommissionState('corrupt');setCommission(null);setPercent('');
    }else setCommissionState('error');}));
  if(only!=='commission')jobs.push(api.get<unknown>('/api/v2/admin/marketplace-settings')
   .then(r=>applySettings(r.data))
   .catch(e=>{if(e instanceof V21ApiError&&e.code==='MARKETPLACE_SETTINGS_INVALID'){
     setSettingsState('corrupt');setSettings(null);setCodLimitText('');setAcceptText('');
    }else setSettingsState('error');}));
  await Promise.all(jobs);
 },[api,applyCommission,applySettings]);
 useEffect(()=>{void load();},[load]);
 async function saveCommission(){
  // Corrupt without the exact repair view parses to null, so presence gates saving.
  if(!commission||busy)return;
  const rateBps=parsePercentToBps(percent);
  if(rateBps===undefined){setError('Commission 0% se 50% ke beech rakho. Sirf number likho, jaise 2.5');return;}
  if(reason.trim().length<12){setError('Wajah likho (kam se kam 12 akshar).');return;}
  setBusyKind('commission');setError('');setInfo('');
  try{
   const r=await api.write<unknown>('PUT','/api/v2/admin/finance/commission-policy',
    {rateBps,expectedVersion:commission.version,reason:reason.trim()});
   const parsed=parseCommission(r.data);
   if(parsed.state!=='configured'||!parsed.commission)throw new Error('Invalid commission response');
   applyCommission(r.data);setInfo('Commission save ho gaya: '+(rateBps/100)+'%');
  }catch(e){setError(e instanceof Error?e.message:'Save nahi hua.');}
  finally{setBusyKind(null);}
 }
 async function saveSettings(){
  if(!settings||busy)return;
  const codLimitPaise=parseRupeesToPaise(codLimitText);
  if(codLimitPaise===undefined){setError('COD limit sahi amount likho. Minus ya zyada decimal nahi. Zyada se zyada ₹1,00,00,000. Khaali chhodo to koi limit nahi.');return;}
  if(!/^\d+$/.test(acceptText.trim())||Number(acceptText)<5||Number(acceptText)>1440){
   setError('Accept time 5 se 1440 minute ke beech poora number likho.');return;}
  if(reason.trim().length<8){setError('Wajah likho (kam se kam 8 akshar).');return;}
  setBusyKind('settings');setError('');setInfo('');
  try{
   const r=await api.write<unknown>('PUT','/api/v2/admin/marketplace-settings',
    {codEnabled:settings.codEnabled,codLimitPaise,
     supportPhone:settings.supportPhone,supportWhatsapp:settings.supportWhatsapp,
     acceptDeadlineMinutes:Number(acceptText),
     expectedVersion:settings.version,reason:reason.trim()});
   const parsed=parseSettings(r.data);
   if(parsed.state!=='configured'||!parsed.settings)throw new Error('Invalid settings response');
   applySettings(r.data);setInfo('Settings save ho gayi.');
  }catch(e){setError(e instanceof Error?e.message:'Save nahi hua.');}
  finally{setBusyKind(null);}
 }
 const spinner=(label:string)=><p role="status" className="mt-3 flex items-center gap-2 text-sm text-slate-600"><span aria-hidden="true" className="inline-block h-4 w-4 animate-spin rounded-full border-2 border-slate-300 border-t-[#174C86]"/>{label}</p>;
 const commissionEditable=canEditCommission&&commission!==null;
 const settingsEditable=canEditSettings&&settings!==null;
 return <section className="space-y-6 rounded-2xl border border-slate-200 bg-white p-6 sm:p-8">
  <div><span className="flex items-center gap-2"><h2 className="text-2xl font-extrabold">Settings — asaan control</h2> <HelpTip label="Settings" text="Commission, COD, support number aur accept time yahan se badlo. Har badlav ke liye wajah likhni padti hai taaki record rahe kisne kyun badla."/></span>
  <p className="mt-1 text-sm text-slate-600">Yahan se commission, COD, support number aur order accept time badlo. Code change nahi chahiye.</p></div>
  {error&&<p role="alert" className="rounded-xl bg-rose-50 p-4 text-sm text-rose-900">{error}</p>}
  {info&&<p role="status" className="rounded-xl bg-emerald-50 p-4 text-sm text-emerald-900">{info}</p>}
  <div className="rounded-2xl border border-amber-200 bg-amber-50 p-4">
   <span className="flex items-center gap-2"><label className="block text-sm font-semibold" htmlFor="settings-reason">Wajah likho (audit ke liye) — save se pehle yahi likhna hai</label><HelpTip label="Wajah" text="Badlav kyun kar rahe ho, ek line me likho. Ye record me rehta hai taaki baad me pata chale kisne kyun badla."/></span>
   <input id="settings-reason" value={reason} onChange={e=>setReason(e.target.value)}
    placeholder="Example: Launch ke liye commission 0% rakha" className="v21-input mt-2"/>
   <p className="mt-1 text-xs text-slate-500">Ek hi wajah dono save ke liye hai: commission ke liye kam se kam 12 akshar, settings ke liye kam se kam 8 akshar.</p>
   {!canEditSettings&&<p className="mt-2 text-sm text-amber-800">COD, support aur accept time sirf Owner badal sakta hai.{canEditCommission?' Commission aap badal sakte hain.':''}</p>}
  </div>
  <div className="grid gap-6 lg:grid-cols-2">
   <div className="rounded-2xl border p-5">
    <span className="flex items-center gap-2"><h3 className="font-extrabold">Commission (%)</h3> <HelpTip label="Commission" text="Har order par company kitna percent legi. 0% matlab abhi kuch nahi katega. Zyada se zyada 50%."/></span>
    {commissionState==='loading'?spinner('Commission load ho raha hai…'): <>
    {commissionState==='corrupt'
     ?<p role="alert" className="mt-1 rounded-lg bg-rose-50 p-3 text-sm text-rose-900">Commission ka saved data kharab (corrupt) hai. Galat value yahan nahi dikha rahe. {commission?'Naya commission aur wajah likhkar save karo — kharab record theek (repair) ho jayega.':'Save band hai — support ko bolo record theek kare, phir page reload karo.'}</p>
     :commissionState==='error'
     ?<p role="alert" className="mt-1 text-sm text-rose-800">Commission load nahi hua. <button type="button" className="underline" onClick={()=>void load('commission')}>Dobara try karo</button></p>
     :<p className="mt-1 text-sm text-slate-600">{commissionState==='configured'
       ?'Abhi commission: '+(((commission?.rateBps)??0)/100)+'%'
       :'Abhi commission set nahi hai. Order nahi hoga. Pehle 0% set karo.'}</p>}
    <span className="mt-4 flex items-center gap-2"><label className="block text-sm font-semibold" htmlFor="commission-percent">Naya commission %</label><HelpTip label="Naya commission" text="Naya percent likho — jaise 2.5 matlab har 100 rupaye par 2.50 rupaye commission."/></span>
    <input id="commission-percent" inputMode="decimal" value={percent} disabled={!commissionEditable}
     onChange={e=>setPercent(e.target.value)} className="v21-input mt-2"/>
    <button type="button" disabled={!commissionEditable||busy} onClick={()=>void saveCommission()}
     className="v21-primary-button mt-4 disabled:opacity-50" aria-busy={busyKind==='commission'}>{busyKind==='commission'?'Save ho raha hai…':'Commission save karo'}</button>
    </>}
   </div>
   <div className="rounded-2xl border p-5">
    <span className="flex items-center gap-2"><h3 className="font-extrabold">COD, support aur accept time</h3> <HelpTip label="COD aur support" text="COD matlab cash on delivery — customer samaan milne par paisa de. Support number customer ko dikhta hai."/></span>
    {settingsState==='loading'?spinner('Settings load ho rahi hain…'): <>
    {settingsState==='corrupt'
     &&<p role="alert" className="mt-1 rounded-lg bg-rose-50 p-3 text-sm text-rose-900">Settings ka saved data kharab (corrupt) hai. Galat value yahan nahi dikha rahe. {settings?'Neeche saari value nayi likho (accept time zaroor), wajah likho aur save karo — kharab record theek (repair) ho jayega.':'Save band hai — support ko bolo record theek kare, phir page reload karo.'}</p>}
    {settingsState==='error'
     &&<p role="alert" className="mt-1 text-sm text-rose-800">Settings load nahi hui. <button type="button" className="underline" onClick={()=>void load('settings')}>Dobara try karo</button></p>}
    {settingsState==='unconfigured'
     &&<p role="status" className="mt-1 rounded-lg bg-amber-50 p-3 text-sm text-amber-900">Settings abhi set nahi hain. Neeche ki value check karke pehli baar save karo — tabhi order chalega.</p>}
    <label className="mt-4 flex min-h-11 items-center gap-3 text-sm font-semibold">
     <input type="checkbox" checked={settings?.codEnabled??false} disabled={!settingsEditable}
      onChange={e=>settings&&setSettings({...settings,codEnabled:e.target.checked})}/>
     Cash on Delivery (COD) chalu <HelpTip label="COD chalu" text="Tick karo to customer samaan milne par cash de sakega. Tick hatao to sirf online payment chalega."/></label>
    <span className="mt-3 flex items-center gap-2"><label className="block text-sm font-semibold" htmlFor="cod-limit">COD limit (₹, khaali = koi limit nahi)</label><HelpTip label="COD limit" text="COD order ki sabse badi rakam. Isse bada order COD par nahi hoga. Khaali chhodo to koi limit nahi."/></span>
    <input id="cod-limit" inputMode="decimal" disabled={!settingsEditable}
     value={codLimitText}
     onChange={e=>setCodLimitText(e.target.value)}
     className="v21-input mt-2"/>
    <span className="mt-3 flex items-center gap-2"><label className="block text-sm font-semibold" htmlFor="support-phone">Support phone (+91…)</label><HelpTip label="Support phone" text="Customer ko dikhne wala phone number. +91 se shuru karo."/></span>
    <input id="support-phone" disabled={!settingsEditable} value={settings?.supportPhone??''}
     onChange={e=>settings&&setSettings({...settings,supportPhone:e.target.value||null})} className="v21-input mt-2"/>
    <span className="mt-3 flex items-center gap-2"><label className="block text-sm font-semibold" htmlFor="support-wa">Support WhatsApp (+91…)</label><HelpTip label="Support WhatsApp" text="Customer ko dikhne wala WhatsApp number. +91 se shuru karo."/></span>
    <input id="support-wa" disabled={!settingsEditable} value={settings?.supportWhatsapp??''}
     onChange={e=>settings&&setSettings({...settings,supportWhatsapp:e.target.value||null})} className="v21-input mt-2"/>
    <span className="mt-3 flex items-center gap-2"><label className="block text-sm font-semibold" htmlFor="accept-min">Supplier accept time (minute)</label><HelpTip label="Supplier accept time" text="Order aane ke baad supplier ko kitne minute me haan bolna hai. Time khatam to order aage badh jata hai."/></span>
    <input id="accept-min" inputMode="numeric" disabled={!settingsEditable} value={acceptText}
     onChange={e=>setAcceptText(e.target.value)} className="v21-input mt-2"/>
    <button type="button" disabled={!settingsEditable||busy} onClick={()=>void saveSettings()}
     className="v21-primary-button mt-4 disabled:opacity-50" aria-busy={busyKind==='settings'}>{busyKind==='settings'?'Save ho raha hai…':'Settings save karo'}</button>
    </>}
   </div>
  </div>
 </section>;
}
