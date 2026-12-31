// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {CategorySetupPanel} from './CategorySetupPanel';
import {ProductSetupPanel} from './ProductSetupPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';

afterEach(()=>{cleanup();vi.restoreAllMocks();});

// Unsaved specification work must never be cleared silently: every
// path that would clear it asks first, and cancelling preserves the
// typed values (and the current selection) exactly.
describe('unsaved specification preserve-on-cancel',()=>{
 it('category: re-Edit of the same definition confirms before discarding typed changes',async()=>{
  const category={id:'cat-cement',name:'Cement',slug:'cement',parentId:null,
   active:true,displayOrder:0,popularOrder:null,imageId:null};
  const get=vi.fn(async(path:string)=>{
   if(path.endsWith('/categories/'+category.id))return {data:{...category,
    allowedUnits:[],attributeDefinitions:[{key:'grade',label:'Grade',
     valueType:'TEXT',unitLabel:null,choices:null,required:false,
     active:true,displayOrder:0}]},requestId:'detail'};
   if(path.includes('/categories'))
    return {data:{items:[category],nextCursor:null},requestId:'cats'};
   throw new Error(path);
  });
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <CategorySetupPanel units={[]}/></V21ApiProvider>);
  fireEvent.click(await screen.findByRole('button',{name:'Edit Cement'}));
  expect(await screen.findByRole('dialog',{name:'Edit category: Cement'}))
   .toBeTruthy();
  fireEvent.click(screen.getByText(/Advanced: product specification/));
  fireEvent.click(await screen.findByRole('button',{name:'Edit Grade'}));
  const label=screen.getByLabelText('Customer-facing specification name');
  fireEvent.change(label,{target:{value:'Grade typed by admin'}});
  // Same-spec re-Edit with dirty work: cancel keeps the typing.
  const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
  fireEvent.click(screen.getByRole('button',{name:'Edit Grade'}));
  expect(confirm).toHaveBeenCalledWith(
   expect.stringContaining('unsaved specification changes'));
  expect((screen.getByLabelText('Customer-facing specification name') as HTMLInputElement).value).toBe('Grade typed by admin');
  // Confirming discards and reloads the saved definition.
  confirm.mockReturnValue(true);
  fireEvent.click(screen.getByRole('button',{name:'Edit Grade'}));
  expect((screen.getByLabelText('Customer-facing specification name') as HTMLInputElement).value).toBe('Grade');
 });

 const categories=[
  {id:'cat1',name:'Cement',slug:'cement',active:true,parentId:null},
  {id:'cat2',name:'Steel',slug:'steel',active:true,parentId:null},
  {id:'cat3',name:'Paint',slug:'paint',active:true,parentId:null}];
 const def=(key:string,label:string)=>({key,label,valueType:'TEXT',
  unitLabel:null,choices:null,required:false,active:true});
 function productSetup(){
  const get=vi.fn(async(path:string)=>{
   if(path.includes('/families'))return {data:{items:[{id:'fam-steel',
    code:'FAM-STEEL',name:'Steel family',categoryId:'cat2',brandId:null,
    active:true}],nextCursor:null},requestId:'families'};
   if(path.endsWith('/categories/cat1'))
    return {data:{attributeDefinitions:[def('grade','Grade')]},requestId:'d1'};
   if(path.endsWith('/categories/cat2'))
    return {data:{attributeDefinitions:[def('size','Size')]},requestId:'d2'};
   if(path.endsWith('/categories/cat3'))
    return {data:{attributeDefinitions:[]},requestId:'d3'};
   if(path.includes('/categories'))
    return {data:{items:categories,nextCursor:null},requestId:'cats'};
   if(path.includes('/brands'))
    return {data:{items:[],nextCursor:null},requestId:'brands'};
   if(path.includes('/products'))
    return {data:{items:[],nextCursor:null},requestId:'products'};
   throw new Error(path);
  });
  const write=vi.fn(async(_method:string,path:string)=>
   path.endsWith('/categories')
    ?{data:{id:'cat3',name:'Paint',active:false,parentId:null},requestId:'made'}
    :{data:{},requestId:'saved'});
  render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}>
   <ProductSetupPanel/></V21ApiProvider>);
  return {get,write};
 }
 async function openWithTypedSpec(){
  fireEvent.click(await screen.findByRole('button',{name:'New master product'}));
  fireEvent.change(screen.getByLabelText('Product category'),
   {target:{value:'cat1'}});
  fireEvent.change(await screen.findByLabelText('Grade'),
   {target:{value:'OPC 53'}});
 }

 it('product: category change confirms; cancel preserves category and specification',async()=>{
  productSetup();
  const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
  fireEvent.click(await screen.findByRole('button',{name:'New master product'}));
  fireEvent.change(screen.getByLabelText('Product category'),
   {target:{value:'cat1'}});
  await screen.findByLabelText('Grade');
  // No specification values yet: changing category needs no confirm.
  fireEvent.change(screen.getByLabelText('Product category'),
   {target:{value:'cat2'}});
  expect(confirm).not.toHaveBeenCalled();
  await screen.findByLabelText('Size');
  fireEvent.change(screen.getByLabelText('Product category'),
   {target:{value:'cat1'}});
  fireEvent.change(await screen.findByLabelText('Grade'),
   {target:{value:'OPC 53'}});
  // Typed values: cancel keeps category and specification exactly.
  fireEvent.change(screen.getByLabelText('Product category'),
   {target:{value:'cat2'}});
  expect(confirm).toHaveBeenCalledWith(
   expect.stringContaining('unsaved specification values'));
  expect((screen.getByLabelText('Product category') as HTMLSelectElement)
   .value).toBe('cat1');
  expect((screen.getByLabelText('Grade') as HTMLInputElement).value)
   .toBe('OPC 53');
  // Confirming changes category and clears the old values.
  confirm.mockReturnValue(true);
  fireEvent.change(screen.getByLabelText('Product category'),
   {target:{value:'cat2'}});
  await screen.findByLabelText('Size');
  expect((screen.getByLabelText('Product category') as HTMLSelectElement)
   .value).toBe('cat2');
  expect(screen.queryByLabelText('Grade')).toBeNull();
 });

 it('product: family change confirms; cancel preserves family, category and specification',async()=>{
  productSetup();
  await openWithTypedSpec();
  const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
  fireEvent.change(screen.getByLabelText('Product family (optional)'),
   {target:{value:'fam-steel'}});
  expect(confirm).toHaveBeenCalledWith(
   expect.stringContaining('unsaved specification values'));
  expect((screen.getByLabelText('Product family (optional)') as HTMLSelectElement).value).toBe('');
  expect((screen.getByLabelText('Product category') as HTMLSelectElement)
   .value).toBe('cat1');
  expect((screen.getByLabelText('Grade') as HTMLInputElement).value)
   .toBe('OPC 53');
  confirm.mockReturnValue(true);
  fireEvent.change(screen.getByLabelText('Product family (optional)'),
   {target:{value:'fam-steel'}});
  await screen.findByLabelText('Size');
  expect((screen.getByLabelText('Product family (optional)') as HTMLSelectElement).value).toBe('fam-steel');
  expect(screen.queryByLabelText('Grade')).toBeNull();
 });

 it('product: inline category create confirms before creating; cancel creates nothing and preserves specification',async()=>{
  const {write}=productSetup();
  await openWithTypedSpec();
  fireEvent.click(screen.getByRole('button',{name:'+ New category here'}));
  fireEvent.change(screen.getByLabelText('New category name (created active)'),
   {target:{value:'Paint'}});
  const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
  fireEvent.click(screen.getByRole('button',
   {name:'Create & activate category'}));
  expect(confirm).toHaveBeenCalledWith(
   expect.stringContaining('unsaved specification values'));
  expect(write).not.toHaveBeenCalled();
  expect((screen.getByLabelText('Grade') as HTMLInputElement).value)
   .toBe('OPC 53');
  expect((screen.getByLabelText('New category name (created active)') as HTMLInputElement).value).toBe('Paint');
  expect((screen.getByLabelText('Product category') as HTMLSelectElement)
   .value).toBe('cat1');
  confirm.mockReturnValue(true);
  fireEvent.click(screen.getByRole('button',
   {name:'Create & activate category'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('POST',
   '/api/v2/admin/catalog/categories',
   {name:'Paint',slug:'paint',displayOrder:0}));
  await waitFor(()=>expect((screen.getByLabelText('Product category') as HTMLSelectElement).value).toBe('cat3'));
  expect(screen.queryByLabelText('Grade')).toBeNull();
 });
});
