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
  expect(await screen.findByText(/Could not load 1 · Categories/)).toBeTruthy();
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
 it('typeahead follows nextCursor, dedupes, and stops on A-B-A',async()=>{
  const pages:Record<string,unknown>={
   '':{items:[{id:'a',label:'Alpha'},{id:'b',label:'Beta'}],nextCursor:'cur-a',hasMore:true,truncated:true},
   'cur-a':{items:[{id:'b',label:'Beta again'},{id:'c',label:'Gamma'}],nextCursor:'cur-b',hasMore:true,truncated:true},
   'cur-b':{items:[{id:'d',label:'Delta'}],nextCursor:'cur-a',hasMore:true,truncated:true}};
  const get=vi.fn(async(path:string)=>{
   const cursor=new URLSearchParams(path.split('?')[1]??'').get('cursor')??'';
   return {data:pages[cursor],requestId:'choices'};});
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <SourcingChoice kind="products" label="Sourced product" value="" onChange={()=>{}}/></V21ApiProvider>);
  fireEvent.click(await screen.findByRole('button',{name:'Load more Sourced product choices'}));
  expect(await screen.findByRole('option',{name:'Gamma'})).toBeTruthy();
  expect(screen.getAllByRole('option',{name:/Beta/})).toHaveLength(1);
  fireEvent.click(screen.getByRole('button',{name:'Load more Sourced product choices'}));
  // A-B-A: error surfaces, loaded choices are retained.
  expect(await screen.findByRole('alert')).toBeTruthy();
  expect(screen.getByRole('option',{name:'Gamma'})).toBeTruthy();
  expect(screen.queryByRole('option',{name:'Delta'})).toBeNull();
 });
 it('typeahead explicit truncation discloses exact cap with count',async()=>{
  const get=vi.fn(async()=>({data:{items:[{id:'a',label:'Alpha'}],nextCursor:null,
   hasMore:true,truncated:true},requestId:'choices'}));
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <SourcingChoice kind="products" label="Sourced product" value="" onChange={()=>{}}/></V21ApiProvider>);
  expect(await screen.findByText(/Showing the first 1 matches\. More exist beyond this list/)).toBeTruthy();
 });
});

