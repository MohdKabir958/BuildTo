import {useCallback,useEffect,useRef,useState} from 'react';
import {useV21Api} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import {humanEnumLabel} from '../../lib/labels';
import {assertFreshCursor} from '../../lib/pagination';
import {EmptyState,Field,HelpTip,Modal,ModalFooter,MoreMenu,StatusPill} from '../../lib/listTemplate';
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
 const dirtyRef=useRef(false);dirtyRef.current=dirty;
 const productIdRef=useRef(productId);productIdRef.current=productId;
 const confirmDiscardGallery=(what:string)=>!dirty||window.confirm(
  'You have unsaved photo order changes. '+what
  +' will discard them. Discard and continue?');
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
 useEffect(()=>{
  if(!initialProductId)return;
  // Never switch product over unsaved photo order: keep the edits
  // and say so, instead of silently replacing them.
  if(productIdRef.current&&productIdRef.current!==initialProductId
   &&dirtyRef.current){
   setNotice('Unsaved photo order kept for the current product. Save or cancel it before opening another product gallery.');
   return;
  }
  setProductId(initialProductId);
 },[initialProductId]);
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
  if(dirty){setError('Save or cancel the unsaved photo order first, then decide this photo.');return;}
  void run(async()=>{await api.write('POST',root+'photos/'+encodeURIComponent(id)+'/review',{decision,expectedReviewStatus:revoke?'APPROVED':'DRAFT'});setPreviewId('');await loadQueue();if(productId)await readGallery();},revoke?'Photo approval revoked.':decision==='APPROVED'?'Photo approved.':'Photo rejected.');
 }
 function upload(){
  if(!file||dirty)return;
  if(file.size>8*1024*1024||!file.size){setError('Choose an image of 8 MB or smaller.');return;}
  void run(async()=>{const r=await api.write<GalleryReply>('POST',galleryPath,file);applyGallery(r.data);setFile(null);if(fileInput.current)fileInput.current.value='';},'Gallery photo uploaded and approved.');
 }
 const entryMap=new Map(entries.map(x=>[x.imageId,x]));
 const cover=ids.find(id=>entryMap.get(id)?.image.reviewStatus==='APPROVED');
 const [productSearch,setProductSearch]=useState('');
 const visibleProducts=products.filter(p=>p.id===productId
  ||(p.name+' '+p.code+' '+(p.categoryName??'')).toLowerCase().includes(productSearch.trim().toLowerCase()));
 const statusTone=(status:string)=>status==='APPROVED'?'green':status==='DRAFT'?'amber':'rose';
 return <div className="mt-5 space-y-5">
  {error&&<p role="alert" className="rounded-lg bg-rose-50 p-3 text-sm text-rose-700">{error}</p>}{notice&&<p role="status" className="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  <section aria-label="Product gallery" className="space-y-4 rounded-xl border p-4">
   <div><span className="flex items-center gap-2"><h3 className="text-lg font-bold">Product gallery</h3>
     <HelpTip label="Product gallery" text="Har master product ki photo yahan lagti hai. Pehli approved photo cover banti hai jo customer ko sabse pehle dikhti hai. Bina approved photo ke product publish nahi hota."/></span>
    <p className="text-sm text-slate-500">Suppliers cannot upload new product photos. Manage up to 12 photos per master product; the first approved photo is the cover. A legacy supplier photo approved by an admin can remain in the gallery and is flagged below. A product needs at least one approved photo before it can be published.</p></div>
   <div className="grid gap-3 sm:grid-cols-2">
    <Field label="Search gallery products" help="Product naam ya code likho, neeche wali list chhanti jayegi.">
     <input className="v21-input mt-1 w-full" value={productSearch} placeholder="e.g. Cement"
      onChange={e=>setProductSearch(e.target.value)}/></Field>
    <Field label="Gallery product" help="Kis product ki photo dekhni ya badalni hai, woh chuno.">
     <select className="v21-input mt-1 w-full" value={productId} disabled={busy||dirty||galleryLoading} onChange={e=>{setProductId(e.target.value);setPreviewId('');setNotice('');setError('');}}><option value="">Choose a product</option>{productId&&!products.some(p=>p.id===productId)&&<option value={productId}>Selected product (not in this list)</option>}{visibleProducts.map(p=><option key={p.id} value={p.id}>{p.name} ({p.code}){p.categoryName?' · '+p.categoryName:''}{p.active===false?' · Not published':''}</option>)}</select></Field>
   </div>
   {dirty&&<p role="status" className="rounded-lg bg-amber-50 p-3 text-sm font-semibold text-amber-900">Photo order is not saved yet. Save or cancel it first. Until then, another product and legacy photo decisions stay locked so your changes are not lost.</p>}
   {moreProducts&&<><p role="status" className="text-xs font-semibold text-amber-900">Showing the first {products.length} products. More exist beyond this list — load more to reach them.</p><button type="button" className={button} disabled={loadingProducts||busy} onClick={moreProducts}>Load more gallery products</button></>}
   {galleryLoading?<p role="status">Loading gallery…</p>:productId&&<>
    <div className="flex flex-wrap items-center gap-2">
     <button type="button" className={button} disabled={busy} onClick={()=>{if(confirmDiscardGallery('Reloading the gallery'))
       void run(async()=>{await readGallery();setPreviewId('');},'Gallery reloaded.');}}>Reload gallery (discard edits)</button>
     <HelpTip label="Reload gallery" text="Photo ki taaza list server se layega. Bina save kiya order badlav hat jayega."/></div>
    {galleryReady&&<>
     <p className="text-sm font-semibold">{galleryTotal} / 12 photos{galleryTruncated?' — showing the first '+ids.length+'; remove photos and save to clean up to 12':''}{galleryIdsTruncated?' — the full photo id list is truncated; saving is blocked until a complete list loads':''}{hasApprovedPhoto===true?' · Approved photo present':hasApprovedPhoto===false?' · No approved photo yet':''}</p>
     {!ids.length&&<EmptyState title="No gallery photos yet"
       text="Neeche se photo upload karo. Bina approved photo ke ye product publish nahi hoga."/>}
     <ol className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">{ids.map((id,i)=>{const entry=entryMap.get(id)!;return <li key={id} className="flex flex-col overflow-hidden rounded-xl border">
      <PhotoThumb id={id} alt={'Photo '+(i+1)+' thumbnail'}/>
      <div className="flex flex-1 flex-col gap-2 p-3">
       <span className="flex flex-wrap items-center gap-2 text-sm"><b>Photo {i+1}</b>
        <StatusPill text={humanEnumLabel(entry.image.reviewStatus)} tone={statusTone(entry.image.reviewStatus)}/>
        {cover===id&&<StatusPill text="Cover" tone="green"/>}</span>
       <span className="text-xs font-semibold text-amber-900">{entry.legacySupplierPhoto||entry.source==='LEGACY_SUPPLIER'||entry.image.uploadedBySupplierId?'Legacy supplier photo — admin-approved for this gallery'+(entry.image.uploadedBySupplier?.displayName?' · '+entry.image.uploadedBySupplier.displayName:''):entry.source==='ADMIN'||entry.image.uploadedByUserId?'Admin-uploaded photo':'Photo source unknown'}</span>
       {entry.decodable===false&&<span className="text-xs font-semibold text-rose-700">This photo file is damaged and cannot be shown. Remove or revoke it.</span>}
       {(entry.categoryCovers?.length??0)>0&&<span className="text-xs font-semibold text-amber-900">Category cover for {entry.categoryCovers!.map(c=>c.name+(c.code?' ('+c.code+')':'')).join(', ')}</span>}
       {entry.image.approvalBlockReason&&<span className="text-xs font-semibold text-amber-900">{entry.image.approvalBlockReason}</span>}
       <span className="break-all text-[11px] text-slate-400">{id}</span>
       <span className="mt-auto flex flex-wrap gap-2 pt-1">
        <button type="button" className={button} disabled={busy} onClick={()=>setPreviewId(id)}>Preview photo {i+1}</button>
        {entry.image.reviewStatus==='APPROVED'&&i>0&&<button type="button" className={button} disabled={busy} onClick={()=>move(i,0)}>Set cover photo {i+1}</button>}
        {entry.image.reviewStatus==='DRAFT'&&<><button type="button" className={primary} disabled={busy||dirty||entry.image.canApprove!==true} onClick={()=>setConfirm({id,decision:'APPROVED'})}>Approve pending photo {i+1}</button>
         <button type="button" className={button} disabled={busy||dirty||entry.image.canReject!==true} onClick={()=>setConfirm({id,decision:'REJECTED'})}>Reject pending photo {i+1}</button></>}
        <MoreMenu label={'photo '+(i+1)}>
         <button type="button" className={button} disabled={busy||i===0} onClick={()=>move(i,i-1)}>Move photo {i+1} up</button>
         <button type="button" className={button} disabled={busy||i===ids.length-1} onClick={()=>move(i,i+1)}>Move photo {i+1} down</button>
         {entry.image.reviewStatus==='APPROVED'&&i===0&&<button type="button" className={button} disabled>Set cover photo {i+1}</button>}
         {entry.image.reviewStatus==='APPROVED'&&<button type="button" className={button} disabled={busy||dirty} onClick={()=>setConfirm({id,decision:'REJECTED',revoke:true})}>Revoke approval for photo {i+1}</button>}
         <button type="button" className={button} disabled={busy||entry.image.reviewStatus==='DRAFT'} onClick={()=>setIds(old=>old.filter(x=>x!==id))}>Remove photo {i+1}</button>
        </MoreMenu>
       </span>
      </div></li>;})}</ol>
     {dirty&&<div className="flex flex-wrap items-center gap-2 rounded-xl bg-amber-50 p-3">
      <span className="text-sm font-semibold text-amber-900">Unsaved photo order</span>
      <button type="button" className={primary} disabled={busy} onClick={()=>ids.length<initial.length||galleryTotal>12?setConfirm('save'):save()}>Save gallery order</button>
      <button type="button" className={button} disabled={busy} onClick={()=>{if(confirmDiscardGallery('Cancelling'))setIds(initial);}}>Cancel gallery edits</button></div>}
     <div className="space-y-3 rounded-xl bg-slate-50 p-4">
      <h4 className="flex items-center gap-2 font-bold">Upload photo
       <HelpTip label="Upload photo" text="Admin ki upload ki photo turant approved ho jati hai, isliye upload se pehle photo achhi tarah dekh lo. Ek product par zyada se zyada 12 photo."/></h4>
      <Field label="Gallery photo file" help="Phone ya computer se photo chuno. 8 MB se chhoti photo chalegi.">
       <input ref={fileInput} className="v21-input mt-1 w-full" type="file" accept="image/jpeg,image/png,image/webp,image/gif,image/bmp,image/heic,image/heif,image/avif" disabled={busy||dirty||ids.length>=12} onChange={e=>setFile(e.target.files?.[0]??null)}/></Field>
      <button type="button" className={primary} disabled={busy||dirty||!file||ids.length>=12} onClick={upload}>Upload gallery photo (approved immediately)</button>
      {ids.length>=12&&<p className="text-xs font-semibold text-amber-900">12 photo poori ho gayi hain. Nayi photo ke liye pehle ek purani hatao aur save karo.</p>}
     </div>
    </>}
   </>}
  </section>
  <details aria-label="Legacy pending photo queue" className="space-y-3 rounded-xl border p-4">
   <summary className="cursor-pointer text-lg font-bold">Legacy pending photos</summary>
   <p className="flex items-center gap-2 text-sm text-slate-500">Migration policy: these photos were uploaded before the master-catalog lock, when suppliers could still submit product photos. Suppliers cannot upload new product photos. Keep this queue until it is empty: approve a photo only if it truly shows the named product (approval attaches it to that product gallery), otherwise reject it. Photos you upload yourself in the gallery above are approved immediately, so check them before uploading; a legacy supplier photo may need a different admin to approve it.
    <HelpTip label="Legacy pending photos" text="Ye purani supplier photo hain jo approval ke liye ruki hain. Photo sahi product ki ho tabhi approve karo, warna reject karo."/></p>
   {queueError?<div role="alert"><p>{queueError}</p><button type="button" className={button} disabled={busy} onClick={()=>void run(async()=>{setQueueError('');await loadQueue();},'Legacy photo queue reloaded.')}>Retry legacy photo queue</button></div>
   :queueLoading?<p role="status">Loading legacy pending photos…</p>
   :!queue.length?<p role="status">No legacy pending photos. The migration queue is empty.</p>
   :<><p className="text-sm font-semibold">{queue.length} legacy pending photo{queue.length===1?'':'s'} shown{queueCursor||queueTruncated?' — more exist beyond this list':''}</p>
   <ol className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">{queue.map((photo,i)=>{
    const targets=[...(photo.proposedProduct?[photo.proposedProduct]:[]),...(photo.galleryEntries??[]).map(g=>g.product)];
    const attached=photo.attached===true||targets.length>0;
    const covers=photo.categoryCovers??[];
    const targetLabel=targets.length?[...new Map(targets.map(t=>[t.code,t])).values()].map(t=>t.name+' ('+t.code+')').join(', '):attached?'Attached (product name unavailable)':'No product attached — approval will be refused until it is attached; reject it if it is not needed';
    return <li key={photo.id} className="flex flex-col overflow-hidden rounded-xl border">
     <PhotoThumb id={photo.id} alt={'Legacy photo '+(i+1)+' thumbnail'}/>
     <div className="flex flex-1 flex-col gap-2 p-3">
      <span className="flex flex-wrap items-center gap-2 text-sm"><b>Legacy photo {i+1}</b>
       <StatusPill text={humanEnumLabel(photo.reviewStatus)} tone={statusTone(photo.reviewStatus)}/></span>
      <span className="text-sm">{targetLabel}</span>
      <span className="text-xs text-slate-500">Uploaded by {photo.uploadedBySupplier?.displayName??(photo.uploadedBySupplierId?'a supplier (name unavailable)':'admin / unknown')} · {new Date(photo.createdAt).toLocaleString('en-IN',{timeZone:'Asia/Kolkata'})} IST</span>
      {covers.length>0&&<span className="text-xs font-semibold text-amber-900">Category cover for {covers.map(c=>c.name+(c.code?' ('+c.code+')':'')).join(', ')} — rejecting or revoking removes that cover</span>}
      {photo.decodable===false?<span className="text-xs font-semibold text-rose-700">This photo file is damaged and cannot be approved. Reject it.</span>
       :photo.approvalBlockReason?<span className="text-xs font-semibold text-amber-900">{photo.approvalBlockReason}</span>
       :photo.canApprove!==true&&<span className="text-xs font-semibold text-amber-900">Approval is not available for this photo</span>}
      <span className="break-all text-[11px] text-slate-400">{photo.id}</span>
      <span className="mt-auto flex flex-wrap gap-2 pt-1">
       <button type="button" className={button} disabled={busy} onClick={()=>setPreviewId(photo.id)}>Preview legacy photo {i+1}</button>
       <button type="button" className={primary} disabled={busy||dirty||!attached||photo.canApprove!==true} onClick={()=>setConfirm({id:photo.id,decision:'APPROVED',legacy:true})}>Approve legacy photo {i+1}</button>
       <button type="button" className={button} disabled={busy||dirty||photo.canReject!==true} onClick={()=>setConfirm({id:photo.id,decision:'REJECTED',legacy:true})}>Reject legacy photo {i+1}</button>
      </span>
     </div></li>;})}</ol>
   {queueCursor&&<button type="button" className={button} disabled={busy} onClick={()=>void run(async()=>{await loadQueue(queueCursor);},'More legacy pending photos loaded.')}>Load more legacy photos</button>}</>}
  </details>
  {previewId&&<Modal title="Private photo preview"
   subtitle="Ye photo sirf admin ko dikh rahi hai."
   help="Badi photo dekh kar check karo ki ye sahi product ki hai aur saaf dikh rahi hai."
   onClose={()=>setPreviewId('')}>
   <section aria-label="Private photo preview">
    {previewError?<p role="alert">{previewError}</p>
     :preview?<img alt="Selected catalog photo" src={preview} className="mx-auto max-h-[70vh] max-w-full rounded-lg object-contain"/>
     :<p role="status">Loading private preview…</p>}
    <ModalFooter><button type="button" className={button} onClick={()=>setPreviewId('')}>Close photo preview</button></ModalFooter>
   </section>
  </Modal>}
  {confirm&&<div role="dialog" aria-modal="true" aria-label="Confirm gallery change" className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4"><div className="w-full max-w-md rounded-xl bg-white p-5"><h3 className="font-bold">Confirm gallery change</h3><p className="my-3 text-sm">{confirm==='save'?'Removed photos will be detached from this product, not deleted from storage.':confirm.legacy&&confirm.decision==='APPROVED'?'Approve this legacy photo? It will join the named product gallery and can become the cover customers see.':confirm.revoke?'Revoke approval everywhere? The photo will become private and be removed from every product gallery and category cover.':'Reject this pending photo and release its gallery slot?'}</p><div className="flex flex-wrap gap-2"><button type="button" className={primary} disabled={busy} onClick={()=>{const target=confirm;setConfirm(null);if(target==='save')save();else review(target.id,target.decision,target.revoke);}}>{confirm==='save'?'Confirm gallery save':'Confirm photo decision'}</button><button type="button" className={button} onClick={()=>setConfirm(null)}>Cancel</button></div></div></div>}
 </div>;
}

