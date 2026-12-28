// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {AdminInbox,parseAdminDeepLink,parseMarkRead,parseNotice} from './AdminInbox';
import {V21ApiProvider} from '../../lib/ApiProvider';
import type {V21ApiClient} from '../../lib/apiClient';
import {asPage,badgeLabel,cappedPage,mergePage} from '../../lib/pagination';

afterEach(()=>{cleanup();vi.restoreAllMocks();});
const uuid='11111111-1111-4111-a111-111111111111';

describe('admin deepLink parser',()=>{
 it('maps known routes to section + id',()=>{
  expect(parseAdminDeepLink('/admin/support/cases/'+uuid)).toEqual({section:'support',id:uuid,kind:'support'});
  expect(parseAdminDeepLink('/admin/finance/refunds/'+uuid)).toEqual({section:'finance',id:uuid,kind:'refund'});
  expect(parseAdminDeepLink('/admin/finance/cod/'+uuid)).toEqual({section:'finance',id:uuid,kind:'cod'});
  expect(parseAdminDeepLink('/admin/orders/'+uuid)).toEqual({section:'orders',id:uuid,kind:'order'});
  expect(parseAdminDeepLink('/supplier-applications/'+uuid)).toEqual({section:'suppliers',id:uuid,kind:'supplier'});
 });
 it('rejects malformed links',()=>{
  for(const bad of ['/admin/orders/not-a-uuid','/admin/orders/'+uuid+'/extra','/admin/orders/'+uuid+'?x=1',
   '/admin/orders/../'+uuid,'https://evil.example/admin/orders/'+uuid,'/orders/'+uuid,'',null,42,
   '/admin/orders/'+uuid+'x'.repeat(200)])
   expect(parseAdminDeepLink(bad)).toBeNull();
 });
 it('mark-read parse is exact: id + read:true, no extra keys',()=>{
  expect(()=>parseMarkRead({id:uuid,read:true},uuid)).not.toThrow();
  for(const bad of [{id:uuid,read:false},{id:'other',read:true},{read:true},
   {id:uuid,read:true,extra:1},null,'ok',42])
   expect(()=>parseMarkRead(bad,uuid)).toThrow();
 });
 it('notice parse drops an overlong deepLink instead of navigating',()=>{
  const notice=parseNotice({id:uuid,title:'t',body:'b',
   deepLink:'/admin/orders/'+uuid+'x'.repeat(200),readAt:null,
   createdAt:'2026-12-28T04:00:00Z'});
  expect(notice.deepLink).toBe('');
  expect(()=>parseNotice({id:uuid,title:1,body:'b',deepLink:'',readAt:null,
   createdAt:'2026-12-28T04:00:00Z'})).toThrow();
 });
});

describe('shared pagination helpers',()=>{
 it('asPage accepts {items,nextCursor} and legacy arrays, rejects junk',()=>{
  expect(asPage({items:[1],nextCursor:'c'})).toEqual(
   {items:[1],nextCursor:'c',hasMore:true,truncated:true});
  expect(asPage([1,2])).toEqual(
   {items:[1,2],nextCursor:null,hasMore:false,truncated:false});
  expect(()=>asPage({nope:true})).toThrow();
 });
 it('mergePage dedupes and stops on repeated cursor',()=>{
  const merged=mergePage([{id:'a'}],{items:[{id:'a'},{id:'b'}],nextCursor:'c1'},'c1');
  expect(merged.items.map(x=>x.id)).toEqual(['a','b']);
  expect(merged.nextCursor).toBeNull();
 });
 it('cappedPage flags a full bare-array cap, not a short page',()=>{
  expect(cappedPage([1,2],2).truncated).toBe(true);
  expect(cappedPage([1],2).truncated).toBe(false);
  expect(cappedPage({items:[1],nextCursor:'c'},100).truncated).toBe(true);
  expect(cappedPage({items:[1],nextCursor:null},100).truncated).toBe(false);
 });
 it('Batch8 page shape: capped choices truncated without a cursor',()=>{
  // Typeahead cap: nextCursor is null yet more matches exist.
  const capped=asPage({items:[1],nextCursor:null,hasMore:true,truncated:true});
  expect(capped.truncated).toBe(true);expect(capped.hasMore).toBe(true);
  expect(cappedPage({items:[1],nextCursor:null,hasMore:true,truncated:true},50))
   .toMatchObject({truncated:true,maybe:false});
  expect(cappedPage([1,2],2).maybe).toBe(true);
  expect(asPage({items:[],nextCursor:null,hasMore:false,truncated:false}))
   .toMatchObject({truncated:false,hasMore:false});
  // Non-boolean flags and empty cursors are contract breaks, not pages.
  expect(()=>asPage({items:[],nextCursor:null,truncated:'yes'})).toThrow();
  expect(()=>asPage({items:[],nextCursor:''})).toThrow();
  const merged=mergePage([{id:'a'}],
   {items:[{id:'b'}],nextCursor:null,truncated:true},'c1');
  expect(merged.truncated).toBe(true);
 });
 it('badge cap 0/99/100',()=>{
  expect(badgeLabel(0)).toBe('');
  expect(badgeLabel(99)).toBe('99');
  expect(badgeLabel(100)).toBe('99+');
 });
});

