import {useCallback,useEffect,useRef,useState} from 'react';
import type {FormEvent} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
import {EmptyState,Field,HelpTip,ListToolbar,Modal,ModalFooter,PaginationBar,StatusPill,usePaged} from '../../lib/listTemplate';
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
 // Unsaved-work guard: loading / starting another product or family,
 // or reloading, never silently replaces typing. The admin confirms
 // discarding, or the draft stays exactly as it is. Closing a popup
 // already preserves the draft (Resume reopens it).
 const draftDirty=!!draft&&(saved&&saved.id===draft.id
  ?JSON.stringify(draft)!==JSON.stringify(saved)
  :JSON.stringify(draft)!==JSON.stringify(blank()));
 const draftDirtyRef=useRef(false);draftDirtyRef.current=draftDirty;
 const [savedFamily,setSavedFamily]=useState<Family|null>(null);
 const familyDirty=!!family&&(savedFamily
  ?JSON.stringify(family)!==JSON.stringify(savedFamily)
  :JSON.stringify(family)!==JSON.stringify(blankFamily()));
 const confirmDiscardProduct=(what:string)=>!draftDirty||window.confirm(
  'You have unsaved product changes. '+what
  +' will discard them. Discard and continue?');
 const confirmDiscardFamily=(what:string)=>!familyDirty||window.confirm(
  'You have unsaved family changes. '+what
  +' will discard them. Discard and continue?');
 // Changing category/family (or inline-creating a category) clears
 // the typed specification values, because they belong to the old
 // category's definitions. That clear is never silent: with values
 // typed, the admin confirms first and cancelling keeps the draft,
 // the specification and the current selection exactly as they are.
 const confirmClearSpec=(what:string)=>{
  const values=draft?Object.values(draft.specification):[];
  if(!values.some(v=>v!==undefined&&v!==''))return true;
  return window.confirm('You have unsaved specification values. '
   +what+' will clear them. Clear and continue?');
 };
 const [busy,setBusy]=useState(false),[loading,setLoading]=useState(true),[error,setError]=useState(''),[notice,setNotice]=useState(''),[search,setSearch]=useState('');
 const [confirm,setConfirm]=useState<'family'|'product'|null>(null);
 const [formOpen,setFormOpen]=useState(false),[familyOpen,setFamilyOpen]=useState(false);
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
 useEffect(()=>{if(createRequest){
  if(draftDirtyRef.current&&!window.confirm(
   'You have unsaved product changes. Creating the suggested product will discard them. Discard and continue?'))return;
  setSaved(null);setCodeTouched(false);setFormOpen(true);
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
  // Confirm before creating: cancelling must not create the category
  // either, and the typed specification + inline name stay put.
  if(inlineKind==='category'
   &&!confirmClearSpec('Creating and selecting the new category'))return;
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
 function saveFamily(e:FormEvent){e.preventDefault();if(!family)return;const f=family;void run(async()=>{const r=await api.write<Family>(f.id?'PATCH':'POST',root+'families'+(f.id?'/'+f.id:''),f.id?{name:f.name.trim()}:{name:f.name.trim(),code:f.code.trim(),categoryId:f.categoryId,brandId:f.brandId});setFamily(r.data);setSavedFamily(r.data);},'Family saved.');}
 function openProduct(id:string){
  if(draft?.id===id){setFormOpen(true);return;}
  if(!confirmDiscardProduct('Opening another product'))return;
  void run(async()=>{loadDraft((await api.get<Detail>(root+'products/'+id)).data);setFormOpen(true);},'Product loaded.');
 }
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
 function changeFamily(id:string,select?:HTMLSelectElement){
  if(id===(draft?.familyId??''))return;
  const f=families.find(x=>x.id===id);
  // Specification definitions belong to the category, so a family
  // in the same category (or removing the family, which keeps the
  // category) keeps typed values without a clear/confirm. Only a
  // family that moves the product to another category clears them.
  const keepsCategory=!f||f.categoryId===draft?.categoryId;
  if(!keepsCategory&&!confirmClearSpec('Changing the family')){
   if(select)select.value=draft?.familyId??'';
   return;
  }
  edit(f?{familyId:f.id,categoryId:f.categoryId,brandId:f.brandId,
    ...(keepsCategory?{}:{specification:{}})}
   :{familyId:null,optionKey:null,optionLabel:null});
 }
 function changeCategory(id:string,select:HTMLSelectElement){
  if(id===draft?.categoryId)return;
  if(!confirmClearSpec('Changing the category')){
   select.value=draft?.categoryId??'';
   return;
  }
  edit({categoryId:id,specification:{}});
 }
 function specChange(key:string,value:Value|undefined){setDraft(d=>{if(!d)return d;const spec={...d.specification};if(value===undefined)delete spec[key];else spec[key]=value;return {...d,specification:spec};});}
 const categoryOptions=(id:string)=>[...eligibleCategories,...categories.filter(c=>c.id===id&&!eligibleCategories.some(x=>x.id===id))];
 // --- List-template view: toolbar + record table; Add/Edit in a popup.
 const [statusFilter,setStatusFilter]=useState('all');
 const [categoryFilter,setCategoryFilter]=useState('');
 const [sort,setSort]=useState('name-asc');
 const categoryName=(id:string)=>categories.find(c=>c.id===id)?.name??'—';
 const brandName=(id:string|null)=>id?brands.find(b=>b.id===id)?.name??'—':'Unbranded';
 const productRows=[...products]
  .filter(p=>(p.name+' '+p.code+' '+categoryName(p.categoryId)+' '+brandName(p.brandId)).toLowerCase().includes(search.trim().toLowerCase()))
  .filter(p=>statusFilter==='all'||(statusFilter==='published')===p.active)
  .filter(p=>!categoryFilter||p.categoryId===categoryFilter)
  .sort((a,b)=>sort==='name-desc'?b.name.localeCompare(a.name)
   :sort==='code'?a.code.localeCompare(b.code)
   :sort==='status'?Number(b.active)-Number(a.active)||a.name.localeCompare(b.name)
   :a.name.localeCompare(b.name));
 const paged=usePaged(productRows,search+statusFilter+categoryFilter+sort);
 const alerts=<>
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
  {notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}</>;
 const sectionTitle=(text:string,help:string)=>
  <span className="flex items-center gap-2"><h5 className="border-t border-slate-100 pt-4 font-bold text-[#173251]">{text}</h5>
   <HelpTip label={text} text={help}/></span>;
 return <section aria-label="Product setup" className="mt-5 space-y-4 rounded-xl border p-4">
  <div className="flex flex-wrap items-center justify-between gap-2"><div>
   <span className="flex items-center gap-2"><h3 className="text-lg font-bold">Master product</h3>
    <HelpTip label="Master product" text="Master product woh asal cheez hai jo admin banata hai — jaise ek cement bag. Supplier isko switch-on karke apni price lagata hai, naya product nahi bana sakta."/></span>
   <p className="text-sm text-slate-500">Step 3 of the process. Create the product here, add its photo in step 4, then publish it from this step. Suppliers only switch a published product on and set their own price, stock and delivery terms.</p></div>
   <button type="button" className={secondary} disabled={busy||loading} onClick={()=>{if(confirmDiscardProduct('Reloading'))
    void run(async()=>{if(draft?.id)loadDraft((await api.get<Detail>(root+'products/'+draft.id)).data);},'Product data reloaded.');}}>Reload product setup</button></div>
  {!formOpen&&!familyOpen&&alerts}
  {loading?<p role="status">Loading product setup…</p>:<>
  <ListToolbar searchLabel="Search products" searchHelp="Product naam, code, category ya brand likho, list turant chhanti jayegi."
   searchValue={search} onSearch={setSearch} placeholder="e.g. Cement 50 kg"
   filters={<>
    <Field label="Product status" help="Published product supplier switch-on kar sakta hai. Not published abhi chhupa hai.">
     <select className="v21-input mt-1 w-auto" value={statusFilter} onChange={e=>setStatusFilter(e.target.value)}>
      <option value="all">All statuses</option><option value="published">Published</option><option value="unpublished">Not published</option></select></Field>
    <Field label="Category" help="Sirf ek category ke product dekho. All categories matlab sab.">
     <select className="v21-input mt-1 w-auto" value={categoryFilter} onChange={e=>setCategoryFilter(e.target.value)}>
      <option value="">All categories</option>{categories.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></Field>
   </>}
   sort={{label:'Sort products',help:'List kis order me dikhe — naam, code ya status se.',value:sort,onChange:setSort,
    options:[{value:'name-asc',label:'Name A–Z'},{value:'name-desc',label:'Name Z–A'},{value:'code',label:'Code A–Z'},{value:'status',label:'Published first'}]}}
   countText={productRows.length+' of '+products.length+' master products shown'}
   action={<span className="flex flex-wrap gap-2">
    {draft&&!formOpen&&<button type="button" className={secondary} disabled={busy} onClick={()=>setFormOpen(true)}>
     {draft.id?'Resume editing product':'Resume unsaved product'}</button>}
    <button type="button" className={primary} disabled={busy} onClick={()=>{if(draft&&!draft.id&&draftDirty){setFormOpen(true);return;}
     if(!confirmDiscardProduct('Starting a new product'))return;
     setSaved(null);setCodeTouched(false);setDraft(blank());setNotice('');setFormOpen(true);}}>New master product</button>
   </span>}/>
  {productRows.length?<div className="overflow-x-auto"><table className="w-full min-w-[640px] text-left text-sm">
   <thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Product</th><th>Category</th><th>Brand</th><th>Status</th><th className="text-right">Actions</th></tr></thead>
   <tbody>{paged.pageItems.map(p=><tr key={p.id} className="border-b border-slate-100">
    <td className="py-3"><b>{p.name}</b><span className="block text-xs text-slate-500">{p.code}</span></td>
    <td>{categoryName(p.categoryId)}</td><td>{brandName(p.brandId)}</td>
    <td><StatusPill text={p.active?'Published':'Not published'} tone={p.active?'green':'amber'}/></td>
    <td className="text-right"><button type="button" disabled={busy} aria-label={'Edit '+p.name}
     className="rounded-lg border px-3 py-2 text-xs font-semibold disabled:opacity-50"
     onClick={()=>openProduct(p.id)}>Edit</button></td></tr>)}</tbody></table></div>
   :<EmptyState title={products.length?'No product matches':'No master products yet'}
     text={products.length?'Search, status ya category filter badal kar dekho.':'Pehla master product banao — upar “New master product” dabao. Pehle category aur brand ready rakho.'}/>}
  <PaginationBar label="products" paged={paged}/>
  <details className="rounded-xl border p-3" open={familyOpen}>
   <summary className="cursor-pointer text-sm font-bold">Advanced: product families (optional)</summary>
   <p className="mt-1 flex items-center gap-2 text-xs text-slate-500">Only for size/weight variants of one product. Most products are standalone and never need a family.
    <HelpTip label="Product family" text="Family matlab ek hi product ke size — jaise 25 kg aur 50 kg wala cement. Aam product ke liye family ki zaroorat nahi hai."/></p>
   <div className="mt-3 flex flex-wrap items-center justify-between gap-2"><h4 className="font-bold">Families</h4>
    <button type="button" className={secondary} disabled={busy} onClick={()=>{if(family&&!family.id&&familyDirty){setFamilyOpen(true);return;}
     if(!confirmDiscardFamily('Starting a new family'))return;
     setFamily(blankFamily());setSavedFamily(null);setNotice('');setFamilyOpen(true);}}>New family</button></div>
   {families.length?<div className="mt-2 divide-y divide-slate-100">{families.map(f=>
    <div key={f.id} className="flex flex-wrap items-center gap-2 py-2 text-sm">
     <span className="min-w-0 flex-1"><b>{f.name}</b> <span className="text-xs text-slate-500">{f.code} · {categoryName(f.categoryId)} · {brandName(f.brandId)}</span></span>
     <StatusPill text={f.active?'Active':'Inactive'} tone={f.active?'green':'slate'}/>
     <button type="button" disabled={busy} aria-label={'Edit family '+f.name}
      className="rounded-lg border px-3 py-2 text-xs font-semibold disabled:opacity-50"
      onClick={()=>{if(family?.id===f.id){setFamilyOpen(true);return;}
      if(!confirmDiscardFamily('Opening another family'))return;
      setFamily(f);setSavedFamily(f);setFamilyOpen(true);}}>Edit</button></div>)}</div>
    :<p className="mt-2 text-sm text-slate-500">No families yet.</p>}
  </details>
  </>}
  {family&&familyOpen&&<Modal title={family.id?'Edit family':'New family'}
   subtitle="Family sirf size/weight variants ke liye hai."
   help="Family ke andar ke sab product ek hi category aur brand ke hote hain. Category ya brand baad me badla nahi ja sakta."
   onClose={()=>{if(!busy)setFamilyOpen(false);}}>
   <form onSubmit={saveFamily} className="space-y-4">{alerts}
    <div className="grid gap-3 sm:grid-cols-2">
     <Field label="Family name" help="Family ka naam — jaise OPC Cement."><input required maxLength={240} className={field} value={family.name} onChange={e=>setFamily({...family,name:e.target.value})}/></Field>
     <Field label="Family code" help="Chhota code jo pehchan ke liye hai. Banne ke baad badla nahi ja sakta."><input required disabled={!!family.id} maxLength={80} className={field} value={family.code} onChange={e=>setFamily({...family,code:e.target.value})}/></Field>
     <Field label="Family category" help="Family kis category me hai. Banne ke baad badla nahi ja sakta."><select required disabled={!!family.id} className={field} value={family.categoryId} onChange={e=>setFamily({...family,categoryId:e.target.value})}><option value="">Select category</option>{categoryOptions(family.categoryId).map(c=><option value={c.id} key={c.id}>{c.name}</option>)}</select></Field>
     <Field label="Family brand" help="Family ka brand, ya Unbranded. Banne ke baad badla nahi ja sakta."><select disabled={!!family.id} className={field} value={family.brandId??''} onChange={e=>setFamily({...family,brandId:e.target.value||null})}><option value="">Unbranded</option>{brands.map(b=><option key={b.id} value={b.id}>{b.name}</option>)}</select></Field>
    </div>
    <ModalFooter>
     {family.id&&<button type="button" className={secondary+' mr-auto'} disabled={busy} onClick={()=>setConfirm('family')}>{family.active?'Archive family':'Activate family'}</button>}
     <button type="button" className={secondary} disabled={busy} onClick={()=>setFamilyOpen(false)}>Cancel</button>
     <button type="submit" className={primary} disabled={busy} aria-busy={busy}>{busy?'Saving…':'Save family'}</button>
    </ModalFooter>
   </form>
  </Modal>}
  {draft&&formOpen&&<Modal wide title={draft.id?'Edit master product':'New master product'}
   subtitle={draft.id?'Badlav karke Save dabao. Publish alag button se hota hai.':'Pehle save karo, phir photo lagao, phir publish karo.'}
   help="Master product admin banata hai. Save karne se product publish nahi hota — publish ke liye category active aur approved photo dono chahiye."
   onClose={()=>{if(!busy)setFormOpen(false);}}>
   <form onSubmit={saveProduct} className="space-y-4">{alerts}
    <div className="flex flex-wrap items-center justify-between gap-2">
     <StatusPill text={draft.id?(draft.active?'Published':'Not published'):'Not saved yet'} tone={draft.active?'green':'amber'}/>
     {draft.id&&<button type="button" className={secondary} disabled={busy} onClick={()=>setConfirm('product')}>{draft.active?'Unpublish product':'Publish product'}</button>}
    </div>
    {draft.physicalIdentityLocked&&<p className="rounded-lg bg-slate-100 p-3 text-sm">Physical identity locked by a supplier listing. Create a distinct product to change its weight, key, label or existing specifications.</p>}
    {sectionTitle('Basic details','Product ka naam, code, weight aur jaankari. Naam customer ko dikhega, isliye saaf likho.')}
    <div className="grid gap-3 sm:grid-cols-2">
     <Field label="Product name" help="Product ka pura naam — jaise cement ka bag. Customer yahi dekhega."><input required maxLength={240} className={field} value={draft.name} onChange={e=>edit(draft.id||codeTouched?{name:e.target.value}:{name:e.target.value,code:e.target.value.toUpperCase().replace(/[^A-Z0-9]+/g,'-').replace(/^-+|-+$/g,'').slice(0,80)})}/></Field>
     <Field label="Product code (auto-filled)" help="Chhota code jo pehchan ke liye hai. Naam se apne aap banta hai. Banne ke baad badla nahi ja sakta."><input required disabled={!!draft.id} maxLength={80} className={field} value={draft.code} onChange={e=>{setCodeTouched(true);edit({code:e.target.value});}}/></Field>
     <Field label="Net weight (kg)" help="Product ka asal weight kilo me — jaise cement bag 50. Delivery aur rate me kaam aata hai."><input disabled={draft.physicalIdentityLocked} className={field} inputMode="decimal" value={draft.netWeightKg??''} onChange={e=>edit({netWeightKg:e.target.value||null})}/></Field>
     <Field label="HSN code" help="Tax ke liye sarkari code. Nahi pata to khaali chhod sakte ho, baad me bhar sakte ho."><input maxLength={12} className={field} value={draft.hsnCode??''} onChange={e=>edit({hsnCode:e.target.value||null})}/></Field>
     {draft.familyId&&<>
      <Field label="Option key" help="Family ke andar is size ki pehchan — jaise 50kg."><input required disabled={draft.physicalIdentityLocked} maxLength={120} className={field} value={draft.optionKey??''} onChange={e=>edit({optionKey:e.target.value})}/></Field>
      <Field label="Option label" help="Customer ko dikhne wala size naam — jaise 50 kg bag."><input required disabled={draft.physicalIdentityLocked} maxLength={160} className={field} value={draft.optionLabel??''} onChange={e=>edit({optionLabel:e.target.value})}/></Field></>}
     <Field label="Description" className="sm:col-span-2" help="Product ke baare me 2-3 line — kis kaam aata hai, kya khaas hai."><textarea maxLength={4000} className={field} rows={3} value={draft.description??''} onChange={e=>edit({description:e.target.value})}/></Field>
    </div>
    {sectionTitle('Category and brand','Product kis category me hai aur kis brand ka hai. Banne ke baad category/brand badla nahi ja sakta.')}
    <div className="grid gap-3 sm:grid-cols-2">
     {(families.length>0||draft.familyId)&&<Field label="Product family (optional)" help="Agar ye product kisi family ka size hai to family chuno, warna Standalone rakho."><select disabled={!!draft.id} className={field} value={draft.familyId??''} onChange={e=>changeFamily(e.target.value,e.target)}><option value="">Standalone product</option>{families.filter(f=>f.active||f.id===draft.familyId).map(f=><option key={f.id} value={f.id}>{f.name} ({f.code}){f.active?'':' · Inactive family'}</option>)}</select></Field>}
     <Field label="Product category" help="Product kis group me hai — jaise Cement. Sirf active category chun sakte ho."><select required disabled={!!draft.id||!!draft.familyId} className={field} value={draft.categoryId} onChange={e=>changeCategory(e.target.value,e.target)}><option value="">Select category</option>{categoryOptions(draft.categoryId).map(c=><option value={c.id} key={c.id}>{c.name}{c.slug?' ('+c.slug+')':''}{c.active?'':' · Inactive'}</option>)}</select></Field>
     <Field label="Product brand" help="Product kis company ka hai, ya Unbranded agar koi brand nahi hai."><select disabled={!!draft.id||!!draft.familyId} className={field} value={draft.brandId??''} onChange={e=>edit({brandId:e.target.value||null})}><option value="">Unbranded</option>{brands.map(b=><option key={b.id} value={b.id}>{b.name}{b.slug?' ('+b.slug+')':''}</option>)}</select></Field>
     {!draft.id&&!draft.familyId&&<div className="flex flex-wrap items-center gap-2 sm:col-span-2">
      <button type="button" className={secondary} disabled={busy} onClick={()=>{setInlineKind(inlineKind==='category'?null:'category');setInlineName('');}}>+ New category here</button>
      <button type="button" className={secondary} disabled={busy} onClick={()=>{setInlineKind(inlineKind==='brand'?null:'brand');setInlineName('');}}>+ New brand here</button>
      <span className="self-center text-xs text-slate-500">Missing category or brand? Create it here — no need to leave this form.</span></div>}
     {!draft.id&&inlineKind&&<div className="flex flex-wrap items-end gap-2 rounded-xl bg-slate-50 p-3 sm:col-span-2">
      <Field className="min-w-0 flex-1" label={inlineKind==='category'?'New category name (created active)':'New brand name'}
       help={inlineKind==='category'?'Nayi category yahin banegi aur active bhi ho jayegi, phir apne aap select ho jayegi.':'Naya brand yahin banega aur apne aap select ho jayega.'}>
       <input className={field} value={inlineName} maxLength={240} autoFocus onChange={e=>setInlineName(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'){e.preventDefault();createInline();}}}/></Field>
      <button type="button" className={primary} disabled={busy||!inlineName.trim()} onClick={createInline}>{inlineKind==='category'?'Create & activate category':'Create brand'}</button>
      <button type="button" className={secondary} disabled={busy} onClick={()=>setInlineKind(null)}>Cancel</button></div>}
    </div>
    {sectionTitle('Category specifications','Category ke hisaab se extra jaankari — jaise grade, size ya weight. Star (*) wale bharna zaroori hai.')}
    {specError?<p role="alert" className="text-sm text-rose-700">Category specifications could not load: {specError} Saving stays disabled until they load. <button type="button" className={secondary} onClick={()=>setSpecNonce(n=>n+1)}>Try again</button></p>
     :!specReady&&<p className="text-sm text-slate-500">Select a category and load its definitions.</p>}
    {specReady&&!defs.some(x=>x.active)&&<p className="text-sm text-slate-500">No active typed definitions. Existing legacy values are retained.</p>}
    <div className="grid gap-3 sm:grid-cols-2">{defs.filter(x=>x.active).map(def=>{const v=draft.specification[def.key],locked=draft.physicalIdentityLocked&&v!==undefined;const label=def.label+(def.unitLabel?' ('+def.unitLabel+')':'')+(def.required?' *':'');
     return <Field key={def.key} label={label} help={'Ye jaankari category se aati hai.'+(def.required?' Bharna zaroori hai.':' Khaali chhod sakte ho.')+(locked?' Ye value lock hai kyunki supplier listing ban chuki hai.':'')}>
      {def.valueType==='BOOLEAN'||def.valueType==='CHOICE'
       ?<select aria-label={label} className={field} disabled={locked} required={def.required&&specChanged} value={v===undefined?'':String(v)} onChange={e=>specChange(def.key,e.target.value===''?undefined:def.valueType==='BOOLEAN'?e.target.value==='true':e.target.value)}><option value="">Choose</option>{locked&&v!==undefined&&!(def.valueType==='BOOLEAN'?['true','false']:def.choices??[]).includes(String(v))&&<option value={String(v)}>{def.valueType==='BOOLEAN'?(v?'Yes':'No'):String(v)} (historical value)</option>}{(def.valueType==='BOOLEAN'?['true','false']:def.choices??[]).map(x=><option key={x} value={x}>{def.valueType==='BOOLEAN'?(x==='true'?'Yes':'No'):x}</option>)}</select>
       :<input aria-label={label} className={field} disabled={locked} required={def.required&&specChanged} type={def.valueType==='TEXT'?'text':'number'} step={def.valueType==='INTEGER'?'1':def.valueType==='DECIMAL'?'any':undefined} value={v===undefined?'':String(v)} onChange={e=>specChange(def.key,e.target.value===''?undefined:def.valueType==='TEXT'?e.target.value:Number(e.target.value))}/>}</Field>;})}</div>
    {Object.entries(draft.specification).filter(([key])=>!defs.some(d=>d.key===key&&d.active)).map(([key,v])=><p key={key} className="text-xs text-slate-500">{humanEnumLabel(key)}: {typeof v==='boolean'?(v?'Yes':'No'):String(v)} (retained historical value)</p>)}
    {draft.id&&!draft.active&&<p className="text-sm text-slate-600">Next step: add an approved photo in “Gallery and photos”, then publish this product from here.{onOpenGallery&&<> <button type="button" className={secondary} disabled={busy} onClick={()=>onOpenGallery(draft.id)}>Open gallery photos for this product</button></>}</p>}
    {!draft.id&&<p className="text-sm text-slate-600">Save in an active category first. After saving, add its gallery photo, then publish.</p>}
    <ModalFooter>
     <span className="mr-auto text-xs text-slate-500">Cancel dabane se likha hua nahi udta — “Resume” se wapas khul jayega.</span>
     <button type="button" className={secondary} disabled={busy} onClick={()=>setFormOpen(false)}>Cancel</button>
     <button type="submit" className={primary} disabled={busy||!specReady} aria-busy={busy}>{busy?'Saving…':'Save master product'}</button>
    </ModalFooter>
   </form>
  </Modal>}
  {confirm&&<Modal narrow title="Confirm master change" onClose={()=>setConfirm(null)}>
   <p className="font-bold">Confirm status change</p>
   <p className="my-3 text-sm">Existing product and supplier links will be retained.</p>
   <ModalFooter><button type="button" className={secondary} onClick={()=>setConfirm(null)}>Cancel</button>
    <button type="button" className={primary} onClick={()=>{const target=confirm;setConfirm(null);void run(async()=>{if(target==='family'&&family){const updated=(await api.write<Family>('PATCH',root+'families/'+family.id,{active:!family.active})).data;setSavedFamily(updated);setFamily(old=>old?{...old,active:updated.active}:old);}if(target==='product'&&draft){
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
     const updated=(await api.write<Detail>('PATCH',root+'products/'+draft.id,{active:!draft.active})).data;
     // Only the status changed: keep any unsaved typing in the form.
     setSaved(updated);setDraft(old=>old?{...old,active:updated.active}:old);
    }},'Master status saved.');}}>Confirm status</button></ModalFooter>
  </Modal>}
 </section>;
}
