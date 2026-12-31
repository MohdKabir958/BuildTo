// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {SettingsPanel,parseCommission,parsePercentToBps,parseRupeesToPaise,parseSettings} from './SettingsPanel';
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
 it('parsers separate unconfigured, configured and corrupt',()=>{
  expect(parseCommission({configured:false,rateBps:null,version:0}).state).toBe('unconfigured');
  expect(parseCommission({configured:true,rateBps:250,version:2}).state).toBe('configured');
  for(const bad of [{configured:true,rateBps:99999,version:1},
   {configured:true,rateBps:'2.5',version:1},{configured:false,rateBps:0,version:0},
   {configured:true,rateBps:0,version:0},null])
   expect(parseCommission(bad).state).toBe('corrupt');
  const base={configured:true,version:1,codEnabled:true,codLimitPaise:null,
   supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:120};
  expect(parseSettings(base).state).toBe('configured');
  expect(parseSettings({...base,configured:false,version:0}).state).toBe('unconfigured');
  for(const bad of [{...base,codLimitPaise:-5},{...base,codEnabled:'yes'},
   {...base,supportPhone:'99999'},{...base,acceptDeadlineMinutes:99999}])
   expect(parseSettings(bad).state).toBe('corrupt');
 });
 it('corrupt values are not echoed and save is disabled',async()=>{
  const api={
   get:vi.fn(async(path:string)=>path.includes('commission')
    ?{data:{configured:true,rateBps:99999,version:3},requestId:'c'}
    :{data:{configured:true,version:3,codEnabled:true,codLimitPaise:-50,
      supportPhone:'bad',supportWhatsapp:null,acceptDeadlineMinutes:120},requestId:'s'}),
   write:vi.fn(async()=>({data:{},requestId:'x'})),
  };
  render(<V21ApiProvider client={api as unknown as V21ApiClient}><SettingsPanel canEditCommission canEditSettings/></V21ApiProvider>);
  expect(await screen.findByText(/Commission ka saved data kharab/)).toBeTruthy();
  expect(screen.getByText(/Settings ka saved data kharab/)).toBeTruthy();
  expect((screen.getByLabelText(/Naya commission/) as HTMLInputElement).value).toBe('');
  expect((screen.getByLabelText(/COD limit/) as HTMLInputElement).value).toBe('');
  expect((screen.getByLabelText(/Support phone/) as HTMLInputElement).value).toBe('');
  expect((screen.getByRole('button',{name:'Commission save karo'}) as HTMLButtonElement).disabled).toBe(true);
  expect((screen.getByRole('button',{name:'Settings save karo'}) as HTMLButtonElement).disabled).toBe(true);
 });
 it('unconfigured settings are shown distinctly from corrupt',async()=>{
  const api={
   get:vi.fn(async(path:string)=>path.includes('commission')
    ?{data:{configured:true,rateBps:0,version:1},requestId:'c'}
    :{data:{configured:false,version:0,codEnabled:true,codLimitPaise:null,supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:120},requestId:'s'}),
   write:vi.fn(async()=>({data:{},requestId:'x'})),
  };
  render(<V21ApiProvider client={api as unknown as V21ApiClient}><SettingsPanel canEditCommission canEditSettings/></V21ApiProvider>);
  expect(await screen.findByText(/Settings abhi set nahi hain/)).toBeTruthy();
  expect((screen.getByRole('button',{name:'Settings save karo'}) as HTMLButtonElement).disabled).toBe(false);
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
 it('corrupt view is repairable: fresh values PUT with expectedVersion',async()=>{
  const api={
   get:vi.fn(async(path:string)=>path.includes('commission')
    ?{data:{configured:true,corrupt:true,rateBps:null,version:7,basis:'NET_MATERIALS'},requestId:'c'}
    :{data:{configured:true,corrupt:true,version:9,codEnabled:null,codLimitPaise:null,
      supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:null},requestId:'s'}),
   write:vi.fn(async(_m:string,path:string)=>path.includes('commission')
    ?{data:{configured:true,corrupt:false,rateBps:250,version:8,basis:'NET_MATERIALS'},requestId:'wc'}
    :{data:{configured:true,corrupt:false,version:10,codEnabled:true,codLimitPaise:null,
      supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:60},requestId:'ws'}),
  };
  render(<V21ApiProvider client={api as unknown as V21ApiClient}><SettingsPanel canEditCommission canEditSettings/></V21ApiProvider>);
  expect(await screen.findAllByText(/repair.*ho jayega/)).toHaveLength(2);
  // Nothing corrupt is echoed; repair inputs start blank and enabled.
  expect((screen.getByLabelText(/Naya commission/) as HTMLInputElement).value).toBe('');
  expect((screen.getByLabelText(/accept time/) as HTMLInputElement).value).toBe('');
  expect((screen.getByRole('button',{name:'Commission save karo'}) as HTMLButtonElement).disabled).toBe(false);
  expect((screen.getByRole('button',{name:'Settings save karo'}) as HTMLButtonElement).disabled).toBe(false);
  fireEvent.change(screen.getByLabelText(/Naya commission/),{target:{value:'2.5'}});
  fireEvent.change(screen.getByLabelText(/accept time/),{target:{value:'60'}});
  fireEvent.click(screen.getByLabelText(/Cash on Delivery/));
  fireEvent.change(screen.getByLabelText(/Wajah likho/),{target:{value:'Corrupt record repair launch'}});
  fireEvent.click(screen.getByRole('button',{name:'Commission save karo'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('PUT','/api/v2/admin/finance/commission-policy',
   {rateBps:250,expectedVersion:7,reason:'Corrupt record repair launch'}));
  fireEvent.click(screen.getByRole('button',{name:'Settings save karo'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('PUT','/api/v2/admin/marketplace-settings',
   {codEnabled:true,codLimitPaise:null,supportPhone:null,supportWhatsapp:null,
    acceptDeadlineMinutes:60,expectedVersion:9,reason:'Corrupt record repair launch'}));
  await screen.findByText(/Settings save ho gayi/);
 });
 it('corrupt flag with echoed values is not repairable',()=>{
  expect(parseCommission({configured:true,corrupt:true,rateBps:250,version:7}))
   .toEqual({state:'corrupt',commission:null});
  expect(parseSettings({configured:true,corrupt:true,version:9,codEnabled:true,
   codLimitPaise:null,supportPhone:null,supportWhatsapp:null,acceptDeadlineMinutes:60}))
   .toEqual({state:'corrupt',settings:null});
  expect(parseCommission({configured:true,corrupt:false,rateBps:250,version:7}).state)
   .toBe('configured');
 });
});

describe('settings placement and per-section loading',()=>{
 it('reason sits before both save cards and one slow section does not blank the other',async()=>{
  // Commission resolves, settings hangs: commission card is usable and
  // the reason field is above the cards, not below the save buttons.
  const api={
   get:vi.fn((path:string)=>path.includes('commission')
    ?Promise.resolve({data:{configured:true,rateBps:250,version:2},requestId:'c'})
    :new Promise(()=>{})),
   write:vi.fn(async()=>({data:{},requestId:'x'})),
  };
  render(<V21ApiProvider client={api as unknown as V21ApiClient}><SettingsPanel canEditCommission canEditSettings/></V21ApiProvider>);
  expect(await screen.findByText(/Abhi commission: 2.5%/)).toBeTruthy();
  expect(screen.getByText(/Settings load ho rahi hain/)).toBeTruthy();
  const reason=screen.getByLabelText(/Wajah likho/);
  const save=screen.getByRole('button',{name:'Commission save karo'});
  // DOM order: reason comes before the save button.
  expect(reason.compareDocumentPosition(save)&Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
 });
});
