// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {CatalogAdminPanel} from './CatalogAdminPanel';
import {HelpTip} from '../../lib/listTemplate';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';

afterEach(()=>{cleanup();vi.restoreAllMocks();});
const category={id:'11111111-1111-4111-a111-111111111111',name:'Cement',slug:'cement',
 active:true,parentId:null,displayOrder:0};

function setup(capabilities:string[],brands:unknown[]=[]){
 const get=vi.fn(async(path:string)=>{
  if(path==='/api/v2/system')return {data:{apiVersion:'v2',capabilities},requestId:'system'};
  if(path.includes('/families'))return {data:{items:[],nextCursor:null},requestId:'families'};
  if(path.includes('/categories/'+category.id))return {data:{...category,attributeDefinitions:[]},requestId:'detail'};
  if(path.includes('/categories'))return {data:{items:[category],nextCursor:null},requestId:'cats'};
  if(path.includes('/brands'))return {data:{items:brands,nextCursor:null},requestId:'brands'};
  if(path.includes('/products'))return {data:{items:[],nextCursor:null},requestId:'products'};
  if(path.includes('/listings/pending'))return {data:{items:[],nextCursor:null},requestId:'listings'};
  if(path.includes('/catalog/units'))return {data:{items:[],nextCursor:null},requestId:'units'};
  throw new Error(path);
 });
 const write=vi.fn(async()=>({data:{},requestId:'saved'}));
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}>
  <CatalogAdminPanel/></V21ApiProvider>);
 return {get,write};
}

describe('admin list template + help tips',()=>{
 it('help tip shows plain explanation on tap and hides again',()=>{
  render(<HelpTip label="Brand" text="Brand matlab company ka naam."/>);
  const tip=screen.getByRole('button',{name:/Help: Brand/});
  const tooltip=screen.getByRole('tooltip');
  expect(tooltip.className).toContain('invisible');
  fireEvent.click(tip);
  expect(tooltip.className).toContain('visible');
  expect(tooltip.textContent).toContain('company ka naam');
  fireEvent.click(tip);
  expect(tooltip.className).toContain('invisible');
 });
 it('brands list searches, adds via popup and shows details popup',async()=>{
  const brands=[{id:'b1',name:'Birla A1',slug:'birla-a1'},
   {id:'b2',name:'UltraTech',slug:'ultratech'}];
  const {write}=setup([],brands);
  fireEvent.click(await screen.findByRole('tab',{name:/Brands/}));
  expect(await screen.findByText('Birla A1')).toBeTruthy();
  expect(screen.getByText('2 of 2 brands shown')).toBeTruthy();
  fireEvent.change(screen.getByLabelText('Search brands'),{target:{value:'ultra'}});
  expect(screen.queryByText('Birla A1')).toBeNull();
  expect(screen.getByText('UltraTech')).toBeTruthy();
  fireEvent.change(screen.getByLabelText('Search brands'),{target:{value:''}});
  // Details popup is read-only and honest about missing edit support.
  fireEvent.click(screen.getByRole('button',{name:'View details of Birla A1'}));
  expect(screen.getByRole('dialog',{name:'Birla A1'})).toBeTruthy();
  expect(screen.getAllByText('birla-a1')).toHaveLength(2); // table row + details popup
  fireEvent.click(screen.getByRole('button',{name:'Close'}));
  // Add opens a popup form; slug auto-fills from the name.
  fireEvent.click(screen.getByRole('button',{name:'+ Add brand'}));
  expect(screen.getByRole('dialog',{name:'Add brand'})).toBeTruthy();
  fireEvent.change(screen.getByLabelText('Name'),{target:{value:'JK Lakshmi'}});
  expect((screen.getByLabelText(/Code \(URL slug/) as HTMLInputElement).value)
   .toBe('jk-lakshmi');
  fireEvent.click(screen.getByRole('button',{name:'Create brand'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('POST',
   '/api/v2/admin/catalog/brands',{name:'JK Lakshmi',slug:'jk-lakshmi'}));
  expect(await screen.findByText('Brand created.')).toBeTruthy();
  expect(screen.queryByRole('dialog',{name:'Add brand'})).toBeNull();
 });
 it('unsaved product draft survives closing popup and switching steps',async()=>{
  setup(['catalog.product-setup']);
  fireEvent.click(await screen.findByRole('tab',{name:/Master product/}));
  fireEvent.click(await screen.findByRole('button',{name:'New master product'}));
  expect(screen.getByRole('dialog',{name:'New master product'})).toBeTruthy();
  fireEvent.change(screen.getByLabelText('Product name'),
   {target:{value:'White cement bag'}});
  fireEvent.click(screen.getByRole('button',{name:'Cancel'}));
  expect(screen.queryByRole('dialog',{name:'New master product'})).toBeNull();
  // Switch away and back: the step stayed mounted, draft is intact.
  fireEvent.click(screen.getByRole('tab',{name:/Brands/}));
  fireEvent.click(screen.getByRole('tab',{name:/Master product/}));
  fireEvent.click(await screen.findByRole('button',{name:'Resume unsaved product'}));
  expect((screen.getByLabelText('Product name') as HTMLInputElement).value)
   .toBe('White cement bag');
 });
});
