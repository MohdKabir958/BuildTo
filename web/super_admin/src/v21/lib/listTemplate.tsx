// Shared admin list-template pattern (pattern borrowed from the
// Release Desk list page, applied to BuildTo's own data): every master
// list is a clean record table with a search / filter / sort toolbar,
// status pills, row actions and pagination, and Add / Edit / Details
// open in a clean popup instead of an overloaded inline form. No
// backend or API shape is defined here — panels keep their own calls.
import {useCallback,useEffect,useId,useLayoutEffect,useRef,useState} from 'react';
import {createPortal} from 'react-dom';
import type {ReactElement,ReactNode} from 'react';
import {ChevronLeft,ChevronRight,Search,X} from 'lucide-react';

/**
 * Small "?" help icon. Hover (desktop), keyboard focus and tap/click
 * (touch) all show the same plain-language explanation. The tooltip is
 * portalled to <body> and fixed-positioned, clamped inside the
 * viewport (flipped above the icon near the bottom edge), so it is
 * never clipped by a popup/table overflow and never shifts layout.
 * Escape closes only the tooltip — it must not also close a popup.
 */
export function HelpTip({label,text,align='left'}:{label:string;text:string;align?:'left'|'right'}){
 const [open,setOpen]=useState(false);
 const [pos,setPos]=useState<{left:number;top:number;width:number}|null>(null);
 const btn=useRef<HTMLButtonElement>(null);
 const tip=useRef<HTMLSpanElement>(null);
 const openAtPointerDown=useRef(false);
 const id=useId();
 const place=useCallback(()=>{
  const r=btn.current?.getBoundingClientRect();if(!r)return;
  const width=Math.min(240,Math.max(160,window.innerWidth-16));
  const wanted=align==='right'?r.right-width:r.left;
  const left=Math.min(Math.max(8,wanted),Math.max(8,window.innerWidth-width-8));
  setPos({left,top:r.bottom+8,width});
 },[align]);
 const show=useCallback(()=>{place();setOpen(true);},[place]);
 // After it renders, flip above the icon / clamp if it would run off
 // the bottom of the screen.
 useEffect(()=>{
  if(!open||!pos||!tip.current||!btn.current)return;
  const h=tip.current.getBoundingClientRect().height;
  const r=btn.current.getBoundingClientRect();
  if(pos.top+h>window.innerHeight-8){
   const top=Math.max(8,r.top-h-8);
   if(top!==pos.top)setPos({...pos,top});
  }
 },[open,pos]);
 useEffect(()=>{
  if(!open)return;
  const again=()=>place();
  window.addEventListener('resize',again);
  window.addEventListener('scroll',again,true);
  return ()=>{window.removeEventListener('resize',again);
   window.removeEventListener('scroll',again,true);};
 },[open,place]);
 return <span className="relative inline-flex shrink-0 align-middle"
  onMouseEnter={show} onMouseLeave={()=>setOpen(false)}>
  <button ref={btn} type="button" aria-expanded={open}
   aria-describedby={open?id:undefined}
   className="v21-help-tip inline-flex items-center justify-center rounded-full border border-slate-300 bg-white text-[11px] font-extrabold leading-none text-slate-500 hover:border-[#174C86] hover:text-[#174C86]"
   onMouseDown={()=>{openAtPointerDown.current=open;}}
   onClick={e=>{e.preventDefault();e.stopPropagation();
    // Focus fires before click and already opened it; only a click
    // that started while open toggles it closed.
    if(e.detail===0){if(open)setOpen(false);else show();}
    else if(openAtPointerDown.current)setOpen(false);else show();
    openAtPointerDown.current=false;}}
   onFocus={show}
   onBlur={()=>setOpen(false)}
   onKeyDown={e=>{if(e.key==='Escape'&&open){
    e.preventDefault();e.stopPropagation();setOpen(false);}}}>
   <span aria-hidden="true">?</span><span className="sr-only">Help: {label}</span></button>
  {createPortal(<span ref={tip} id={id} role="tooltip"
   style={pos?{left:pos.left,top:pos.top,width:pos.width}:undefined}
   className={'pointer-events-none fixed z-[90] rounded-xl bg-[#173251] px-3 py-2 text-left text-xs font-medium normal-case leading-relaxed tracking-normal text-white shadow-lg transition-opacity '
    +(open&&pos?'visible opacity-100':'invisible opacity-0')}>
   {text}</span>,document.body)}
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
 * True when an ancestor hides this element: the catalog keeps visited
 * tabs mounted under a `hidden` wrapper so unsaved typing survives a
 * step switch, and anything inside such a wrapper is off screen even
 * though it is still mounted. Checked live (not cached) so a tab
 * switch is honoured by the very next key press.
 */
function ancestorHidden(el:Element|null):boolean{
 let node=el?.parentElement??null;
 while(node){
  if(node.hasAttribute('hidden')
   ||node.getAttribute('aria-hidden')==='true')return true;
  const style=getComputedStyle(node);
  if(style.display==='none'||style.visibility==='hidden')return true;
  node=node.parentElement;
 }
 return false;
}

// Every mounted Modal registers here in mount order. Only the topmost
// *visible* one may answer Escape / Tab or take focus: a confirm
// dialog over a form popup closes alone, and a popup left open in a
// hidden catalog tab never fights the visible tab's popup.
type ModalEntry={hidden:()=>boolean};
const modalStack:ModalEntry[]=[];
function isTopVisibleModal(entry:ModalEntry){
 for(let i=modalStack.length-1;i>=0;i--)
  if(!modalStack[i].hidden())return modalStack[i]===entry;
 return false;
}

/**
 * Clean Add / Edit / Details popup: title + plain subtitle + optional
 * "?" help in the header, scrollable body, close on backdrop click,
 * the X button or Escape. Closing never saves anything by itself.
 *
 * A popup mounted inside a hidden ancestor (a visited-but-inactive
 * catalog tab) is inert: it does not take focus, does not answer
 * Escape or Tab, and stays mounted so its draft survives. Switching
 * back to its tab makes it the live popup again and refocuses it.
 */
export function Modal({title,subtitle,help,onClose,wide=false,narrow=false,children}:
 {title:string;subtitle?:string;help?:string;onClose:()=>void;wide?:boolean;narrow?:boolean;children:ReactNode}){
 const root=useRef<HTMLDivElement>(null);
 const box=useRef<HTMLDivElement>(null);
 const [hidden,setHidden]=useState(false);
 const hiddenRef=useRef(false);
 // Latest onClose in a ref: focusing must happen once on open, never
 // on re-render, or typing in the popup would lose focus each key.
 const closeRef=useRef(onClose);closeRef.current=onClose;
 const entryRef=useRef<ModalEntry|null>(null);
 if(!entryRef.current)entryRef.current={hidden:()=>ancestorHidden(root.current)};
 // Sync inert/aria-hidden + focus with the ancestor's visibility.
 // Runs on mount, on every render (a tab switch re-renders this
 // popup) and from a MutationObserver (a hidden toggle that does
 // not re-render it), so no path leaves a hidden popup live.
 const syncVisibility=useCallback((initial=false)=>{
  const entry=entryRef.current!;
  const nowHidden=ancestorHidden(root.current);
  if(nowHidden===hiddenRef.current&&!initial)return;
  hiddenRef.current=nowHidden;
  setHidden(nowHidden);
  if(nowHidden){
   // Focus must not stay inside an off-screen popup.
   const active=document.activeElement;
   if(active instanceof HTMLElement&&box.current?.contains(active))
    active.blur();
  }else if(isTopVisibleModal(entry)){
   box.current?.focus();
  }
 },[]);
 useLayoutEffect(()=>{syncVisibility();});
 useLayoutEffect(()=>{
  if(root.current)
   (root.current as HTMLElement&{inert:boolean}).inert=hidden;
 },[hidden]);
 useEffect(()=>{
  const entry=entryRef.current!;
  modalStack.push(entry);
  const before=document.activeElement instanceof HTMLElement
   ?document.activeElement:null;
  syncVisibility(true);
  const observer=new MutationObserver(()=>syncVisibility());
  let node=root.current?.parentElement??null;
  while(node){
   observer.observe(node,{attributes:true,
    attributeFilter:['hidden','class','style','aria-hidden']});
   node=node.parentElement;
  }
  const onKey=(e:KeyboardEvent)=>{
   // Hidden-tab popups and popups under a visible confirm dialog
   // never answer keys; the topmost visible popup alone does.
   if(ancestorHidden(root.current)||!isTopVisibleModal(entry))return;
   // A HelpTip / More menu that handled Escape stops it reaching here;
   // defaultPrevented is the second guard so one Escape closes one layer.
   if(e.key==='Escape'&&!e.defaultPrevented){closeRef.current();return;}
   if(e.key!=='Tab'||!box.current)return;
   // Focus trap: Tab cycles inside the popup, never into the page
   // behind it — including when focus somehow sits outside it.
   const items=[...box.current.querySelectorAll<HTMLElement>(
    'button:not([disabled]),input:not([disabled]),select:not([disabled]),'
    +'textarea:not([disabled]),a[href],[tabindex]:not([tabindex="-1"])')]
    .filter(el=>!el.closest('[hidden]')
     &&getComputedStyle(el).display!=='none'
     &&getComputedStyle(el).visibility!=='hidden');
   if(!items.length){e.preventDefault();box.current.focus();return;}
   const first=items[0],last=items[items.length-1];
   const active=document.activeElement;
   if(!box.current.contains(active)){
    e.preventDefault();(e.shiftKey?last:first).focus();
   }else if(e.shiftKey&&(active===first||active===box.current)){
    e.preventDefault();last.focus();
   }else if(!e.shiftKey&&active===last){
    e.preventDefault();first.focus();
   }
  };
  document.addEventListener('keydown',onKey);
  return ()=>{
   document.removeEventListener('keydown',onKey);
   observer.disconnect();
   const at=modalStack.indexOf(entry);
   if(at>=0)modalStack.splice(at,1);
   // Restore focus only when this popup held it and the element to
   // return to is still on screen. A hidden popup unmounting, or a
   // popup closing while focus already moved elsewhere, must never
   // steal focus from the visible tab.
   const active=document.activeElement;
   const heldFocus=!active||active===document.body
    ||!!box.current?.contains(active);
   if(heldFocus&&before?.isConnected&&!ancestorHidden(before)
    &&!before.hasAttribute('hidden'))before.focus();
  };
 },[syncVisibility]);
 return <div ref={root} role="dialog" aria-modal="true" aria-label={title}
  aria-hidden={hidden||undefined}
  className="fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-slate-900/60 p-3 sm:items-center sm:p-4"
  onMouseDown={e=>{if(e.target===e.currentTarget&&!ancestorHidden(root.current))onClose();}}>
  <div ref={box} tabIndex={-1}
   className={'my-auto w-full rounded-2xl bg-white shadow-xl outline-none '+(wide?'max-w-4xl':narrow?'max-w-md':'max-w-2xl')}>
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
 * its main action instead of six or seven buttons. The menu is
 * portalled to <body> and fixed-positioned, clamped inside the
 * viewport, so a card/table with overflow-hidden can never clip it.
 * Escape / outside click / scroll close it; choosing an item closes
 * it after that item's own action runs.
 */
export function MoreMenu({label,children}:{label:string;children:ReactNode}){
 const [open,setOpen]=useState(false);
 const [pos,setPos]=useState<{left:number;top:number}|null>(null);
 const btn=useRef<HTMLButtonElement>(null);
 const menu=useRef<HTMLDivElement>(null);
 const width=240;
 const place=useCallback(()=>{
  const r=btn.current?.getBoundingClientRect();if(!r)return;
  const left=Math.min(Math.max(8,r.right-width),
   Math.max(8,window.innerWidth-width-8));
  setPos({left,top:r.bottom+4});
 },[]);
 const close=useCallback((refocus=false)=>{
  setOpen(false);if(refocus)btn.current?.focus();
 },[]);
 useEffect(()=>{
  if(!open||!pos||!menu.current||!btn.current)return;
  const h=menu.current.getBoundingClientRect().height;
  const r=btn.current.getBoundingClientRect();
  if(pos.top+h>window.innerHeight-8){
   const top=Math.max(8,r.top-h-4);
   if(top!==pos.top)setPos({...pos,top});
  }
 },[open,pos]);
 useEffect(()=>{
  if(!open)return;
  // The menu is portalled to <body>, so a tab switch hiding its
  // button would otherwise leave it floating over the visible tab
  // and answering Escape first. Close it as soon as that happens.
  if(ancestorHidden(btn.current)){close();return;}
  menu.current?.querySelector<HTMLElement>('button:not([disabled])')?.focus();
  const observer=new MutationObserver(()=>{
   if(ancestorHidden(btn.current))close();});
  let node=btn.current?.parentElement??null;
  while(node){
   observer.observe(node,{attributes:true,
    attributeFilter:['hidden','class','style','aria-hidden']});
   node=node.parentElement;
  }
  const onDown=(e:MouseEvent)=>{
   if(menu.current?.contains(e.target as Node)
    ||btn.current?.contains(e.target as Node))return;
   close();
  };
  const onKey=(e:KeyboardEvent)=>{
   if(e.key!=='Escape')return;
   if(ancestorHidden(btn.current)){close();return;}
   e.preventDefault();e.stopPropagation();close(true);
  };
  const onScroll=(e:Event)=>{
   if(menu.current?.contains(e.target as Node))return;
   close();
  };
  document.addEventListener('mousedown',onDown);
  document.addEventListener('keydown',onKey,true);
  const onResize=()=>close();
  window.addEventListener('resize',onResize);
  window.addEventListener('scroll',onScroll,true);
  return ()=>{observer.disconnect();
   document.removeEventListener('mousedown',onDown);
   document.removeEventListener('keydown',onKey,true);
   window.removeEventListener('resize',onResize);
   window.removeEventListener('scroll',onScroll,true);};
 },[open,close]);
 return <>
  <button ref={btn} type="button" aria-haspopup="true" aria-expanded={open}
   aria-label={'More actions for '+label}
   className="flex min-h-11 items-center rounded-lg border border-slate-300 px-3 py-2 text-sm font-semibold"
   onClick={()=>{if(open)close();else{place();setOpen(true);}}}>
   More</button>
  {open&&pos&&createPortal(
   <div ref={menu} role="menu" aria-label={'More actions for '+label}
    style={{left:pos.left,top:pos.top,width}}
    className="fixed z-[90] flex max-h-[calc(100vh-16px)] flex-col gap-1 overflow-y-auto rounded-xl border border-slate-200 bg-white p-2 shadow-lg"
    onClick={()=>close()}>
    {children}</div>,document.body)}
 </>;
}
