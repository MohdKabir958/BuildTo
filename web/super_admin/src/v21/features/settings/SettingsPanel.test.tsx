// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {SettingsPanel} from './SettingsPanel';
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
  render(<V21ApiProvider client={api as unknown as V21ApiClient}><SettingsPanel canEdit/></V21ApiProvider>);
  await screen.findByText(/commission set nahi hai/);
  fireEvent.change(screen.getByLabelText(/Wajah likho/),{target:{value:'Launch commission zero rakha'}});
  fireEvent.click(screen.getByRole('button',{name:'Commission save karo'}));
  await waitFor(()=>expect(api.write).toHaveBeenCalledWith('PUT','/api/v2/admin/finance/commission-policy',
   {rateBps:0,expectedVersion:0,reason:'Launch commission zero rakha'}));
  await screen.findByText(/Commission save ho gaya: 0%/);
 });
});
