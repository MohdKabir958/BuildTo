import {useCallback,useEffect,useState} from 'react';
import type {FormEvent} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
type Page<T>={items:T[];nextCursor:string|null;hasMore?:boolean;truncated?:boolean};
type Category={id:string;name:string;slug?:string;active:boolean;parentId:string|null};
type Brand={id:string;name:string;slug?:string};
type Family={id:string;code:string;name:string;categoryId:string;brandId:string|null;active:boolean};
type Product={id:string;name:string;code:string;categoryId:string;brandId:string|null;active:boolean};
type Value=string|number|boolean;
type Definition={key:string;label:string;valueType:string;unitLabel:string|null;choices:string[]|null;required:boolean;active:boolean};
type Detail=Product&{familyId:string|null;optionKey:string|null;optionLabel:string|null;netWeightKg:string|null;physicalIdentityLocked:boolean;description:string|null;hsnCode:string|null;specification:Record<string,Value>};
const root='/api/v2/admin/catalog/';
const primary='rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50';
const secondary='v21-outline-button disabled:opacity-50';
const field='v21-input mt-1 w-full';
const blank=():Detail=>({id:'',name:'',code:'',categoryId:'',brandId:null,active:false,familyId:null,optionKey:null,optionLabel:null,netWeightKg:null,physicalIdentityLocked:false,description:null,hsnCode:null,specification:{}});
const blankFamily=():Family=>({id:'',code:'',name:'',categoryId:'',brandId:null,active:false});
const errorText=(e:unknown)=>e instanceof V21ApiError?e.message:e instanceof Error&&e.message?e.message:'Product setup request failed. Reload and retry.';
export function ProductSetupPanel({createRequest=null,photoGateSupported=false,onOpenGallery}:{createRequest?:{name:string;brand?:string|null;nonce:number}|null;photoGateSupported?:boolean;onOpenGallery?:(productId?:string)=>void}={}){
 const api=useV21Api();
 const [families,setFamilies]=useState<Family[]>([]),[categories,setCategories]=useState<Category[]>([]),[brands,setBrands]=useState<Brand[]>([]),[products,setProducts]=useState<Product[]>([]);
 const [family,setFamily]=useState<Family|null>(null),[draft,setDraft]=useState<Detail|null>(null),[defs,setDefs]=useState<Definition[]>([]),[specReady,setSpecReady]=useState(false);
 const [saved,setSaved]=useState<Detail|null>(null);
 const specChanged=!!draft&&(!draft.id||!saved||JSON.stringify(draft.specification)!==JSON.stringify(saved.specification));
 function loadDraft(d:Detail){setSaved(d);setDraft(d);}
 const [busy,setBusy]=useState(false),[loading,setLoading]=useState(true),[error,setError]=useState(''),[notice,setNotice]=useState(''),[search,setSearch]=useState('');
 const [confirm,setConfirm]=useState<'family'|'product'|null>(null);
 const [codeTouched,setCodeTouched]=useState(false);
 const [specError,setSpecError]=useState(''),[specNonce,setSpecNonce]=useState(0);
 const [inlineKind,setInlineKind]=useState<'category'|'brand'|null>(null),[inlineName,setInlineName]=useState('');
 const all=useCallback(async<T,>(kind:string,signal?:AbortSignal):Promise<T[]>=>{
  let cursor:string|null=null;const rows:T[]=[];const seen=new Set<string>();
  do{const r:{data:Page<T>}=await api.get<Page<T>>(root+kind+'?limit=50'+(cursor?'&cursor='+encodeURIComponent(cursor):''),signal);if(!Array.isArray(r.data.items))throw Error('Invalid catalog page');rows.push(...r.data.items);cursor=r.data.nextCursor;if((r.data.truncated||r.data.hasMore)&&!cursor)throw Error('Catalog list is truncated and cannot be paged further');if(cursor&&seen.has(cursor))throw Error('Invalid cursor');if(cursor)seen.add(cursor);if(rows.length>10000)throw Error('Catalog too large');}while(cursor);
  return rows;
 },[api]);
 const reload=useCallback(async(signal?:AbortSignal)=>{
  // Per-section load: a failed list keeps its previous rows and is
  // named in the error; the other sections still update. Never
  // all-or-nothing, never a silent empty list.
  const sections=[['families',all<Family>('families',signal),setFamilies],
   ['categories',all<Category>('categories',signal),setCategories],
   ['brands',all<Brand>('brands',signal),setBrands],
   ['products',all<Product>('products',signal),setProducts]] as const;
  const results=await Promise.allSettled(sections.map(x=>x[1]));
  if(signal?.aborted)return;
  const failedNames:string[]=[];
  results.forEach((result,i)=>{
   if(result.status==='fulfilled')(sections[i][2] as (rows:never[])=>void)(result.value as never[]);
   else failedNames.push(sections[i][0]);
  });
  if(failedNames.length)setError('Could not load: '+failedNames.join(', ')+'. Other sections loaded; shown rows for the failed section may be old. Reload product setup to retry.');
 },[all]);
 useEffect(()=>{if(createRequest){setSaved(null);setCodeTouched(false);
  // Prefill the asked-for brand only on an exact master-brand match;
  // never invent a brand from free text.
  const brand=createRequest.brand?brands.find(b=>b.name.trim().toLowerCase()===createRequest.brand!.trim().toLowerCase()):undefined;
  setDraft({...blank(),name:createRequest.name,code:createRequest.name.toUpperCase().replace(/[^A-Z0-9]+/g,'-').replace(/^-+|-+$/g,'').slice(0,80),brandId:brand?.id??null});
  setNotice(createRequest.brand&&!brand?'Brand asked: “'+createRequest.brand+'” is not a master brand yet. Create it in Brands first, or choose Unbranded.':'');
 }},[createRequest]);
 useEffect(()=>{const c=new AbortController();setLoading(true);reload(c.signal).catch(e=>{if(!c.signal.aborted)setError(errorText(e));}).finally(()=>{if(!c.signal.aborted)setLoading(false);});return()=>c.abort();},[reload]);
 useEffect(()=>{if(createRequest?.brand&&draft&&!draft.id&&!draft.brandId){
  const brand=brands.find(b=>b.name.trim().toLowerCase()===createRequest.brand!.trim().toLowerCase());
  if(brand){setDraft({...draft,brandId:brand.id});setNotice('');}
 }},[brands]); // eslint-disable-line react-hooks/exhaustive-deps
 const categoryId=draft?.categoryId??'';
 useEffect(()=>{setDefs([]);setSpecReady(false);setSpecError('');if(!categoryId)return;const c=new AbortController();api.get<{attributeDefinitions:Definition[]}>(root+'categories/'+categoryId,c.signal).then(r=>{if(!c.signal.aborted){setDefs(r.data.attributeDefinitions);setSpecReady(true);}}).catch(e=>{if(!c.signal.aborted)setSpecError(errorText(e));});return()=>c.abort();},[api,categoryId,specNonce]);
 function activeCategory(c:Category){const seen=new Set<string>();let x:Category|undefined=c;while(x){if(!x.active||seen.has(x.id))return false;seen.add(x.id);if(!x.parentId)return true;const pid:string=x.parentId;x=categories.find(a=>a.id===pid);}return false;}
 const eligibleCategories=categories.filter(activeCategory);
 async function run(fn:()=>Promise<void>,message:string){setBusy(true);setError('');setNotice('');try{await fn();await reload();setNotice(message);}catch(e){setError(errorText(e));}finally{setBusy(false);}}
 // Inline create so the process never dead-ends: a missing category or
 // brand is created here and selected, without leaving the product form.
 // A new category is activated in the same action (label says so); if
 // activation fails the error says it exists but is inactive.
 function createInline(){
  const name=inlineName.trim();if(!name||!inlineKind||busy)return;
  const slug=name.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,'').slice(0,140);
  if(!slug){setError('Use letters or numbers in the name so a code can be made.');return;}
  const kind=inlineKind;
  void run(async()=>{
   if(kind==='brand'){
    const r=await api.write<Brand>('POST',root+'brands',{name,slug});
    setInlineKind(null);setInlineName('');edit({brandId:r.data.id});
   }else{
    const r=await api.write<Category>('POST',root+'categories',{name,slug,displayOrder:0});
    try{await api.write('PATCH',root+'categories/'+encodeURIComponent(r.data.id),{active:true});}
    catch{throw new Error('Category “'+name+'” was created but could not be activated. Activate it in step 1 · Categories, then select it here.');}
    setInlineKind(null);setInlineName('');edit({categoryId:r.data.id,specification:{}});
   }
  },kind==='brand'?'Brand created and selected.':'Category created, activated and selected.');
 }
 function saveFamily(e:FormEvent){e.preventDefault();if(!family)return;const f=family;void run(async()=>{const r=await api.write<Family>(f.id?'PATCH':'POST',root+'families'+(f.id?'/'+f.id:''),f.id?{name:f.name.trim()}:{name:f.name.trim(),code:f.code.trim(),categoryId:f.categoryId,brandId:f.brandId});setFamily(r.data);},'Family saved.');}
 function openProduct(id:string){void run(async()=>{loadDraft((await api.get<Detail>(root+'products/'+id)).data);},'Product loaded.');}
 function saveProduct(e:FormEvent){e.preventDefault();if(!draft||!specReady)return;const d=draft;
  const values:Record<string,Value>={};for(const def of defs.filter(x=>x.active)){const v=d.specification[def.key];if(v!==undefined&&v!=='')values[def.key]=v;}
  const metadata={name:d.name.trim(),description:d.description?.trim()||null,hsnCode:d.hsnCode||null};
  const physical={optionKey:d.familyId?d.optionKey:null,optionLabel:d.familyId?d.optionLabel:null,netWeightKg:d.netWeightKg||null};
  // Send only changed fields on an existing product. In particular, never
  // re-submit untouched legacy specs or force them through today's rules.
  const body:Record<string,unknown>=d.id?{}:{...metadata,...physical,specification:values,code:d.code.trim(),categoryId:d.categoryId,brandId:d.brandId,familyId:d.familyId};
  if(d.id){
   if(!saved||saved.id!==d.id)return;
   for(const key of ['name','description','hsnCode'] as const)if(metadata[key]!==saved[key])body[key]=metadata[key];
   if(!d.physicalIdentityLocked)for(const key of ['optionKey','optionLabel','netWeightKg'] as const)if(physical[key]!==saved[key])body[key]=physical[key];
   if(specChanged)body.specification=values;
   if(!Object.keys(body).length){setNotice('Product saved.');return;}
  }
  void run(async()=>{loadDraft((await api.write<Detail>(d.id?'PATCH':'POST',root+'products'+(d.id?'/'+d.id:''),body)).data);},'Product saved.');
 }
 const edit=(part:Partial<Detail>)=>setDraft(d=>d?{...d,...part}:d);
 function changeFamily(id:string){const f=families.find(x=>x.id===id);edit(f?{familyId:f.id,categoryId:f.categoryId,brandId:f.brandId,specification:{}}:{familyId:null,optionKey:null,optionLabel:null,specification:{}});}
 function specChange(key:string,value:Value|undefined){setDraft(d=>{if(!d)return d;const spec={...d.specification};if(value===undefined)delete spec[key];else spec[key]=value;return {...d,specification:spec};});}
 const categoryOptions=(id:string)=>[...eligibleCategories,...categories.filter(c=>c.id===id&&!eligibleCategories.some(x=>x.id===id))];
 return <section aria-label="Product setup" className="mt-5 space-y-4 rounded-xl border p-4">
  <div className="flex flex-wrap items-center justify-between gap-2"><div><h3 className="text-lg font-bold">Master product</h3><p className="text-sm text-slate-500">Step 3 of the process. Create the product here, add its photo in step 4, then publish it from this step. Suppliers only switch a published product on and set their own price, stock and delivery terms.</p></div><button type="button" className={secondary} disabled={busy||loading} onClick={()=>void run(async()=>{if(draft?.id)loadDraft((await api.get<Detail>(root+'products/'+draft.id)).data);},'Product data reloaded.')}>Reload product setup</button></div>
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}{notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  {loading?<p role="status">Loading product setup…</p>:<>
  <div className="grid gap-4 lg:grid-cols-[minmax(240px,1fr)_minmax(0,2fr)]">
   <div className="space-y-4 min-w-0"><div className="rounded-xl border p-3"><div className="flex flex-wrap justify-between gap-2"><h4 className="font-bold">Master products</h4><button type="button" className={secondary} disabled={busy} onClick={()=>{setSaved(null);setCodeTouched(false);setDraft(blank());setNotice('');}}>New master product</button></div>
    <label className="block text-xs font-bold mt-2">Search products<input className={field} value={search} onChange={e=>setSearch(e.target.value)}/></label>
    <div className="max-h-96 overflow-auto">{products.filter(p=>(p.name+' '+p.code).toLowerCase().includes(search.toLowerCase())).map(p=><button type="button" disabled={busy} key={p.id} className="block w-full rounded-lg p-2 text-left text-sm hover:bg-slate-50" onClick={()=>openProduct(p.id)}>{p.name} · {p.code} · {p.active?'Published':'Inactive'}</button>)}</div></div>
    <details className="rounded-xl border p-3" open={!!family}><summary className="cursor-pointer text-sm font-bold">Advanced: product families (optional)</summary><p className="mt-1 text-xs text-slate-500">Only for size/weight variants of one product. Most products are standalone and never need a family.</p><div className="mt-3"><div><div className="flex flex-wrap justify-between gap-2"><h4 className="font-bold">Families</h4><button type="button" className={secondary} disabled={busy} onClick={()=>{setFamily(blankFamily());setNotice('');}}>New family</button></div>
    <div className="max-h-64 overflow-auto">{families.map(f=><button type="button" key={f.id} disabled={busy} className="block w-full rounded-lg p-2 text-left text-sm hover:bg-slate-50" onClick={()=>setFamily(f)}>{f.name} · {f.code} · {f.active?'Active':'Inactive'}</button>)}</div>{!families.length&&<p className="text-sm text-slate-500">No families yet.</p>}</div></div></details>
   </div>
   <div className="min-w-0 space-y-4">
    {family&&<form onSubmit={saveFamily} className="space-y-3 rounded-xl border p-4"><div className="flex flex-wrap justify-between gap-2"><h4 className="font-bold">{family.id?'Edit family':'New family'}</h4>{family.id&&<button type="button" className={secondary} disabled={busy} onClick={()=>setConfirm('family')}>{family.active?'Archive family':'Activate family'}</button>}</div><div className="grid gap-3 sm:grid-cols-2">
    <label className="text-xs font-bold">Family name<input required maxLength={240} className={field} value={family.name} onChange={e=>setFamily({...family,name:e.target.value})}/></label><label className="text-xs font-bold">Family code<input required disabled={!!family.id} maxLength={80} className={field} value={family.code} onChange={e=>setFamily({...family,code:e.target.value})}/></label>
    <label className="text-xs font-bold">Family category<select required disabled={!!family.id} className={field} value={family.categoryId} onChange={e=>setFamily({...family,categoryId:e.target.value})}><option value="">Select category</option>{categoryOptions(family.categoryId).map(c=><option value={c.id} key={c.id}>{c.name}</option>)}</select></label>
    <label className="text-xs font-bold">Family brand<select disabled={!!family.id} className={field} value={family.brandId??''} onChange={e=>setFamily({...family,brandId:e.target.value||null})}><option value="">Unbranded</option>{brands.map(b=><option key={b.id} value={b.id}>{b.name}</option>)}</select></label></div><button type="submit" className={primary} disabled={busy}>Save family</button></form>}
    {draft&&<form onSubmit={saveProduct} className="space-y-3 rounded-xl border p-4"><div className="flex flex-wrap justify-between gap-2"><h4 className="font-bold">{draft.id?'Edit master product':'New master product'}</h4>{draft.id&&<button type="button" className={secondary} disabled={busy} onClick={()=>setConfirm('product')}>{draft.active?'Unpublish product':'Publish product'}</button>}</div>
    {draft.physicalIdentityLocked&&<p className="rounded-lg bg-slate-100 p-3 text-sm">Physical identity locked by a supplier listing. Create a distinct product to change its weight, key, label or existing specifications.</p>}
    <div className="grid gap-3 sm:grid-cols-2"><label className="text-xs font-bold">Product name<input required maxLength={240} className={field} value={draft.name} onChange={e=>edit(draft.id||codeTouched?{name:e.target.value}:{name:e.target.value,code:e.target.value.toUpperCase().replace(/[^A-Z0-9]+/g,'-').replace(/^-+|-+$/g,'').slice(0,80)})}/></label><label className="text-xs font-bold">Product code (auto-filled)<input required disabled={!!draft.id} maxLength={80} className={field} value={draft.code} onChange={e=>{setCodeTouched(true);edit({code:e.target.value});}}/></label>
    {(families.length>0||draft.familyId)&&<label className="text-xs font-bold">Product family (optional)<select disabled={!!draft.id} className={field} value={draft.familyId??''} onChange={e=>changeFamily(e.target.value)}><option value="">Standalone product</option>{families.filter(f=>f.active||f.id===draft.familyId).map(f=><option key={f.id} value={f.id}>{f.name} ({f.code}){f.active?'':' · Inactive family'}</option>)}</select></label>}
    <label className="text-xs font-bold">Product category<select required disabled={!!draft.id||!!draft.familyId} className={field} value={draft.categoryId} onChange={e=>edit({categoryId:e.target.value,specification:{}})}><option value="">Select category</option>{categoryOptions(draft.categoryId).map(c=><option value={c.id} key={c.id}>{c.name}{c.slug?' ('+c.slug+')':''}{c.active?'':' · Inactive'}</option>)}</select></label>
    <label className="text-xs font-bold">Product brand<select disabled={!!draft.id||!!draft.familyId} className={field} value={draft.brandId??''} onChange={e=>edit({brandId:e.target.value||null})}><option value="">Unbranded</option>{brands.map(b=><option key={b.id} value={b.id}>{b.name}{b.slug?' ('+b.slug+')':''}</option>)}</select></label>
    {!draft.id&&!draft.familyId&&<div className="flex flex-wrap gap-2 sm:col-span-2">
     <button type="button" className={secondary} disabled={busy} onClick={()=>{setInlineKind(inlineKind==='category'?null:'category');setInlineName('');}}>+ New category here</button>
     <button type="button" className={secondary} disabled={busy} onClick={()=>{setInlineKind(inlineKind==='brand'?null:'brand');setInlineName('');}}>+ New brand here</button>
     <span className="self-center text-xs text-slate-500">Missing category or brand? Create it here — no need to leave this form.</span></div>}
    {!draft.id&&inlineKind&&<div className="flex flex-wrap items-end gap-2 rounded-xl bg-slate-50 p-3 sm:col-span-2">
     <label className="min-w-0 flex-1 text-xs font-bold">{inlineKind==='category'?'New category name (created active)':'New brand name'}<input className={field} value={inlineName} maxLength={240} autoFocus onChange={e=>setInlineName(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();createInline();}}}/></label>
     <button type="button" className={primary} disabled={busy||!inlineName.trim()} onClick={createInline}>{inlineKind==='category'?'Create & activate category':'Create brand'}</button>
     <button type="button" className={secondary} disabled={busy} onClick={()=>setInlineKind(null)}>Cancel</button></div>}
    <label className="text-xs font-bold">Net weight (kg)<input disabled={draft.physicalIdentityLocked} className={field} inputMode="decimal" value={draft.netWeightKg??''} onChange={e=>edit({netWeightKg:e.target.value||null})}/></label>
    {draft.familyId&&<><label className="text-xs font-bold">Option key<input required disabled={draft.physicalIdentityLocked} maxLength={120} className={field} value={draft.optionKey??''} onChange={e=>edit({optionKey:e.target.value})}/></label><label className="text-xs font-bold">Option label<input required disabled={draft.physicalIdentityLocked} maxLength={160} className={field} value={draft.optionLabel??''} onChange={e=>edit({optionLabel:e.target.value})}/></label></>}
    <label className="text-xs font-bold">HSN code<input maxLength={12} className={field} value={draft.hsnCode??''} onChange={e=>edit({hsnCode:e.target.value||null})}/></label><label className="text-xs font-bold sm:col-span-2">Description<textarea aria-label="Description" maxLength={4000} className={field} rows={3} value={draft.description??''} onChange={e=>edit({description:e.target.value})}/></label></div>
    <h5 className="font-bold">Category specifications</h5>{specError?<p role="alert" className="text-sm text-rose-700">Category specifications could not load: {specError} Saving stays disabled until they load. <button type="button" className={secondary} onClick={()=>setSpecNonce(n=>n+1)}>Try again</button></p>:!specReady&&<p className="text-sm text-slate-500">Select a category and load its definitions.</p>}{specReady&&!defs.some(x=>x.active)&&<p className="text-sm text-slate-500">No active typed definitions. Existing legacy values are retained.</p>}
    <div className="grid gap-3 sm:grid-cols-2">{defs.filter(x=>x.active).map(def=>{const v=draft.specification[def.key],locked=draft.physicalIdentityLocked&&v!==undefined;const label=def.label+(def.unitLabel?' ('+def.unitLabel+')':'')+(def.required?' *':'');return <label key={def.key} className="text-xs font-bold">{label}{def.valueType==='BOOLEAN'||def.valueType==='CHOICE'?<select aria-label={label} className={field} disabled={locked} required={def.required&&specChanged} value={v===undefined?'':String(v)} onChange={e=>specChange(def.key,e.target.value===''?undefined:def.valueType==='BOOLEAN'?e.target.value==='true':e.target.value)}><option value="">Choose</option>{locked&&v!==undefined&&!(def.valueType==='BOOLEAN'?['true','false']:def.choices??[]).includes(String(v))&&<option value={String(v)}>{def.valueType==='BOOLEAN'?(v?'Yes':'No'):String(v)} (historical value)</option>}{(def.valueType==='BOOLEAN'?['true','false']:def.choices??[]).map(x=><option key={x} value={x}>{def.valueType==='BOOLEAN'?(x==='true'?'Yes':'No'):x}</option>)}</select>:<input aria-label={label} className={field} disabled={locked} required={def.required&&specChanged} type={def.valueType==='TEXT'?'text':'number'} step={def.valueType==='INTEGER'?'1':def.valueType==='DECIMAL'?'any':undefined} value={v===undefined?'':String(v)} onChange={e=>specChange(def.key,e.target.value===''?undefined:def.valueType==='TEXT'?e.target.value:Number(e.target.value))}/>}</label>;})}</div>
    {Object.entries(draft.specification).filter(([key])=>!defs.some(d=>d.key===key&&d.active)).map(([key,v])=><p key={key} className="text-xs text-slate-500">{humanEnumLabel(key)}: {typeof v==='boolean'?(v?'Yes':'No'):String(v)} (retained historical value)</p>)}
    <button type="submit" className={primary} disabled={busy||!specReady}>Save master product</button>
    {draft.id&&!draft.active&&<p className="text-sm text-slate-600">Next step: add an approved photo in “Gallery and photos”, then publish this product from here.{onOpenGallery&&<> <button type="button" className={secondary} disabled={busy} onClick={()=>onOpenGallery(draft.id)}>Open gallery photos for this product</button></>}</p>}
    {!draft.id&&<p className="text-sm text-slate-600">Save in an active category first. After saving, add its gallery photo, then publish.</p>}</form>}
   </div>
  </div></>}
  {confirm&&<div role="dialog" aria-modal="true" aria-label="Confirm master change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4"><div className="w-full max-w-md rounded-xl bg-white p-5"><h4 className="font-bold">Confirm status change</h4><p className="my-3 text-sm">Existing product and supplier links will be retained.</p><div className="flex gap-2"><button type="button" className={primary} onClick={()=>{const target=confirm;setConfirm(null);void run(async()=>{if(target==='family'&&family)setFamily((await api.write<Family>('PATCH',root+'families/'+family.id,{active:!family.active})).data);if(target==='product'&&draft){
     if(!draft.active){
      if(!eligibleCategories.some(c=>c.id===draft.categoryId))throw new Error('Activate this product’s category first, then publish the product.');
      const family=draft.familyId?families.find(f=>f.id===draft.familyId):undefined;
      if(family&&!family.active)throw new Error('Activate the family “'+family.name+'” first, then publish the product.');
      if(photoGateSupported){
       const gallery=await api.get<{hasApprovedPhoto?:unknown}>(root+'products/'+draft.id+'/gallery');
       if(typeof gallery.data.hasApprovedPhoto!=='boolean')
        throw new Error('Could not verify the approved photo. Reload and retry.');
       if(!gallery.data.hasApprovedPhoto)
        throw new Error('Add an approved photo in “Gallery and photos” first, then publish this product.');
      }
     }
     loadDraft((await api.write<Detail>('PATCH',root+'products/'+draft.id,{active:!draft.active})).data);
    }},'Master status saved.');}}>Confirm status</button><button type="button" className={secondary} onClick={()=>setConfirm(null)}>Cancel</button></div></div></div>}
 </section>;
}
