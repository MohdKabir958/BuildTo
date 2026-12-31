// Shared admin list-template pattern (pattern borrowed from the
// Release Desk list page, applied to BuildTo's own data): every master
// list is a clean record table with a search / filter / sort toolbar,
// status pills, row actions and pagination, and Add / Edit / Details
// open in a clean popup instead of an overloaded inline form. No
// backend or API shape is defined here — panels keep their own calls.
import {useEffect,useId,useRef,useState} from 'react';
import type {ReactElement,ReactNode} from 'react';
import {ChevronLeft,ChevronRight,Search,X} from 'lucide-react';

/**
 * Small "?" help icon. Hover (desktop), keyboard focus and tap/click
 * (touch) all show the same plain-language explanation. The tooltip is
 * absolutely positioned, so showing it never shifts the layout.
 */
export function HelpTip({label,text,align='left'}:{label:string;text:string;align?:'left'|'right'}){
 const [open,setOpen]=useState(false);
 const id=useId();
 return <span className="group/help relative inline-flex shrink-0 align-middle">
  <button type="button" aria-expanded={open}
   aria-describedby={open?id:undefined}
   className="v21-help-tip inline-flex items-center justify-center rounded-full border border-slate-300 bg-white text-[11px] font-extrabold leading-none text-slate-500 hover:border-[#174C86] hover:text-[#174C86]"
   onClick={e=>{e.preventDefault();e.stopPropagation();setOpen(v=>!v);}}
   onBlur={()=>setOpen(false)}
   onKeyDown={e=>{if(e.key==='Escape')setOpen(false);}}>
   <span aria-hidden="true">?</span><span className="sr-only">Help: {label}</span></button>
  <span id={id} role="tooltip"
   className={'pointer-events-none absolute top-full z-[70] mt-2 w-60 max-w-[80vw] rounded-xl bg-[#173251] px-3 py-2 text-left text-xs font-medium normal-case leading-relaxed tracking-normal text-white shadow-lg transition-opacity '
    +(align==='right'?'right-0':'left-0')+' '
    +(open?'visible opacity-100':'invisible opacity-0 group-hover/help:visible group-hover/help:opacity-100 group-focus-within/help:visible group-focus-within/help:opacity-100')}>
   {text}</span>
 </span>;
}

/**
 * One labelled form field: label text, optional "?" help beside it, the
 * control, and an optional hint under it. The label is linked to the
 * control by id so screen readers and tests see the exact label text.
 */
export function Field({label,help,hint,className='',controlId,children}:
 {label:string;help?:string;hint?:string;className?:string;controlId?:string;children:ReactElement}){
 const id=useId();
 // Only native controls get the generated id; wrapped controls pass
 // their own id through controlId so the label still points at them.
 const native=typeof children.type==='string'
  &&['input','select','textarea'].includes(children.type);
 const control=native&&!children.props.id
  ?<children.type {...children.props} id={controlId??id}/>:children;
 return <div className={'min-w-0 '+className}>
  <span className="flex items-center gap-1.5">
   <label htmlFor={controlId??children.props.id??id} className="text-xs font-bold text-slate-700">{label}</label>
   {help&&<HelpTip label={label} text={help}/>}
  </span>
  {control}
  {hint&&<span className="mt-1 block text-xs font-normal text-slate-500">{hint}</span>}
 </div>;
}

/**
 * Clean Add / Edit / Details popup: title + plain subtitle + optional
 * "?" help in the header, scrollable body, close on backdrop click,
 * the X button or Escape. Closing never saves anything by itself.
 */
export function Modal({title,subtitle,help,onClose,wide=false,children}:
 {title:string;subtitle?:string;help?:string;onClose:()=>void;wide?:boolean;children:ReactNode}){
 const box=useRef<HTMLDivElement>(null);
 // Latest onClose in a ref: focusing must happen once on open, never
 // on re-render, or typing in the popup would lose focus each key.
 const closeRef=useRef(onClose);closeRef.current=onClose;
 useEffect(()=>{
  box.current?.focus();
  const onKey=(e:KeyboardEvent)=>{if(e.key==='Escape')closeRef.current();};
  document.addEventListener('keydown',onKey);
  return ()=>document.removeEventListener('keydown',onKey);
 },[]);
 return <div role="dialog" aria-modal="true" aria-label={title}
  className="fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-slate-900/60 p-3 sm:items-center sm:p-4"
  onMouseDown={e=>{if(e.target===e.currentTarget)onClose();}}>
  <div ref={box} tabIndex={-1}
   className={'my-auto w-full rounded-2xl bg-white shadow-xl outline-none '+(wide?'max-w-4xl':'max-w-2xl')}>
   <div className="sticky top-0 z-10 flex items-start justify-between gap-3 rounded-t-2xl border-b border-slate-100 bg-white px-5 py-4">
    <div className="min-w-0">
     <span className="flex items-center gap-2"><h3 className="text-lg font-extrabold text-[#173251]">{title}</h3>
      {help&&<HelpTip label={title} text={help}/>}</span>
     {subtitle&&<p className="mt-0.5 text-sm text-slate-500">{subtitle}</p>}
    </div>
    <button type="button" aria-label="Close popup" onClick={onClose}
     className="flex h-11 w-11 shrink-0 items-center justify-center rounded-lg border border-slate-200 text-slate-600 hover:bg-slate-50">
     <X size={18}/></button>
   </div>
   <div className="px-5 py-4">{children}</div>
  </div>
 </div>;
}

/** Sticky popup footer: Cancel (quiet) first, Save (primary) last. */
export function ModalFooter({children}:{children:ReactNode}){
 return <div className="sticky bottom-0 -mx-5 -mb-4 mt-5 flex flex-wrap items-center justify-end gap-2 border-t border-slate-100 bg-white px-5 py-3">
  {children}</div>;
}

