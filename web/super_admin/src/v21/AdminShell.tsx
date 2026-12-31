import {useEffect,useMemo,useState} from 'react';
import {LogoMark} from '../components/ui/Logo';
import {
  ArrowRight, Building2, CircleHelp, Command, ExternalLink, LockKeyhole,
  LogOut, Menu, RefreshCw, ShieldCheck, X,
} from 'lucide-react';
import type {Section,SectionId} from './navigation';
import {SECTIONS} from './navigation';
import {fetchPublicRelease,validateApiOrigin} from './publicRelease';
import type {PublicRelease} from './publicRelease';
import {canViewSection} from './auth/roles';
import {roleLabel} from './lib/labels';
import {TeamPanel} from './features/team/TeamPanel';
import {SupplierPanel} from './features/suppliers/SupplierPanel';
import {CatalogAdminPanel} from './features/catalog/CatalogAdminPanel';
import {DeliveryAdminPanel} from './features/delivery/DeliveryAdminPanel';
import {DashboardPanel} from './features/overview/DashboardPanel';
import {AdminOrdersPanel} from './features/orders/AdminOrdersPanel';
import {SupportAdminPanel} from './features/support/SupportAdminPanel';
import {FinanceWorkspace} from './features/finance/FinanceWorkspace';
import {AuditPanel} from './features/audit/AuditPanel';
import {SettingsPanel} from './features/settings/SettingsPanel';
import type {VerifiedAdminSession} from './auth/adminSession';
import {AdminInbox} from './features/notifications/AdminInbox';
import type {AdminDeepLink} from './features/notifications/AdminInbox';

type Connection={state:'unconfigured'|'checking'|'connected'|'failed';release?:PublicRelease};
type Props={apiBaseUrl?:string;administrator?:VerifiedAdminSession;onSignOut?:()=>void};
const groupNames=['Marketplace','Operations','Administration'] as const;
const byId=(id:SectionId):Section=>SECTIONS.find(s=>s.id===id)!;