describe('loading honesty and single process (manual-test fixes)',()=>{
 it('capability tabs never vanish: unsupported gallery/sourcing explain themselves',async()=>{
  // Old staging without gallery/sourcing capabilities: both tabs stay
  // visible with an honest not-enabled message instead of disappearing.
  setup([]);
  await screen.findByText('Cement');
  fireEvent.click(screen.getByRole('tab',{name:/Gallery and photos/}));
  expect(await screen.findByText(/photo gallery is not enabled by the connected API/)).toBeTruthy();
  fireEvent.click(screen.getByRole('tab',{name:/Product suggestions/}));
  expect(await screen.findByText(/Product suggestions are not enabled by the connected API/)).toBeTruthy();
 });
 it('one failed section does not blank the others',async()=>{
  // Brands endpoint down, categories fine: categories still render and
  // the brands tab names its own failure.
  const get=vi.fn(async(path:string)=>{
   if(path==='/api/v2/system')return {data:{apiVersion:'v2',capabilities:[]},requestId:'system'};
   if(path.includes('/brands'))throw new Error('brands offline');
   if(path.includes('/categories'))return {data:{items:[category],nextCursor:null},requestId:'cats'};
   if(path.includes('/products'))return {data:{items:[],nextCursor:null},requestId:'products'};
   if(path.includes('/listings/pending'))return {data:{items:[],nextCursor:null},requestId:'listings'};
   if(path.includes('/catalog/units'))return {data:{items:[],nextCursor:null},requestId:'units'};
   throw new Error(path);
  });
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}><CatalogAdminPanel/></V21ApiProvider>);
  expect(await screen.findByText('Cement')).toBeTruthy();
  fireEvent.click(screen.getByRole('tab',{name:/Brands/}));
  expect(await screen.findByText(/Could not load 2 · Brands/)).toBeTruthy();
  expect(screen.getByText(/Other sections above still work/)).toBeTruthy();
 });
 it('product setup is the single product list: no duplicate table or Publish',async()=>{
  const product={id:'44444444-4444-4444-a444-444444444444',code:'CEM-50',name:'Cement 50 kg',
   categoryId:category.id,categoryName:'Cement',categoryActive:true,brandId:null,brandName:null,
   active:false,hsnCode:null};
  const get=vi.fn(async(path:string)=>{
   if(path==='/api/v2/system')return {data:{apiVersion:'v2',capabilities:['catalog.product-setup']},requestId:'system'};
   if(path.includes('/families'))return {data:{items:[],nextCursor:null},requestId:'families'};
   if(path.includes('/categories'))return {data:{items:[{...category,active:true}],nextCursor:null},requestId:'cats'};
   if(path.includes('/brands'))return {data:{items:[],nextCursor:null},requestId:'brands'};
   if(path.includes('/products'))return {data:{items:[product],nextCursor:null},requestId:'products'};
   if(path.includes('/listings/pending'))return {data:{items:[],nextCursor:null},requestId:'listings'};
   if(path.includes('/catalog/units'))return {data:{items:[{code:'BAG',name:'Bag'}],nextCursor:null},requestId:'units'};
   throw new Error(path);
  });
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}><CatalogAdminPanel/></V21ApiProvider>);
  fireEvent.click(await screen.findByRole('tab',{name:/Master product/}));
  // Exactly one row for the product (setup list), no legacy table copy.
  expect(await screen.findAllByText(/Cement 50 kg/)).toHaveLength(1);
  expect(screen.queryByRole('button',{name:'Publish'})).toBeNull();
  // Families are advanced/optional, not part of the main process.
  expect(screen.getByText(/Advanced: product families \(optional\)/)).toBeTruthy();
 });
 it('inline brand create inside the product form selects the new brand',async()=>{
  const brand={id:'55555555-5555-4555-a555-555555555555',name:'Birla A1',slug:'birla-a1'};
  const get=vi.fn(async(path:string)=>{
   if(path==='/api/v2/system')return {data:{apiVersion:'v2',capabilities:['catalog.product-setup']},requestId:'system'};
   if(path.includes('/families'))return {data:{items:[],nextCursor:null},requestId:'families'};
   if(path.includes('/categories/'+category.id))return {data:{...category,active:true,attributeDefinitions:[]},requestId:'detail'};
   if(path.includes('/categories'))return {data:{items:[{...category,active:true}],nextCursor:null},requestId:'cats'};
   if(path.includes('/brands'))return {data:{items:[brand],nextCursor:null},requestId:'brands'};
   if(path.includes('/products'))return {data:{items:[],nextCursor:null},requestId:'products'};
   if(path.includes('/listings/pending'))return {data:{items:[],nextCursor:null},requestId:'listings'};
   if(path.includes('/catalog/units'))return {data:{items:[],nextCursor:null},requestId:'units'};
   throw new Error(path);
  });
  const write=vi.fn(async()=>({data:brand,requestId:'saved'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><CatalogAdminPanel/></V21ApiProvider>);
  fireEvent.click(await screen.findByRole('tab',{name:/Master product/}));
  fireEvent.click(await screen.findByRole('button',{name:'New master product'}));
  fireEvent.click(screen.getByRole('button',{name:'+ New brand here'}));
  fireEvent.change(screen.getByLabelText(/New brand name/),{target:{value:'Birla A1'}});
  fireEvent.click(screen.getByRole('button',{name:'Create brand'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('POST',
   '/api/v2/admin/catalog/brands',{name:'Birla A1',slug:'birla-a1'}));
  expect(await screen.findByText(/Brand created and selected/)).toBeTruthy();
 });
});