// Small card thumbnail from the same private preview endpoint the big
// preview uses. Results are cached per photo id for the session so
// re-renders and tab switches do not refetch; a failed or damaged
// photo shows a clear placeholder instead of a broken image.
const thumbCache=new Map<string,string>();
function PhotoThumb({id,alt}:{id:string;alt:string}){
 const api=useV21Api();
 const [src,setSrc]=useState<string|null>(thumbCache.get(id)??null);
 const [failed,setFailed]=useState(false);
 useEffect(()=>{
  if(thumbCache.has(id)){setSrc(thumbCache.get(id)!);return;}
  const c=new AbortController();
  api.get<{dataUrl:string}>(root+'photos/'+encodeURIComponent(id)+'/preview',c.signal)
   .then(r=>{if(c.signal.aborted)return;
    if(typeof r.data.dataUrl==='string'&&r.data.dataUrl){
     if(thumbCache.size>60)thumbCache.clear();
     thumbCache.set(id,r.data.dataUrl);setSrc(r.data.dataUrl);
    }else setFailed(true);})
   .catch(()=>{if(!c.signal.aborted)setFailed(true);});
  return ()=>c.abort();
 },[api,id]);
 if(src)return <img alt={alt} src={src} className="h-40 w-full bg-slate-50 object-cover"/>;
 return <div role="img" aria-label={alt} className="flex h-40 w-full items-center justify-center bg-slate-100 px-3 text-center text-xs font-semibold text-slate-500">
  {failed?'Photo preview unavailable':'Loading photo…'}</div>;
}
