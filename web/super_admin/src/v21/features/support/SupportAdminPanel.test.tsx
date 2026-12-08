// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {SupportAdminPanel} from './SupportAdminPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';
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
  if(path.endsWith('/returns'))return {data:returns,requestId:'returns'};
  if(path.endsWith('/reviews?status=PENDING'))return {data:reviews,requestId:'reviews'};
  if(path.endsWith('/reviews?status=PUBLISHED'))return {data:reviews.map(r=>({...r,status:'PUBLISHED'})),requestId:'published'};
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
   return {data:[],requestId:'other'};
  });
  const write=vi.fn(async(_method:string,_path:string,_body?:unknown)=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/All materials rejected: SH-123/);
  fireEvent.click(screen.getByRole('button',{name:'Open conversation'}));
  expect(await screen.findByText(/All-rejected handover review/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'IN PROGRESS'}));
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
   return {data:[],requestId:'other'};
  });
  const write=vi.fn(async(_method:string,_path:string,_body?:unknown)=>({data:{},requestId:'written'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><SupportAdminPanel/></V21ApiProvider>);
  await screen.findByText(/All materials rejected: SH-123/);
  fireEvent.click(screen.getByRole('button',{name:'Open conversation'}));
  expect(await screen.findByText('Shipment disposition: PENDING')).toBeTruthy();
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
  fireEvent.click(screen.getByRole('button',{name:'APPROVE'}));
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
});
