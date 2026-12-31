import {useCallback,useEffect,useRef,useState} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
import {cappedPage,mergePage,TruncationBanner} from '../../lib/pagination';
type Product={id:string;name:string;code:string};
type Entry={imageId:string;position:number;image:{reviewStatus:string;uploadedBySupplierId:string|null}};
type Pending={id:string;proposedProductId:string|null;uploadedBySupplierId:string|null;proposedProduct:{name:string;code:string}|null;uploadedBySupplier:{displayName:string}|null;galleryEntries:{productId:string;product:{name:string;code:string}}[]};
const root='/api/v2/admin/catalog/';
const button='rounded-lg border border-slate-300 px-3 py-2 text-sm font-semibold disabled:opacity-50';
const primary='rounded-lg bg-[#174C86] px-3 py-2 text-sm font-semibold text-white disabled:opacity-50';
const errorText=(e:unknown)=>e instanceof V21ApiError?e.message:'Gallery request failed. Please reload and retry.';
export function GalleryAdminPanel({products,moreProducts,loadingProducts}:{products:Product[];moreProducts?:()=>void;loadingProducts:boolean}){
 const api=useV21Api();
 const [productId,setProductId]=useState(''),[entries,setEntries]=useState<Entry[]>([]),[ids,setIds]=useState<string[]>([]);
 const [queue,setQueue]=useState<Pending[]>([]),[cursor,setCursor]=useState<string|null>(null),[capped,setCapped]=useState<{truncated:boolean;maybe:boolean}>({truncated:false,maybe:false});
 const [galleryLoading,setGalleryLoading]=useState(false),[galleryReady,setGalleryReady]=useState(false),[queueLoading,setQueueLoading]=useState(true);
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [file,setFile]=useState<File|null>(null),[previewId,setPreviewId]=useState(''),[preview,setPreview]=useState<string|null>(null),[previewError,setPreviewError]=useState('');
 const [confirm,setConfirm]=useState<{id:string;decision:'APPROVED'|'REJECTED';revoke?:boolean}|'save'|null>(null);
 const lock=useRef(false),fileInput=useRef<HTMLInputElement>(null);
 const galleryPath=root+'products/'+encodeURIComponent(productId)+'/gallery';
 const initial=entries.map(x=>x.imageId);
 const dirty=JSON.stringify(initial)!==JSON.stringify(ids);
 const readQueue=useCallback(async(signal?:AbortSignal)=>{
  const r=await api.get<unknown>(root+'photos',signal);if(!signal?.aborted){const page=cappedPage<Pending>(r.data,100);setQueue(page.items);setCursor(page.nextCursor);setCapped(page.nextCursor?{truncated:false,maybe:false}:page);}
 },[api]);
 const applyGallery=(items:Entry[])=>{setEntries(items);setIds(items.map(x=>x.imageId));setGalleryReady(true);};
 const readGallery=useCallback(async(signal?:AbortSignal)=>{
  if(!productId)return;
  const r=await api.get<{items:Entry[]}>(root+'products/'+encodeURIComponent(productId)+'/gallery',signal);
  if(!signal?.aborted){setEntries(r.data.items);setIds(r.data.items.map(x=>x.imageId));setGalleryReady(true);}
 },[api,productId]);
 useEffect(()=>{const c=new AbortController();setQueueLoading(true);readQueue(c.signal).catch(e=>{if(!c.signal.aborted)setError(errorText(e));}).finally(()=>{if(!c.signal.aborted)setQueueLoading(false);});return()=>c.abort();},[readQueue]);
 useEffect(()=>{const c=new AbortController();setEntries([]);setIds([]);setGalleryReady(false);setFile(null);if(fileInput.current)fileInput.current.value='';setGalleryLoading(!!productId);readGallery(c.signal).catch(e=>{if(!c.signal.aborted)setError(errorText(e));}).finally(()=>{if(!c.signal.aborted)setGalleryLoading(false);});return()=>c.abort();},[readGallery,productId]);
 useEffect(()=>{const c=new AbortController();setPreview(null);setPreviewError('');if(previewId)api.get<{dataUrl:string}>(root+'photos/'+encodeURIComponent(previewId)+'/preview',c.signal).then(r=>{if(!c.signal.aborted)setPreview(r.data.dataUrl);}).catch(e=>{if(!c.signal.aborted)setPreviewError(errorText(e));});return()=>c.abort();},[api,previewId]);
 async function run(fn:()=>Promise<void>,message:string){
  if(lock.current)return;lock.current=true;setBusy(true);setError('');setNotice('');
  try{await fn();setNotice(message);}catch(e){setError(errorText(e));}finally{lock.current=false;setBusy(false);}
 }
 function move(index:number,target:number){setIds(old=>{const next=[...old];const [id]=next.splice(index,1);next.splice(target,0,id);return next;});}
 function save(){void run(async()=>{const r=await api.write<{items:Entry[]}>('PUT',galleryPath,{expectedImageIds:initial,imageIds:ids});applyGallery(r.data.items);setPreviewId('');},'Gallery saved.');}
 function review(id:string,decision:'APPROVED'|'REJECTED',revoke=false){
  void run(async()=>{await api.write('POST',root+'photos/'+encodeURIComponent(id)+'/review',{decision,expectedReviewStatus:revoke?'APPROVED':'DRAFT'});setPreviewId('');await readQueue();if(productId)await readGallery();},revoke?'Photo approval revoked.':decision==='APPROVED'?'Photo approved.':'Photo rejected.');
 }
 function upload(){
  if(!file||dirty)return;
  if(file.size>8*1024*1024||!file.size){setError('Choose an image of 8 MB or smaller.');return;}
  void run(async()=>{const r=await api.write<{items:Entry[]}>('POST',galleryPath,file);applyGallery(r.data.items);setFile(null);if(fileInput.current)fileInput.current.value='';},'Gallery photo uploaded.');
 }
 const entryMap=new Map(entries.map(x=>[x.imageId,x]));
 const cover=ids.find(id=>entryMap.get(id)?.image.reviewStatus==='APPROVED');
 return <div className="mt-5 space-y-5">
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}{notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  <section aria-label="Product gallery" className="space-y-3 rounded-xl border p-4">
   <h3 className="text-lg font-bold">Product gallery</h3><p className="text-sm text-slate-500">Manage up to 12 photos per physical product. The first approved photo is the cover.</p>
   <label className="block text-sm font-semibold">Gallery product<select aria-label="Gallery product" className="v21-input mt-1 w-full" value={productId} disabled={busy||dirty||galleryLoading} onChange={e=>{setProductId(e.target.value);setPreviewId('');setNotice('');setError('');}}><option value="">Choose a product</option>{products.map(p=><option key={p.id} value={p.id}>{p.name} ({p.code})</option>)}</select></label>
   {moreProducts&&<><p role="status" className="text-xs font-semibold text-amber-900">Showing the first {products.length} products. More exist beyond this list — load more to reach them.</p><button type="button" className={button} disabled={loadingProducts||busy} onClick={moreProducts}>Load more gallery products</button></>}
   {galleryLoading?<p role="status">Loading gallery…</p>:productId&&<>
    <div className="flex flex-wrap gap-2"><button type="button" className={button} disabled={busy} onClick={()=>void run(async()=>{await readGallery();setPreviewId('');},'Gallery reloaded.')}>Reload gallery (discard edits)</button></div>
    {galleryReady&&<><p className="text-sm font-semibold">{ids.length} / 12 photos</p>{!ids.length&&<p>No gallery photos.</p>}
    <ol className="space-y-2">{ids.map((id,i)=>{const entry=entryMap.get(id)!;return <li key={id} className="flex flex-wrap items-center gap-2 rounded-lg border p-3"><span className="min-w-0 flex-1 break-all text-sm"><b>Photo {i+1}</b> · {humanEnumLabel(entry.image.reviewStatus)}{cover===id?' · Cover':''}<span className="block text-xs text-slate-500">{id}</span></span>
      <button type="button" className={button} disabled={busy} onClick={()=>setPreviewId(id)}>Preview photo {i+1}</button>
      <button type="button" className={button} disabled={busy||i===0||entry.image.reviewStatus!=='APPROVED'} onClick={()=>move(i,0)}>Set cover photo {i+1}</button>
      <button type="button" className={button} disabled={busy||i===0} onClick={()=>move(i,i-1)}>Move photo {i+1} up</button>
      <button type="button" className={button} disabled={busy||i===ids.length-1} onClick={()=>move(i,i+1)}>Move photo {i+1} down</button>
      {entry.image.reviewStatus==='APPROVED'&&<button type="button" className={button} disabled={busy||dirty} onClick={()=>setConfirm({id,decision:'REJECTED',revoke:true})}>Revoke approval for photo {i+1}</button>}
      <button type="button" className={button} disabled={busy||entry.image.reviewStatus==='DRAFT'} onClick={()=>setIds(old=>old.filter(x=>x!==id))}>Remove photo {i+1}</button></li>;})}</ol>
    {dirty&&<div className="flex flex-wrap gap-2"><button type="button" className={primary} disabled={busy} onClick={()=>ids.length<initial.length?setConfirm('save'):save()}>Save gallery order</button><button type="button" className={button} disabled={busy} onClick={()=>setIds(initial)}>Cancel gallery edits</button></div>}
    <label className="block text-sm font-semibold">Gallery photo file<input ref={fileInput} aria-label="Gallery photo file" className="v21-input mt-1 w-full" type="file" accept="image/jpeg,image/png,image/webp,image/gif,image/bmp,image/heic,image/heif,image/avif" disabled={busy||dirty||ids.length>=12} onChange={e=>setFile(e.target.files?.[0]??null)}/></label>
    <button type="button" className={primary} disabled={busy||dirty||!file||ids.length>=12} onClick={upload}>Upload gallery photo</button></>}
   </>}
  </section>
  <section aria-label="Photo review queue" className="space-y-3 rounded-xl border p-4">
   <div className="flex flex-wrap justify-between gap-2"><h3 className="text-lg font-bold">Photo review queue</h3><button type="button" className={button} disabled={busy||queueLoading||dirty} onClick={()=>void run(readQueue,'Photo queue reloaded.')}>Reload photo queue</button></div>
   <p className="text-sm text-slate-500">Supplier uploads remain private until an independent catalog admin approves them. Reject unsuitable or unattached photos.</p>
   {queueLoading?<p role="status">Loading photo queue…</p>:!queue.length?<p>No pending photos.</p>:queue.map(p=><article key={p.id} className="space-y-2 rounded-lg border p-3"><p className="break-all text-sm"><b>{p.proposedProduct?.name??p.galleryEntries.map(x=>x.product.name).join(', ')??''}</b> {p.proposedProduct||p.galleryEntries.length?'':'Unattached photo'}<span className="block text-xs text-slate-500">{p.uploadedBySupplier?.displayName??'Historical / admin upload'} · {p.id}</span></p><div className="flex flex-wrap gap-2"><button type="button" className={button} onClick={()=>setPreviewId(p.id)}>Preview photo {p.id}</button><button type="button" className={primary} disabled={busy||dirty||(!p.proposedProductId&&!p.galleryEntries.length)} onClick={()=>setConfirm({id:p.id,decision:'APPROVED'})}>Approve photo {p.id}</button><button type="button" className={button} disabled={busy||dirty} onClick={()=>setConfirm({id:p.id,decision:'REJECTED'})}>Reject photo {p.id}</button></div></article>)}
   {capped.truncated&&!cursor&&<TruncationBanner maybe={capped.maybe} shown={queue.length} label="pending photos"/>}{cursor&&<button type="button" className={button} disabled={busy||dirty} onClick={()=>void run(async()=>{const requested=cursor;const r=await api.get<unknown>(root+'photos?cursor='+encodeURIComponent(requested));const page=cappedPage<Pending>(r.data,100);setQueue(old=>{const merged=mergePage(old,page,requested);setCursor(merged.nextCursor);setCapped({truncated:merged.truncated&&!merged.nextCursor,maybe:false});return merged.items;});},'More photos loaded.')}>Load more pending photos</button>}
  </section>
  {previewId&&<section aria-label="Private photo preview" className="rounded-xl border p-4"><div className="flex justify-between gap-2"><h3 className="font-bold">Private photo preview</h3><button type="button" className={button} onClick={()=>setPreviewId('')}>Close photo preview</button></div>{previewError?<p role="alert">{previewError}</p>:preview?<img alt="Selected catalog photo" src={preview} className="mx-auto max-h-80 max-w-full object-contain"/>:<p role="status">Loading private preview…</p>}</section>}
  {confirm&&<div role="dialog" aria-modal="true" aria-label="Confirm gallery change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4"><div className="w-full max-w-md rounded-xl bg-white p-5"><h3 className="font-bold">Confirm gallery change</h3><p className="my-3 text-sm">{confirm==='save'?'Removed photos will be detached from this product, not deleted from storage.':confirm.revoke?'Revoke approval everywhere? The photo will become private and be removed from every product gallery and category cover.':confirm.decision==='APPROVED'?'Approve this photo for its attached product?':'Reject this photo and release its gallery slots?'}</p><div className="flex flex-wrap gap-2"><button type="button" className={primary} disabled={busy} onClick={()=>{const target=confirm;setConfirm(null);if(target==='save')save();else review(target.id,target.decision,target.revoke);}}>{confirm==='save'?'Confirm gallery save':'Confirm photo decision'}</button><button type="button" className={button} onClick={()=>setConfirm(null)}>Cancel</button></div></div></div>}
 </div>;
}
