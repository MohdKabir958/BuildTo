// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor,within} from '@testing-library/react';
import {AdminShell} from './AdminShell';
import {V21ApiProvider} from './lib/ApiProvider';
import type {V21ApiClient} from './lib/apiClient';
import {fetchPublicRelease,validateApiOrigin} from './publicRelease';

afterEach(()=>{cleanup();vi.unstubAllGlobals();vi.restoreAllMocks();});

describe('Splyzo A01 admin shell',()=>{
  it('shows real empty-state foundation, without legacy requests or invented KPIs',()=>{
    const fetch=vi.fn();vi.stubGlobal('fetch',fetch);
    render(<AdminShell apiBaseUrl=""/>);
    expect(screen.getByRole('heading',{name:'Built for better marketplace operations.'})).toBeTruthy();
    expect(screen.getByText('API origin not configured')).toBeTruthy();
    expect(screen.getByRole('button',{name:'Suppliers'})).toBeTruthy();
    expect(screen.queryByText(/restaurant|rider|₹[0-9]/i)).toBeNull();
    expect(fetch).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button',{name:'Catalog'}));
    expect(screen.getByText(/Sign in with an approved administrator account to open this module/)).toBeTruthy();
    expect(screen.getByText('Sign-in required')).toBeTruthy();
    expect(fetch).not.toHaveBeenCalled();
  });

  it('uses only public V2.1 system metadata and never sends bearer credentials',async()=>{
    const fetch=vi.fn(async (_url:string,_init?:RequestInit)=>new Response(JSON.stringify({data:{
      apiVersion:'v2',releaseStage:'unreleased-staging-candidate',productionReady:false,
      automaticRefundExecution:false,automaticPayoutExecution:false,
    }}),{status:200,headers:{'Content-Type':'application/json'}}));
    vi.stubGlobal('fetch',fetch);
    render(<AdminShell apiBaseUrl="https://buildto-v21-staging.onrender.com"/>);
    await waitFor(()=>expect(screen.getByText('V2.1 staging API verified')).toBeTruthy());
    expect(fetch).toHaveBeenCalledWith('https://buildto-v21-staging.onrender.com/api/v2/system',
      expect.objectContaining({credentials:'omit',method:'GET'}));
    const sent=fetch.mock.calls[0][1] as RequestInit;
    expect(sent.headers).not.toHaveProperty('Authorization');
    expect(screen.getAllByText('disabled')).toHaveLength(2);
  });

  it('shows the human role label, never the raw role value',async()=>{
    const api={get:vi.fn(async()=>{throw new Error('offline');})};
    const {container}=render(<V21ApiProvider client={api as unknown as V21ApiClient}>
      <AdminShell apiBaseUrl="" administrator={{id:'11111111-1111-4111-a111-111111111111',
        displayName:'Ops Admin',role:'OPERATIONS'}}/></V21ApiProvider>);
    // Sidebar session line and header badge both use the label.
    expect(container.textContent).toContain('Ops Admin · Operations · Permissions enforced by the server.');
    expect(screen.getAllByText('Operations').length).toBeGreaterThanOrEqual(2);
    expect(container.textContent).not.toContain('OPERATIONS');
  });

  it('searches and opens a module from the quick navigation',()=>{
    render(<AdminShell apiBaseUrl=""/>);
    fireEvent.keyDown(document,{key:'k',ctrlKey:true});
    const dialog=screen.getByRole('dialog',{name:'Quick workspace navigation'});
    fireEvent.change(within(dialog).getByRole('textbox'),{target:{value:'catalog'}});
    fireEvent.click(within(dialog).getByRole('button',{name:'Catalog'}));
    expect(screen.queryByRole('dialog',{name:'Quick workspace navigation'})).toBeNull();
    expect(screen.getByRole('heading',{name:'Catalog',level:1})).toBeTruthy();
  });

  it('opens and closes mobile navigation with Escape',()=>{
    render(<AdminShell apiBaseUrl=""/>);
    fireEvent.click(screen.getByRole('button',{name:'Open navigation'}));
    expect(screen.getByRole('dialog',{name:'Mobile navigation'})).toBeTruthy();
    fireEvent.keyDown(document,{key:'Escape'});
    expect(screen.queryByRole('dialog',{name:'Mobile navigation'})).toBeNull();
  });
});

describe('Splyzo public API origin contract',()=>{
  it('rejects arbitrary origins and paths',()=>{
    expect(()=>validateApiOrigin('http://other.example')).toThrow();
    expect(()=>validateApiOrigin('https://buildto.example/path')).toThrow();
    expect(()=>validateApiOrigin('https://user:pass@buildto.example')).toThrow();
    expect(validateApiOrigin('http://localhost:3000')).toBe('http://localhost:3000');
  });
  it('fails closed on production-ready or automatic money execution',async()=>{
    vi.stubGlobal('fetch',vi.fn(async()=>new Response(JSON.stringify({data:{
      apiVersion:'v2',releaseStage:'production',productionReady:true,
      automaticRefundExecution:true,automaticPayoutExecution:true,
    }}),{status:200})));
    await expect(fetchPublicRelease('https://buildto.example')).rejects.toThrow(/safety contract/);
  });
});
