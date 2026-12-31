// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {CatalogAdminPanel} from './CatalogAdminPanel';
import {GalleryAdminPanel} from './GalleryAdminPanel';
import {SourcingPanel} from './SourcingPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';

afterEach(()=>{cleanup();vi.restoreAllMocks();});
const product={id:'44444444-4444-4444-a444-444444444444',code:'CEM-50',name:'Cement 50 kg',
 categoryId:'11111111-1111-4111-a111-111111111111',categoryName:'Cement',categoryActive:true,
 brandId:null,brandName:null,active:false,hsnCode:null};

function catalogSetup(galleryItems:unknown[],categoryActive=true){
 const get=vi.fn(async(path:string)=>{
  if(path==='/api/v2/system')return {data:{apiVersion:'v2',capabilities:['catalog.gallery-admin']},requestId:'system'};
  if(path.endsWith('/gallery'))return {data:{items:galleryItems,totalCount:galleryItems.length,
   imageIds:(galleryItems as {imageId:string}[]).map(x=>x.imageId),idsTruncated:false,truncated:false,
   hasApprovedPhoto:(galleryItems as {image:{reviewStatus:string}}[]).some(x=>x.image.reviewStatus==='APPROVED')},requestId:'gallery'};
  if(path.includes('/categories'))return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'cats'};
  if(path.includes('/brands'))return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'brands'};
  if(path.includes('/products'))return {data:{items:[{...product,categoryActive}],nextCursor:null,hasMore:false,truncated:false},requestId:'products'};
  if(path.includes('/listings/pending'))return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'listings'};
  if(path.includes('/catalog/units'))return {data:{items:[{code:'BAG',name:'Bag'}],nextCursor:null,hasMore:false,truncated:false},requestId:'units'};
  throw new Error(path);
 });
 const write=vi.fn(async()=>({data:{},requestId:'saved'}));
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><CatalogAdminPanel/></V21ApiProvider>);
 return {get,write};
}
async function openProductsAndPublish(){
 fireEvent.click(await screen.findByRole('tab',{name:/Master product/}));
 fireEvent.click(await screen.findByRole('button',{name:'Publish'}));
 fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
}