export function AdminShell({apiBaseUrl,administrator,onSignOut}:Props) {
  const [active,setActive]=useState<SectionId>('overview');
  const [initial,setInitial]=useState<AdminDeepLink|null>(null);
  const [mobileOpen,setMobileOpen]=useState(false);
  const [quickOpen,setQuickOpen]=useState(false);
  const [query,setQuery]=useState('');
  const origin=apiBaseUrl??import.meta.env.VITE_API_BASE_URL??'';
  const [connection,setConnection]=useState<Connection>({state:origin?'checking':'unconfigured'});
  const [refresh,setRefresh]=useState(0);
  const current=useMemo(()=>byId(active),[active]);
  const visibleSections=useMemo(()=>SECTIONS.filter(s=>!administrator||canViewSection(administrator.role,s.id)),[administrator]);

  useEffect(()=>{
    if(!origin){setConnection({state:'unconfigured'});return;}
    const controller=new AbortController();
    setConnection({state:'checking'});
    fetchPublicRelease(origin,controller.signal)
      .then(release=>{if(!controller.signal.aborted)setConnection({state:'connected',release});})
      .catch(()=>{if(!controller.signal.aborted)setConnection({state:'failed'});});
    return ()=>controller.abort();
  },[origin,refresh]);

  useEffect(()=>{
    if(!mobileOpen)return;
    const onKey=(event:KeyboardEvent)=>{if(event.key==='Escape')setMobileOpen(false);};
    document.addEventListener('keydown',onKey);
    return ()=>document.removeEventListener('keydown',onKey);
  },[mobileOpen]);

  useEffect(()=>{
    const shortcut=(event:KeyboardEvent)=>{
      if((event.ctrlKey||event.metaKey)&&event.key.toLowerCase()==='k'){
        event.preventDefault();setMobileOpen(false);setQuickOpen(value=>!value);setQuery('');
      }
      if(event.key==='Escape')setQuickOpen(false);
    };
    document.addEventListener('keydown',shortcut);
    return ()=>document.removeEventListener('keydown',shortcut);
  },[]);
  const navigate=(section:SectionId)=>{
    if(!visibleSections.some(item=>item.id===section))return;
    setInitial(null);
    setActive(section);setMobileOpen(false);setQuickOpen(false);setQuery('');
  };
  const openDeepLink=(link:AdminDeepLink)=>{
    if(!visibleSections.some(item=>item.id===link.section))return;
    setInitial(link);setActive(link.section);setMobileOpen(false);
  };
  const statusText={
    unconfigured:'API origin not configured',
    checking:'Checking API…',
    connected:'V2.1 staging API verified',
    failed:'API unavailable or safety check failed',
  }[connection.state];

  const sidebar=(
    <>
      <div className="flex items-center gap-3 border-b border-white/10 bg-white/[0.025] px-6 py-7">
        <LogoMark size={44}/>
        <div>
          <p className="text-xl font-black leading-none tracking-tight text-white">Splyzo</p>
          <p className="mt-1 text-xs font-semibold tracking-wide text-slate-300">ADMIN CONSOLE</p>
        </div>
      </div>
      <nav aria-label="Admin sections" className="flex-1 overflow-y-auto px-3 py-5">
        {groupNames.map(group=>(
          <div key={group} className="mb-7">
            <p className="px-3 pb-3 text-xs font-bold uppercase tracking-[0.19em] text-slate-400">{group}</p>
            <div className="space-y-1">
              {visibleSections.filter(section=>section.group===group).map(section=>{
                const Icon=section.icon;
                return <button
                  key={section.id}
                  type="button"
                  onClick={()=>navigate(section.id)}
                  aria-current={active===section.id?'page':undefined}
                  className={`group flex min-h-[48px] w-full items-center gap-3 rounded-xl px-3.5 text-left text-sm font-semibold transition-all ${active===section.id?'bg-white text-[#122f58] shadow-[0_6px_18px_rgba(3,18,41,0.17)]':'text-slate-300 hover:bg-white/10 hover:text-white'}`}>
                  <Icon size={18} className="shrink-0" aria-hidden="true"/>
                  <span className="min-w-0 break-words">{section.label}</span>
                </button>;
              })}
            </div>
          </div>
        ))}
      </nav>
      <div className="border-t border-white/10 px-5 py-5">
        <div className="flex gap-3 rounded-xl bg-white/10 p-3">
          <LockKeyhole className="mt-0.5 shrink-0 text-amber-300" size={18} aria-hidden="true"/>
          <div>
            <p className="text-xs font-bold text-white">{administrator?'Verified admin session':'Staging preview only'}</p>
            <p className="mt-1 text-xs leading-relaxed text-slate-300">{administrator?administrator.displayName+' · '+roleLabel(administrator.role)+' · Permissions enforced by the server.':'Clerk sign-in is required before any private module is enabled. Preview loads no private data.'}</p>
          </div>
        </div>
      </div>
    </>
  );

  return <div className="v21-admin min-h-screen bg-[#f3f6fb] text-[#172D49]">
    <div className="flex min-h-screen">
      <aside aria-label="Desktop navigation" className="sticky top-0 hidden h-screen w-[264px] shrink-0 flex-col bg-[#0e2849] shadow-[4px_0_24px_rgba(10,32,63,0.07)] lg:flex">{sidebar}</aside>
      {mobileOpen&&<div className="fixed inset-0 z-40 lg:hidden">
        <div className="absolute inset-0 bg-[#10213D]/70" aria-hidden="true" onClick={()=>setMobileOpen(false)}/>
        <div role="dialog" aria-modal="true" aria-label="Mobile navigation" className="absolute inset-y-0 left-0 flex w-[min(85vw,300px)] flex-col bg-[#102B4D] shadow-2xl">
          <button type="button" className="absolute right-3 top-3 z-10 flex h-11 w-11 items-center justify-center rounded-full text-white hover:bg-white/10" aria-label="Close navigation" onClick={()=>setMobileOpen(false)}><X size={19}/></button>
          {sidebar}
        </div>
      </div>}
      {quickOpen&&<div className="fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-slate-950/60 p-4 pt-16">
        <section role="dialog" aria-modal="true" aria-label="Quick workspace navigation" className="w-full max-w-lg rounded-2xl bg-white p-4 shadow-xl">
          <div className="flex items-center justify-between gap-2"><h2 className="font-bold">Find a workspace module</h2><button type="button" aria-label="Close quick navigation" onClick={()=>setQuickOpen(false)} className="min-h-11 min-w-11"><X size={20}/></button></div>
          <input autoFocus aria-label="Search workspace modules" value={query} onChange={event=>setQuery(event.target.value)} placeholder="Search modules" className="my-3 w-full rounded-xl border border-slate-300 p-3"/>
          <div className="space-y-1">{visibleSections.filter(item=>(item.label+' '+item.caption).toLowerCase().includes(query.trim().toLowerCase())).map(item=><button key={item.id} type="button" onClick={()=>navigate(item.id)} className="block min-h-11 w-full rounded-lg px-3 py-2 text-left font-semibold hover:bg-slate-100">{item.label}</button>)}</div>
          {!visibleSections.some(item=>(item.label+' '+item.caption).toLowerCase().includes(query.trim().toLowerCase()))&&<p className="p-3 text-sm text-slate-600">No matching modules.</p>}
        </section>
      </div>}
      <div className="min-w-0 flex-1">
        <header className="sticky top-0 z-20 flex min-h-[84px] flex-wrap items-center justify-between gap-2 py-2 border-b border-slate-200/80 bg-white/95 px-4 shadow-[0_1px_15px_rgba(10,40,76,0.035)] backdrop-blur-xl sm:px-8">
          <div className="flex min-w-0 items-center gap-3">
            <button type="button" className="inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-xl border border-slate-200 lg:hidden" aria-label="Open navigation" onClick={()=>setMobileOpen(true)}><Menu size={21}/></button>
            <div>
              <p className="text-xs font-extrabold uppercase tracking-[0.18em] text-[#36577d]">Splyzo / Administration</p>
              <h1 className="mt-1 text-2xl font-extrabold tracking-[-0.035em] text-[#152f50] sm:text-[27px]">{current.label}</h1>
            </div>
          </div>
          <div className="flex items-center gap-2">
            <button type="button" aria-label="Find workspace module" onClick={()=>{setMobileOpen(false);setQuery('');setQuickOpen(true);}} className="inline-flex min-h-11 items-center gap-2 rounded-xl border border-slate-200 px-3 text-xs font-semibold"><Command size={16}/><span className="hidden sm:inline">Find module</span></button>
            {administrator&&<AdminInbox administratorId={administrator.id} role={administrator.role} onOpen={openDeepLink}/>}
            {administrator&&<span className="hidden rounded-full border border-slate-200 px-3 py-2 text-xs font-semibold text-slate-700 sm:inline-flex">{roleLabel(administrator.role)}</span>}
            <span className="flex items-center gap-2 rounded-full border border-amber-200 bg-amber-50 px-3 py-2 text-xs font-bold text-amber-800" title="Production is disabled"><span className="h-2 w-2 rounded-full bg-amber-500" aria-hidden="true"/>Staging</span>
            {administrator&&onSignOut&&<button type="button" onClick={onSignOut} className="inline-flex min-h-10 items-center gap-2 rounded-xl border border-slate-200 bg-white px-3 text-xs font-semibold text-slate-700 hover:bg-slate-50"><LogOut size={15}/>Sign out</button>}
          </div>
        </header>
        {/* Keyed by administrator id+role: panel state from a previous
            admin never survives an in-place identity swap. */}
        <main key={administrator?administrator.id+':'+administrator.role:'preview'} id="main-content" className="mx-auto max-w-[1480px] px-4 py-7 sm:px-8 sm:py-9">
          <div className="mb-7 flex flex-wrap items-center justify-between gap-3 border-b border-slate-200/70 pb-5">
            <p className="text-sm text-slate-500">{current.caption}</p>
            <div className="flex min-w-0 flex-wrap items-center gap-2">
              <span role="status" className={`rounded-full border px-3 py-1.5 text-xs font-semibold ${connection.state==='connected'?'border-emerald-200 bg-emerald-50 text-emerald-800':connection.state==='failed'?'border-rose-200 bg-rose-50 text-rose-700':'border-slate-200 bg-white text-slate-600'}`}>{statusText}</span>
              {origin&&<button type="button" aria-label="Recheck staging API" onClick={()=>setRefresh(n=>n+1)} className="flex h-11 w-11 items-center justify-center rounded-lg border border-slate-200 bg-white text-slate-600 hover:text-slate-950"><RefreshCw size={17}/></button>}
            </div>
          </div>
          {active==='overview'
            ? administrator ? <DashboardPanel/> : <Overview onNavigate={navigate} connection={connection} administrator={administrator} />
            : active==='suppliers'&&administrator&&['OWNER','OPERATIONS'].includes(administrator.role)
            ? <SupplierPanel key={initial?.id??'list'} currentAdminId={administrator.id} initialId={initial?.section==='suppliers'?initial.id:undefined}/>
            : active==='catalog'&&administrator&&['OWNER','CATALOG'].includes(administrator.role)
            ? <CatalogAdminPanel/>
            : active==='delivery'&&administrator&&['OWNER','OPERATIONS'].includes(administrator.role)
            ? <DeliveryAdminPanel/>
            : active==='orders'&&administrator&&['OWNER','OPERATIONS','SUPPORT','FINANCE'].includes(administrator.role)
            ? <AdminOrdersPanel key={initial?.id??'list'} initialId={initial?.section==='orders'?initial.id:undefined}/>
            : active==='support'&&administrator&&['OWNER','OPERATIONS','SUPPORT'].includes(administrator.role)
            ? <SupportAdminPanel key={initial?.id??'list'} initialId={initial?.section==='support'?initial.id:undefined}/>
            : active==='finance'&&administrator&&['OWNER','FINANCE'].includes(administrator.role)
            ? <FinanceWorkspace key={initial?.id??'list'} initialId={initial?.section==='finance'?initial.id:undefined} initialKind={initial?.section==='finance'?initial.kind:undefined}/>
            : active==='audit'&&administrator&&['OWNER','AUDITOR'].includes(administrator.role)
            ? <AuditPanel/>
            : active==='settings'&&administrator&&['OWNER','FINANCE'].includes(administrator.role)
            ? <SettingsPanel canEditCommission={['OWNER','FINANCE'].includes(administrator.role)} canEditSettings={administrator.role==='OWNER'}/>
            : active==='team'&&administrator?.role==='OWNER'
            ? <TeamPanel currentAdminId={administrator.id}/>
            : <ModulePlaceholder section={current} administrator={administrator} />}
        </main>
        <footer className="mx-auto flex max-w-[1480px] flex-wrap justify-between gap-3 px-4 pb-8 text-xs text-slate-500 sm:px-8">
          <span>Splyzo V2.1 · Administrator workspace</span>
          <span>{administrator?'Clerk identity verified; server permissions remain authoritative.':'Public preview only. No administrator data is loaded.'}</span>
        </footer>
      </div>
    </div>
  </div>;
}


