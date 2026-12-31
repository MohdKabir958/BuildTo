import {useCallback,useEffect,useRef,useState} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
import {assertFreshCursor} from '../../lib/pagination';
type Product={id:string;name:string;code:string;categoryName?:string;active?:boolean};
type Entry={imageId:string;position:number;source?:string;legacySupplierPhoto?:boolean;decodable?:boolean;attached?:boolean;categoryCovers?:{categoryId:string;name:string;code?:string}[];image:{reviewStatus:string;uploadedBySupplierId:string|null;uploadedByUserId?:string|null;canApprove?:boolean;canReject?:boolean;approvalBlockReason?:string|null;uploadedBySupplier?:{displayName:string}|null}};
// Exact backend photo DTO: attached/categoryCovers/truncated flags
// and approvalBlockReason are backend truth. canApprove/canReject
// absent means unknown, and unknown never enables a decision.
type LegacyPhoto={id:string;reviewStatus:string;proposedProductId:string|null;uploadedBySupplierId:string|null;createdAt:string;source?:string;attached?:boolean;categoryCovers?:{categoryId:string;name:string;code?:string}[];canApprove?:boolean;canReject?:boolean;approvalBlockReason?:string|null;decodable?:boolean;proposedProduct?:{name:string;code:string}|null;uploadedBySupplier?:{displayName:string}|null;galleryEntries?:{productId:string;product:{name:string;code:string}}[]};
const root='/api/v2/admin/catalog/';
const button='rounded-lg border border-slate-300 px-3 py-2 text-sm font-semibold disabled:opacity-50';
const primary='rounded-lg bg-[#174C86] px-3 py-2 text-sm font-semibold text-white disabled:opacity-50';
const errorText=(e:unknown)=>e instanceof V21ApiError?e.message:'Gallery request failed. Please reload and retry.';
export function GalleryAdminPanel({products,moreProducts,loadingProducts,initialProductId=''}:{products:Product[];moreProducts?:()=>void;loadingProducts:boolean;initialProductId?:string}){
 const api=useV21Api();
 const [productId,setProductId]=useState(initialProductId),[entries,setEntries]=useState<Entry[]>([]),[ids,setIds]=useState<string[]>([]);
 const [galleryTotal,setGalleryTotal]=useState(0),[galleryAllIds,setGalleryAllIds]=useState<string[]>([]),[galleryTruncated,setGalleryTruncated]=useState(false),[galleryIdsTruncated,setGalleryIdsTruncated]=useState(false),[hasApprovedPhoto,setHasApprovedPhoto]=useState<boolean|null>(null);
 const [galleryLoading,setGalleryLoading]=useState(false),[galleryReady,setGalleryReady]=useState(false);
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [file,setFile]=useState<File|null>(null),[previewId,setPreviewId]=useState(''),[preview,setPreview]=useState<string|null>(null),[previewError,setPreviewError]=useState('');
 const [confirm,setConfirm]=useState<{id:string;decision:'APPROVED'|'REJECTED';revoke?:boolean;legacy?:boolean}|'save'|null>(null);
 const [queue,setQueue]=useState<LegacyPhoto[]>([]),[queueCursor,setQueueCursor]=useState<string|null>(null),[queueTruncated,setQueueTruncated]=useState(false);
 const [queueLoading,setQueueLoading]=useState(true),[queueError,setQueueError]=useState('');
 const lock=useRef(false),fileInput=useRef<HTMLInputElement>(null),seenQueueCursors=useRef(new Set<string>());
 const galleryPath=root+'products/'+encodeURIComponent(productId)+'/gallery';
 const initial=entries.map(x=>x.imageId);
 const dirty=JSON.stringify(initial)!==JSON.stringify(ids);
 type GalleryReply={items:Entry[];truncated?:boolean;totalCount?:number;imageIds?:string[];idsTruncated?:boolean;hasApprovedPhoto?:boolean};
 const applyGallery=(data:GalleryReply)=>{
  if(!Array.isArray(data.items))throw new Error('Invalid gallery');
  for(const flag of [data.truncated,data.idsTruncated,data.hasApprovedPhoto])
   if(flag!==undefined&&typeof flag!=='boolean')throw new Error('Invalid gallery');
  if(data.imageIds!==undefined&&(!Array.isArray(data.imageIds)||data.imageIds.some(x=>typeof x!=='string')))
   throw new Error('Invalid gallery');
  setEntries(data.items);setIds(data.items.map(x=>x.imageId));
  setGalleryTotal(data.totalCount??data.items.length);
  setGalleryAllIds(data.imageIds??data.items.map(x=>x.imageId));
  // Distinct truths: truncated = more entries than shown;
  // idsTruncated = the full id list itself is incomplete, so a
  // save claiming expectedImageIds would be a guess (blocked).
  setGalleryTruncated(data.truncated===true);
  setGalleryIdsTruncated(data.idsTruncated===true);
  setHasApprovedPhoto(typeof data.hasApprovedPhoto==='boolean'?data.hasApprovedPhoto:null);
  setGalleryReady(true);};
 const readGallery=useCallback(async(signal?:AbortSignal)=>{
  if(!productId)return;
  const r=await api.get<GalleryReply>(root+'products/'+encodeURIComponent(productId)+'/gallery',signal);
  if(!signal?.aborted)applyGallery(r.data);
 },[api,productId]);
 useEffect(()=>{const c=new AbortController();setEntries([]);setIds([]);setGalleryReady(false);setFile(null);if(fileInput.current)fileInput.current.value='';setGalleryLoading(!!productId);readGallery(c.signal).catch(e=>{if(!c.signal.aborted)setError(errorText(e));}).finally(()=>{if(!c.signal.aborted)setGalleryLoading(false);});return()=>c.abort();},[readGallery,productId]);
 useEffect(()=>{if(initialProductId)setProductId(initialProductId);},[initialProductId]);
 const loadQueue=useCallback(async(cursor?:string,signal?:AbortSignal)=>{
  const r=await api.get<{items:LegacyPhoto[];nextCursor:string|null;hasMore?:boolean;truncated?:boolean}>(root+'photos'+(cursor?'?cursor='+encodeURIComponent(cursor):''),signal);
  if(signal?.aborted)return;
  if(!Array.isArray(r.data.items)||!(r.data.nextCursor===null||typeof r.data.nextCursor==='string'))
   throw new Error('Invalid photo queue');
  for(const flag of [r.data.hasMore,r.data.truncated])
   if(flag!==undefined&&typeof flag!=='boolean')throw new Error('Invalid photo queue');
  if(cursor)assertFreshCursor(r.data.nextCursor,seenQueueCursors.current,cursor);
  else seenQueueCursors.current.clear();
  setQueue(old=>cursor?[...old,...r.data.items.filter(x=>!old.some(y=>y.id===x.id))]:[...new Map(r.data.items.map(x=>[x.id,x])).values()]);
  setQueueCursor(r.data.nextCursor);
  setQueueTruncated((r.data.truncated===true||r.data.hasMore===true)&&!r.data.nextCursor);
 },[api]);
 useEffect(()=>{const c=new AbortController();setQueueLoading(true);setQueueError('');
  loadQueue(undefined,c.signal).catch(e=>{if(!c.signal.aborted)setQueueError(errorText(e));})
  .finally(()=>{if(!c.signal.aborted)setQueueLoading(false);});
  return()=>c.abort();},[loadQueue]);
 useEffect(()=>{const c=new AbortController();setPreview(null);setPreviewError('');if(previewId)api.get<{dataUrl:string}>(root+'photos/'+encodeURIComponent(previewId)+'/preview',c.signal).then(r=>{if(!c.signal.aborted)setPreview(r.data.dataUrl);}).catch(e=>{if(!c.signal.aborted)setPreviewError(errorText(e));});return()=>c.abort();},[api,previewId]);
 async function run(fn:()=>Promise<void>,message:string){
  if(lock.current)return;lock.current=true;setBusy(true);setError('');setNotice('');
  try{await fn();setNotice(message);}catch(e){setError(errorText(e));}finally{lock.current=false;setBusy(false);}
 }
 function move(index:number,target:number){setIds(old=>{const next=[...old];const [id]=next.splice(index,1);next.splice(target,0,id);return next;});}
 function save(){if(galleryIdsTruncated){setError('The full photo id list is truncated, so saving could detach photos you cannot see. Reload the gallery first.');return;}void run(async()=>{const r=await api.write<GalleryReply>('PUT',galleryPath,{expectedImageIds:galleryAllIds.length?galleryAllIds:initial,imageIds:ids.slice(0,12)});applyGallery(r.data);setPreviewId('');},'Gallery saved.');}
 function review(id:string,decision:'APPROVED'|'REJECTED',revoke=false){
  void run(async()=>{await api.write('POST',root+'photos/'+encodeURIComponent(id)+'/review',{decision,expectedReviewStatus:revoke?'APPROVED':'DRAFT'});setPreviewId('');await loadQueue();if(productId)await readGallery();},revoke?'Photo approval revoked.':decision==='APPROVED'?'Photo approved.':'Photo rejected.');
 }
 function upload(){
  if(!file||dirty)return;
  if(file.size>8*1024*1024||!file.size){setError('Choose an image of 8 MB or smaller.');return;}
  void run(async()=>{const r=await api.write<GalleryReply>('POST',galleryPath,file);applyGallery(r.data);setFile(null);if(fileInput.current)fileInput.current.value='';},'Gallery photo uploaded and approved.');
 }
 const entryMap=new Map(entries.map(x=>[x.imageId,x]));
 const cover=ids.find(id=>entryMap.get(id)?.image.reviewStatus==='APPROVED');
 return <div className="mt-5 space-y-5">
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}{notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  <section aria-label="Product gallery" className="space-y-3 rounded-xl border p-4">
   <h3 className="text-lg font-bold">Product gallery</h3><p className="text-sm text-slate-500">Suppliers cannot upload new product photos. Manage up to 12 photos per master product; the first approved photo is the cover. A legacy supplier photo approved by an admin can remain in the gallery and is flagged below. A product needs at least one approved photo before it can be published.</p>
   <label className="block text-sm font-semibold">Gallery product<select aria-label="Gallery product" className="v21-input mt-1 w-full" value={productId} disabled={busy||dirty||galleryLoading} onChange={e=>{setProductId(e.target.value);setPreviewId('');setNotice('');setError('');}}><option value="">Choose a product</option>{productId&&!products.some(p=>p.id===productId)&&<option value={productId}>Selected product (not in this list)</option>}{products.map(p=><option key={p.id} value={p.id}>{p.name} ({p.code}){p.categoryName?' · '+p.categoryName:''}{p.active===false?' · Not published':''}</option>)}</select></label>
   {moreProducts&&<><p role="status" className="text-xs font-semibold text-amber-900">Showing the first {products.length} products. More exist beyond this list — load more to reach them.</p><button type="button" className={button} disabled={loadingProducts||busy} onClick={moreProducts}>Load more gallery products</button></>}
   {galleryLoading?<p role="status">Loading gallery…</p>:productId&&<>
    <div className="flex flex-wrap gap-2"><button type="button" className={button} disabled={busy} onClick={()=>void run(async()=>{await readGallery();setPreviewId('');},'Gallery reloaded.')}>Reload gallery (discard edits)</button></div>
    {galleryReady&&<><p className="text-sm font-semibold">{galleryTotal} / 12 photos{galleryTruncated?' — showing the first '+ids.length+'; remove photos and save to clean up to 12':''}{galleryIdsTruncated?' — the full photo id list is truncated; saving is blocked until a complete list loads':''}{hasApprovedPhoto===true?' · Approved photo present':hasApprovedPhoto===false?' · No approved photo yet':''}</p>{!ids.length&&<p>No gallery photos yet. Upload a photo below — this product cannot be published until it has an approved photo.</p>}
    <ol className="space-y-2">{ids.map((id,i)=>{const entry=entryMap.get(id)!;return <li key={id} className="flex flex-wrap items-center gap-2 rounded-lg border p-3"><span className="min-w-0 flex-1 break-all text-sm"><b>Photo {i+1}</b> · {humanEnumLabel(entry.image.reviewStatus)}{cover===id?' · Cover':''}<span className="block text-xs font-semibold text-amber-900">{entry.legacySupplierPhoto||entry.source==='LEGACY_SUPPLIER'||entry.image.uploadedBySupplierId?'Legacy supplier photo — admin-approved for this gallery'+(entry.image.uploadedBySupplier?.displayName?' · '+entry.image.uploadedBySupplier.displayName:''):entry.source==='ADMIN'||entry.image.uploadedByUserId?'Admin-uploaded photo':'Photo source unknown'}</span><span className="block text-xs text-slate-500">{id}</span>{entry.decodable===false&&<span className="block text-xs font-semibold text-rose-700">This photo file is damaged and cannot be shown. Remove or revoke it.</span>}{(entry.categoryCovers?.length??0)>0&&<span className="block text-xs font-semibold text-amber-900">Category cover for {entry.categoryCovers!.map(c=>c.name+(c.code?' ('+c.code+')':'')).join(', ')}</span>}{entry.image.approvalBlockReason&&<span className="block text-xs font-semibold text-amber-900">{entry.image.approvalBlockReason}</span>}</span>
      <button type="button" className={button} disabled={busy} onClick={()=>setPreviewId(id)}>Preview photo {i+1}</button>
      <button type="button" className={button} disabled={busy||i===0||entry.image.reviewStatus!=='APPROVED'} onClick={()=>move(i,0)}>Set cover photo {i+1}</button>
      <button type="button" className={button} disabled={busy||i===0} onClick={()=>move(i,i-1)}>Move photo {i+1} up</button>
      <button type="button" className={button} disabled={busy||i===ids.length-1} onClick={()=>move(i,i+1)}>Move photo {i+1} down</button>
      {entry.image.reviewStatus==='APPROVED'&&<button type="button" className={button} disabled={busy||dirty} onClick={()=>setConfirm({id,decision:'REJECTED',revoke:true})}>Revoke approval for photo {i+1}</button>}
      {entry.image.reviewStatus==='DRAFT'&&<><button type="button" className={button} disabled={busy||dirty||entry.image.canApprove!==true} onClick={()=>setConfirm({id,decision:'APPROVED'})}>Approve pending photo {i+1}</button><button type="button" className={button} disabled={busy||dirty||entry.image.canReject!==true} onClick={()=>setConfirm({id,decision:'REJECTED'})}>Reject pending photo {i+1}</button></>}
      <button type="button" className={button} disabled={busy||entry.image.reviewStatus==='DRAFT'} onClick={()=>setIds(old=>old.filter(x=>x!==id))}>Remove photo {i+1}</button></li>;})}</ol>
    {dirty&&<div className="flex flex-wrap gap-2"><button type="button" className={primary} disabled={busy} onClick={()=>ids.length<initial.length||galleryTotal>12?setConfirm('save'):save()}>Save gallery order</button><button type="button" className={button} disabled={busy} onClick={()=>setIds(initial)}>Cancel gallery edits</button></div>}
    <label className="block text-sm font-semibold">Gallery photo file<input ref={fileInput} aria-label="Gallery photo file" className="v21-input mt-1 w-full" type="file" accept="image/jpeg,image/png,image/webp,image/gif,image/bmp,image/heic,image/heif,image/avif" disabled={busy||dirty||ids.length>=12} onChange={e=>setFile(e.target.files?.[0]??null)}/></label>
    <button type="button" className={primary} disabled={busy||dirty||!file||ids.length>=12} onClick={upload}>Upload gallery photo (approved immediately)</button></>}
   </>}
  </section>
  <details aria-label="Legacy pending photo queue" className="space-y-3 rounded-xl border p-4">
   <summary className="cursor-pointer text-lg font-bold">Legacy pending photos</summary>
   <p className="text-sm text-slate-500">Migration policy: these photos were uploaded before the master-catalog lock, when suppliers could still submit product photos. Suppliers cannot upload new product photos. Keep this queue until it is empty: approve a photo only if it truly shows the named product (approval attaches it to that product gallery), otherwise reject it. Photos you upload yourself in the gallery above are approved immediately, so check them before uploading; a legacy supplier photo may need a different admin to approve it.</p>
   {queueError?<div role="alert"><p>{queueError}</p><button type="button" className={button} disabled={busy} onClick={()=>void run(async()=>{setQueueError('');await loadQueue();},'Legacy photo queue reloaded.')}>Retry legacy photo queue</button></div>
   :queueLoading?<p role="status">Loading legacy pending photos…</p>
   :!queue.length?<p role="status">No legacy pending photos. The migration queue is empty.</p>
   :<><p className="text-sm font-semibold">{queue.length} legacy pending photo{queue.length===1?'':'s'} shown{queueCursor||queueTruncated?' — more exist beyond this list':''}</p>
   <ol className="space-y-2">{queue.map((photo,i)=>{
    const targets=[...(photo.proposedProduct?[photo.proposedProduct]:[]),...(photo.galleryEntries??[]).map(g=>g.product)];
    const attached=photo.attached===true||targets.length>0;
    const covers=photo.categoryCovers??[];
    const targetLabel=targets.length?[...new Map(targets.map(t=>[t.code,t])).values()].map(t=>t.name+' ('+t.code+')').join(', '):attached?'Attached (product name unavailable)':'No product attached — approval will be refused until it is attached; reject it if it is not needed';
    return <li key={photo.id} className="flex flex-wrap items-center gap-2 rounded-lg border p-3">
     <span className="min-w-0 flex-1 break-all text-sm"><b>Legacy photo {i+1}</b> · {humanEnumLabel(photo.reviewStatus)} · {targetLabel}
     <span className="block text-xs text-slate-500">Uploaded by {photo.uploadedBySupplier?.displayName??(photo.uploadedBySupplierId?'a supplier (name unavailable)':'admin / unknown')} · {new Date(photo.createdAt).toLocaleString('en-IN',{timeZone:'Asia/Kolkata'})} IST</span>
     {covers.length>0&&<span className="block text-xs font-semibold text-amber-900">Category cover for {covers.map(c=>c.name+(c.code?' ('+c.code+')':'')).join(', ')} — rejecting or revoking removes that cover</span>}
     <span className="block text-xs text-slate-500">{photo.id}</span></span>
     <button type="button" className={button} disabled={busy} onClick={()=>setPreviewId(photo.id)}>Preview legacy photo {i+1}</button>
     <button type="button" className={button} disabled={busy||!attached||photo.canApprove!==true} onClick={()=>setConfirm({id:photo.id,decision:'APPROVED',legacy:true})}>Approve legacy photo {i+1}</button>{photo.decodable===false?<span className="text-xs font-semibold text-rose-700">This photo file is damaged and cannot be approved. Reject it.</span>:photo.approvalBlockReason?<span className="text-xs font-semibold text-amber-900">{photo.approvalBlockReason}</span>:photo.canApprove!==true&&<span className="text-xs font-semibold text-amber-900">Approval is not available for this photo</span>}
     <button type="button" className={button} disabled={busy||photo.canReject!==true} onClick={()=>setConfirm({id:photo.id,decision:'REJECTED',legacy:true})}>Reject legacy photo {i+1}</button>
    </li>;})}</ol>
   {queueCursor&&<button type="button" className={button} disabled={busy} onClick={()=>void run(async()=>{await loadQueue(queueCursor);},'More legacy pending photos loaded.')}>Load more legacy photos</button>}</>}
  </details>
  {previewId&&<section aria-label="Private photo preview" className="rounded-xl border p-4"><div className="flex justify-between gap-2"><h3 className="font-bold">Private photo preview</h3><button type="button" className={button} onClick={()=>setPreviewId('')}>Close photo preview</button></div>{previewError?<p role="alert">{previewError}</p>:preview?<img alt="Selected catalog photo" src={preview} className="mx-auto max-h-80 max-w-full object-contain"/>:<p role="status">Loading private preview…</p>}</section>}
  {confirm&&<div role="dialog" aria-modal="true" aria-label="Confirm gallery change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4"><div className="w-full max-w-md rounded-xl bg-white p-5"><h3 className="font-bold">Confirm gallery change</h3><p className="my-3 text-sm">{confirm==='save'?'Removed photos will be detached from this product, not deleted from storage.':confirm.legacy&&confirm.decision==='APPROVED'?'Approve this legacy photo? It will join the named product gallery and can become the cover customers see.':confirm.revoke?'Revoke approval everywhere? The photo will become private and be removed from every product gallery and category cover.':'Reject this pending photo and release its gallery slot?'}</p><div className="flex flex-wrap gap-2"><button type="button" className={primary} disabled={busy} onClick={()=>{const target=confirm;setConfirm(null);if(target==='save')save();else review(target.id,target.decision,target.revoke);}}>{confirm==='save'?'Confirm gallery save':'Confirm photo decision'}</button><button type="button" className={button} onClick={()=>setConfirm(null)}>Cancel</button></div></div></div>}
 </div>;
}
