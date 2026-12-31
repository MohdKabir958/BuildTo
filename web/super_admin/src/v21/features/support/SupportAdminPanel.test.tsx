// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {SupportAdminPanel} from './SupportAdminPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';
import {V21ApiError} from '../../lib/apiClient';
afterEach(()=>{cleanup();vi.restoreAllMocks();});
const caseId='11111111-1111-4111-a111-111111111111';
const returnId='22222222-2222-4222-a222-222222222222';
const reviewId='33333333-3333-4333-a333-333333333333';
const entry={id:caseId,publicNumber:'SUP-123',orderId:null,subject:'Wrong cement bag',priority:'NORMAL',status:'OPEN',createdAt:'2026-11-04T10:00:00Z',resolvedAt:null};
const returns=[{id:returnId,supplierOrderId:'44444444-4444-4444-a444-444444444444',reason:'Incorrect bag delivered',status:'REQUESTED',financialStatus:'NOT_REFUNDED',resolutionNote:null,items:[{orderItemId:'55555555-5555-4555-a555-555555555555',quantity:'1.000'}],createdAt:'2026-11-04T10:00:00Z'}];
const reviews=[{id:reviewId,supplierId:'66666666-6666-4666-a666-666666666666',supplierOrderId:'77777777-7777-4777-a777-777777777777',rating:2,comment:'Delivery needs improvement',status:'PENDING',createdAt:'2026-11-04T10:00:00Z'}];
function setup(legacy=false,withNext=false){
 const get=vi.fn(async(path:string)=>{
  if(path.endsWith('/support/cases/'+caseId))return {data:{...entry,messages:[]},requestId:'detail'};
  if(path.endsWith('/support/cases?page=true'))return {data:legacy?[entry]:{items:[entry],nextCursor:withNext?caseId:null},requestId:'case'};
  if(path.endsWith('/support/cases?page=true&cursor='+caseId))return {data:{items:[entry,{...entry,id:returnId,publicNumber:'SUP-456',subject:'Earlier support case'}],nextCursor:null},requestId:'more'};
  if(path.endsWith('/returns'))return {data:{items:returns,nextCursor:null,hasMore:false,truncated:false},requestId:'returns'};
  if(path.endsWith('/reviews?status=PENDING'))return {data:{items:reviews,nextCursor:null,hasMore:false,truncated:false},requestId:'reviews'};
  if(path.endsWith('/reviews?status=PUBLISHED'))return {data:{items:reviews.map(r=>({...r,status:'PUBLISHED'})),nextCursor:null,hasMore:false,truncated:false},requestId:'published'};
  throw new Error(path);
 });
 const write=vi.fn(async(_method:string,_path:string,_body?:unknown)=>({data:{},requestId:'written'}));
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
 return {get,write};
}
describe('A11 customer care',()=>{
 it('supports the legacy case array without inventing pagination',async()=>{
  setup(true);await screen.findByText(/SUP-123/);
  expect(screen.queryByRole('button',{name:'Load more support cases'})).toBeNull();
 });
 it('loads the next case page and deduplicates prior rows',async()=>{
  const api=setup(false,true);await screen.findByText(/SUP-123/);
  fireEvent.click(await screen.findByRole('button',{name:'Load more support cases'}));
  await screen.findByText(/SUP-456/);
  expect(screen.getAllByText(/SUP-123/)).toHaveLength(1);
  expect(screen.queryByRole('button',{name:'Load more support cases'})).toBeNull();
  expect(api.get).toHaveBeenCalledWith('/api/v2/admin/support/cases?page=true&cursor='+caseId);
 });
 it('opens rejected shipment review and records support progress without moving money or stock',async()=>{
  const rejected={...entry,publicNumber:'SUP-SH-123',subject:'All materials rejected: SH-123',priority:'HIGH'};
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/support/cases/'+caseId))return {data:{...rejected,messages:[]},requestId:'detail'};
   if(path.endsWith('/support/cases?page=true'))return {data:{items:[rejected],nextCursor:null},requestId:'case'};
   return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'other'};
  });
  const write=vi.fn(async(_method:string,_path:string,_body?:unknown)=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/All materials rejected: SH-123/);
  fireEvent.click(screen.getByRole('button',{name:'Open conversation'}));
  expect(await screen.findByText(/All-rejected handover review/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'In progress'}));
  fireEvent.change(screen.getByLabelText(/Reason \/ customer-visible note/),{target:{value:'Review carrier custody and authorized disposition.'}});
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('PATCH','/api/v2/admin/support/cases/'+caseId,{
   status:'IN_PROGRESS',note:'Review carrier custody and authorized disposition.'
  }));
  expect(write.mock.calls).toHaveLength(1);
 });
 it('requires separate disposition even for a generically closed shipment case',async()=>{
  const rejected={...entry,publicNumber:'SUP-SH-123',subject:'All materials rejected: SH-123',status:'CLOSED'};
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/support/cases/'+caseId))return {data:{...rejected,messages:[],shipmentReview:{shipmentId:returnId,warehouseId:reviewId,disposition:'PENDING',items:[{orderItemId:reviewId,quantity:'2'}]}},requestId:'detail'};
   if(path.endsWith('/support/cases?page=true'))return {data:{items:[rejected],nextCursor:null},requestId:'case'};
   return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'other'};
  });
  const write=vi.fn(async(_method:string,_path:string,_body?:unknown)=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/All materials rejected: SH-123/);
  fireEvent.click(screen.getByRole('button',{name:'Open conversation'}));
  expect(await screen.findByText('Shipment disposition: Pending')).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Authorize exact replacement'}));
  fireEvent.change(screen.getByLabelText(/Reason \/ customer-visible note/),{target:{value:'Approved exact replacement with eligible stock.'}});
  fireEvent.change(screen.getByLabelText(/Verified custody/),{target:{value:'Carrier retains rejected materials in quarantine.'}});
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('POST','/api/v2/admin/support/cases/'+caseId+'/shipment-disposition',{
   disposition:'REPLACE',note:'Approved exact replacement with eligible stock.',custody:'Carrier retains rejected materials in quarantine.'
  }));
  expect(write.mock.calls).toHaveLength(1);
 });
 it('saves internal staff note without accidentally making it public',async()=>{
  const api=setup();await screen.findByText(/SUP-123/);
  fireEvent.click(screen.getByRole('button',{name:'Open conversation'}));
  await screen.findByText(/Wrong cement bag/);
  fireEvent.change(screen.getByLabelText('Reply or private note'),{target:{value:'Check driver handover proof with operator'}});
  fireEvent.click(screen.getByLabelText(/Internal note only/));
  fireEvent.click(screen.getByRole('button',{name:'Save internal note'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('POST','/api/v2/admin/support/cases/'+caseId+'/messages',{
   message:'Check driver handover proof with operator',internal:true
  }));
 });
 it('reviews a return but does not call a refund or payout endpoint',async()=>{
  const api=setup();await screen.findByText(/SUP-123/);
  fireEvent.click(screen.getByRole('tab',{name:/Return claims/}));
  await screen.findByText(/Incorrect bag delivered/);
  fireEvent.click(screen.getByRole('button',{name:'Approve'}));
  expect(screen.getByText(/NOT a refund, credit note/)).toBeTruthy();
  fireEvent.change(screen.getByLabelText(/Reason \/ customer-visible note/),{target:{value:'Verified quantity and condition with operations'}});
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('POST','/api/v2/admin/returns/'+returnId+'/review',{
   decision:'APPROVE',note:'Verified quantity and condition with operations'
  }));
  expect(api.write.mock.calls.every(call=>!String(call[1]).includes('/finance/'))).toBe(true);
 });
 it('hides a published review through the authorized moderation endpoint',async()=>{
  const api=setup();await screen.findByText(/SUP-123/);
  fireEvent.click(screen.getByRole('tab',{name:/Supplier reviews/}));
  fireEvent.change(screen.getByLabelText('Review status'),{target:{value:'PUBLISHED'}});
  await screen.findByRole('button',{name:'Hide review'});
  fireEvent.click(screen.getByRole('button',{name:'Hide review'}));
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('POST','/api/v2/admin/reviews/'+reviewId+'/moderate',{decision:'HIDE'}));
 });
 it('publishes pending reviews only through the moderation endpoint',async()=>{
  const api=setup();await screen.findByText(/SUP-123/);
  fireEvent.click(screen.getByRole('tab',{name:/Supplier reviews/}));
  await screen.findByText('Delivery needs improvement');
  fireEvent.click(screen.getByRole('button',{name:'Publish review'}));
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('POST','/api/v2/admin/reviews/'+reviewId+'/moderate',{decision:'PUBLISH'}));
 });
 it('shows human labels while sending raw enum decisions',async()=>{
  setup();await screen.findByText(/SUP-123/);
  expect(screen.getByText(/Normal · Open/)).toBeTruthy();
  fireEvent.click(screen.getByRole('tab',{name:/Return claims/}));
  await screen.findByText(/Incorrect bag delivered/);
  expect(screen.getByText(/Requested/)).toBeTruthy();
  expect(screen.getByText(/Not refunded/)).toBeTruthy();
  expect(screen.queryByRole('button',{name:'APPROVE'})).toBeNull();
 });
 it('banners a truncated case page with no cursor instead of silently capping',async()=>{
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/support/cases?page=true'))return {data:{items:[entry],nextCursor:null,hasMore:true,truncated:true},requestId:'case'};
   return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'other'};
  });
  const write=vi.fn(async()=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/SUP-123/);
  expect(await screen.findByText(/Showing the first 1 support cases/)).toBeTruthy();
  expect(screen.queryByRole('button',{name:'Load more support cases'})).toBeNull();
 });
 it('repeated case cursor is an error, keeping rows and the load-more path',async()=>{
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/support/cases?page=true'))return {data:{items:[entry],nextCursor:caseId},requestId:'case'};
   if(path.includes('cursor='))return {data:{items:[{...entry,id:returnId,publicNumber:'SUP-999'}],nextCursor:caseId},requestId:'loop'};
   return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'other'};
  });
  const write=vi.fn(async()=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/SUP-123/);
  fireEvent.click(screen.getByRole('button',{name:'Load more support cases'}));
  expect(await screen.findByRole('alert')).toBeTruthy();
  expect(screen.getByText(/SUP-123/)).toBeTruthy();
  expect(screen.queryByText(/SUP-999/)).toBeNull();
  expect(screen.getByRole('button',{name:'Load more support cases'})).toBeTruthy();
 });
 it('hidden reviews can be republished and rejected reviews offer no action',async()=>{
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/support/cases?page=true'))return {data:{items:[entry],nextCursor:null},requestId:'case'};
   if(path.includes('status=HIDDEN'))return {data:{items:reviews.map(r=>({...r,status:'HIDDEN'})),nextCursor:null,hasMore:false,truncated:false},requestId:'hidden'};
   if(path.includes('status=REJECTED'))return {data:{items:reviews.map(r=>({...r,status:'REJECTED'})),nextCursor:null,hasMore:false,truncated:false},requestId:'rejected'};
   return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'other'};
  });
  const write=vi.fn(async(_m:string,_p:string,_b?:unknown)=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/SUP-123/);
  fireEvent.click(screen.getByRole('tab',{name:/Supplier reviews/}));
  fireEvent.change(screen.getByLabelText('Review status'),{target:{value:'HIDDEN'}});
  await screen.findByRole('button',{name:'Publish review'});
  expect(screen.queryByRole('button',{name:'Reject review'})).toBeNull();
  fireEvent.change(screen.getByLabelText('Review status'),{target:{value:'REJECTED'}});
  await screen.findByText('Delivery needs improvement');
  expect(screen.queryByRole('button',{name:'Publish review'})).toBeNull();
  expect(screen.queryByRole('button',{name:'Reject review'})).toBeNull();
 });
 it('exact decimal receipt equality does not reopen a complete receipt',async()=>{
  const received=[{...returns[0],status:'RECEIVED',items:[{orderItemId:returnId,quantity:'9007199254740993.000',receivedQuantity:'9007199254740993',receiptCondition:'Sealed'}]}];
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/support/cases?page=true'))return {data:{items:[entry],nextCursor:null},requestId:'case'};
   if(path.endsWith('/returns'))return {data:{items:received,nextCursor:null,hasMore:false,truncated:false},requestId:'returns'};
   return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'other'};
  });
  const write=vi.fn(async()=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/SUP-123/);
  fireEvent.click(screen.getByRole('tab',{name:/Return claims/}));
  await screen.findByText(/Incorrect bag delivered/);
  expect(screen.queryByRole('button',{name:'Reopen incomplete receipt'})).toBeNull();
 });
});