function Overview({onNavigate,connection,administrator}:{onNavigate:(id:SectionId)=>void;connection:Connection;administrator?:VerifiedAdminSession}){
  return <>
    <section className="relative overflow-hidden rounded-[26px] bg-[#102B4D] px-6 py-9 text-white shadow-lg sm:px-10 sm:py-11">
      <div className="pointer-events-none absolute -right-14 -top-24 h-64 w-64 rounded-full border-[40px] border-white/5" aria-hidden="true"/>
      <div className="relative max-w-2xl">
        <div className="inline-flex items-center gap-2 rounded-full border border-white/20 bg-white/10 px-3 py-1 text-xs font-bold text-amber-200"><ShieldCheck size={15}/> Splyzo V2.1</div>
        <h2 className="mt-5 text-3xl font-extrabold tracking-tight sm:text-4xl">Built for better marketplace operations.</h2>
        <p className="mt-4 max-w-xl text-sm leading-7 text-slate-200">{administrator
          ?'Your Clerk session and admin role are verified by the V2.1 API. Open a module below; the server enforces your role on every request.'
          :'Sign in with an approved administrator account to open these modules. This preview loads no administrator data and shows no invented totals.'}</p>
      </div>
    </section>
    <section aria-labelledby="setup-title" className="mt-8">
      <div className="mb-4 flex items-center justify-between gap-2">
        <h3 id="setup-title" className="text-lg font-extrabold">Workspace modules</h3>
        <span className="text-xs font-medium text-slate-500">{administrator?'Available to your role':'Sign-in required'}</span>
      </div>
      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {SECTIONS.filter(section=>section.id!=='overview'&&(!administrator||canViewSection(administrator.role,section.id))).map(section=>{
          const Icon=section.icon;
          return <button type="button" key={section.id} onClick={()=>onNavigate(section.id)} className="group rounded-2xl border border-slate-200 bg-white p-5 text-left shadow-sm transition hover:-translate-y-0.5 hover:border-[#95AAC2] hover:shadow-md">
            <span className="inline-flex h-11 w-11 items-center justify-center rounded-xl bg-[#EAF1FA] text-[#174C86]"><Icon size={20}/></span>
            <h4 className="mt-6 text-base font-bold">{section.label}</h4>
            <p className="mt-2 min-h-[48px] text-xs leading-5 text-slate-500">{section.caption}</p>
            <span className="mt-4 flex items-center justify-between border-t border-slate-100 pt-3 text-xs font-bold text-[#174C86]">
              {administrator?'Open module':'Sign in to open'}<ArrowRight size={16} className="transition group-hover:translate-x-0.5"/>
            </span>
          </button>;
        })}
      </div>
    </section>
    <section className="mt-8 grid gap-4 lg:grid-cols-2">
      <div className="rounded-2xl border border-slate-200 bg-white p-6">
        <div className="flex items-center gap-3"><Command size={20} className="text-[#174C86]"/><h3 className="font-bold">Backend release contract</h3></div>
        {connection.state==='connected'&&connection.release
          ? <div className="mt-5 space-y-2 text-sm"><p>API version: <strong>{connection.release.apiVersion}</strong></p><p>Release stage: <strong>{connection.release.releaseStage}</strong></p><p>Production readiness: <strong>disabled</strong></p><p>Automatic refund and payout execution: <strong>disabled</strong></p></div>
          : <p className="mt-4 text-sm leading-6 text-slate-500">No verified backend metadata loaded. Configure the exact public staging API origin to check its release flags; this panel never guesses readiness.</p>}
      </div>
      <div className="rounded-2xl border border-slate-200 bg-white p-6">
        <div className="flex items-center gap-3"><CircleHelp size={20} className="text-[#174C86]"/><h3 className="font-bold">{administrator?'Your permissions':'Secure admin sign-in'}</h3></div>
        <p className="mt-4 text-sm leading-6 text-slate-500">{administrator
          ?'You are signed in as '+administrator.displayName+' ('+roleLabel(administrator.role)+'). Modules outside your role stay hidden, and the server rejects actions your role cannot perform.'
          :'Clerk sign-in is checked against the database-backed admin membership before any module opens. Until then, this preview intentionally exposes no admin data, management buttons or financial actions.'}</p>
      </div>
    </section>
  </>;
}

