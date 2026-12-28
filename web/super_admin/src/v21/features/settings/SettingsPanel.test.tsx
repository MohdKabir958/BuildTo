// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {SettingsPanel,parsePercentToBps,parseRupeesToPaise} from './SettingsPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';
afterEach(()=>{cleanup();vi.restoreAllMocks();});
describe('Batch3 settings',()=>{
 it('shows unconfigured commission and saves 0%',async()=>{
  const api={
   get:vi.fn(async(path:string)=>path.includes('commission')
    ?{data:{configured:false,rateBps:null,version:0},requestId:'c'}
    :{data:{configured:false,version:0,codEnabled:true,codLimitPaise:null,supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:120},requestId:'s'}),
   write:vi.fn(async()=>({data:{configured:true,rateBps:0,version:1},requestId:'saved'})),
  };
  render(<V21ApiProvider client={api as unknown as V21ApiClient}><SettingsPanel canEditCommission canEditSettings/></V21ApiProvider>);
  await screen.findByText(/commission set nahi hai/);
  fireEvent.change(screen.getByLabelText(/Wajah likho/),{target:{value:'Launch commission zero rakha'}});
  fireEvent.click(screen.getByRole('button',{name:'Commission save karo'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('PUT','/api/v2/admin/finance/commission-policy',
   {rateBps:0,expectedVersion:0,reason:'Launch commission zero rakha'}));
  await screen.findByText(/Commission save ho gaya: 0%/);
  });
 it('money parsing rejects NaN, negative, excess decimals and over-limit',()=>{
  expect(parseRupeesToPaise('')).toBeNull();
  expect(parseRupeesToPaise('10.5')).toBe(1050);
  expect(parseRupeesToPaise('10.999')).toBeUndefined();
  expect(parseRupeesToPaise('-5')).toBeUndefined();
  expect(parseRupeesToPaise('abc')).toBeUndefined();
  expect(parseRupeesToPaise('NaN')).toBeUndefined();
  expect(parseRupeesToPaise('10000000')).toBe(1000000000);
  expect(parseRupeesToPaise('10000000.01')).toBeUndefined();
  expect(parsePercentToBps('2.5')).toBe(250);
  expect(parsePercentToBps('')).toBeUndefined();
  expect(parsePercentToBps('-1')).toBeUndefined();
  expect(parsePercentToBps('50.01')).toBeUndefined();
 });
 it('finance can edit commission but not COD settings',async()=>{
  const api={
   get:vi.fn(async(path:string)=>path.includes('commission')
    ?{data:{configured:true,rateBps:0,version:1},requestId:'c'}
    :{data:{configured:true,version:1,codEnabled:true,codLimitPaise:null,supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:120},requestId:'s'}),
   write:vi.fn(async()=>({data:{},requestId:'x'})),
  };
  render(<V21ApiProvider client={api as unknown as V21ApiClient}>
   <SettingsPanel canEditCommission canEditSettings={false}/></V21ApiProvider>);
  await screen.findByText(/Commission aap badal sakte hain/);
  expect((screen.getByLabelText(/Naya commission/) as HTMLInputElement).disabled).toBe(false);
  expect((screen.getByLabelText(/COD limit/) as HTMLInputElement).disabled).toBe(true);
  expect((screen.getByRole('button',{name:'Settings save karo'}) as HTMLButtonElement).disabled).toBe(true);
 });
});
