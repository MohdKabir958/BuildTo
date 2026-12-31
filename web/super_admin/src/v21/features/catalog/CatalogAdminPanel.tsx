import {useCallback,useEffect,useRef,useState} from 'react';
import type {FormEvent} from 'react';
import {Layers3,PackageCheck,RefreshCw} from 'lucide-react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {asPage,assertFreshCursor,cappedPage,mergePage,TruncationBanner} from '../../lib/pagination';
import {CategorySetupPanel} from './CategorySetupPanel';
import {ProductSetupPanel} from './ProductSetupPanel';
import {GalleryAdminPanel} from './GalleryAdminPanel';
import {OfferModerationPanel} from './OfferModerationPanel';
import {SourcingPanel} from './SourcingPanel';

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
 const seenCursors=useRef<Record<string,Set<string>>>({});

 const load=useCallback(async(signal?:AbortSignal)=>{
  setLoading(true);setPendingSections(['categories','brands','products','listings','units','system']);setFailed([]);setFailureDetails({});setFeatureError(false);setCatalogDenied(false);setError('');
  const run=async(kind:string,work:()=>Promise<void>)=>{
   try{await work();}catch(e){if(!signal?.aborted){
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
  if(tab==='categories')void write(async()=>{await api.write('POST','/api/v2/admin/catalog/categories',{name:newName.trim(),slug:newSlug.trim(),displayOrder:0});setNewName('');setNewSlug('');setSlugTouched(false);},'Inactive category created; publish it explicitly.');
  if(tab==='brands')void write(async()=>{await api.write('POST','/api/v2/admin/catalog/brands',{name:newName.trim(),slug:newSlug.trim()});setNewName('');setNewSlug('');setSlugTouched(false);},'Brand created.');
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
 const table='w-full min-w-[550px] text-left text-sm';
 return <div className="min-w-0 w-full space-y-6">
  <section className="v21-surface min-w-0 w-full rounded-[24px] border border-slate-200 bg-white p-[12px] shadow-sm sm:p-8">
   <div className="flex flex-wrap justify-between gap-3"><div className="flex items-center gap-3">
    <Layers3 className="text-[#174C86]"/><div><h2 className="text-xl font-extrabold tracking-tight text-[#173251]">Construction materials catalog</h2>
     <p className="text-sm text-slate-500">Admin creates the master catalog. Suppliers only switch a product on and set their own price, stock and delivery terms.</p></div>
   </div><button type="button" disabled={loading||busy} onClick={()=>void load()} className="v21-outline-button disabled:opacity-50"><RefreshCw size={16} className="mr-2 inline"/>Refresh</button></div>
   <p className="mt-4 text-xs font-semibold text-slate-600">Process: Category → Brand → Master product → Photo → Publish. Publish happens on the Master product step, only when its category is active and it has an approved gallery photo.</p>
   <div className="mt-3 flex flex-wrap gap-2" role="tablist" aria-label="Catalog process: Category, Brand, Master product, Photo, Publish">
    {TAB_ORDER.map(t=><button type="button" key={t} role="tab" aria-selected={tab===t}
     className={'rounded-lg px-4 py-2 text-sm font-bold '+(tab===t?'bg-[#174C86] text-white':'border border-slate-200 text-slate-700')}
     onClick={()=>{setTab(t);setConfirm(null);}}>{t==='listings'&&offerModerationSupported?'Supplier offers':LABELS[t]}{t==='listings'&&!offerModerationSupported?' ('+listings.length+')':''}</button>)}
   </div>
   {error&&<p role="alert" className="mt-4 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}
   {notice&&<p role="status" className="mt-4 rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
   {featureError&&<p role="alert">Could not verify advanced catalog features. Refresh to try again.</p>}
   {catalogDenied?<p role="alert">You do not have catalog approval permission.</p>:pendingSections.includes(tab==='gallery'?'products':tab)?<p role="status" className="mt-5 text-sm text-slate-500">Loading {LABELS[tab]}…</p>:failed.includes(tab)&&!(tab==='listings'&&offerModerationSupported)?<p role="alert" className="mt-5">Could not load {LABELS[tab]}. {failureDetails[tab]||'Check your connection and retry.'} Other sections above still work. <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Try again</button></p>:
   <>
    {(tab==='brands'||(tab==='categories'&&!setupSupported))&&<form onSubmit={create} className="mt-5 grid min-w-0 grid-cols-[minmax(0,1fr)] items-end gap-3 rounded-xl bg-slate-50 p-[12px] sm:grid-cols-2 sm:p-4">
     <label className="block min-w-0 text-xs font-bold">Name<input className={fieldClass+' mt-1'} value={newName} onChange={e=>{setNewName(e.target.value);if(!slugTouched)setNewSlug(e.target.value.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,''));}} required maxLength={240}/></label>
     <label className="block min-w-0 text-xs font-bold">Code (URL slug, auto-filled)<input className={fieldClass+' mt-1'} value={newSlug} onChange={e=>{setSlugTouched(true);setNewSlug(e.target.value);}} required maxLength={140} pattern="[a-z0-9]+(-[a-z0-9]+)*"/></label>
     <button type="submit" disabled={busy} className="rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Create {tab==='categories'?'category':'brand'}</button>
    </form>}
    {tab==='products'&&!productSetupSupported&&<p className="mt-5 rounded-xl bg-slate-50 p-4 text-sm text-slate-600">{pendingSections.includes('system')?'Checking whether master product setup is enabled on this API… The product list below is read from the API as-is.':featureError?'Could not verify master product setup on this API. The product list and publish controls below still work; Refresh to recheck setup.':'Advanced product setup is not enabled by the connected API. The product list and publish controls below still work.'}</p>}
    {tab==='products'&&productSetupSupported&&<ProductSetupPanel createRequest={createRequest} photoGateSupported={gallerySupported} onOpenGallery={productId=>{if(productId)setGalleryProductId(productId);setTab('gallery');}}/>}
    {tab==='sourcing'&&!sourcingSupported&&<p role="status" className="mt-5 rounded-xl bg-slate-50 p-4 text-sm text-slate-600">{pendingSections.includes('system')?'Checking whether product suggestions are enabled on this API…':featureError?'Could not verify product suggestions on this API. Refresh to try again — this tab stays visible so the state is never hidden.':'Product suggestions are not enabled by the connected API (staging may still be on an older build). Refresh after the API updates.'} <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Refresh</button></p>}
    {tab==='sourcing'&&sourcingSupported&&<SourcingPanel onCreateProduct={productSetupSupported?(name,brand)=>{setCreateRequest({name,brand,nonce:Date.now()});setTab('products');setNotice('Create the master product for “'+name+'”'+(brand?' (brand asked: '+brand+')':'')+', add its gallery photo, publish it, then link it back in Product suggestions.');}:undefined}/>}
    {tab==='gallery'&&!gallerySupported&&<p role="status" className="mt-5 rounded-xl bg-slate-50 p-4 text-sm text-slate-600">{pendingSections.includes('system')?'Checking whether the photo gallery is enabled on this API…':featureError?'Could not verify the photo gallery on this API. Refresh to try again — this tab stays visible so the state is never hidden.':'The photo gallery is not enabled by the connected API (staging may still be on an older build), so photos cannot be added or approved here yet. Refresh after the API updates.'} <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Refresh</button></p>}
    {tab==='gallery'&&gallerySupported&&<GalleryAdminPanel products={products} moreProducts={page.products?()=>void more('products'):undefined} loadingProducts={busy} initialProductId={galleryProductId}/>}
    <div className={'mt-5 min-w-0 '+(tab==='categories'?'':'overflow-x-auto')}>
     {tab==='categories'&&setupSupported&&failed.includes('units')&&<p role="alert" className="mb-3 rounded-lg bg-rose-50 p-3 text-sm text-rose-700">Selling units could not load ({failureDetails.units||'check your connection'}), so unit choices below may be empty. Categories themselves still work. <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Try again</button></p>}
     {tab==='categories'&&setupSupported&&<CategorySetupPanel units={units}/>}
     {tab==='categories'&&!setupSupported&&<><p role="status" className="mb-3 rounded-lg bg-slate-50 p-3 text-sm text-slate-600">Advanced category setup is not enabled by the connected API. Existing category controls remain available.</p><div className="overflow-x-auto"><table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Category</th><th>Slug</th><th>Status</th><th className="text-right">Action</th></tr></thead><tbody>{categories.map(c=><tr key={c.id} className="border-b border-slate-100"><td className="py-3 font-semibold">{c.name}</td><td>{c.slug}</td><td>{c.active?'Active':'Inactive'}</td><td className="text-right"><button type="button" disabled={busy} onClick={()=>setConfirm({kind:'category',id:c.id,name:c.name,active:c.active})} className="rounded-lg border px-3 py-2 text-xs font-semibold">{c.active?'Deactivate':'Activate'}</button></td></tr>)}</tbody></table></div>{!categories.length&&<p className="py-6 text-sm text-slate-500">No entries in this section.</p>}</>}
     {tab==='brands'&&<table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Brand</th><th>Slug</th></tr></thead><tbody>
      {brands.map(b=><tr key={b.id} className="border-b border-slate-100"><td className="py-3 font-semibold">{b.name}</td><td>{b.slug}</td></tr>)}</tbody></table>}
     {tab==='products'&&!productSetupSupported&&<table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Product</th><th>Category / brand</th><th>Status</th><th className="text-right">Action</th></tr></thead><tbody>
      {products.map(p=><tr key={p.id} className="border-b border-slate-100"><td className="py-3"><b>{p.name}</b><span className="block text-xs text-slate-500">{p.code} · HSN {p.hsnCode||'not set'}</span></td><td>{p.categoryName}{p.categoryActive?'':' (category inactive)'} / {p.brandName||'Unbranded'}</td><td>{p.active?'Published':'Not published'}</td><td className="space-x-2 text-right">{!p.active&&gallerySupported&&<button type="button" onClick={()=>{setGalleryProductId(p.id);setTab('gallery');}} className="rounded-lg border px-3 py-2 text-xs font-semibold">Add photo</button>}<button type="button" onClick={()=>setConfirm({kind:'product',id:p.id,name:p.name,active:p.active})} className="rounded-lg border px-3 py-2 text-xs font-semibold">{p.active?'Deactivate':'Publish'}</button></td></tr>)}</tbody></table>}
     {tab==='listings'&&offerModerationSupported&&<OfferModerationPanel/>}
     {tab==='listings'&&!offerModerationSupported&&listingsTruncated.truncated&&<TruncationBanner maybe={listingsTruncated.maybe} shown={listings.length} label="pending listings"/>}
     {tab==='listings'&&!offerModerationSupported&&<table className={table}><thead><tr className="border-b text-xs uppercase text-slate-500"><th className="pb-2">Listing</th><th>Exact unit price</th><th>Version</th><th className="text-right">Moderation</th></tr></thead><tbody>
      {listings.map(l=><tr key={l.id} className="border-b border-slate-100"><td className="py-3"><b>{l.sku}</b><span className="block text-xs text-slate-500">Supplier {l.supplierId.slice(0,8)}… · {l.unitCode}</span></td><td>INR {l.unitPrice} / {l.unitCode}</td><td>{l.version}</td><td className="space-x-2 text-right">{(['APPROVE','REJECT'] as const).map(decision=><button type="button" key={decision} className="rounded-lg border px-3 py-2 text-xs font-bold" onClick={()=>setConfirm({kind:'listing',id:l.id,name:l.sku,version:l.version,decision})}>{decision==='APPROVE'?'Approve':'Reject'}</button>)}</td></tr>)}</tbody></table>}
     {((tab==='brands'&&brands.length===0)||(tab==='products'&&!productSetupSupported&&products.length===0)||(tab==='listings'&&!offerModerationSupported&&listings.length===0))&&
      <p className="py-6 text-sm text-slate-500">No entries in this section.</p>}
    </div>
    {(tab==='categories'||tab==='brands'||tab==='products')&&capped[tab].truncated&&!page[tab]&&<TruncationBanner maybe={capped[tab].maybe} shown={tab==='categories'?categories.length:tab==='brands'?brands.length:products.length} label={tab}/>}{tab!=='sourcing'&&tab!=='gallery'&&tab!=='listings'&&(tab!=='categories'||!setupSupported)&&(tab!=='products'||!productSetupSupported)&&page[tab]&&<button type="button" onClick={()=>void more(tab)} disabled={busy} className="mt-3 rounded-lg border px-4 py-2 text-sm font-semibold disabled:opacity-50">Load more {tab}</button>}
   </>}
  </section>
  {tab==='products'&&!catalogDenied&&(failed.includes('units')||failed.includes('products'))&&<p role="alert" className="rounded-[24px] border border-rose-200 bg-rose-50 p-5 text-sm text-rose-700">Exact product unit conversion is unavailable because {failed.includes('units')?'selling units':'products'} could not load. The master product step above is unaffected. <button type="button" disabled={loading||busy} className="v21-outline-button" onClick={()=>void load()}>Try again</button></p>}
  {tab==='products'&&!catalogDenied&&!pendingSections.includes('products')&&!pendingSections.includes('units')&&!failed.includes('products')&&!failed.includes('units')&&<form onSubmit={conversion} className="v21-surface rounded-[24px] border border-slate-200 bg-white p-6 shadow-sm sm:p-8">
   <div className="flex items-center gap-2"><PackageCheck size={18}/><h3 className="font-bold">Exact product unit conversion</h3></div>
   <p className="mt-2 text-xs text-slate-500">This only converts units for a product that already exists, such as bag to kg.</p>
   <div className="mt-4 grid gap-3 sm:grid-cols-4">
    <label className="text-xs font-bold">Product<select className={fieldClass+' mt-1'} required value={conversionProduct} onChange={e=>setConversionProduct(e.target.value)}><option value="">Choose</option>{products.map(p=><option value={p.id} key={p.id}>{p.name}</option>)}</select>{(page.products||capped.products.truncated)&&<span role="status" className="mt-1 block text-xs font-semibold text-amber-900">Showing the first {products.length} products. {capped.products.maybe?'More may exist':'More exist'} — load more products in the Products tab to reach them.</span>}</label>
    <label className="text-xs font-bold">From<select className={fieldClass+' mt-1'} required value={fromUnit} onChange={e=>setFromUnit(e.target.value)}><option value="">Choose</option>{units.map(u=><option value={u.code} key={u.code}>{u.name} ({u.code})</option>)}</select></label>
    <label className="text-xs font-bold">To<select className={fieldClass+' mt-1'} required value={toUnit} onChange={e=>setToUnit(e.target.value)}><option value="">Choose</option>{units.map(u=><option value={u.code} key={u.code}>{u.name} ({u.code})</option>)}</select></label>
    <label className="text-xs font-bold">Exact multiplier<input className={fieldClass+' mt-1'} required pattern="[0-9]+(\.[0-9]{1,9})?" value={multiplier} onChange={e=>setMultiplier(e.target.value)}/></label>
   </div>
   <button type="submit" disabled={busy||!conversionProduct||!fromUnit||!toUnit||fromUnit===toUnit} className="mt-3 rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Add conversion</button>
  </form>}
  {confirm&&<div role="dialog" aria-modal="true" aria-label="Confirm catalog change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
   <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-lg"><h3 className="text-lg font-bold">Confirm catalog change</h3>
    <p className="mt-3 text-sm text-slate-600">Change {confirm.name}? This action affects marketplace catalog visibility and may be rejected if dependent records exist.</p>
    <div className="mt-5 flex gap-3"><button type="button" disabled={busy} onClick={commitConfirm} className="rounded-lg bg-[#174C86] px-4 py-2 text-sm font-bold text-white">Confirm</button>
     <button type="button" onClick={()=>setConfirm(null)} className="rounded-lg border px-4 py-2 text-sm font-semibold">Cancel</button></div>
   </div>
  </div>}
 </div>;
}
