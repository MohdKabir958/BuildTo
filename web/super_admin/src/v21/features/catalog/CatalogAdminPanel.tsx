import {useCallback,useEffect,useRef,useState} from 'react';
import type {FormEvent} from 'react';
import {Layers3,PackageCheck} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {asPage,assertFreshCursor,cappedPage,mergePage,TruncationBanner} from '../../lib/pagination';
import {CategorySetupPanel} from './CategorySetupPanel';
import {ProductSetupPanel} from './ProductSetupPanel';
import {GalleryAdminPanel} from './GalleryAdminPanel';
import {OfferModerationPanel} from './OfferModerationPanel';
import {SourcingPanel} from './SourcingPanel';
import {EmptyState,Field,HelpTip,ListToolbar,Modal,ModalFooter,PaginationBar,StatusPill,usePaged} from '../../lib/listTemplate';

type Page<T>={items:T[];nextCursor:string|null};
type Category={id:string;name:string;slug:string;active:boolean;parentId:string|null;displayOrder:number};
type Brand={id:string;name:string;slug:string};
type Product={id:string;code:string;name:string;categoryId:string;categoryName:string;categoryActive:boolean;brandId:string|null;brandName:string|null;active:boolean;hsnCode:string|null};
type Listing={id:string;supplierId:string;productId:string;sku:string;unitCode:string;unitPrice:string;taxRateBps:number;status:string;active:boolean;version:number;minOrderQty:string};
type Unit={code:string;name:string};
type Tab='categories'|'brands'|'products'|'listings'|'gallery'|'sourcing';
// One process, one nav row: Category -> Brand -> Master product ->
// Photo -> Publish. Publish is the action on the Master product step
// (after photo approval), not a second list. Listings/suggestions are
// separate work queues after the process steps.
const LABELS:Record<Tab,string>={categories:'1 · Categories',brands:'2 · Brands',products:'3 · Master product',gallery:'4 · Gallery and photos',listings:'Pending listings',sourcing:'Product suggestions'};
const TAB_ORDER:Tab[]=['categories','brands','products','gallery','listings','sourcing'];
const err=(e:unknown)=>e instanceof V21ApiError?
 e.status===409?e.message:
 e.status===403?'You do not have catalog approval permission.':e.message:
 e instanceof Error&&e.message?e.message:'Catalog request failed; check the connection and retry.';
const fieldClass='w-full v21-input';

