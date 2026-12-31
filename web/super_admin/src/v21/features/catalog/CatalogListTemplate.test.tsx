// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {CatalogAdminPanel} from './CatalogAdminPanel';
import {HelpTip,Modal,MoreMenu} from '../../lib/listTemplate';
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
 it('catalog reload after a write never replaces an unsaved product draft',async()=>{
  setup(['catalog.product-setup']);
  fireEvent.click(await screen.findByRole('tab',{name:/Master product/}));
  fireEvent.click(await screen.findByRole('button',{name:'New master product'}));
  fireEvent.change(screen.getByLabelText('Product name'),
   {target:{value:'Draft kept through reload'}});
  fireEvent.click(screen.getByRole('button',{name:'Cancel'}));
  // Creating a brand reloads every catalog section; the loading state
  // must not unmount the product step and destroy the draft.
  fireEvent.click(screen.getByRole('tab',{name:/Brands/}));
  fireEvent.click(await screen.findByRole('button',{name:'+ Add brand'}));
  fireEvent.change(screen.getByLabelText('Name'),{target:{value:'Reload Brand'}});
  fireEvent.click(screen.getByRole('button',{name:'Create brand'}));
  expect(await screen.findByText('Brand created.')).toBeTruthy();
  fireEvent.click(screen.getByRole('tab',{name:/Master product/}));
  fireEvent.click(await screen.findByRole('button',{name:'Resume unsaved product'}));
  expect((screen.getByLabelText('Product name') as HTMLInputElement).value)
   .toBe('Draft kept through reload');
 },20000);
 it('add-brand popup keeps typed text when closed and reopened',async()=>{
  setup([]);
  fireEvent.click(await screen.findByRole('tab',{name:/Brands/}));
  fireEvent.click(await screen.findByRole('button',{name:'+ Add brand'}));
  fireEvent.change(screen.getByLabelText('Name'),{target:{value:'Kept Brand'}});
  fireEvent.click(screen.getByRole('button',{name:'Cancel'}));
  fireEvent.click(screen.getByRole('button',{name:'+ Add brand'}));
  expect((screen.getByLabelText('Name') as HTMLInputElement).value)
   .toBe('Kept Brand');
 });
 it('help tip Escape closes only the tip, not the popup, and stays clamped',()=>{
  const onClose=vi.fn();
  render(<Modal title="Edit thing" help="Simple help text." onClose={onClose}>
   <button type="button">Inside</button></Modal>);
  const tip=screen.getByRole('button',{name:/Help: Edit thing/});
  fireEvent.click(tip);
  const tooltip=screen.getByRole('tooltip');
  expect(tooltip.className).toContain('visible');
  // Portalled + fixed + clamped width, never a w-60 absolute overflow.
  expect(tooltip.parentElement).toBe(document.body);
  expect(parseFloat(tooltip.style.width)).toBeLessThanOrEqual(240);
  expect(parseFloat(tooltip.style.left)).toBeGreaterThanOrEqual(8);
  fireEvent.keyDown(tip,{key:'Escape'});
  expect(tooltip.className).toContain('invisible');
  expect(onClose).not.toHaveBeenCalled();
  expect(screen.getByRole('dialog',{name:'Edit thing'})).toBeTruthy();
 });
 it('modal Tab focus trap cycles inside the popup',()=>{
  render(<Modal title="Trap" onClose={vi.fn()}>
   <button type="button">First action</button>
   <button type="button">Last action</button></Modal>);
  const last=screen.getByRole('button',{name:'Last action'});
  last.focus();
  fireEvent.keyDown(document,{key:'Tab'});
  expect(document.activeElement)
   .toBe(screen.getByRole('button',{name:'Close popup'}));
 });
 it('more menu is portalled out of overflow-hidden cards and Escape closes it',()=>{
  render(<div className="overflow-hidden"><MoreMenu label="photo 1">
   <button type="button">Move photo 1 up</button>
   <button type="button">Remove photo 1</button></MoreMenu></div>);
  fireEvent.click(screen.getByRole('button',{name:'More actions for photo 1'}));
  const menu=screen.getByRole('menu',{name:'More actions for photo 1'});
  expect(menu.parentElement).toBe(document.body);
  expect(menu.className).toContain('fixed');
  fireEvent.keyDown(document,{key:'Escape'});
  expect(screen.queryByRole('menu')).toBeNull();
 });
 it('hidden-tab modal is inert: Escape/Tab/focus belong to the visible modal only',async()=>{
  const hiddenClose=vi.fn(),visibleClose=vi.fn();
  function Harness(){
   const [tab,setTab]=React.useState<'a'|'b'>('a');
   const [visibleOpen,setVisibleOpen]=React.useState(true);
   return <>
    <button type="button" onClick={()=>setTab(tab==='a'?'b':'a')}>Switch tab</button>
    <div hidden={tab!=='a'}>
     <Modal title="First popup" onClose={hiddenClose}>
      <button type="button">First action</button></Modal></div>
    <div hidden={tab!=='b'}>
     {visibleOpen&&<Modal title="Second popup"
       onClose={()=>{visibleClose();setVisibleOpen(false);}}>
      <button type="button">Second first</button>
      <button type="button">Second last</button></Modal>}</div>
   </>;
  }
  const {container}=render(<Harness/>);
  // A hidden popup is out of the accessibility tree, so query it by
  // attribute; the visible one is queried by role as users see it.
  const dialogByLabel=(name:string)=>container.querySelector(
   '[role="dialog"][aria-label="'+name+'"]')!;
  // First tab live, second mounted-but-hidden and inert.
  expect(screen.getByRole('dialog',{name:'First popup'})
   .contains(document.activeElement)).toBe(true);
  const hiddenDialog=dialogByLabel('Second popup');
  expect(hiddenDialog.getAttribute('aria-hidden')).toBe('true');
  expect((hiddenDialog as HTMLElement&{inert:boolean}).inert).toBe(true);
  // Tab switch while both are open: first goes inert, second takes
  // focus, and neither steals it back.
  fireEvent.click(screen.getByRole('button',{name:'Switch tab'}));
  const firstDialog=dialogByLabel('First popup');
  expect(firstDialog.getAttribute('aria-hidden')).toBe('true');
  expect((firstDialog as HTMLElement&{inert:boolean}).inert).toBe(true);
  const secondDialog=screen.getByRole('dialog',{name:'Second popup'});
  expect(secondDialog.getAttribute('aria-hidden')).toBeNull();
  expect(secondDialog.contains(document.activeElement)).toBe(true);
  // Tab traps inside the visible popup only.
  screen.getByRole('button',{name:'Second last'}).focus();
  fireEvent.keyDown(document,{key:'Tab'});
  expect(document.activeElement).toBe(
   within(secondDialog).getByRole('button',{name:'Close popup'}));
  // Escape closes only the visible popup; the hidden one remains.
  fireEvent.keyDown(document,{key:'Escape'});
  expect(visibleClose).toHaveBeenCalledTimes(1);
  expect(hiddenClose).not.toHaveBeenCalled();
  expect(screen.queryByRole('dialog',{name:'Second popup'})).toBeNull();
  // Focus is not restored into the hidden popup either.
  expect(firstDialog.contains(document.activeElement)).toBe(false);
  expect(dialogByLabel('First popup')).toBeTruthy();
  // With only the hidden popup mounted, Escape does nothing.
  fireEvent.keyDown(document,{key:'Escape'});
  expect(hiddenClose).not.toHaveBeenCalled();
  // Switching back revives it: live, refocused, Escape closes it.
  fireEvent.click(screen.getByRole('button',{name:'Switch tab'}));
  await waitFor(()=>expect(screen.getByRole('dialog',{name:'First popup'})
   .getAttribute('aria-hidden')).toBeNull());
  expect(screen.getByRole('dialog',{name:'First popup'})
   .contains(document.activeElement)).toBe(true);
  fireEvent.keyDown(document,{key:'Escape'});
  expect(hiddenClose).toHaveBeenCalledTimes(1);
 });
 it('more menu closes when its tab becomes hidden',async()=>{
  function Harness(){
   const [hidden,setHidden]=React.useState(false);
   return <>
    <button type="button" onClick={()=>setHidden(true)}>Hide tab</button>
    <div hidden={hidden}><MoreMenu label="photo 1">
     <button type="button">Move photo 1 up</button></MoreMenu></div>
   </>;
  }
  render(<Harness/>);
  fireEvent.click(screen.getByRole('button',{name:'More actions for photo 1'}));
  expect(screen.getByRole('menu',{name:'More actions for photo 1'})).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Hide tab'}));
  await waitFor(()=>expect(screen.queryByRole('menu')).toBeNull());
 });

 it('stacked visible modals: Escape and Tab belong to the top one only',()=>{
  const formClose=vi.fn(),confirmClose=vi.fn();
  render(<>
   <Modal title="Form popup" onClose={formClose}>
    <button type="button">Form action</button></Modal>
   <Modal title="Confirm popup" onClose={confirmClose}>
    <button type="button">Confirm action</button></Modal>
  </>);
  const confirmDialog=screen.getByRole('dialog',{name:'Confirm popup'});
  expect(confirmDialog.contains(document.activeElement)).toBe(true);
  screen.getByRole('button',{name:'Confirm action'}).focus();
  fireEvent.keyDown(document,{key:'Tab'});
  expect(document.activeElement).toBe(
   within(confirmDialog).getByRole('button',{name:'Close popup'}));
  fireEvent.keyDown(document,{key:'Escape'});
  expect(confirmClose).toHaveBeenCalledTimes(1);
  expect(formClose).not.toHaveBeenCalled();
 });

});