describe('Batch 9 admin catalog workflow',()=>{
 it('blocks publishing without an approved gallery photo',async()=>{
  const {write}=catalogSetup([]);
  await openProductsAndPublish();
  expect(await screen.findByText(/Add an approved photo in “Gallery and photos” first/)).toBeTruthy();
  expect(write).not.toHaveBeenCalledWith('PATCH',
   '/api/v2/admin/catalog/products/'+product.id,{active:true});
 });
 it('blocks publishing when the category is inactive',async()=>{
  const {write}=catalogSetup([{imageId:'x',image:{reviewStatus:'APPROVED'}}],false);
  await openProductsAndPublish();
  expect(await screen.findByText(/Activate the category “Cement” first/)).toBeTruthy();
  expect(write).not.toHaveBeenCalled();
 });
 it('publishes with active category and approved photo, with one process nav',async()=>{
  const {write}=catalogSetup([{imageId:'x',image:{reviewStatus:'APPROVED'}}]);
  // One nav row carries the whole process; there is no second steps row.
  expect(await screen.findByLabelText('Catalog process: Category, Brand, Master product, Photo, Publish')).toBeTruthy();
  expect(screen.getByText(/Process: Category → Brand → Master product → Photo → Publish/)).toBeTruthy();
  expect(screen.getByText(/Suppliers only switch a product on/)).toBeTruthy();
  await openProductsAndPublish();
  await waitFor(()=>expect(write).toHaveBeenCalledWith('PATCH',
   '/api/v2/admin/catalog/products/'+product.id,{active:true}));
 });
 it('gallery keeps the legacy pending-photo queue and shows product category',async()=>{
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/gallery'))return {data:{items:[
    {imageId:'draft-1',position:0,source:'LEGACY_SUPPLIER',legacySupplierPhoto:true,attached:true,categoryCovers:[],
     image:{reviewStatus:'DRAFT',uploadedBySupplierId:'s1',canApprove:true,canReject:true,approvalBlockReason:null,uploadedBySupplier:{displayName:'Old Supplier'}}}],
    totalCount:1,imageIds:['draft-1'],idsTruncated:false,truncated:false,hasApprovedPhoto:false},requestId:'g'};
   if(path==='/api/v2/admin/catalog/photos')return {data:{items:[
    {id:'legacy-1',reviewStatus:'DRAFT',proposedProductId:product.id,uploadedBySupplierId:'s1',source:'LEGACY_SUPPLIER',attached:true,
     categoryCovers:[{categoryId:'cat-1',name:'Cement',code:'CEM'}],canApprove:false,canReject:true,
     approvalBlockReason:'A different admin must approve this photo',
     createdAt:'2026-12-30T00:00:00Z',proposedProduct:{name:'Cement 50 kg',code:'CEM-50'},
     uploadedBySupplier:{displayName:'Old Supplier'},galleryEntries:[]},
    {id:'legacy-2',reviewStatus:'DRAFT',proposedProductId:null,uploadedBySupplierId:null,attached:false,categoryCovers:[],
     approvalBlockReason:null,canReject:true,
     createdAt:'2026-12-30T00:00:00Z',proposedProduct:null,uploadedBySupplier:null,galleryEntries:[]},
   ],nextCursor:null,hasMore:false,truncated:false},requestId:'queue'};
   throw new Error('unexpected '+path);
  });
  const write=vi.fn(async()=>({data:{items:[]},requestId:'saved'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}>
   <GalleryAdminPanel products={[{...product}]} loadingProducts={false}/></V21ApiProvider>);
  expect(await screen.findByLabelText('Legacy pending photo queue')).toBeTruthy();
  expect(screen.getByText(/Migration policy/)).toBeTruthy();
  expect(screen.getByText(/Uploaded by Old Supplier/)).toBeTruthy();
  expect(screen.getByText(/No product attached/)).toBeTruthy();
  // Unattached legacy photo cannot be approved from the UI.
  expect((screen.getByRole('button',{name:'Approve legacy photo 2'}) as HTMLButtonElement).disabled).toBe(true);
  expect(screen.getAllByText(/Suppliers cannot upload new product photos/).length).toBeGreaterThan(0);
  // Backend canApprove=false disables approve with a reason.
  expect((screen.getByRole('button',{name:'Approve legacy photo 1'}) as HTMLButtonElement).disabled).toBe(true);
  expect(screen.getByText(/different admin must approve/)).toBeTruthy();
  expect(screen.getByText(/Category cover for Cement \(CEM\)/)).toBeTruthy();
  // Undefined canApprove fails closed too.
  expect(screen.getByText(/Approval is not available for this photo/)).toBeTruthy();
  fireEvent.change(screen.getByLabelText('Gallery product'),{target:{value:product.id}});
  expect(await screen.findByRole('button',{name:'Reject pending photo 1'})).toBeTruthy();
  expect(screen.getByRole('option',{name:/Cement 50 kg \(CEM-50\) · Cement · Not published/})).toBeTruthy();
  expect(get.mock.calls.some(([p])=>p==='/api/v2/admin/catalog/photos')).toBe(true);
  // Gallery provenance is flagged, not claimed admin-only.
  expect(screen.getByText(/Legacy supplier photo/)).toBeTruthy();
  // Pending gallery photo can be approved too, not only rejected.
  expect(screen.getByRole('button',{name:'Approve pending photo 1'})).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Reject pending photo 1'}));
  fireEvent.click(screen.getByRole('button',{name:'Confirm photo decision'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('POST',
   '/api/v2/admin/catalog/photos/draft-1/review',{decision:'REJECTED',expectedReviewStatus:'DRAFT'}));
 });
 it('missing-product request offers a create-master-product path',async()=>{
  // Supplier-origin request: requester identity is shown as the
  // supplier, never relabelled as a customer.
  const row={id:'req-1',publicNumber:'SRC-1',materialName:'AAC block 600x200',brandText:'Birla A1',
   sizeText:'600x200x100',quantityText:'500',notes:'Customers ask daily',status:'NEW',version:1,assignedAdminId:null,
   originType:'SUPPLIER',originSupplierId:'sup-1',originSupplierName:'Shree Traders',customerId:null,customerName:null,
   assignedSupplierId:null,sourcedProductId:null,duplicateOfId:null,resolutionNote:null,
   searchContext:null,createdAt:'2026-12-30T00:00:00Z',history:[],historyTruncated:true};
  const get=vi.fn(async(path:string)=>{
   if(path.includes('/choices/'))return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'choices'};
   if(path.endsWith('/req-1'))return {data:row,requestId:'detail'};
   return {data:{items:[row],nextCursor:null,hasMore:false,truncated:false},requestId:'rows'};
  });
  const onCreateProduct=vi.fn();
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <SourcingPanel onCreateProduct={onCreateProduct}/></V21ApiProvider>);
  expect(await screen.findByText(/Supplier: Shree Traders/)).toBeTruthy();
  expect(screen.getByText(/Brand: Birla A1/)).toBeTruthy();
  expect(screen.getByText(/Note: Customers ask daily/)).toBeTruthy();
  expect(screen.queryByText(/Customers asked for these materials/)).toBeNull();
  fireEvent.click(await screen.findByRole('button',{name:/AAC block 600x200/}));
  expect(await screen.findByText(/Requested by: Supplier: Shree Traders/)).toBeTruthy();
  expect(screen.getByText(/Status history is truncated/)).toBeTruthy();
  fireEvent.click(await screen.findByRole('button',
   {name:'Create master product for “AAC block 600x200”'}));
  expect(onCreateProduct).toHaveBeenCalledWith('AAC block 600x200','Birla A1');
 });
 it('sourcing request without requester identity is not called a customer',async()=>{
  const row={id:'req-2',publicNumber:'SRC-2',materialName:'White cement',brandText:null,
   sizeText:null,quantityText:null,notes:null,status:'NEW',version:1,assignedAdminId:null,
   assignedSupplierId:null,sourcedProductId:null,duplicateOfId:null,resolutionNote:null,
   searchContext:null,createdAt:'2026-12-30T00:00:00Z',history:[],
   // Exact backend DTO for an older row: UNKNOWN origin, no identity.
   originType:'UNKNOWN',originSupplierId:null,originSupplierName:null,
   customerId:null,customerName:null,historyTruncated:false};
  const get=vi.fn(async(path:string)=>{
   if(path.includes('/choices/'))return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'choices'};
   if(path.endsWith('/req-2'))return {data:row,requestId:'detail'};
   return {data:{items:[row],nextCursor:null,hasMore:false,truncated:false},requestId:'rows'};
  });
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <SourcingPanel/></V21ApiProvider>);
  expect(await screen.findByText(/Requester not recorded/)).toBeTruthy();
 });
});