export function StatusPill({text,tone}:{text:string;tone:'green'|'amber'|'slate'|'rose'}){
 const tones={green:'bg-emerald-50 text-emerald-700 ring-emerald-200',
  amber:'bg-amber-50 text-amber-800 ring-amber-200',
  slate:'bg-slate-100 text-slate-600 ring-slate-200',
  rose:'bg-rose-50 text-rose-700 ring-rose-200'};
 return <span className={'inline-flex items-center whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ring-1 '+tones[tone]}>{text}</span>;
}

/** Empty list state: says what is empty and gives one next action. */
export function EmptyState({title,text,action}:{title:string;text:string;action?:ReactNode}){
 return <div className="rounded-xl border border-dashed border-slate-200 px-4 py-10 text-center">
  <p className="font-bold text-slate-700">{title}</p>
  <p className="mx-auto mt-1 max-w-md text-sm text-slate-500">{text}</p>
  {action&&<div className="mt-4 flex justify-center">{action}</div>}
 </div>;
}

export type SortOption={value:string;label:string};

/**
 * List toolbar: search box, optional filter controls, sort select,
 * record count and the primary Add action — one row above the table.
 */
export function ListToolbar({searchLabel,searchHelp,searchValue,onSearch,placeholder,
 filters,sort,countText,action}:
 {searchLabel:string;searchHelp?:string;searchValue:string;
  onSearch:(value:string)=>void;placeholder?:string;filters?:ReactNode;
  sort?:{label:string;help?:string;value:string;onChange:(value:string)=>void;options:SortOption[]};
  countText:string;action?:ReactNode}){
 const searchId=useId();
 return <div className="flex flex-wrap items-end gap-3">
  <div className="min-w-[200px] flex-1">
   <Field label={searchLabel} help={searchHelp} controlId={searchId}>
    <span className="relative mt-1 block">
     <Search size={16} aria-hidden="true" className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-slate-400"/>
     <input id={searchId} className="v21-input w-full pl-9" value={searchValue} placeholder={placeholder}
      onChange={e=>onSearch(e.target.value)}/>
    </span>
   </Field>
  </div>
  {filters}
  {sort&&<Field label={sort.label} help={sort.help}>
   <select className="v21-input mt-1 w-auto" value={sort.value}
    onChange={e=>sort.onChange(e.target.value)}>
    {sort.options.map(o=><option key={o.value} value={o.value}>{o.label}</option>)}
   </select></Field>}
  {action}
  <p role="status" className="w-full text-xs font-semibold text-slate-500">{countText}</p>
 </div>;
}

/**
 * Client pagination over the already-loaded, filtered rows. Server
 * cursor loading ("Load more") stays with the panel; this only pages
 * what is on screen so long lists stay readable.
 */
export function usePaged<T>(items:T[],resetKey:string,defaultSize=10){
 const [page,setPage]=useState(1);
 const [pageSize,setPageSize]=useState(defaultSize);
 useEffect(()=>{setPage(1);},[resetKey]);
 const pageCount=Math.max(1,Math.ceil(items.length/pageSize));
 const safePage=Math.min(page,pageCount);
 const pageItems=items.slice((safePage-1)*pageSize,safePage*pageSize);
 return {page:safePage,setPage,pageSize,setPageSize,pageCount,pageItems,
  from:items.length?(safePage-1)*pageSize+1:0,
  to:Math.min(items.length,safePage*pageSize),total:items.length};
}

export function PaginationBar({label,paged}:
 {label:string;paged:ReturnType<typeof usePaged<unknown>>}){
 if(paged.total<=10&&paged.pageSize>=paged.total)return null;
 return <div className="flex flex-wrap items-center justify-between gap-3 pt-3">
  <p className="text-xs font-semibold text-slate-500">
   Showing {paged.from}–{paged.to} of {paged.total} {label}</p>
  <div className="flex items-center gap-2">
   <Field label="Rows per page" help="Kitni rows ek page par dikhein. Zyada rows matlab kam page badalna padega.">
    <select className="v21-input mt-1 w-auto" value={paged.pageSize}
     onChange={e=>{paged.setPageSize(Number(e.target.value));paged.setPage(1);}}>
     {[10,20,50].map(n=><option key={n} value={n}>{n}</option>)}
    </select></Field>
   <button type="button" aria-label={'Previous page of '+label} disabled={paged.page<=1}
    className="v21-outline-button disabled:opacity-50"
    onClick={()=>paged.setPage(paged.page-1)}><ChevronLeft size={16}/></button>
   <span className="text-sm font-bold">Page {paged.page} of {paged.pageCount}</span>
   <button type="button" aria-label={'Next page of '+label} disabled={paged.page>=paged.pageCount}
    className="v21-outline-button disabled:opacity-50"
    onClick={()=>paged.setPage(paged.page+1)}><ChevronRight size={16}/></button>
  </div>
 </div>;
}

/**
 * Secondary row actions behind one "More" menu, so a row shows only
 * its main action instead of six or seven buttons.
 */
export function MoreMenu({label,children}:{label:string;children:ReactNode}){
 return <details className="relative inline-block text-left">
  <summary aria-label={'More actions for '+label}
   className="flex min-h-11 cursor-pointer list-none items-center rounded-lg border border-slate-300 px-3 py-2 text-sm font-semibold [&::-webkit-details-marker]:hidden">
   More</summary>
  <div className="absolute right-0 z-40 mt-1 flex w-60 flex-col gap-1 rounded-xl border border-slate-200 bg-white p-2 shadow-lg">
   {children}</div>
 </details>;
}
