import {useCallback,useEffect,useMemo,useRef,useState} from 'react';
import type {FormEvent} from 'react';
import {FolderTree,ImagePlus,Plus,Save} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
import {EmptyState,Field,HelpTip,ListToolbar,Modal,PaginationBar,StatusPill,usePaged} from '../../lib/listTemplate';
type Unit={code:string;name:string};
type Category={id:string;name:string;slug:string;parentId:string|null;active:boolean;displayOrder:number;popularOrder:number|null;imageId:string|null};
type Spec={key:string;label:string;valueType:string;unitLabel:string|null;choices:string[]|null;required:boolean;active:boolean;displayOrder:number};
type Detail=Category&{allowedUnits:{unitCode:string;active:boolean;unit:{name:string;active:boolean}}[];attributeDefinitions:Spec[]};
type Page={items:Category[];nextCursor:string|null;hasMore?:boolean;truncated?:boolean};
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
 const [creating,setCreating]=useState(false),[slugTouched,setSlugTouched]=useState(false),[name,setName]=useState(''),[slug,setSlug]=useState(''),[parent,setParent]=useState(''),[order,setOrder]=useState('0'),[popular,setPopular]=useState('');
 const [allowed,setAllowed]=useState<string[]>([]),[spec,setSpec]=useState<Spec>(blank),[choices,setChoices]=useState(''),[editingKey,setEditingKey]=useState<string|null>(null);
 const [preview,setPreview]=useState<string|null>(null),[file,setFile]=useState<File|null>(null),[confirm,setConfirm]=useState(false);
 const [formOpen,setFormOpen]=useState(false);
 // Unsaved-work guard: a snapshot of the form as last loaded/saved.
 // Loading another category, starting a new one or reloading must
 // never silently replace typing — the admin confirms discarding,
 // or the draft stays exactly as it is.
 type FormSnap={name:string;slug:string;parent:string;order:string;
  popular:string;allowed:string[];spec:Spec;choices:string;hasFile:boolean};
 const snapRef=useRef<FormSnap|null>(null);
 const formRef=useRef<FormSnap>({name:'',slug:'',parent:'',order:'0',
  popular:'',allowed:[],spec:blank(),choices:'',hasFile:false});
 formRef.current={name,slug,parent,order,popular,
  allowed:[...allowed].sort(),spec,choices,hasFile:!!file};
 const formDirty=!!snapRef.current
  &&JSON.stringify(formRef.current)!==JSON.stringify(snapRef.current);
 const confirmDiscard=(what:string)=>!formDirty||window.confirm(
  'You have unsaved category changes. '+what
  +' will discard them. Discard and continue?');
 const loadTree=useCallback(async(signal?:AbortSignal)=>{
  const all:Category[]=[];let cursor:string|null=null;const seen=new Set<string>();
  do{const r:{data:Page;requestId:string}=await api.get<Page>(route+'?limit=50'+(cursor?'&cursor='+encodeURIComponent(cursor):''),signal);if(!Array.isArray(r.data.items))throw new Error('Invalid category page');all.push(...r.data.items);cursor=r.data.nextCursor;if((r.data.truncated||r.data.hasMore)&&!cursor)throw new Error('Category list is truncated and cannot be paged further');if(cursor&&seen.has(cursor))throw new Error('Invalid category pagination');if(cursor)seen.add(cursor);if(all.length>10000)throw new Error('Catalog tree too large');}while(cursor);
  if(!signal?.aborted)setRows(all);
 },[api]);
 const loadDetail=useCallback(async(id:string,signal?:AbortSignal,preserve=false,savedSection?:'basic'|'units'|'spec'|'image')=>{
  const r=await api.get<Detail>(route+'/'+encodeURIComponent(id),signal);if(signal?.aborted)return;
  const d=r.data;setDetail(d);
  const serverAllowed=d.allowedUnits.filter(x=>x.active&&x.unit.active).map(x=>x.unitCode);
  // Baseline always moves to the server truth. With preserve (after
  // saving one section), fields the admin has typed in other
  // sections stay untouched and simply remain "unsaved" against the
  // new baseline — a section save never wipes another section.
  const keep=preserve&&!!snapRef.current
   &&JSON.stringify(formRef.current)!==JSON.stringify(snapRef.current);
  snapRef.current={name:d.name,slug:d.slug,parent:d.parentId??'',
   order:String(d.displayOrder),
   popular:d.popularOrder==null?'':String(d.popularOrder),
   allowed:[...serverAllowed].sort(),spec:blank(),choices:'',hasFile:false};
  // The section just saved is clean against what was typed; other
  // sections keep their unsaved state against the new baseline.
  if(keep&&savedSection==='spec'){
   snapRef.current.spec=formRef.current.spec;
   snapRef.current.choices=formRef.current.choices;
  }
  if(keep&&savedSection==='image')setFile(null);
  if(!keep){
   setName(d.name);setSlug(d.slug);setParent(d.parentId??'');
   setOrder(String(d.displayOrder));
   setPopular(d.popularOrder==null?'':String(d.popularOrder));
   setAllowed(serverAllowed);setSpec(blank());setEditingKey(null);
   setChoices('');setPreview(null);setFile(null);
  }
  if(d.imageId&&(!formRef.current.hasFile||savedSection==='image')){
   const image=await api.get<{dataUrl:string|null}>(route+'/'+encodeURIComponent(id)+'/image',signal);
   if(!signal?.aborted)setPreview(image.data.dataUrl);}
 },[api]);
 useEffect(()=>{const c=new AbortController();setLoading(true);loadTree(c.signal).catch(e=>{if(!c.signal.aborted)setError(err(e));}).finally(()=>{if(!c.signal.aborted)setLoading(false);});return()=>c.abort();},[loadTree]);
 useEffect(()=>{if(!selected||creating)return;const c=new AbortController();setDetail(null);setError('');setLoading(true);loadDetail(selected,c.signal).catch(e=>{if(!c.signal.aborted)setError(err(e));}).finally(()=>{if(!c.signal.aborted)setLoading(false);});return()=>c.abort();},[selected,creating,loadDetail]);
 const tree=useMemo(()=>{const sorted=[...rows].sort((a,b)=>a.displayOrder-b.displayOrder||a.name.localeCompare(b.name)||a.id.localeCompare(b.id));const result:{row:Category;depth:number}[]=[];const seen=new Set<string>();const children=new Map<string|null,Category[]>();for(const row of sorted){const a=children.get(row.parentId)??[];a.push(row);children.set(row.parentId,a);}function visit(row:Category,depth:number){if(seen.has(row.id))return;seen.add(row.id);result.push({row,depth});for(const c of children.get(row.id)??[])visit(c,depth+1);}for(const root of children.get(null)??[])visit(root,0);for(const r of sorted)visit(r,0);return result;},[rows]);
 const parents=rows.filter(r=>visibleParent(rows,r.id)&&(!selected||creating||!descendants(rows,selected).has(r.id)));
 function start(){
  if(creating&&formDirty){setFormOpen(true);return;}
  if(!confirmDiscard('Starting a new category'))return;
  snapRef.current={name:'',slug:'',parent:'',order:'0',popular:'',
   allowed:[],spec:blank(),choices:'',hasFile:false};
  setFormOpen(true);setCreating(true);setSlugTouched(false);setSelected('');
  setDetail(null);setName('');setSlug('');setParent('');setOrder('0');
  setPopular('');setAllowed([]);setSpec(blank());setEditingKey(null);
  setChoices('');setPreview(null);setFile(null);setError('');setNotice('');
 }
 async function run(fn:()=>Promise<unknown>,message:string,id=selected,preserve=true,savedSection?:'basic'|'units'|'spec'|'image'){
  setBusy(true);setError('');setNotice('');
  try{await fn();await loadTree();
   if(id)await loadDetail(id,undefined,preserve,savedSection);
   setNotice(message);}catch(e){setError(err(e));}finally{setBusy(false);}
 }
 function save(e:FormEvent){e.preventDefault();if(creating){void run(async()=>{const r=await api.write<Category>('POST',route,{name:name.trim(),slug:slug.trim(),parentId:parent||null,displayOrder:Number(order)});setCreating(false);setSelected(r.data.id);},'Inactive category created. Activate it when ready.','');}
  else void run(()=>api.write('PATCH',route+'/'+selected,{name:name.trim(),...(parent!==(detail?.parentId??'')?{parentId:parent||null}:{}),displayOrder:Number(order),popularOrder:popular===''?null:Number(popular)}),'Category saved.',selected,true,'basic');}
 function specSave(e:FormEvent){e.preventDefault();void run(()=>api.write('PUT',route+'/'+selected+'/specifications/'+encodeURIComponent(spec.key),{label:spec.label,valueType:spec.valueType,unitLabel:spec.unitLabel||null,choices:spec.valueType==='CHOICE'?choices.split('\n').map(x=>x.trim()).filter(Boolean):null,required:spec.required,active:spec.active,displayOrder:spec.displayOrder}),'Specification saved.',selected,true,'spec');}
 function select(row:Category){
  if(!creating&&selected===row.id&&detail){setFormOpen(true);return;}
  if(!confirmDiscard('Opening another category'))return;
  setFormOpen(true);
  setCreating(false);setSelected(row.id);setNotice('');setError('');
 }
 // --- List-template view: toolbar + record table (hierarchy shown by
 // indent + parent column); Add/Edit in a popup with grouped sections.
 const [search,setSearch]=useState(''),[statusFilter,setStatusFilter]=useState('all');
 const [levelFilter,setLevelFilter]=useState('all'),[sort,setSort]=useState('tree');
 const parentName=(row:Category)=>row.parentId?rows.find(r=>r.id===row.parentId)?.name??'—':'Root';
 const visibleTree=tree
  .filter(({row})=>(row.name+' '+row.slug+' '+parentName(row)).toLowerCase().includes(search.trim().toLowerCase()))
  .filter(({row})=>statusFilter==='all'||(statusFilter==='active')===row.active)
  .filter(({row})=>levelFilter==='all'||(levelFilter==='root')===(row.parentId===null));
 const sortedTree=sort==='tree'?visibleTree:[...visibleTree].sort((a,b)=>
  sort==='name-desc'?b.row.name.localeCompare(a.row.name)
  :sort==='order'?a.row.displayOrder-b.row.displayOrder||a.row.name.localeCompare(b.row.name)
  :a.row.name.localeCompare(b.row.name));
 const paged=usePaged(sortedTree,search+statusFilter+levelFilter+sort,20);
 const alerts=<>
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
  {notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}</>;
 const sectionTitle=(text:string,help:string)=>
  <span className="flex items-center gap-2"><h4 className="font-bold text-[#173251]">{text}</h4>
   <HelpTip label={text} text={help}/></span>;
 return <div className="min-w-0 w-full space-y-4" aria-label="Category setup">
  <div className="flex flex-wrap items-center justify-between gap-2"><div>
   <span className="flex items-center gap-2"><h3 className="flex items-center gap-2 text-lg font-bold"><FolderTree size={20}/>Category setup</h3>
    <HelpTip label="Category setup" text="Category matlab material ka group — jaise Cement, uske andar OPC aur PPC. Yahan category ka naam, photo, selling unit aur specification set hote hain."/></span>
   <p className="text-sm text-slate-500">Manage the hierarchy, cover images, selling units and product specification definitions.</p></div>
   <div className="flex min-w-0 flex-wrap gap-2">
    <button type="button" className={button} disabled={busy||loading} onClick={()=>{if(confirmDiscard('Reloading'))
     void run(async()=>{},'Category data reloaded.',selected,false);}}>Reload categories</button>
    {(creating||detail)&&!formOpen&&<button type="button" className={button} disabled={busy} onClick={()=>setFormOpen(true)}>Resume category form</button>}
    <button type="button" className={primary} disabled={busy||loading} onClick={start}><Plus size={16} className="inline mr-1"/>New category</button>
   </div></div>
  {!formOpen&&alerts}
  {loading&&!formOpen&&<p role="status" className="text-sm text-slate-500">Loading category setup…</p>}
  <ListToolbar searchLabel="Search categories" searchHelp="Category naam, code ya parent naam likho, list turant chhanti jayegi."
   searchValue={search} onSearch={setSearch} placeholder="e.g. Cement"
   filters={<>
    <Field label="Category status" help="Active category customer ko dikhti hai. Inactive chhupi rehti hai.">
     <select className="v21-input mt-1 w-auto" value={statusFilter} onChange={e=>setStatusFilter(e.target.value)}>
      <option value="all">All statuses</option><option value="active">Active</option><option value="inactive">Inactive</option></select></Field>
    <Field label="Category level" help="Root matlab sabse upar wali category. Child matlab kisi category ke andar wali.">
     <select className="v21-input mt-1 w-auto" value={levelFilter} onChange={e=>setLevelFilter(e.target.value)}>
      <option value="all">All levels</option><option value="root">Root only</option><option value="child">Child only</option></select></Field>
   </>}
   sort={{label:'Sort categories',help:'Hierarchy matlab parent ke neeche uske child. Naam ya display order se bhi sort kar sakte ho.',value:sort,onChange:setSort,
    options:[{value:'tree',label:'Hierarchy'},{value:'name-asc',label:'Name A–Z'},{value:'name-desc',label:'Name Z–A'},{value:'order',label:'Display order'}]}}
   countText={sortedTree.length+' of '+rows.length+' categories shown'}/>
  {sortedTree.length?<div className="overflow-x-auto"><table className="w-full min-w-[640px] text-left text-sm">
   <thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Category</th><th>Parent</th><th>Display order</th><th>Status</th><th className="text-right">Actions</th></tr></thead>
   <tbody>{paged.pageItems.map(({row,depth})=><tr key={row.id} className="border-b border-slate-100">
    <td className="py-3" style={{paddingLeft:sort==='tree'?Math.min(depth,8)*18:0}}>
     <span className="font-semibold">{sort==='tree'&&depth>0?'↳ ':''}{row.name}</span>
     <span className="block text-xs text-slate-500">{row.slug}</span></td>
    <td>{parentName(row)}</td><td>{row.displayOrder}</td>
    <td><StatusPill text={row.active?'Active':'Inactive'} tone={row.active?'green':'slate'}/></td>
    <td className="text-right"><button type="button" disabled={busy||loading} aria-label={'Edit '+row.name}
     className="rounded-lg border px-3 py-2 text-xs font-semibold disabled:opacity-50"
     onClick={()=>select(row)}>Edit</button></td></tr>)}</tbody></table></div>
   :!loading&&<EmptyState title={rows.length?'No category matches':'No categories yet'}
     text={rows.length?'Search ya filter badal kar dekho.':'Pehli root category banao — upar “New category” dabao.'}/>}
  <PaginationBar label="categories" paged={paged}/>
  {formOpen&&(creating||detail||loading)&&<Modal wide
   title={creating?'New category':detail?'Edit category: '+detail.name:'Category'}
   subtitle="Har section ka apna Save button hai — jo badlo, usi section ka Save dabao."
   help="Category ke andar product rehte hain. Category active hogi tabhi uske product publish ho sakte hain."
   onClose={()=>{if(!busy)setFormOpen(false);}}>
   <div className="space-y-5">{alerts}
    {loading&&!detail&&!creating?<p role="status" className="text-sm text-slate-500">Loading category setup…</p>:<>
    <form onSubmit={save} className="space-y-3">
     <div className="flex flex-wrap items-center justify-between gap-2">
      {sectionTitle('Basic details','Category ka naam, code, parent aur order. Code banne ke baad badla nahi ja sakta.')}
      {detail&&!creating&&<span className="flex items-center gap-2">
       <StatusPill text={detail.active?'Active':'Inactive'} tone={detail.active?'green':'slate'}/>
       <button type="button" disabled={busy} className={button} onClick={()=>setConfirm(true)}>{detail.active?'Archive':'Activate'}</button></span>}
     </div>
     <div className="grid min-w-0 grid-cols-[minmax(0,1fr)] gap-3 sm:grid-cols-2">
      <Field label="Name" help="Category ka saaf naam — jaise Cement. Customer yahi dekhega.">
       <input className={input} required maxLength={160} value={name} onChange={e=>{setName(e.target.value);if(creating&&!slugTouched)setSlug(e.target.value.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,''));}}/></Field>
      <Field label="Category code (URL slug, auto-filled)" help="Chhota code jo link me use hota hai. Naam se apne aap banta hai. Banne ke baad badla nahi ja sakta.">
       <input placeholder="cement-and-concrete" className={input} required disabled={!creating} maxLength={140} pattern="[a-z0-9]+(-[a-z0-9]+)*" value={slug} onChange={e=>{setSlugTouched(true);setSlug(e.target.value);}}/></Field>
      <Field label="Parent category" help="Ye category kisi badi category ke andar hai to woh chuno. Sabse upar wali hai to Root category rakho.">
       <select className={input} value={parent} onChange={e=>setParent(e.target.value)}><option value="">Root category</option>{parents.map(p=><option key={p.id} value={p.id}>{p.name} ({p.slug})</option>)}{parent&&!parents.some(p=>p.id===parent)&&<option value={parent} disabled>Current parent (unavailable)</option>}</select></Field>
      <Field label="Display order" help="List me pehle kaun dikhe. Chhota number matlab pehle. Jaise 1, 2, 3.">
       <input className={input} type="number" min="0" max="1000000" required value={order} onChange={e=>setOrder(e.target.value)}/></Field>
      {!creating&&<Field label="Popular order (optional)" help="Popular categories wali list me number. Khaali chhodo to ye category Popular me nahi dikhegi."
        hint="Blank removes it from Popular categories.">
       <input className={input} type="number" min="0" max="1000000" value={popular} onChange={e=>setPopular(e.target.value)}/></Field>}
     </div>
     <div className="flex flex-wrap gap-2">
      <button type="submit" disabled={busy} className={primary} aria-busy={busy}><Save size={15} className="mr-1 inline"/>{busy?'Saving…':creating?'Create category':'Save category'}</button>
      <button type="button" disabled={busy} className={button} onClick={()=>setFormOpen(false)}>Cancel</button>
      <span className="self-center text-xs text-slate-500">Cancel se likha hua nahi udta — “Resume category form” se wapas khul jayega.</span>
     </div>
    </form>
    {detail&&!creating&&<>
     <section className="space-y-3 border-t border-slate-100 pt-4">
      {sectionTitle('Category image','Category ki cover photo jo customer ko list me dikhti hai.')}
      {preview?<img className="h-28 w-40 rounded-lg object-cover" alt={detail.name+' category cover'} src={preview}/>:<p className="text-sm text-slate-500">No approved cover image.</p>}
      <Field label="Choose image" help="Phone ya computer se photo chuno. 8 MB se chhoti photo chalegi.">
       <input className="mt-1 block w-full text-sm" type="file" accept="image/jpeg,image/png,image/webp,image/gif,image/bmp,image/heic,image/heif,image/avif" onChange={e=>{const f=e.target.files?.[0]??null;if(f&&(!f.size||f.size>8*1024*1024)){setFile(null);setError('Choose an image of 8 MB or smaller.');}else setFile(f);}}/></Field>
      <div className="flex flex-wrap gap-2">
       <button type="button" disabled={busy||!file} className={primary} onClick={()=>{if(file){if(file.size>8*1024*1024){setError('Choose an image of 8 MB or smaller.');return;}void run(()=>api.write('POST',route+'/'+selected+'/image',file),'Category image saved.',selected,true,'image');}}}><ImagePlus size={15} className="mr-1 inline"/>Upload image</button>
       {detail.imageId&&<button type="button" disabled={busy} className={button} onClick={()=>void run(()=>api.write('PATCH',route+'/'+selected,{imageId:null}),'Image detached; history retained.')}>Remove cover</button>}
      </div>
     </section>
     <section className="space-y-3 border-t border-slate-100 pt-4">
      {sectionTitle('Allowed selling units','Is category ke product kin unit me bik sakte hain — jaise Bag, Kg, Piece. Jo unit chahiye us par tick karo, phir Save dabao.')}
      <p className="text-sm text-slate-500">Select from active master units. Removing a unit archives the rule, not existing listings.</p>
      <div className="grid gap-2 sm:grid-cols-2">{units.map(u=><label key={u.code} className="flex min-h-11 items-center gap-2 text-sm"><input type="checkbox" checked={allowed.includes(u.code)} onChange={e=>setAllowed(v=>e.target.checked?[...v,u.code]:v.filter(x=>x!==u.code))}/>{u.name} ({u.code})</label>)}</div>
      {!units.length&&<p className="text-sm text-slate-500">No active selling units configured.</p>}
      {detail.allowedUnits.filter(u=>!u.active||!u.unit.active).map(u=><p key={u.unitCode} className="text-xs text-slate-500">{u.unitCode} — {u.active?'Master unit inactive':'Archived rule'}</p>)}
      <button type="button" disabled={busy} className={primary} onClick={()=>void run(()=>api.write('PUT',route+'/'+selected+'/units',{unitCodes:allowed}),'Selling units saved.',selected,true,'units')}>Save selling units</button>
     </section>
     <details className="space-y-3 border-t border-slate-100 pt-4">
      <summary className="cursor-pointer font-bold">Advanced: product specification definitions</summary>
      <p className="flex items-center gap-2 text-sm text-slate-500">Saved specification codes retain their meaning. Archive a definition before creating a replacement with a different format, unit or choices.
       <HelpTip label="Specification definitions" text="Specification matlab product ki extra jaankari ke khane — jaise Grade, Bag weight. Yahan woh khane bante hain, product form me woh bharte hain."/></p>
      {detail.attributeDefinitions.map(d=><div key={d.key} className="flex flex-wrap items-center gap-2 border-b pb-2 text-sm">
       <div className="flex-1"><b>{d.label}</b><div className="text-xs text-slate-500">{d.key} · {humanEnumLabel(d.valueType)}{d.unitLabel?' · '+d.unitLabel:''} · {d.active?'Active':'Archived'}{d.required?' · Required':''}</div></div>
       <button type="button" className={button} disabled={busy} onClick={()=>{const loaded={key:d.key,label:d.label,valueType:d.valueType,unitLabel:d.unitLabel,choices:d.choices,required:d.required,active:d.active,displayOrder:d.displayOrder};
       // Dirty means typed since the loaded baseline, not merely
       // "a definition is open" — opening Edit is never unsaved work.
       const specDirty=JSON.stringify(spec)!==JSON.stringify(snapRef.current?.spec??blank())||choices!==(snapRef.current?.choices??'');
       if(specDirty&&editingKey!==d.key&&!window.confirm('You have unsaved specification changes. Open this definition and discard them?'))return;
       if(snapRef.current){snapRef.current.spec=loaded;snapRef.current.choices=d.choices?.join('\n')??'';}
       setSpec(loaded);setEditingKey(d.key);setChoices(d.choices?.join('\n')??'');}}>Edit {d.label}</button></div>)}
      <form onSubmit={specSave} className="grid min-w-0 grid-cols-[minmax(0,1fr)] gap-3 sm:grid-cols-2">
       <Field label="Specification code (e.g. bag_weight)" help="Chhota English code, chhote akshar aur underscore (_) ke saath — jaise bag_weight. Banne ke baad badla nahi ja sakta.">
        <input placeholder="bag_weight" required pattern="[a-z][a-z0-9_]{0,39}" maxLength={40} className={input} disabled={editingKey!==null} value={spec.key} onChange={e=>setSpec({...spec,key:e.target.value})}/></Field>
       <Field label="Customer-facing specification name" help="Customer ko dikhne wala naam — jaise Bag weight.">
        <input placeholder="Bag weight" required maxLength={160} className={input} value={spec.label} onChange={e=>setSpec({...spec,label:e.target.value})}/></Field>
       <Field label="Value format" help="Is khane me kya bhara jayega — Text (shabd), Number, Yes/No ya Choice (list se chunna).">
        <select className={input} disabled={editingKey!==null} value={spec.valueType} onChange={e=>setSpec({...spec,valueType:e.target.value,unitLabel:null,choices:null})}>{fields.map(t=><option key={t} value={t}>{humanEnumLabel(t)}</option>)}</select></Field>
       <Field label="Specification order" help="Product form me ye khana kis number par dikhe. Chhota number matlab pehle.">
        <input required type="number" min="0" max="1000000" className={input} value={spec.displayOrder} onChange={e=>setSpec({...spec,displayOrder:Number(e.target.value)})}/></Field>
       {['DECIMAL','INTEGER'].includes(spec.valueType)&&<Field label="Measurement unit (e.g. kg)" help="Number ke saath wali unit — jaise kg ya mm.">
        <input placeholder="kg" className={input} disabled={editingKey!==null} maxLength={40} value={spec.unitLabel??''} onChange={e=>setSpec({...spec,unitLabel:e.target.value})}/></Field>}
       {spec.valueType==='CHOICE'&&<Field label="Choices (one per line)" className="sm:col-span-2" help="Har line me ek choice likho — jaise OPC 43, OPC 53, PPC.">
        <textarea className={input} disabled={editingKey!==null} required value={choices} onChange={e=>setChoices(e.target.value)}/></Field>}
       <label className="flex min-h-11 items-center gap-2 text-sm"><input type="checkbox" checked={spec.required} onChange={e=>setSpec({...spec,required:e.target.checked})}/>Required
        <HelpTip label="Required" text="Tick karo to product banate time ye khana bharna zaroori hoga."/></label>
       <label className="flex min-h-11 items-center gap-2 text-sm"><input type="checkbox" checked={spec.active} onChange={e=>setSpec({...spec,active:e.target.checked})}/>Active definition
        <HelpTip label="Active definition" text="Tick hatao to ye khana naye product me nahi dikhega. Purani value bani rahegi."/></label>
       <div className="flex flex-wrap gap-2 sm:col-span-2">
        <button type="submit" className={primary} disabled={busy}>Save specification</button>
        <button type="button" className={button} disabled={busy} onClick={()=>{const specDirty=JSON.stringify(spec)!==JSON.stringify(snapRef.current?.spec??blank())||choices!==(snapRef.current?.choices??'');
         if(specDirty&&!window.confirm('You have unsaved specification changes. Start a new definition and discard them?'))return;
         if(snapRef.current){snapRef.current.spec=blank();snapRef.current.choices='';}
         setSpec(blank());setEditingKey(null);setChoices('');}}>New definition</button>
       </div>
      </form>
     </details>
    </>}
    </>}
   </div>
  </Modal>}
  {confirm&&detail&&<div role="dialog" aria-modal="true" aria-label="Confirm catalog change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4"><div className="w-full max-w-md rounded-2xl bg-white p-6"><h4 className="font-bold">{detail.active?'Archive':'Activate'} {detail.name}?</h4><p className="my-3 text-sm">Existing links and history are retained. Active dependent products or child categories prevent archiving.</p><div className="flex gap-2"><button type="button" className={primary} onClick={()=>{setConfirm(false);void run(()=>api.write('PATCH',route+'/'+selected,{active:!detail.active}),'Category status updated.');}}>Confirm</button><button type="button" className={button} onClick={()=>setConfirm(false)}>Cancel</button></div></div></div>}
 </div>;
}
