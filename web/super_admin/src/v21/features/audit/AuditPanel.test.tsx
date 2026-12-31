// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {AuditPanel} from './AuditPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';

afterEach(()=>{cleanup();vi.restoreAllMocks();});
describe('A14 audit viewer',()=>{
  it('fetches only the redacted audit page, applies filters and paginates',async()=>{
    const first={items:[{id:'11111111-1111-4111-8111-111111111111',
      createdAt:'2026-11-04T12:00:00.000Z',actorRole:'ADMIN_OWNER',
      actorUserId:null,action:'ADMIN_ACCESS_GRANTED',entityType:'AdminMembership',
      entityId:'22222222-2222-4222-8222-222222222222'}],
      nextCursor:'11111111-1111-4111-8111-111111111111',hasMore:true,truncated:true};
    const api={get:vi.fn(async()=>({data:first,requestId:'req-audit'}))};
    render(<V21ApiProvider client={api as unknown as V21ApiClient}><AuditPanel/></V21ApiProvider>);
    // Human labels on screen; raw values only in the filter payload below.
    await screen.findByText('Admin access granted');
    expect(screen.getByText('Owner')).toBeTruthy();
    expect(screen.getByText('Admin membership')).toBeTruthy();
    expect(screen.queryByText('ADMIN_OWNER')).toBeNull();
    expect(screen.queryByText('ADMIN_ACCESS_GRANTED')).toBeNull();
    expect(api.get).toHaveBeenCalledWith('/api/v2/admin/audit?limit=25',expect.anything());
    fireEvent.change(screen.getByLabelText('Entity type'),{target:{value:'AdminMembership'}});
    fireEvent.change(screen.getByLabelText('Action'),{target:{value:'ADMIN_ACCESS_GRANTED'}});
    fireEvent.click(screen.getByRole('button',{name:'Apply filters'}));
    await waitFor(()=>expect(api.get).toHaveBeenCalledWith(
      '/api/v2/admin/audit?limit=25&entityType=AdminMembership&action=ADMIN_ACCESS_GRANTED',expect.anything()
    ));
    fireEvent.click(screen.getByRole('button',{name:'Load older events'}));
    await waitFor(()=>expect(api.get).toHaveBeenCalledWith(
      '/api/v2/admin/audit?limit=25&entityType=AdminMembership&action=ADMIN_ACCESS_GRANTED&cursor=11111111-1111-4111-8111-111111111111',undefined
    ));
  });
  it('handles permission denial without fake data',async()=>{
    const api={get:vi.fn(async()=>{throw new Error('offline');})};
    render(<V21ApiProvider client={api as unknown as V21ApiClient}><AuditPanel/></V21ApiProvider>);
    expect(await screen.findByRole('alert')).toBeTruthy();
    expect(screen.queryByText('Admin access granted')).toBeNull();
  });
  it('repeated cursor errors and retains rows and Load older, not silent truncation',async()=>{
    const row={id:'11111111-1111-4111-8111-111111111111',
      createdAt:'2026-11-04T12:00:00.000Z',actorRole:'ADMIN_AUDITOR',
      actorUserId:null,action:'ADMIN_ACCESS_REVOKED',entityType:'AdminMembership',
      entityId:'22222222-2222-4222-8222-222222222222'};
    const page={items:[row],nextCursor:row.id,hasMore:true,truncated:true};
    const api={get:vi.fn(async()=>({data:page,requestId:'req-audit'}))};
    render(<V21ApiProvider client={api as unknown as V21ApiClient}><AuditPanel/></V21ApiProvider>);
    await screen.findByText('Admin access revoked');
    expect(screen.getByText('Auditor')).toBeTruthy();
    fireEvent.click(screen.getByRole('button',{name:'Load older events'}));
    expect(await screen.findByRole('alert')).toBeTruthy();
    // Loaded row and the paging button survive: the trail is not
    // presented as complete.
    expect(screen.getByText('Admin access revoked')).toBeTruthy();
    expect(screen.getByRole('button',{name:'Load older events'})).toBeTruthy();
    expect(api.get).toHaveBeenLastCalledWith(
      '/api/v2/admin/audit?limit=25&cursor='+row.id,undefined);
  });
  it('hasMore contradicting nextCursor is a contract break',async()=>{
    const api={get:vi.fn(async()=>({data:{items:[],nextCursor:null,hasMore:true,truncated:false},requestId:'req-audit'}))};
    render(<V21ApiProvider client={api as unknown as V21ApiClient}><AuditPanel/></V21ApiProvider>);
    expect(await screen.findByRole('alert')).toBeTruthy();
  });
  it('A-B-A cursor errors and retains rows',async()=>{
    const row=(id:string)=>({id,createdAt:'2026-11-04T12:00:00.000Z',actorRole:'ADMIN_AUDITOR',
      actorUserId:null,action:'ADMIN_ACCESS_REVOKED',entityType:'AdminMembership',entityId:'e-'+id});
    const pages:Record<string,unknown>={'':{items:[row('a')],nextCursor:'cur-a',hasMore:true,truncated:true},
      'cur-a':{items:[row('b')],nextCursor:'cur-b',hasMore:true,truncated:true},
      'cur-b':{items:[row('c')],nextCursor:'cur-a',hasMore:true,truncated:true}};
    const api={get:vi.fn(async(path:string)=>{
      const cursor=new URLSearchParams(path.split('?')[1]??'').get('cursor')??'';
      return {data:pages[cursor],requestId:'req-audit'};})};
    render(<V21ApiProvider client={api as unknown as V21ApiClient}><AuditPanel/></V21ApiProvider>);
    await screen.findByText('e-a');
    fireEvent.click(screen.getByRole('button',{name:'Load older events'}));
    await screen.findByText('e-b');
    fireEvent.click(screen.getByRole('button',{name:'Load older events'}));
    expect(await screen.findByRole('alert')).toBeTruthy();
    expect(screen.getByText('e-b')).toBeTruthy();
    expect(screen.queryByText('e-c')).toBeNull();
  });
});