describe('authorized replacement cancellation',()=>{
 const replacementId='44444444-4444-4444-a444-444444444444';
 const warehouseId='55555555-5555-4555-a555-555555555555';
 const itemId='66666666-6666-4666-a666-666666666666';
 const note='Replacement transport cannot proceed today.';
 const custody='Verified physical stock at the original warehouse.';
 const base='/api/v2/admin/support/cases/'+caseId;
 function replacementSetup(mode:'success'|'stale'|'legacy'|'denied'|'uncertain'|'uncertain-refresh-fails'='success'){
  let state='PACKED';let attempts=0;let failedRead=false;
  const other={...entry,id:returnId,publicNumber:'SUP-OTHER',subject:'Other case'};
  const replacement=()=>({id:replacementId,shipmentNumber:'SH-REPLACEMENT',status:state,warehouseId,warehouseName:'Hyderabad yard',canCancel:state==='PACKED'&&mode!=='denied',
   items:[{orderItemId:itemId,sku:'CEMENT-50',name:'Cement bag',unitCode:'BAG',quantity:'2',minSellableQty:'0',maxSellableQty:state==='PACKED'?'2':'0',...(state==='CANCELLED'?{sellableQty:'1.5',segregatedQty:'0.5'}:{})}]});
  const get=vi.fn(async(path:string)=>{
   if(path===base&&mode==='uncertain-refresh-fails'&&attempts===1&&!failedRead){failedRead=true;throw new V21ApiError(0,'NETWORK','Read failed');}
   if(path==='/api/v2/admin/support/cases/'+other.id)return {data:{...other,messages:[]},requestId:'other-detail'};
   if(path===base)return {data:{...entry,messages:[],shipmentReview:{shipmentId:returnId,warehouseId,disposition:'REPLACE',replacementShipmentId:replacementId,items:[{orderItemId:itemId,quantity:'2'}],...(mode==='legacy'?{}:{replacement:replacement()})}},requestId:'detail'};
   if(path.endsWith('/support/cases?page=true'))return {data:{items:mode==='uncertain-refresh-fails'?[entry,other]:[entry],nextCursor:null},requestId:'case'};
   return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'other'};
  });
  const write=vi.fn(async(_method:string,_path:string,_body?:unknown)=>{
   attempts++;
   if(mode==='stale'){state='DISPATCHED';throw new V21ApiError(409,'SHIPMENT_ALREADY_DISPATCHED','Shipment dispatched');}
   if((mode==='uncertain'||mode==='uncertain-refresh-fails')&&attempts===1)throw new V21ApiError(0,'NETWORK','Connection lost');
   state='CANCELLED';return {data:{},requestId:'written'};
  });
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  return {get,write};
 }
 async function open(){
  fireEvent.click((await screen.findAllByRole('button',{name:'Open conversation'}))[0]);
  await screen.findByText('Shipment disposition: Replace');
 }
 async function fill(){
  fireEvent.click(await screen.findByRole('button',{name:/^Cancel replacement$/}));
  fireEvent.change(screen.getByLabelText(/Verified sellable quantity/),{target:{value:'1.5'}});
  fireEvent.change(screen.getByLabelText('Custody verification (internal)'),{target:{value:custody}});
  fireEvent.change(screen.getByLabelText('Cancellation reason (internal)'),{target:{value:note}});
  fireEvent.click(screen.getByLabelText(/I confirm the exact quantities/));
 }
 it('requires explicit bounded quantities and confirmation, saves and reloads actual cancelled state',async()=>{
  const api=replacementSetup();await open();
  expect(screen.getByText('Shipment number: SH-REPLACEMENT')).toBeTruthy();
  expect(screen.getByText('Warehouse: Hyderabad yard')).toBeTruthy();
  expect(screen.getByText('Replacement quantity: 2 BAG')).toBeTruthy();
  await fill();
  const quantity=screen.getByLabelText(/Verified sellable quantity/);
  const confirm=screen.getByRole('button',{name:'Confirm replacement cancellation'}) as HTMLButtonElement;
  for(const invalid of ['', '-1','2.001','1.0001','1e0']){
   fireEvent.change(quantity,{target:{value:invalid}});expect(confirm.disabled).toBe(true);
  }
  fireEvent.change(quantity,{target:{value:'1.5'}});
  fireEvent.click(screen.getByLabelText(/I confirm the exact quantities/));expect(confirm.disabled).toBe(true);
  fireEvent.click(screen.getByLabelText(/I confirm the exact quantities/));expect(confirm.disabled).toBe(false);
  fireEvent.click(confirm);
  await screen.findByText('Current status: Cancelled');
  expect(api.write.mock.calls).toEqual([['POST',base+'/replacements/'+replacementId+'/cancel',{warehouseId,lines:[{orderItemId:itemId,sellableQty:'1.5'}],note,custody}]]);
  expect(screen.queryByRole('button',{name:/^Cancel replacement$/})).toBeNull();
  expect(screen.getByText('Shipment disposition: Replace')).toBeTruthy();
  expect(screen.getByText('Verified sellable: 1.5 BAG · Segregated: 0.5 BAG')).toBeTruthy();
 });
 it('refreshes stale dispatched state and removes action without resubmitting',async()=>{
  const api=replacementSetup('stale');await open();await fill();
  fireEvent.click(screen.getByRole('button',{name:'Confirm replacement cancellation'}));
  await screen.findByText('Current status: Dispatched');
  expect(screen.queryByRole('dialog',{name:'Confirm replacement cancellation'})).toBeNull();
  expect(screen.queryByRole('button',{name:/^Cancel replacement$/})).toBeNull();
  expect(api.write.mock.calls).toHaveLength(1);
 });
 it('keeps an uncertain decision locked and retries the exact payload',async()=>{
  const api=replacementSetup('uncertain');await open();await fill();
  fireEvent.click(screen.getByRole('button',{name:'Confirm replacement cancellation'}));
  const retry=await screen.findByRole('button',{name:'Retry exact cancellation'});
  await waitFor(()=>expect((retry as HTMLButtonElement).disabled).toBe(false));
  expect((screen.getByLabelText('Cancellation reason (internal)') as HTMLTextAreaElement).closest('fieldset')?.disabled).toBe(true);
  fireEvent.click(retry);
  await screen.findByText('Current status: Cancelled');
  expect(api.write.mock.calls).toHaveLength(2);
  expect(api.write.mock.calls[1]).toEqual(api.write.mock.calls[0]);
 });
 it('closes an uncertain attempt after a failed refresh, navigates another case, and reopens the exact decision',async()=>{
  const api=replacementSetup('uncertain-refresh-fails');await open();await fill();
  fireEvent.click(screen.getByRole('button',{name:'Confirm replacement cancellation'}));
  const close=await screen.findByRole('button',{name:'Close / check later'}) as HTMLButtonElement;
  await waitFor(()=>expect(close.disabled).toBe(false));
  fireEvent.click(close);
  expect(api.write.mock.calls).toHaveLength(1);
  expect(screen.queryByRole('dialog',{name:'Confirm replacement cancellation'})).toBeNull();
  fireEvent.click(screen.getAllByRole('button',{name:'Open conversation'})[1]);
  await waitFor(()=>expect(screen.getByRole('region',{name:'Support conversation'}).textContent).toContain('SUP-OTHER'));
  expect(screen.queryByRole('button',{name:'Reopen exact cancellation attempt'})).toBeNull();
  await open();
  expect(screen.queryByRole('button',{name:/^Cancel replacement$/})).toBeNull();
  fireEvent.click(await screen.findByRole('button',{name:'Reopen exact cancellation attempt'}));
  expect((screen.getByLabelText('Cancellation reason (internal)') as HTMLTextAreaElement).value).toBe(note);
  expect((screen.getByLabelText('Cancellation reason (internal)') as HTMLTextAreaElement).closest('fieldset')?.disabled).toBe(true);
  expect(api.write.mock.calls).toHaveLength(1);
  fireEvent.click(screen.getByRole('button',{name:'Retry exact cancellation'}));
  await screen.findByText('Current status: Cancelled');
  expect(api.write.mock.calls).toHaveLength(2);
  expect(api.write.mock.calls[1]).toEqual(api.write.mock.calls[0]);
  expect(screen.queryByRole('button',{name:'Reopen exact cancellation attempt'})).toBeNull();
 });
 for(const mode of ['legacy','denied'] as const)it('does not offer cancellation for '+mode+' responses',async()=>{
  const api=replacementSetup(mode);await open();
  expect(screen.queryByRole('button',{name:/^Cancel replacement$/})).toBeNull();
  expect(api.write).not.toHaveBeenCalled();
 });
});
