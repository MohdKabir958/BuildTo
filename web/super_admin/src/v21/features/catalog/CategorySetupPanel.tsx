import {useCallback,useEffect,useMemo,useState} from 'react';
import type {FormEvent} from 'react';
import {ChevronDown,FolderTree,ImagePlus,Plus,Save} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
type Unit={code:string;name:string};
type Category={id:string;name:string;slug:string;parentId:string|null;active:boolean;displayOrder:number;popularOrder:number|null;imageId:string|null};
type Spec={key:string;label:string;valueType:string;unitLabel:string|null;choices:string[]|null;required:boolean;active:boolean;displayOrder:number};
type Detail=Category&{allowedUnits:{unitCode:string;active:boolean;unit:{name:string;active:boolean}}[];attributeDefinitions:Spec[]};
type Page={items:Category[];nextCursor:string|null};
const route='/api/v2/admin/catalog/categories';
const button='v21-outline-button disabled:opacity-50';
const primary='rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50';
const input='v21-input mt-1 w-full';
const err=(e:unknown)=>e instanceof V21ApiError?e.status===403?'You do not have catalog approval permission.':e.message:'Category request failed. Check the connection and retry.';
const blank=():Spec=>({key:'',label:'',valueType:'TEXT',unitLabel:null,choices:null,required:false,active:true,displayOrder:0});
const fields=['TEXT','DECIMAL','INTEGER','BOOLEAN','CHOICE'];
function descendants(rows:Category[],id:string){
 const excluded=new Set([id]);let changed=true;
 while(changed){changed=false;for(const r of rows)if(r.parentId&&excluded.has(r.parentId)&&!excluded.has(r.id)){excluded.add(r.id);changed=true;}}
 return excluded;
}
function visibleParent(rows:Category[],id:string){const seen=new Set<string>();let current=rows.find(x=>x.id===id);while(current){if(seen.has(current.id)||!current.active)return false;seen.add(current.id);if(!current.parentId)return true;current=rows.find(x=>x.id===current!.parentId);}return false;}
export function CategorySetupPanel({units}:{units:Unit[]}){
 const api=useV21Api();
 const [rows,setRows]=useState<Category[]>([]),[selected,setSelected]=useState(''),[detail,setDetail]=useState<Detail|null>(null);
 const [loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [creating,setCreating]=useState(false),[name,setName]=useState(''),[slug,setSlug]=useState(''),[parent,setParent]=useState(''),[order,setOrder]=useState('0'),[popular,setPopular]=useState('');
 const [allowed,setAllowed]=useState<string[]>([]),[spec,setSpec]=useState<Spec>(blank),[choices,setChoices]=useState(''),[editingKey,setEditingKey]=useState<string|null>(null);
 const [preview,setPreview]=useState<string|null>(null),[file,setFile]=useState<File|null>(null),[confirm,setConfirm]=useState(false);
 const loadTree=useCallback(async(signal?:AbortSignal)=>{
  const all:Category[]=[];let cursor:string|null=null;const seen=new Set<string>();
  do{const r:{data:Page;requestId:string}=await api.get<Page>(route+'?limit=50'+(cursor?'&cursor='+encodeURIComponent(cursor):''),signal);all.push(...r.data.items);cursor=r.data.nextCursor;if(cursor&&seen.has(cursor))throw new Error('Invalid category pagination');if(cursor)seen.add(cursor);if(all.length>10000)throw new Error('Catalog tree too large');}while(cursor);
  if(!signal?.aborted)setRows(all);
 },[api]);
 const loadDetail=useCallback(async(id:string,signal?:AbortSignal)=>{
  const r=await api.get<Detail>(route+'/'+encodeURIComponent(id),signal);if(signal?.aborted)return;
  const d=r.data;setDetail(d);setName(d.name);setSlug(d.slug);setParent(d.parentId??'');setOrder(String(d.displayOrder));setPopular(d.popularOrder==null?'':String(d.popularOrder));
  setAllowed(d.allowedUnits.filter(x=>x.active&&x.unit.active).map(x=>x.unitCode));setSpec(blank());setEditingKey(null);setChoices('');setPreview(null);setFile(null);
  if(d.imageId){const image=await api.get<{dataUrl:string|null}>(route+'/'+encodeURIComponent(id)+'/image',signal);if(!signal?.aborted)setPreview(image.data.dataUrl);}
 },[api]);
 useEffect(()=>{const c=new AbortController();setLoading(true);loadTree(c.signal).catch(e=>{if(!c.signal.aborted)setError(err(e));}).finally(()=>{if(!c.signal.aborted)setLoading(false);});return()=>c.abort();},[loadTree]);
 useEffect(()=>{if(!selected||creating)return;const c=new AbortController();setDetail(null);setError('');setLoading(true);loadDetail(selected,c.signal).catch(e=>{if(!c.signal.aborted)setError(err(e));}).finally(()=>{if(!c.signal.aborted)setLoading(false);});return()=>c.abort();},[selected,creating,loadDetail]);
 const tree=useMemo(()=>{const sorted=[...rows].sort((a,b)=>a.displayOrder-b.displayOrder||a.name.localeCompare(b.name)||a.id.localeCompare(b.id));const result:{row:Category;depth:number}[]=[];const seen=new Set<string>();const children=new Map<string|null,Category[]>();for(const row of sorted){const a=children.get(row.parentId)??[];a.push(row);children.set(row.parentId,a);}function visit(row:Category,depth:number){if(seen.has(row.id))return;seen.add(row.id);result.push({row,depth});for(const c of children.get(row.id)??[])visit(c,depth+1);}for(const root of children.get(null)??[])visit(root,0);for(const r of sorted)visit(r,0);return result;},[rows]);
 const parents=rows.filter(r=>visibleParent(rows,r.id)&&(!selected||creating||!descendants(rows,selected).has(r.id)));
 function start(){setCreating(true);setSelected('');setDetail(null);setName('');setSlug('');setParent('');setOrder('0');setPopular('');setError('');setNotice('');}
 async function run(fn:()=>Promise<unknown>,message:string,id=selected){
  setBusy(true);setError('');setNotice('');try{await fn();await loadTree();if(id)await loadDetail(id);setNotice(message);}catch(e){setError(err(e));}finally{setBusy(false);}
 }
 function save(e:FormEvent){e.preventDefault();if(creating){void run(async()=>{const r=await api.write<Category>('POST',route,{name:name.trim(),slug:slug.trim(),parentId:parent||null,displayOrder:Number(order)});setCreating(false);setSelected(r.data.id);},'Inactive category created. Activate it when ready.','');}
  else void run(()=>api.write('PATCH',route+'/'+selected,{name:name.trim(),...(parent!==(detail?.parentId??'')?{parentId:parent||null}:{}),displayOrder:Number(order),popularOrder:popular===''?null:Number(popular)}),'Category saved.');}
 function specSave(e:FormEvent){e.preventDefault();void run(()=>api.write('PUT',route+'/'+selected+'/specifications/'+encodeURIComponent(spec.key),{label:spec.label,valueType:spec.valueType,unitLabel:spec.unitLabel||null,choices:spec.valueType==='CHOICE'?choices.split('\n').map(x=>x.trim()).filter(Boolean):null,required:spec.required,active:spec.active,displayOrder:spec.displayOrder}),'Specification saved.');}
 function select(row:Category){setCreating(false);setSelected(row.id);setNotice('');setError('');}
 return <div className="min-w-0 w-full space-y-4" aria-label="Category setup">
  <div className="flex flex-wrap items-center justify-between gap-2"><div><h3 className="flex items-center gap-2 text-lg font-bold"><FolderTree size={20}/>Category setup</h3><p className="text-sm text-slate-500">Manage the hierarchy, cover images, selling units and product specification definitions.</p></div><div className="flex min-w-0 flex-wrap gap-2"><button type="button" className={button} disabled={busy||loading} onClick={()=>void run(async()=>{},'Category data reloaded.')}>Reload categories</button><button type="button" className={primary} disabled={busy||loading} onClick={start}><Plus size={16} className="inline mr-1"/>New category</button></div></div>
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
  {notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  {loading&&<p role="status" className="text-sm text-slate-500">Loading category setup…</p>}
  <div className="grid min-w-0 grid-cols-[minmax(0,1fr)] gap-4 lg:grid-cols-[minmax(240px,1fr)_minmax(0,2fr)]">
   <section className="min-w-0 rounded-xl border p-[12px] sm:p-3" aria-label="Category tree"><h4 className="mb-2 font-bold">Category tree <span className="text-xs font-normal text-slate-500">({rows.length})</span></h4>
   {!loading&&!rows.length&&<p className="py-3 text-sm text-slate-500">No categories found. Create a root category.</p>}
   <div className="max-h-[640px] overflow-auto">{tree.map(({row,depth})=><button key={row.id} type="button" disabled={busy||loading} aria-pressed={selected===row.id&&!creating} onClick={()=>select(row)} className={'flex w-full items-center gap-2 rounded-md py-2 pr-2 text-left text-sm '+(selected===row.id&&!creating?'bg-blue-50 text-[#174C86]':'hover:bg-slate-50')} style={{paddingLeft:8+Math.min(depth,8)*12}}><ChevronDown size={13} className="shrink-0"/><span className="min-w-0 flex-1 break-words font-semibold">{row.name}</span><span className="shrink-0 text-xs">{row.active?'Active':'Inactive'}</span></button>)}</div></section>
   <div className="min-w-0 space-y-4">{(creating||detail)&&!loading?<><form onSubmit={save} className="min-w-0 w-full space-y-3 rounded-xl border p-[12px] sm:p-4"><div className="flex flex-wrap justify-between gap-2"><h4 className="font-bold">{creating?'New category':'Category details'}</h4>{detail&&!creating&&<button type="button" disabled={busy} className={button} onClick={()=>setConfirm(true)}>{detail.active?'Archive':'Activate'}</button>}</div>
    <div className="grid min-w-0 grid-cols-[minmax(0,1fr)] gap-3 sm:grid-cols-2"><label className="block min-w-0 text-xs font-bold">Name<input className={input} required maxLength={160} value={name} onChange={e=>setName(e.target.value)}/></label><label className="block min-w-0 text-xs font-bold">Category code (URL slug)<input placeholder="cement-and-concrete" className={input} required disabled={!creating} maxLength={140} pattern="[a-z0-9]+(-[a-z0-9]+)*" value={slug} onChange={e=>setSlug(e.target.value)}/></label>
    <label className="block min-w-0 text-xs font-bold">Parent category<select className={input} value={parent} onChange={e=>setParent(e.target.value)}><option value="">Root category</option>{parents.map(p=><option key={p.id} value={p.id}>{p.name} ({p.slug})</option>)}{parent&&!parents.some(p=>p.id===parent)&&<option value={parent} disabled>Current parent (unavailable)</option>}</select></label><label className="block min-w-0 text-xs font-bold">Display order<input className={input} type="number" min="0" max="1000000" required value={order} onChange={e=>setOrder(e.target.value)}/></label>
    {!creating&&<label className="block min-w-0 text-xs font-bold">Popular order (optional)<input className={input} type="number" min="0" max="1000000" value={popular} onChange={e=>setPopular(e.target.value)}/><span className="font-normal text-slate-500">Blank removes it from Popular categories.</span></label>}</div>
    <button type="submit" disabled={busy} className={primary}><Save size={15} className="mr-1 inline"/>{creating?'Create category':'Save category'}</button></form>
    {detail&&!creating&&<>
     <section className="space-y-3 rounded-xl border p-4"><h4 className="font-bold">Category image</h4>{preview?<img className="h-28 w-40 rounded-lg object-cover" alt={detail.name+' category cover'} src={preview}/>:<p className="text-sm text-slate-500">No approved cover image.</p>}
      <label className="block text-xs font-bold">Choose image<input className="mt-1 block w-full text-sm" type="file" accept="image/jpeg,image/png,image/webp,image/gif,image/bmp,image/avif" onChange={e=>setFile(e.target.files?.[0]??null)}/></label>
      <div className="flex flex-wrap gap-2"><button type="button" disabled={busy||!file} className={primary} onClick={()=>{if(file){if(file.size>8*1024*1024){setError('Choose an image of 8 MB or smaller.');return;}void run(()=>api.write('POST',route+'/'+selected+'/image',file),'Category image saved.');}}}><ImagePlus size={15} className="mr-1 inline"/>Upload image</button>{detail.imageId&&<button type="button" disabled={busy} className={button} onClick={()=>void run(()=>api.write('PATCH',route+'/'+selected,{imageId:null}),'Image detached; history retained.')}>Remove cover</button>}</div></section>
     <section className="space-y-3 rounded-xl border p-4"><h4 className="font-bold">Allowed selling units</h4><p className="text-sm text-slate-500">Select from active master units. Removing a unit archives the rule, not existing listings.</p>
      <div className="grid gap-2 sm:grid-cols-2">{units.map(u=><label key={u.code} className="flex items-center gap-2 text-sm"><input type="checkbox" checked={allowed.includes(u.code)} onChange={e=>setAllowed(v=>e.target.checked?[...v,u.code]:v.filter(x=>x!==u.code))}/>{u.name} ({u.code})</label>)}</div>
      {!units.length&&<p className="text-sm text-slate-500">No active selling units configured.</p>}{detail.allowedUnits.filter(u=>!u.active||!u.unit.active).map(u=><p key={u.unitCode} className="text-xs text-slate-500">{u.unitCode} — {u.active?'Master unit inactive':'Archived rule'}</p>)}
      <button type="button" disabled={busy} className={primary} onClick={()=>void run(()=>api.write('PUT',route+'/'+selected+'/units',{unitCodes:allowed}),'Selling units saved.')}>Save selling units</button></section>
     <section className="space-y-3 rounded-xl border p-4"><h4 className="font-bold">Typed specification definitions</h4><p className="text-sm text-slate-500">Saved specification codes retain their meaning. Archive a definition before creating a replacement with a different format, unit or choices.</p>
      {detail.attributeDefinitions.map(d=><div key={d.key} className="flex flex-wrap items-center gap-2 border-b pb-2 text-sm"><div className="flex-1"><b>{d.label}</b><div className="text-xs text-slate-500">{d.key} · {humanEnumLabel(d.valueType)}{d.unitLabel?' · '+d.unitLabel:''} · {d.active?'Active':'Archived'}{d.required?' · Required':''}</div></div><button type="button" className={button} disabled={busy} onClick={()=>{setSpec({key:d.key,label:d.label,valueType:d.valueType,unitLabel:d.unitLabel,choices:d.choices,required:d.required,active:d.active,displayOrder:d.displayOrder});setEditingKey(d.key);setChoices(d.choices?.join('\n')??'');}}>Edit {d.label}</button></div>)}
      <form onSubmit={specSave} className="grid min-w-0 grid-cols-[minmax(0,1fr)] gap-3 sm:grid-cols-2"><label className="block min-w-0 text-xs font-bold">Specification code (e.g. bag_weight)<input placeholder="bag_weight" required pattern="[a-z][a-z0-9_]{0,39}" maxLength={40} className={input} disabled={editingKey!==null} value={spec.key} onChange={e=>setSpec({...spec,key:e.target.value})}/></label><label className="block min-w-0 text-xs font-bold">Customer-facing specification name<input placeholder="Bag weight" required maxLength={160} className={input} value={spec.label} onChange={e=>setSpec({...spec,label:e.target.value})}/></label>
      <label className="block min-w-0 text-xs font-bold">Value format<select className={input} disabled={editingKey!==null} value={spec.valueType} onChange={e=>setSpec({...spec,valueType:e.target.value,unitLabel:null,choices:null})}>{fields.map(t=><option key={t} value={t}>{humanEnumLabel(t)}</option>)}</select></label>
      <label className="block min-w-0 text-xs font-bold">Specification order<input required type="number" min="0" max="1000000" className={input} value={spec.displayOrder} onChange={e=>setSpec({...spec,displayOrder:Number(e.target.value)})}/></label>
      {['DECIMAL','INTEGER'].includes(spec.valueType)&&<label className="block min-w-0 text-xs font-bold">Measurement unit (e.g. kg)<input placeholder="kg" className={input} disabled={editingKey!==null} maxLength={40} value={spec.unitLabel??''} onChange={e=>setSpec({...spec,unitLabel:e.target.value})}/></label>}
      {spec.valueType==='CHOICE'&&<label className="text-xs font-bold sm:col-span-2">Choices (one per line)<textarea className={input} disabled={editingKey!==null} required value={choices} onChange={e=>setChoices(e.target.value)}/></label>}
      <label className="flex gap-2 text-sm"><input type="checkbox" checked={spec.required} onChange={e=>setSpec({...spec,required:e.target.checked})}/>Required</label><label className="flex gap-2 text-sm"><input type="checkbox" checked={spec.active} onChange={e=>setSpec({...spec,active:e.target.checked})}/>Active definition</label>
      <div className="flex flex-wrap gap-2 sm:col-span-2"><button type="submit" className={primary} disabled={busy}>Save specification</button><button type="button" className={button} disabled={busy} onClick={()=>{setSpec(blank());setEditingKey(null);setChoices('');}}>New definition</button></div></form></section>
     </>}</>:!loading&&<p className="rounded-xl border p-5 text-sm text-slate-500">Select a category to manage its setup.</p>}</div></div>
  {confirm&&detail&&<div role="dialog" aria-modal="true" aria-label="Confirm catalog change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4"><div className="w-full max-w-md rounded-2xl bg-white p-6"><h4 className="font-bold">{detail.active?'Archive':'Activate'} {detail.name}?</h4><p className="my-3 text-sm">Existing links and history are retained. Active dependent products or child categories prevent archiving.</p><div className="flex gap-2"><button type="button" className={primary} onClick={()=>{setConfirm(false);void run(()=>api.write('PATCH',route+'/'+selected,{active:!detail.active}),'Category status updated.');}}>Confirm</button><button type="button" className={button} onClick={()=>setConfirm(false)}>Cancel</button></div></div></div>}
 </div>;
}
