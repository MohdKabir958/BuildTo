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
  if(path.endsWith('/gallery'))return {data:{items:galleryItems},requestId:'gallery'};
  if(path.includes('/categories'))return {data:{items:[],nextCursor:null},requestId:'cats'};
  if(path.includes('/brands'))return {data:{items:[],nextCursor:null},requestId:'brands'};
  if(path.includes('/products'))return {data:{items:[{...product,categoryActive}],nextCursor:null},requestId:'products'};
  if(path.includes('/listings/pending'))return {data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'listings'};
  if(path.includes('/catalog/units'))return {data:{items:[{code:'BAG',name:'Bag'}],nextCursor:null,hasMore:false,truncated:false},requestId:'units'};
  throw new Error(path);
 });
 const write=vi.fn(async()=>({data:{},requestId:'saved'}));
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><CatalogAdminPanel/></V21ApiProvider>);
 return {get,write};
}
async function openProductsAndPublish(){
 fireEvent.click(await screen.findByRole('tab',{name:'Products'}));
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
 it('publishes with active category and approved photo, with workflow steps',async()=>{
  const {write}=catalogSetup([{imageId:'x',image:{reviewStatus:'APPROVED'}}]);
  expect(await screen.findByLabelText('Catalog setup steps')).toBeTruthy();
  expect(screen.getByText(/Suppliers only switch a product on/)).toBeTruthy();
  await openProductsAndPublish();
  await waitFor(()=>expect(write).toHaveBeenCalledWith('PATCH',
   '/api/v2/admin/catalog/products/'+product.id,{active:true}));
 });
 it('gallery has no supplier-photo moderation queue and shows product category',async()=>{
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/gallery'))return {data:{items:[
    {imageId:'draft-1',position:0,image:{reviewStatus:'DRAFT',uploadedBySupplierId:'s1'}}]},requestId:'g'};
   throw new Error('unexpected '+path);
  });
  const write=vi.fn(async()=>({data:{items:[]},requestId:'saved'}));
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}>
   <GalleryAdminPanel products={[{...product}]} loadingProducts={false}/></V21ApiProvider>);
  expect(screen.queryByLabelText('Photo review queue')).toBeNull();
  expect(screen.getByText(/suppliers do not upload product photos/)).toBeTruthy();
  fireEvent.change(screen.getByLabelText('Gallery product'),{target:{value:product.id}});
  expect(await screen.findByRole('button',{name:'Reject pending photo 1'})).toBeTruthy();
  expect(screen.getByRole('option',{name:/Cement 50 kg \(CEM-50\) · Cement · Not published/})).toBeTruthy();
  expect(get.mock.calls.some(([p])=>p==='/api/v2/admin/catalog/photos')).toBe(false);
  fireEvent.click(screen.getByRole('button',{name:'Reject pending photo 1'}));
  fireEvent.click(screen.getByRole('button',{name:'Confirm photo decision'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('POST',
   '/api/v2/admin/catalog/photos/draft-1/review',{decision:'REJECTED',expectedReviewStatus:'DRAFT'}));
 });
 it('missing-product request offers a create-master-product path',async()=>{
  const row={id:'req-1',publicNumber:'SRC-1',materialName:'AAC block 600x200',brandText:null,
   sizeText:null,quantityText:'500',notes:null,status:'NEW',version:1,assignedAdminId:null,
   assignedSupplierId:null,sourcedProductId:null,duplicateOfId:null,resolutionNote:null,
   searchContext:null,createdAt:'2026-12-30T00:00:00Z',history:[]};
  const get=vi.fn(async(path:string)=>{
   if(path.includes('/choices/'))return {data:[],requestId:'choices'};
   if(path.endsWith('/req-1'))return {data:row,requestId:'detail'};
   return {data:{items:[row],nextCursor:null},requestId:'rows'};
  });
  const onCreateProduct=vi.fn();
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <SourcingPanel onCreateProduct={onCreateProduct}/></V21ApiProvider>);
  fireEvent.click(await screen.findByRole('button',{name:/AAC block 600x200/}));
  fireEvent.click(await screen.findByRole('button',
   {name:'Create master product for “AAC block 600x200”'}));
  expect(onCreateProduct).toHaveBeenCalledWith('AAC block 600x200');
 });
});
