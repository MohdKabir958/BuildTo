// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {CatalogAdminPanel} from './CatalogAdminPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';
const category={id:'11111111-1111-4111-a111-111111111111',name:'Cement',slug:'cement',active:false,parentId:null,displayOrder:0};
const listing={id:'22222222-2222-4222-a222-222222222222',sku:'CEM-100',
 supplierId:'33333333-3333-4333-a333-333333333333',productId:'44444444-4444-4444-a444-444444444444',
 unitCode:'BAG',unitPrice:'435.0000',taxRateBps:1800,status:'PENDING',active:false,version:7,minOrderQty:'1.000'};
afterEach(()=>{cleanup();vi.restoreAllMocks();});
function setup(capability:unknown=['catalog.category-setup']){
 const get=vi.fn(async(path:string)=>{
  if(path==='/api/v2/system'){if(capability==='unreachable')throw new Error('offline');return {data:{apiVersion:'v2',capabilities:capability},requestId:'system'};}
  if(path.includes('/categories/'+category.id))return {data:{...category,popularOrder:null,imageId:null,allowedUnits:[],attributeDefinitions:[]},requestId:'detail'};
  if(path.includes('/categories'))return {data:{items:[category],nextCursor:null},requestId:'cats'};
  if(path.includes('/brands'))return {data:{items:[],nextCursor:null},requestId:'brands'};
  if(path.includes('/products'))return {data:{items:[],nextCursor:null},requestId:'products'};
  if(path.includes('/listings/pending'))return {data:{items:[listing],nextCursor:null,hasMore:false,truncated:false},requestId:'listings'};
  if(path.includes('/catalog/units'))return {data:{items:[{code:'BAG',name:'Bag'}],nextCursor:null,hasMore:false,truncated:false},requestId:'units'};
  throw new Error(path);
 });
 const write=vi.fn(async()=>({data:{},requestId:'saved'}));
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><CatalogAdminPanel/></V21ApiProvider>);
 return {get,write};
}
describe('A07 master catalog UI',()=>{
 it('renders inactive category and requires confirmation to activate',async()=>{
  const {write}=setup();
  await screen.findByText('Cement');
  fireEvent.click(screen.getByRole('button',{name:/Cement/}));
  fireEvent.click(await screen.findByRole('button',{name:'Activate'}));
  expect(screen.getByRole('dialog',{name:'Confirm catalog change'})).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('PATCH',
   '/api/v2/admin/catalog/categories/'+category.id,{active:true}));
 });
 it.each([[[]],[null],['catalog.category-setup'],['unreachable']])('falls back without an explicit capability array (%j)',async capability=>{
  const {get,write}=setup(capability);
  await screen.findByText('Cement');
  expect(screen.queryByLabelText('Category setup')).toBeNull();
  expect(screen.queryByRole('button',{name:'New category'})).toBeNull();
  expect(screen.getByText(/Advanced category setup is not enabled/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Activate'}));fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('PATCH','/api/v2/admin/catalog/categories/'+category.id,{active:true}));
  expect(get.mock.calls.some(([p])=>p==='/api/v2/admin/catalog/categories/'+category.id)).toBe(false);
 });
 it('moderates a supplier listing with expected optimistic version and exact price',async()=>{
  const {write}=setup();
  await screen.findByText('Cement');
  fireEvent.click(screen.getByRole('tab',{name:/Pending listings/}));
  expect(screen.getByText('INR 435.0000 / BAG')).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Approve'}));
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('POST',
   '/api/v2/admin/catalog/listings/'+listing.id+'/review',{decision:'APPROVE',expectedVersion:7}));
 });
 it('shows request failure instead of inventing empty successful data',async()=>{
  const api={get:vi.fn(async()=>{throw new Error('offline');}),write:vi.fn()};
  render(<V21ApiProvider client={api as unknown as V21ApiClient}><CatalogAdminPanel/></V21ApiProvider>);
  expect(await screen.findByText(/Could not load this section/)).toBeTruthy();
  expect(screen.getByText(/Could not verify advanced catalog features/)).toBeTruthy();
 });
});

import {OfferModerationPanel} from './OfferModerationPanel';
import {SourcingChoice} from './SourcingPanel';
describe('raw labels and partial caps (catalog)',()=>{
 it('offer filter shows human labels, keeps raw values, discloses capped page',async()=>{
  const offer={...listing,supplierName:'Cement House',productName:'Cement',productCode:'CEM',
   productActive:true,supplierApproval:'APPROVED',supplierSuspended:false,canApprove:true,
   canReject:true,canSuspend:false,approvalBlockReason:null,packSize:'1',stepQty:'1',
   maxOrderQty:null,taxInclusive:true,active:false,priceTiers:[]};
  const get=vi.fn(async()=>({data:{items:[offer],nextCursor:null,hasMore:true,truncated:true},requestId:'offers'}));
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <OfferModerationPanel/></V21ApiProvider>);
  const filter=await screen.findByLabelText('Offer status filter');
  expect([...filter.querySelectorAll('option')].map(o=>o.textContent))
   .toEqual(['Pending','Approved','Suspended','Rejected','Draft','Archived','All statuses']);
  expect(await screen.findByText(/Showing the first 1 supplier offers\. More exist/)).toBeTruthy();
  fireEvent.change(filter,{target:{value:'APPROVED'}});
  await waitFor(()=>expect(get).toHaveBeenCalledWith(
   '/api/v2/admin/catalog/listings?status=APPROVED',expect.anything()));
 });
 it('typeahead bare array at the 50 cap discloses possible truncation',async()=>{
  const items=Array.from({length:50},(_,i)=>({id:'id-'+i,label:'Choice '+i}));
  const get=vi.fn(async()=>({data:items,requestId:'choices'}));
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <SourcingChoice kind="products" label="Sourced product" value="" onChange={()=>{}}/></V21ApiProvider>);
  expect(await screen.findByText(/Showing the first 50 matches\. More may exist beyond this list/)).toBeTruthy();
 });
 it('typeahead explicit truncation discloses exact cap with count',async()=>{
  const get=vi.fn(async()=>({data:{items:[{id:'a',label:'Alpha'}],nextCursor:null,
   hasMore:true,truncated:true},requestId:'choices'}));
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <SourcingChoice kind="products" label="Sourced product" value="" onChange={()=>{}}/></V21ApiProvider>);
  expect(await screen.findByText(/Showing the first 1 matches\. More exist beyond this list/)).toBeTruthy();
 });
});