export function CatalogAdminPanel(){
 const api=useV21Api();
 const [tab,setTab]=useState<Tab>('categories');
 // Visited steps stay mounted (hidden) so unsaved typing survives a
 // step switch; unvisited steps are not loaded early.
 const [visited,setVisited]=useState<Tab[]>(['categories']);
 const goTab=(t:Tab)=>{setVisited(old=>old.includes(t)?old:[...old,t]);setTab(t);};
 const [addOpen,setAddOpen]=useState<'categories'|'brands'|null>(null);
 const [details,setDetails]=useState<{title:string;help:string;rows:[string,string][]}|null>(null);
 const [categories,setCategories]=useState<Category[]>([]);
 const [setupSupported,setSetupSupported]=useState(false);
 const [productSetupSupported,setProductSetupSupported]=useState(false);
 const [gallerySupported,setGallerySupported]=useState(false);
 const [offerModerationSupported,setOfferModerationSupported]=useState(false);
 const [sourcingSupported,setSourcingSupported]=useState(false);
 const [brands,setBrands]=useState<Brand[]>([]);
 const [products,setProducts]=useState<Product[]>([]);
 const [listingsTruncated,setListingsTruncated]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
 const [listings,setListings]=useState<Listing[]>([]);
 const [units,setUnits]=useState<Unit[]>([]);
 const [page,setPage]=useState<Record<'categories'|'brands'|'products',string|null>>({categories:null,brands:null,products:null});
 const [capped,setCapped]=useState<Record<'categories'|'brands'|'products',{truncated:boolean;maybe:boolean}>>({categories:{truncated:false,maybe:false},brands:{truncated:false,maybe:false},products:{truncated:false,maybe:false}});
 const [loading,setLoading]=useState(true);
 const [pendingSections,setPendingSections]=useState<string[]>(['categories','brands','products','listings','units','system']);
 // Sections that have loaded at least once. A later reload (or a
 // failed reload) must never replace their panel with a loading /
 // error placeholder: unmounting it would destroy unsaved typing.
 const [everLoaded,setEverLoaded]=useState<string[]>([]);
 const [failureDetails,setFailureDetails]=useState<Record<string,string>>({});
 const [failed,setFailed]=useState<string[]>([]);
 const [featureError,setFeatureError]=useState(false);
 const [catalogDenied,setCatalogDenied]=useState(false);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [newName,setNewName]=useState('');
 const [newSlug,setNewSlug]=useState('');
 const [conversionProduct,setConversionProduct]=useState('');
 const [fromUnit,setFromUnit]=useState('');
 const [toUnit,setToUnit]=useState('');
 const [multiplier,setMultiplier]=useState('1');
 const [confirm,setConfirm]=useState<{kind:'category'|'product'|'listing';id:string;name:string;active?:boolean;version?:number;decision?:'APPROVE'|'REJECT'}|null>(null);
 const [createRequest,setCreateRequest]=useState<{name:string;brand?:string|null;nonce:number}|null>(null);
 const [galleryProductId,setGalleryProductId]=useState('');
 const [slugTouched,setSlugTouched]=useState(false);
 // Typed Add-popup text is kept per kind: closing the popup (Cancel,
 // X, Escape, backdrop) never discards it; reopening resumes it.
 const addDrafts=useRef<Record<string,{name:string;slug:string;touched:boolean}>>({});
 function openAdd(kind:'categories'|'brands'){
  const kept=addDrafts.current[kind];
  setNewName(kept?.name??'');setNewSlug(kept?.slug??'');
  setSlugTouched(kept?.touched??false);setError('');setAddOpen(kind);
 }
 function closeAdd(){
  if(addOpen)addDrafts.current[addOpen]={name:newName,slug:newSlug,touched:slugTouched};
  setAddOpen(null);
 }
 const seenCursors=useRef<Record<string,Set<string>>>({});

 const load=useCallback(async(signal?:AbortSignal)=>{
  setLoading(true);setPendingSections(['categories','brands','products','listings','units','system']);setFailed([]);setFailureDetails({});setFeatureError(false);setCatalogDenied(false);setError('');
  const run=async(kind:string,work:()=>Promise<void>)=>{
   try{await work();
    if(!signal?.aborted)setEverLoaded(old=>old.includes(kind)?old:[...old,kind]);
   }catch(e){if(!signal?.aborted){
    setFailed(old=>[...old,kind,...(kind==='products'?['gallery']:[])]);
    setFailureDetails(old=>({...old,[kind]:err(e),...(kind==='products'?{gallery:err(e)}:{})}));
    if(kind==='system')setFeatureError(true);
    if(kind==='categories'&&e instanceof V21ApiError&&e.status===403)setCatalogDenied(true);
   }}finally{if(!signal?.aborted)setPendingSections(old=>old.filter(x=>x!==kind));}
  };
  const pageRead=async<T,>(kind:'categories'|'brands'|'products',apply:(items:T[])=>void)=>{
   const r=await api.get<unknown>('/api/v2/admin/catalog/'+kind+'?limit=50',signal);
   const page=cappedPage<T>(r.data,50);
   if(!signal?.aborted){seenCursors.current[kind]=new Set();apply(page.items);setPage(old=>({...old,[kind]:page.nextCursor}));
    setCapped(old=>({...old,[kind]:page.nextCursor?{truncated:false,maybe:false}:page}));}
  };
  await Promise.all([
   run('categories',()=>pageRead<Category>('categories',setCategories)),
   run('brands',()=>pageRead<Brand>('brands',setBrands)),
   run('products',()=>pageRead<Product>('products',setProducts)),
   // Pending listings is a cursor page (legacy bare cap still tolerated).
   run('listings',async()=>{const r=await api.get<unknown>('/api/v2/admin/catalog/listings/pending',signal);const page=cappedPage<Listing>(r.data,100);if(!signal?.aborted){setListings(page.items);setListingsTruncated(page);}}),
   run('units',async()=>{const all:Unit[]=[];let cursor:string|null=null;const seen=new Set<string>();do{const r:{data:unknown}=await api.get<unknown>('/api/v2/catalog/units'+(cursor?'?cursor='+encodeURIComponent(cursor):''),signal);const page=asPage<Unit>(r.data);if(page.items.some((u:Unit)=>!u||typeof u.code!=='string'||typeof u.name!=='string'))throw new Error('Invalid units');all.push(...page.items);cursor=page.nextCursor;if(page.truncated&&!cursor)throw new Error('Units list is truncated and cannot be paged further');if(cursor&&seen.has(cursor))throw new Error('Invalid units pagination');if(cursor)seen.add(cursor);if(all.length>10000)throw new Error('Units list too large');}while(cursor);if(!signal?.aborted)setUnits(all);}),
   run('system',async()=>{const r=await api.get<{apiVersion?:unknown;capabilities?:unknown}>('/api/v2/system',signal);if(!signal?.aborted){
    const caps=r.data?.apiVersion==='v2'&&Array.isArray(r.data.capabilities)?r.data.capabilities:[];
    setSetupSupported(caps.includes('catalog.category-setup'));setProductSetupSupported(caps.includes('catalog.product-setup'));setGallerySupported(caps.includes('catalog.gallery-admin'));setOfferModerationSupported(caps.includes('catalog.offer-moderation'));setSourcingSupported(caps.includes('catalog.sourcing-admin'));
   }})
  ]);
  if(!signal?.aborted)setLoading(false);
 },[api]);
 useEffect(()=>{const c=new AbortController();void load(c.signal);return ()=>c.abort();},[load]);

 async function more(kind:'categories'|'brands'|'products'){
  if(!page[kind]||busy)return;
  setBusy(true);setError('');
  try{
   const nextRaw=await api.get<unknown>('/api/v2/admin/catalog/'+kind+'?limit=50&cursor='+encodeURIComponent(page[kind]!));
   const next={data:cappedPage<Category|Brand|Product>(nextRaw.data,50)};
   const requested=page[kind]!;
   assertFreshCursor(next.data.nextCursor,seenCursors.current[kind]??=new Set(),requested);
   const apply=<T extends {id:string}>(setter:(fn:(prev:T[])=>T[])=>void)=>{
    setter(prev=>{const merged=mergePage(prev,next.data as unknown as Page<T>,requested);
     setPage(p=>({...p,[kind]:merged.nextCursor}));
     setCapped(p=>({...p,[kind]:{truncated:merged.truncated&&!merged.nextCursor,maybe:false}}));return merged.items;});
   };
   if(kind==='categories')apply<Category>(setCategories);
   if(kind==='brands')apply<Brand>(setBrands);
   if(kind==='products')apply<Product>(setProducts);
  }catch(e){setError(err(e));}finally{setBusy(false);}
 }
 async function write(action:()=>Promise<unknown>,message:string){
  setBusy(true);setError('');setNotice('');
  try{await action();await load();setNotice(message);}catch(e){setError(err(e));}
  finally{setBusy(false);}
 }
 function create(event:FormEvent<HTMLFormElement>){
  event.preventDefault();
  if(tab==='categories')void write(async()=>{await api.write('POST','/api/v2/admin/catalog/categories',{name:newName.trim(),slug:newSlug.trim(),displayOrder:0});delete addDrafts.current.categories;setNewName('');setNewSlug('');setSlugTouched(false);setAddOpen(null);},'Inactive category created; publish it explicitly.');
  if(tab==='brands')void write(async()=>{await api.write('POST','/api/v2/admin/catalog/brands',{name:newName.trim(),slug:newSlug.trim()});delete addDrafts.current.brands;setNewName('');setNewSlug('');setSlugTouched(false);setAddOpen(null);},'Brand created.');
 }
 function conversion(event:FormEvent<HTMLFormElement>){
  event.preventDefault();
  void write(()=>api.write('POST','/api/v2/admin/catalog/products/'+encodeURIComponent(conversionProduct)+'/conversions',{
   fromUnit,toUnit,multiplier
  }),'Product unit conversion saved as an exact decimal.');
 }
 function commitConfirm(){
  if(!confirm)return;
  const pending=confirm;setConfirm(null);
  if(pending.kind==='category')
   void write(()=>api.write('PATCH','/api/v2/admin/catalog/categories/'+encodeURIComponent(pending.id),{active:!pending.active}),
    'Category status updated.');
  if(pending.kind==='product'&&pending.active)
   void write(()=>api.write('PATCH','/api/v2/admin/catalog/products/'+encodeURIComponent(pending.id),{active:false}),
    'Product unpublished.');
  if(pending.kind==='product'&&!pending.active)
   void write(async()=>{
    const product=products.find(x=>x.id===pending.id);
    if(product){
     // categoryActive covers only the immediate category; an inactive
     // parent still hides the product, so walk the loaded ancestry too.
     let category=categories.find(x=>x.id===product.categoryId);
     const seen=new Set<string>();
     while(category&&!seen.has(category.id)){
      seen.add(category.id);
      if(!category.active)throw new Error('Activate the category “'+category.name+'” first, then publish this product.');
      category=category.parentId?categories.find(x=>x.id===category!.parentId):undefined;
     }
     if(!product.categoryActive)throw new Error('Activate the category “'+product.categoryName+'” first, then publish this product.');
    }
    if(gallerySupported){
     // Existence truth from the backend flag, never the first page of
     // gallery items (an approved photo beyond it still counts, and a
     // truncated page without one proves nothing).
     const gallery=await api.get<{hasApprovedPhoto?:unknown}>('/api/v2/admin/catalog/products/'+encodeURIComponent(pending.id)+'/gallery');
     if(typeof gallery.data.hasApprovedPhoto!=='boolean')
      throw new Error('Could not verify the approved photo. Reload and retry.');
     if(!gallery.data.hasApprovedPhoto)
      throw new Error('Add an approved photo in “Gallery and photos” first, then publish this product.');
    }
    await api.write('PATCH','/api/v2/admin/catalog/products/'+encodeURIComponent(pending.id),{active:true});
   },'Product published. Suppliers can now switch it on with their own price and stock.');
  if(pending.kind==='listing')
   void write(()=>api.write('POST','/api/v2/admin/catalog/listings/'+encodeURIComponent(pending.id)+'/review',{
    decision:pending.decision,expectedVersion:pending.version
   }),'Supplier listing reviewed using its current version.');
 }
 // --- List-template state: search / filter / sort per fallback list.
 // The setup panels (categories, products) run their own toolbars.
 const [brandSearch,setBrandSearch]=useState(''),[brandSort,setBrandSort]=useState('name-asc');
 const [catSearch,setCatSearch]=useState(''),[catStatus,setCatStatus]=useState('all'),[catSort,setCatSort]=useState('order');
 const [prodSearch,setProdSearch]=useState(''),[prodStatus,setProdStatus]=useState('all'),[prodSort,setProdSort]=useState('name-asc');
 const [listingSearch,setListingSearch]=useState('');
 const byName=(a:{name:string},b:{name:string})=>a.name.localeCompare(b.name);
 const brandRows=[...brands]
  .filter(b=>(b.name+' '+b.slug).toLowerCase().includes(brandSearch.trim().toLowerCase()))
  .sort((a,b)=>brandSort==='name-desc'?byName(b,a):brandSort==='slug'?a.slug.localeCompare(b.slug):byName(a,b));
 const catRows=[...categories]
  .filter(c=>(c.name+' '+c.slug).toLowerCase().includes(catSearch.trim().toLowerCase()))
  .filter(c=>catStatus==='all'||(catStatus==='active')===c.active)
  .sort((a,b)=>catSort==='name-asc'?byName(a,b):catSort==='name-desc'?byName(b,a):a.displayOrder-b.displayOrder||byName(a,b));
 const prodRows=[...products]
  .filter(p=>(p.name+' '+p.code+' '+p.categoryName+' '+(p.brandName??'')).toLowerCase().includes(prodSearch.trim().toLowerCase()))
  .filter(p=>prodStatus==='all'||(prodStatus==='published')===p.active)
  .sort((a,b)=>prodSort==='name-desc'?byName(b,a):prodSort==='code'?a.code.localeCompare(b.code):byName(a,b));
 const listingRows=listings.filter(l=>(l.sku+' '+l.unitCode).toLowerCase().includes(listingSearch.trim().toLowerCase()));
 const brandPaged=usePaged(brandRows,brandSearch+brandSort);
 const catPaged=usePaged(catRows,catSearch+catStatus+catSort);
 const prodPaged=usePaged(prodRows,prodSearch+prodStatus+prodSort);
 const listingPaged=usePaged(listingRows,listingSearch);
 const table='w-full min-w-[550px] text-left text-sm';
 const primaryBtn='rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50';
 const rowBtn='rounded-lg border px-3 py-2 text-xs font-semibold disabled:opacity-50';
 const statusFilter=(label:string,value:string,onChange:(v:string)=>void,options:[string,string][],help:string)=>
  <Field label={label} help={help}><select className="v21-input mt-1 w-auto" value={value} onChange={e=>onChange(e.target.value)}>
   {options.map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></Field>;
 const loadMore=(kind:'categories'|'brands'|'products')=>page[kind]&&
  <button type="button" onClick={()=>void more(kind)} disabled={busy} className="mt-3 rounded-lg border px-4 py-2 text-sm font-semibold disabled:opacity-50">
   {busy?'Loading…':'Load more '+kind}</button>;
 const truncation=(kind:'categories'|'brands'|'products',shown:number)=>
  capped[kind].truncated&&!page[kind]&&<TruncationBanner maybe={capped[kind].maybe} shown={shown} label={kind}/>;

 // One tab's content. Visited tabs stay mounted (hidden) below, so
 // unsaved typing in a step is never lost by switching steps.
 function tabContent(t:Tab){
  if(catalogDenied)return <p role="alert" className="mt-5">You do not have catalog approval permission.</p>;
  const sectionKey=t==='gallery'?'products':t;
  // First load only: once a section has loaded, keep its panel mounted
  // through every reload so unsaved drafts are never replaced.
  if(pendingSections.includes(sectionKey)&&!everLoaded.includes(sectionKey))
   return <p role="status" className="mt-5 text-sm text-slate-500">Loading {LABELS[t]}…</p>;
  if(failed.includes(t)&&!everLoaded.includes(sectionKey)
   &&!(t==='listings'&&offerModerationSupported))
   return <p role="alert" className="mt-5">Could not load {LABELS[t]}. {failureDetails[t]||'Check your connection and retry.'} Other sections above still work. <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Try again</button></p>;
  if(t==='categories'){
   if(setupSupported)return <div className="mt-5 min-w-0">
    {failed.includes('units')&&<p role="alert" className="mb-3 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">Selling units could not load ({failureDetails.units||'check your connection'}), so unit choices below may be empty. Categories themselves still work. <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Try again</button></p>}
    <CategorySetupPanel units={units}/></div>;
   return <div className="mt-5 space-y-3">
    <p role="status" className="rounded-lg bg-slate-50 p-3 text-sm text-slate-600">Advanced category setup is not enabled by the connected API. Existing category controls remain available.</p>
    <ListToolbar searchLabel="Search categories" searchHelp="Naam ya code likho, list turant chhanti jayegi. Sirf screen par loaded categories me khojta hai."
     searchValue={catSearch} onSearch={setCatSearch} placeholder="e.g. Cement"
     filters={statusFilter('Category status',catStatus,setCatStatus,[['all','All statuses'],['active','Active'],['inactive','Inactive']],'Active category customer ko dikhti hai. Inactive chhupi rehti hai.')}
     sort={{label:'Sort categories',help:'List kis order me dikhe — naam se ya display order se.',value:catSort,onChange:setCatSort,
      options:[{value:'order',label:'Display order'},{value:'name-asc',label:'Name A–Z'},{value:'name-desc',label:'Name Z–A'}]}}
     countText={catRows.length+' of '+categories.length+' categories shown'}
     action={<button type="button" className={primaryBtn} disabled={busy} onClick={()=>openAdd('categories')}>+ Add category</button>}/>
    {catRows.length?<div className="overflow-x-auto"><table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Category</th><th>Slug</th><th>Status</th><th className="text-right">Actions</th></tr></thead>
     <tbody>{catPaged.pageItems.map(c=><tr key={c.id} className="border-b border-slate-100"><td className="py-3 font-semibold">{c.name}</td><td>{c.slug}</td>
      <td><StatusPill text={c.active?'Active':'Inactive'} tone={c.active?'green':'slate'}/></td>
      <td className="space-x-2 text-right"><button type="button" aria-label={'View details of '+c.name} className={rowBtn} onClick={()=>setDetails({title:c.name,help:'Category ki jaankari. Active matlab customer ko dikhegi, inactive matlab chhupi rahegi.',rows:[['Name',c.name],['Code (slug)',c.slug],['Status',c.active?'Active':'Inactive'],['Display order',String(c.displayOrder)]]})}>Details</button>
      <button type="button" disabled={busy} onClick={()=>setConfirm({kind:'category',id:c.id,name:c.name,active:c.active})} className={rowBtn}>{c.active?'Deactivate':'Activate'}</button></td></tr>)}</tbody></table></div>
     :<EmptyState title={categories.length?'No category matches':'No categories yet'}
       text={categories.length?'Search ya status filter badal kar dekho.':'Pehli category banao — jaise Cement, Steel, Paint. Upar “Add category” dabao.'}/>}
    <PaginationBar label="categories" paged={catPaged}/>{truncation('categories',categories.length)}{loadMore('categories')}
   </div>;
  }
  if(t==='brands')return <div className="mt-5 space-y-3">
   <ListToolbar searchLabel="Search brands" searchHelp="Brand ka naam ya code likho, list turant chhanti jayegi."
    searchValue={brandSearch} onSearch={setBrandSearch} placeholder="e.g. Birla"
    sort={{label:'Sort brands',help:'List kis order me dikhe — naam se ya code se.',value:brandSort,onChange:setBrandSort,
     options:[{value:'name-asc',label:'Name A–Z'},{value:'name-desc',label:'Name Z–A'},{value:'slug',label:'Code A–Z'}]}}
    countText={brandRows.length+' of '+brands.length+' brands shown'}
    action={<button type="button" className={primaryBtn} disabled={busy} onClick={()=>openAdd('brands')}>+ Add brand</button>}/>
   {brandRows.length?<div className="overflow-x-auto"><table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Brand</th><th>Slug</th><th className="text-right">Actions</th></tr></thead>
    <tbody>{brandPaged.pageItems.map(b=><tr key={b.id} className="border-b border-slate-100"><td className="py-3 font-semibold">{b.name}</td><td>{b.slug}</td>
     <td className="text-right"><button type="button" aria-label={'View details of '+b.name} className={rowBtn} onClick={()=>setDetails({title:b.name,help:'Brand ki jaankari. Brand ka naam ya code badalna abhi system me nahi hai — galat brand ho to naya banao aur product me woh chuno.',rows:[['Name',b.name],['Code (slug)',b.slug]]})}>Details</button></td></tr>)}</tbody></table></div>
    :<EmptyState title={brands.length?'No brand matches':'No brands yet'}
      text={brands.length?'Search badal kar dekho.':'Pehla brand banao — jaise Birla A1, UltraTech. Upar “Add brand” dabao. Bina brand ke product bhi ban sakta hai (Unbranded).'}/>}
   <PaginationBar label="brands" paged={brandPaged}/>{truncation('brands',brands.length)}{loadMore('brands')}
  </div>;
  if(t==='products')return <div className="mt-5 space-y-4">
   {!productSetupSupported&&<p className="rounded-xl bg-slate-50 p-4 text-sm text-slate-600">{pendingSections.includes('system')?'Checking whether master product setup is enabled on this API… The product list below is read from the API as-is.':featureError?'Could not verify master product setup on this API. The product list and publish controls below still work; Refresh to recheck setup.':'Advanced product setup is not enabled by the connected API. The product list and publish controls below still work.'}</p>}
   {productSetupSupported
    ?<ProductSetupPanel createRequest={createRequest} photoGateSupported={gallerySupported} onOpenGallery={productId=>{if(productId)setGalleryProductId(productId);goTab('gallery');}}/>
    :<div className="space-y-3">
     <ListToolbar searchLabel="Search products" searchHelp="Product naam, code, category ya brand likho, list turant chhanti jayegi."
      searchValue={prodSearch} onSearch={setProdSearch} placeholder="e.g. Cement 50 kg"
      filters={statusFilter('Product status',prodStatus,setProdStatus,[['all','All statuses'],['published','Published'],['unpublished','Not published']],'Published product supplier switch-on kar sakta hai. Not published abhi chhupa hai.')}
      sort={{label:'Sort products',help:'List kis order me dikhe — naam se ya code se.',value:prodSort,onChange:setProdSort,
       options:[{value:'name-asc',label:'Name A–Z'},{value:'name-desc',label:'Name Z–A'},{value:'code',label:'Code A–Z'}]}}
      countText={prodRows.length+' of '+products.length+' products shown'}/>
     {prodRows.length?<div className="overflow-x-auto"><table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Product</th><th>Category / brand</th><th>Status</th><th className="text-right">Actions</th></tr></thead>
      <tbody>{prodPaged.pageItems.map(p=><tr key={p.id} className="border-b border-slate-100"><td className="py-3"><b>{p.name}</b><span className="block text-xs text-slate-500">{p.code} · HSN {p.hsnCode||'not set'}</span></td>
       <td>{p.categoryName}{p.categoryActive?'':' (category inactive)'} / {p.brandName||'Unbranded'}</td>
       <td><StatusPill text={p.active?'Published':'Not published'} tone={p.active?'green':'amber'}/></td>
       <td className="space-x-2 text-right"><button type="button" aria-label={'View details of '+p.name} className={rowBtn} onClick={()=>setDetails({title:p.name,help:'Master product ki jaankari. Publish karne se pehle category active aur approved photo dono chahiye.',rows:[['Name',p.name],['Code',p.code],['Category',p.categoryName+(p.categoryActive?'':' (inactive)')],['Brand',p.brandName||'Unbranded'],['HSN code',p.hsnCode||'Not set'],['Status',p.active?'Published':'Not published']]})}>Details</button>
       {!p.active&&gallerySupported&&<button type="button" onClick={()=>{setGalleryProductId(p.id);goTab('gallery');}} className={rowBtn}>Add photo</button>}
       <button type="button" onClick={()=>setConfirm({kind:'product',id:p.id,name:p.name,active:p.active})} className={rowBtn}>{p.active?'Deactivate':'Publish'}</button></td></tr>)}</tbody></table></div>
      :<EmptyState title={products.length?'No product matches':'No master products yet'}
        text={products.length?'Search ya status filter badal kar dekho.':'Abhi koi master product nahi hai.'}/>}
     <PaginationBar label="products" paged={prodPaged}/>{truncation('products',products.length)}{loadMore('products')}
    </div>}
   {(failed.includes('units')||failed.includes('products'))
    ?<p role="alert" className="rounded-[24px] border border-rose-200 bg-rose-50 p-5 text-sm text-rose-700">Exact product unit conversion is unavailable because {failed.includes('units')?'selling units':'products'} could not load. The master product step above is unaffected. <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Try again</button></p>
    :!pendingSections.includes('units')&&<details className="rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8"><summary className="cursor-pointer font-bold">Advanced: exact product unit conversion</summary><form onSubmit={conversion} className="mt-4">
     <div className="flex items-center gap-2"><PackageCheck size={18}/><h3 className="font-bold">Exact product unit conversion</h3>
      <HelpTip label="Unit conversion" text="Ek unit ko dusri me badalna — jaise 1 bag = 50 kg. Ye sirf pehle se bane product ke liye hai."/></div>
     <p className="mt-2 text-xs text-slate-500">This only converts units for a product that already exists, such as bag to kg.</p>
     <div className="mt-4 grid gap-3 sm:grid-cols-4">
      <Field label="Product" help="Kis product ke unit badalne hain, woh chuno.">
       <select className={fieldClass+' mt-1'} required value={conversionProduct} onChange={e=>setConversionProduct(e.target.value)}><option value="">Choose</option>{products.map(p=><option value={p.id} key={p.id}>{p.name}</option>)}</select></Field>
      <Field label="From" help="Purani unit — jisse badalna hai, jaise Bag.">
       <select className={fieldClass+' mt-1'} required value={fromUnit} onChange={e=>setFromUnit(e.target.value)}><option value="">Choose</option>{units.map(u=><option value={u.code} key={u.code}>{u.name} ({u.code})</option>)}</select></Field>
      <Field label="To" help="Nayi unit — jisme badalna hai, jaise Kg.">
       <select className={fieldClass+' mt-1'} required value={toUnit} onChange={e=>setToUnit(e.target.value)}><option value="">Choose</option>{units.map(u=><option value={u.code} key={u.code}>{u.name} ({u.code})</option>)}</select></Field>
      <Field label="Exact multiplier" help="1 purani unit = kitni nayi unit. Jaise 1 bag = 50 kg, to yahan 50 likho.">
       <input className={fieldClass+' mt-1'} required pattern="[0-9]+(\.[0-9]{1,9})?" value={multiplier} onChange={e=>setMultiplier(e.target.value)}/></Field>
     </div>
     {(page.products||capped.products.truncated)&&<span role="status" className="mt-2 block text-xs font-semibold text-amber-900">Showing the first {products.length} products. {capped.products.maybe?'More may exist':'More exist'} — load more products in the Products tab to reach them.</span>}
     <button type="submit" disabled={busy||!conversionProduct||!fromUnit||!toUnit||fromUnit===toUnit} className="mt-3 rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Add conversion</button>
    </form></details>}
  </div>;
  if(t==='gallery'){
   if(!gallerySupported)return <p role="status" className="mt-5 rounded-xl bg-slate-50 p-4 text-sm text-slate-600">{pendingSections.includes('system')?'Checking whether the photo gallery is enabled on this API…':featureError?'Could not verify the photo gallery on this API. Refresh to try again — this tab stays visible so the state is never hidden.':'The photo gallery is not enabled by the connected API (staging may still be on an older build), so photos cannot be added or approved here yet. Refresh after the API updates.'} <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Refresh</button></p>;
   return <GalleryAdminPanel products={products} moreProducts={page.products?()=>void more('products'):undefined} loadingProducts={busy} initialProductId={galleryProductId}/>;
  }
  if(t==='sourcing'){
   if(!sourcingSupported)return <p role="status" className="mt-5 rounded-xl bg-slate-50 p-4 text-sm text-slate-600">{pendingSections.includes('system')?'Checking whether product suggestions are enabled on this API…':featureError?'Could not verify product suggestions on this API. Refresh to try again — this tab stays visible so the state is never hidden.':'Product suggestions are not enabled by the connected API (staging may still be on an older build). Refresh after the API updates.'} <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Refresh</button></p>;
   return <div className="mt-5"><SourcingPanel onCreateProduct={productSetupSupported?(name,brand)=>{setCreateRequest({name,brand,nonce:Date.now()});goTab('products');setNotice('Create the master product for “'+name+'”'+(brand?' (brand asked: '+brand+')':'')+', add its gallery photo, publish it, then link it back in Product suggestions.');}:undefined}/></div>;
  }
  // Pending listings (fallback queue; offer moderation has its own panel).
  if(offerModerationSupported)return <div className="mt-5"><OfferModerationPanel/></div>;
  return <div className="mt-5 space-y-3">
   <ListToolbar searchLabel="Search listings" searchHelp="Supplier listing ka SKU ya unit likho, list chhanti jayegi."
    searchValue={listingSearch} onSearch={setListingSearch} placeholder="e.g. CEM-100"
    countText={listingRows.length+' of '+listings.length+' pending listings shown'}/>
   {listingsTruncated.truncated&&<TruncationBanner maybe={listingsTruncated.maybe} shown={listings.length} label="pending listings"/>}
   {listingRows.length?<div className="overflow-x-auto"><table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Listing</th><th>Exact unit price</th><th>Version</th><th className="text-right">Moderation</th></tr></thead>
    <tbody>{listingPaged.pageItems.map(l=><tr key={l.id} className="border-b border-slate-100"><td className="py-3"><b>{l.sku}</b><span className="block text-xs text-slate-500">Supplier {l.supplierId.slice(0,8)}… · {l.unitCode}</span></td><td>INR {l.unitPrice} / {l.unitCode}</td><td>{l.version}</td>
     <td className="space-x-2 text-right">{(['APPROVE','REJECT'] as const).map(decision=><button type="button" key={decision} className="rounded-lg border px-3 py-2 text-xs font-bold" onClick={()=>setConfirm({kind:'listing',id:l.id,name:l.sku,version:l.version,decision})}>{decision==='APPROVE'?'Approve':'Reject'}</button>)}</td></tr>)}</tbody></table></div>
    :<EmptyState title={listings.length?'No listing matches':'No pending listings'}
      text={listings.length?'Search badal kar dekho.':'Supplier ki koi listing approval ke liye ruki nahi hai. Sab clear hai.'}/>}
   <PaginationBar label="listings" paged={listingPaged}/>
  </div>;
 }

 return <div className="min-w-0 w-full space-y-6">
  <section className="v21-surface min-w-0 w-full rounded-[24px] border border-slate-200 bg-white p-[12px] shadow-sm sm:p-8">
   <div className="flex flex-wrap justify-between gap-3"><div className="flex items-center gap-3">
    <Layers3 className="text-[#174C86]"/><div>
     <span className="flex items-center gap-2"><h2 className="text-xl font-extrabold tracking-tight text-[#173251]">Construction materials catalog</h2>
      <HelpTip label="Master catalog" text="Ye master list hai jo admin banata hai — category, brand, product aur photo. Supplier sirf published product ko switch-on karke apni price aur stock lagata hai."/></span>
     <p className="text-sm text-slate-500">Admin creates the master catalog. Suppliers only switch a product on and set their own price, stock and delivery terms.</p></div>
   </div></div>
   <p className="mt-4 flex items-center gap-2 text-xs font-semibold text-slate-600">Process: Category → Brand → Master product → Photo → Publish. Publish happens on the Master product step, only when its category is active and it has an approved gallery photo.
    <HelpTip label="Catalog process" text="Order yahi rakho: pehle category, phir brand, phir product, phir photo, aakhir me publish. Step badalne se likha hua kaam nahi udta — wapas aane par waisa hi milega."/></p>
   <div className="mt-3 flex flex-wrap gap-2" role="tablist" aria-label="Catalog process: Category, Brand, Master product, Photo, Publish">
    {TAB_ORDER.map(t=><button type="button" key={t} role="tab" aria-selected={tab===t}
     className={'rounded-lg px-4 py-2 text-sm font-bold '+(tab===t?'bg-[#174C86] text-white':'border border-slate-200 text-slate-700')}
     onClick={()=>{goTab(t);setConfirm(null);}}>{t==='listings'&&offerModerationSupported?'Supplier offers':LABELS[t]}{t==='listings'&&!offerModerationSupported?' ('+listings.length+')':''}</button>)}
   </div>
   {error&&!addOpen&&<p role="alert" className="mt-4 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
   {notice&&<p role="status" className="mt-4 rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
   {featureError&&<p role="alert">Could not verify advanced catalog features. Refresh to try again.</p>}
   {TAB_ORDER.filter(t=>visited.includes(t)).map(t=>
    <div key={t} hidden={tab!==t}>{tabContent(t)}</div>)}
  </section>
  {addOpen&&<Modal title={addOpen==='categories'?'Add category':'Add brand'}
   subtitle={addOpen==='categories'?'Nayi category pehle inactive banti hai. Ready ho tab use activate karo.':'Brand banne ke baad product me chuna ja sakta hai.'}
   help={addOpen==='categories'?'Category matlab material ka group — jaise Cement, Steel, Paint. Product hamesha ek category me rehta hai.':'Brand matlab company ka naam — jaise Birla A1 ya UltraTech. Bina brand ka product Unbranded rehta hai.'}
   onClose={()=>{if(!busy)closeAdd();}}>
   <form onSubmit={create} className="space-y-4">
    {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
    <Field label="Name" help={addOpen==='categories'?'Category ka saaf naam likho jo customer ko samajh aaye — jaise Cement.':'Brand ka pura naam likho — jaise Birla A1.'}>
     <input className={fieldClass+' mt-1'} autoFocus value={newName} onChange={e=>{setNewName(e.target.value);if(!slugTouched)setNewSlug(e.target.value.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,''));}} required maxLength={240}/></Field>
    <Field label="Code (URL slug, auto-filled)" help="Chhota code jo link me use hota hai. Naam se apne aap banta hai — aam taur par badalne ki zaroorat nahi."
     hint="Sirf chhote akshar, number aur beech me dash (-) chalega.">
     <input className={fieldClass+' mt-1'} value={newSlug} onChange={e=>{setSlugTouched(true);setNewSlug(e.target.value);}} required maxLength={140} pattern="[a-z0-9]+(-[a-z0-9]+)*"/></Field>
    <ModalFooter>
     <button type="button" disabled={busy} onClick={closeAdd} className="v21-outline-button disabled:opacity-50">Cancel</button>
     <span className="mr-auto text-xs text-slate-500">Cancel keeps what you typed. Open Add again to continue.</span>
     <button type="submit" disabled={busy} className={primaryBtn}>{busy?'Creating…':'Create '+(addOpen==='categories'?'category':'brand')}</button>
    </ModalFooter>
   </form>
  </Modal>}
  {details&&<Modal title={details.title} help={details.help} onClose={()=>setDetails(null)}>
   <dl className="divide-y divide-slate-100">
    {details.rows.map(([label,value])=><div key={label} className="grid grid-cols-[140px_1fr] gap-3 py-2.5 text-sm">
     <dt className="font-bold text-slate-500">{label}</dt><dd className="min-w-0 break-words font-semibold text-slate-800">{value}</dd></div>)}
   </dl>
   <ModalFooter><button type="button" onClick={()=>setDetails(null)} className={primaryBtn}>Close</button></ModalFooter>
  </Modal>}
  {confirm&&<div role="dialog" aria-modal="true" aria-label="Confirm catalog change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
   <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-lg"><h3 className="text-lg font-bold">Confirm catalog change</h3>
    <p className="mt-3 text-sm text-slate-600">Change {confirm.name}? This action affects marketplace catalog visibility and may be rejected if dependent records exist.</p>
    <div className="mt-5 flex gap-3"><button type="button" disabled={busy} onClick={commitConfirm} className="rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white">Confirm</button>
     <button type="button" onClick={()=>setConfirm(null)} className="rounded-lg border px-4 py-2 text-sm font-semibold">Cancel</button></div>
   </div>
  </div>}
 </div>;
}