function setup(role:'OWNER'|'CATALOG',deepLink:string,writeResult?:unknown){
 const notice={id:'22222222-2222-4222-a222-222222222222',title:'Refund approval needed',
  body:'A refund is waiting.',deepLink,readAt:null,createdAt:'2026-12-28T04:00:00Z'};
 const get=vi.fn(async()=>({data:{items:[notice],nextCursor:null,unreadCount:3},requestId:'n'}));
 const write=vi.fn(async()=>({data:writeResult??{id:notice.id,read:true},requestId:'r'}));
 const onOpen=vi.fn();
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}>
  <AdminInbox role={role} onOpen={onOpen}/></V21ApiProvider>);
 return{get,write,onOpen,notice};
}

describe('admin inbox bell and drawer',()=>{
 it('polls badge, lists, marks read and opens the mapped section',async()=>{
  const {get,write,onOpen,notice}=setup('OWNER','/admin/finance/refunds/'+uuid);
  const bell=await screen.findByRole('button',{name:'Notifications: 3'});
  expect(bell.textContent).toContain('3');
  fireEvent.click(bell);
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  await waitFor(()=>expect(onOpen).toHaveBeenCalledWith({section:'finance',id:uuid,kind:'refund'}));
  expect(write).toHaveBeenCalledWith('POST','/api/v2/me/notifications/'+notice.id+'/read',{});
  expect(get).toHaveBeenCalledWith('/api/v2/me/notifications');
 });
 it('role-gates a section the admin cannot view, without navigating',async()=>{
  const {onOpen}=setup('CATALOG','/admin/finance/refunds/'+uuid);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  expect(await screen.findByText(/CATALOG role cannot open the finance section/)).toBeTruthy();
  expect(onOpen).not.toHaveBeenCalled();
 });
 it('bad mark-read shape: no navigation, stays unread, error shown',async()=>{
  const {onOpen}=setup('OWNER','/admin/finance/refunds/'+uuid,{ok:true});
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  expect(await screen.findByText(/could not be marked as read/)).toBeTruthy();
  expect(onOpen).not.toHaveBeenCalled();
  expect(screen.getByText('New')).toBeTruthy();
 });
 it('role-gated tap does not mark the notice read',async()=>{
  const {write}=setup('CATALOG','/admin/finance/refunds/'+uuid);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  expect(await screen.findByText(/no access for your role/)).toBeTruthy();
  expect(write).not.toHaveBeenCalled();
 });
 it('malformed link navigates nowhere',async()=>{
  const {onOpen}=setup('OWNER','/admin/orders/not-a-uuid');
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  expect(await screen.findByText(/not a recognised admin record/)).toBeTruthy();
  expect(onOpen).not.toHaveBeenCalled();
 });
});