function ModulePlaceholder({section,administrator}:{section:Section;administrator?:VerifiedAdminSession}){
  const Icon=section.icon;
  return <section className="rounded-[24px] border border-slate-200 bg-white px-6 py-14 text-center shadow-sm sm:px-10">
    <div className="mx-auto flex h-16 w-16 items-center justify-center rounded-2xl bg-[#EAF1FA] text-[#174C86]"><Icon size={29}/></div>
    <h2 className="mt-5 text-xl font-extrabold">{section.label}</h2>
    <p className="mx-auto mt-3 max-w-lg text-sm leading-7 text-slate-600">{section.caption}. {administrator
      ?'Your '+roleLabel(administrator.role)+' role does not have permission for this module. Ask an owner to grant access if you need it; no data was loaded.'
      :'Sign in with an approved administrator account to open this module. No administrator data is loaded in this preview.'}</p>
    <span className="mt-6 inline-flex items-center gap-2 rounded-full border border-slate-200 bg-slate-50 px-4 py-2 text-xs font-bold text-slate-600"><Building2 size={15}/> {administrator?'Permission required':'Sign-in required'}</span>
    <a href="https://buildto-v21-staging.onrender.com/ready" target="_blank" rel="noreferrer" className="mx-auto mt-7 flex w-fit items-center gap-1 text-sm font-semibold text-[#174C86] underline-offset-4 hover:underline">Staging API readiness <ExternalLink size={14}/></a>
  </section>;
}
