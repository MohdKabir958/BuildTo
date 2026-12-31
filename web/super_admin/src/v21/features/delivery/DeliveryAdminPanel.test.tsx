// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {DeliveryAdminPanel} from './DeliveryAdminPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';
afterEach(()=>{cleanup();vi.restoreAllMocks();});
const city={id:'11111111-1111-4111-a111-111111111111',code:'HYD',name:'Hyderabad',stateCode:'TG',active:false};
const area={id:'22222222-2222-4222-a222-222222222222',cityId:city.id,name:'Old town',postalCodes:['500001'],active:false,centerLat:null,centerLng:null,radiusKm:null};
function setup(){
 const get=vi.fn(async(path:string)=>path.includes('/promotions')?{data:{items:[],nextCursor:null,hasMore:false,truncated:false},requestId:'promo'}:
  path.includes('/areas?')?{data:{items:[area],nextCursor:null,hasMore:false,truncated:false},requestId:'area'}:{data:{items:[city],nextCursor:null,hasMore:false,truncated:false},requestId:'city'});
 const write=vi.fn(async()=>({data:{},requestId:'changed'}));
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><DeliveryAdminPanel/></V21ApiProvider>);
 return {get,write};
}
describe('A08 delivery and promotions UI',()=>{
 it('only activates a city after confirmation, preserving exact route',async()=>{
  const {write}=setup();
  await screen.findByText(/Hyderabad/);
  fireEvent.click(screen.getByRole('button',{name:'Activate'}));
  expect(screen.getByRole('dialog',{name:'Confirm delivery configuration change'})).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('PATCH','/api/v2/admin/delivery/cities/'+city.id,{active:true}));
 });
 it('loads inactive PIN zones from admin API and sends exact area activation',async()=>{
  const {write,get}=setup();
  await screen.findByText(/Hyderabad/);
  fireEvent.click(screen.getByRole('tab',{name:'PIN zones'}));
  fireEvent.change(screen.getByLabelText('City'),{target:{value:city.id}});
  await screen.findByText('Old town');
  expect(get).toHaveBeenCalledWith('/api/v2/admin/delivery/areas?cityId='+city.id,expect.anything());
  fireEvent.click(screen.getByRole('button',{name:'Activate'}));
  fireEvent.click(screen.getByRole('button',{name:'Confirm'}));
  await waitFor(()=>expect(write).toHaveBeenCalledWith('PATCH','/api/v2/admin/delivery/areas/'+area.id,{active:true}));
 });
});

import {AvailabilityReviewPanel} from './AvailabilityReviewPanel';
import {ReturnPolicyPanel} from './BestSellingReturnPolicyPanel';
describe('raw labels and partial caps (delivery)',()=>{
 it('availability filter shows human labels and discloses capped page',async()=>{
  const get=vi.fn(async()=>({data:{items:[],nextCursor:null,hasMore:true,truncated:true},requestId:'avail'}));
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <AvailabilityReviewPanel/></V21ApiProvider>);
  const filter=await screen.findByLabelText('Availability status filter');
  expect([...filter.querySelectorAll('option')].map(o=>[o.textContent,(o as HTMLOptionElement).value]))
   .toEqual([['Draft','DRAFT'],['Approved','APPROVED'],['Rejected','REJECTED'],['All statuses','ALL']]);
  expect(await screen.findByText(/Showing the first 0 availability revisions\. More exist/)).toBeTruthy();
 });
 it('return policy status filter shows human labels, keeps raw values',async()=>{
  const get=vi.fn(async()=>({data:{items:[],nextPage:null,hasMore:true,truncated:true},requestId:'policies'}));
  render(<V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
   <ReturnPolicyPanel/></V21ApiProvider>);
  const filter=await screen.findByLabelText('Policy status');
  expect([...filter.querySelectorAll('option')].map(o=>[o.textContent,(o as HTMLOptionElement).value]))
   .toEqual([['All versions',''],['Draft','DRAFT'],['Approved','APPROVED'],['Rejected','REJECTED'],['Revoked','REVOKED']]);
  expect(await screen.findByText(/Showing the first 0 policy versions\. More exist/)).toBeTruthy();
 });
});
