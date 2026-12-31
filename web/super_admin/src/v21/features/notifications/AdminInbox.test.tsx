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
const adminId='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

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
 it('mark-read parse is exact: id + read:true, optional server unreadCount only',()=>{
  expect(parseMarkRead({id:uuid,read:true},uuid)).toBeUndefined();
  expect(parseMarkRead({id:uuid,read:true,unreadCount:7},uuid)).toBe(7);
  for(const bad of [{id:uuid,read:false},{id:'other',read:true},{read:true},
   {id:uuid,read:true,extra:1},{id:uuid,read:true,unreadCount:-1},
   {id:uuid,read:true,unreadCount:1.5},{id:uuid,read:true,unreadCount:'7'},null,'ok',42])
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
 it('mergePage dedupes and errors on a repeated cursor, never silently truncates',()=>{
  const merged=mergePage([{id:'a'}],{items:[{id:'a'},{id:'b'}],nextCursor:'c2'},'c1');
  expect(merged.items.map(x=>x.id)).toEqual(['a','b']);
  expect(merged.nextCursor).toBe('c2');
  expect(()=>mergePage([{id:'a'}],{items:[{id:'b'}],nextCursor:'c1'},'c1'))
   .toThrow(/Repeated pagination cursor/);
  // truncated/hasMore without a cursor still reports more rows exist.
  expect(mergePage([{id:'a'}],{items:[{id:'b'}],nextCursor:null,hasMore:true},'c1'))
   .toMatchObject({nextCursor:null,hasMore:true,truncated:true});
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
 it('bare-array cap boundaries 99/100/101 and missing meta are strict',()=>{
  const rows=(n:number)=>Array.from({length:n},(_,i)=>({id:'r'+i}));
  expect(asPage(rows(99)).truncated).toBe(false);
  expect(()=>asPage(rows(100))).toThrow(/Truncated/);
  expect(()=>asPage(rows(101))).toThrow(/Truncated/);
  expect(cappedPage(rows(99),100)).toMatchObject({truncated:false,maybe:false});
  expect(cappedPage(rows(100),100)).toMatchObject({truncated:true,maybe:true});
  expect(cappedPage(rows(101),100)).toMatchObject({truncated:true,maybe:true});
  expect(()=>asPage({items:[{id:'a'}]})).toThrow();
  expect(()=>mergePage([{id:'a'}],{items:[{id:'b'}]} as never,'c1')).toThrow();
  expect(()=>mergePage([{id:'a'}],[{id:'b'}] as never,'c1')).toThrow();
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
  <AdminInbox administratorId={adminId} role={role} onOpen={onOpen}/></V21ApiProvider>);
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
  expect(await screen.findByText(/Catalog role cannot open the Finance section/)).toBeTruthy();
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

describe('admin inbox truncation, stale poll and server unread count',()=>{
 const notice={id:'22222222-2222-4222-a222-222222222222',title:'Refund approval needed',
  body:'A refund is waiting.',deepLink:'/admin/finance/refunds/'+uuid,readAt:null,
  createdAt:'2026-12-28T04:00:00Z'};
 function renderInbox(get:ReturnType<typeof vi.fn>,write?:ReturnType<typeof vi.fn>){
  const onOpen=vi.fn();
  render(<V21ApiProvider client={{get,write:write??vi.fn()} as unknown as V21ApiClient}>
   <AdminInbox administratorId={adminId} role="OWNER" onOpen={onOpen}/></V21ApiProvider>);
  return onOpen;
 }
 it('surfaces truncated/hasMore with a banner when nextCursor is null',async()=>{
  const get=vi.fn(async()=>({data:{items:[notice],nextCursor:null,
   hasMore:true,truncated:true,unreadCount:9},requestId:'n'}));
  renderInbox(get);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 9'}));
  expect(await screen.findByText(/Showing the first 1 notifications\. More exist beyond this list/)).toBeTruthy();
  expect(screen.queryByRole('button',{name:'Load earlier notifications'})).toBeNull();
 });
 it('repeated cursor errors and retains loaded notices and paging',async()=>{
  const older={...notice,id:'33333333-3333-4333-a333-333333333333',title:'Older notice'};
  const get=vi.fn(async(path:string)=>({data:path.includes('cursor=')
   ?{items:[older],nextCursor:'c1',unreadCount:3}
   :{items:[notice],nextCursor:'c1',unreadCount:3},requestId:'n'}));
  renderInbox(get);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:'Load earlier notifications'}));
  expect(await screen.findByText(/Earlier notifications could not be loaded/)).toBeTruthy();
  expect(screen.getByRole('button',{name:/Refund approval needed/})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Older notice/})).toBeNull();
  expect(screen.getByRole('button',{name:'Load earlier notifications'})).toBeTruthy();
 });
 it('poll failure marks the badge stale; a successful load clears it',async()=>{
  let fail=true;
  const get=vi.fn(async()=>{if(fail)throw new Error('offline');
   return{data:{items:[notice],nextCursor:null,unreadCount:3},requestId:'n'};});
  renderInbox(get);
  const bell=await screen.findByRole('button',{name:'Notifications, may be out of date'});
  fail=false;
  fireEvent.click(bell);
  expect(await screen.findByRole('button',{name:/Refund approval needed/})).toBeTruthy();
  expect(screen.queryByText(/may be out of date/)).toBeNull();
  expect(screen.getByRole('button',{name:'Notifications: 3'})).toBeTruthy();
 });
 it('unread count comes from the mark-read server response, not a decrement',async()=>{
  const get=vi.fn(async()=>({data:{items:[notice],nextCursor:null,unreadCount:3},requestId:'n'}));
  // Server says 7 unread after marking read (new notices arrived):
  // a local decrement would wrongly show 2.
  const write=vi.fn(async()=>({data:{id:notice.id,read:true,unreadCount:7},requestId:'r'}));
  const onOpen=renderInbox(get,write);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  await waitFor(()=>expect(onOpen).toHaveBeenCalled());
  expect(await screen.findByRole('button',{name:'Notifications: 7'})).toBeTruthy();
 });
 it('without a response count, unread is refetched from the server',async()=>{
  let calls=0;
  const get=vi.fn(async()=>{calls+=1;
   // Poll + drawer load see 3; the post-mark-read refetch sees 1
   // (another notice was read elsewhere) — decrement would show 2.
   return{data:{items:[notice],nextCursor:null,unreadCount:calls<3?3:1},requestId:'n'};});
  const write=vi.fn(async()=>({data:{id:notice.id,read:true},requestId:'r'}));
  const onOpen=renderInbox(get,write);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  await waitFor(()=>expect(onOpen).toHaveBeenCalled());
  expect(await screen.findByRole('button',{name:'Notifications: 1'})).toBeTruthy();
  expect(calls).toBeGreaterThanOrEqual(3);
 });
 it('load failure marks stale and retains items; poll success refreshes items before clearing stale',async()=>{
  const newer={...notice,id:'44444444-4444-4444-a444-444444444444',title:'Newer notice'};
  let mode:'ok'|'fail'|'newer'='ok';
  const get=vi.fn(async()=>{
   if(mode==='fail')throw new Error('offline');
   return{data:{items:[mode==='newer'?newer:notice],nextCursor:null,
    unreadCount:mode==='newer'?5:3},requestId:'n'};});
  const intervals:{ms:number,cb:()=>void}[]=[];
  const realSetInterval=window.setInterval;
  window.setInterval=((cb:()=>void,ms:number)=>{intervals.push({ms,cb});
   return realSetInterval(()=>{},100000);}) as typeof window.setInterval;
  try{
   renderInbox(get);
   fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
   expect(await screen.findByRole('button',{name:/Refund approval needed/})).toBeTruthy();
   mode='fail';
   fireEvent.click(screen.getByRole('button',{name:'Close notifications'}));
   fireEvent.click(screen.getByRole('button',{name:'Notifications: 3'}));
   expect(await screen.findByText(/Notifications could not be loaded/)).toBeTruthy();
   expect(screen.getByText(/may be out of date/)).toBeTruthy();
   expect(screen.getByRole('button',{name:/Refund approval needed/})).toBeTruthy();
   mode='newer';
   const poll=intervals.find(i=>i.ms===45000);
   expect(poll).toBeTruthy();
   poll!.cb();
   expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
   await waitFor(()=>expect(screen.queryByText(/may be out of date/)).toBeNull());
   expect(screen.getByRole('button',{name:'Notifications: 5'})).toBeTruthy();
  }finally{window.setInterval=realSetInterval;}
 });
});

describe('admin inbox generation guard races',()=>{
 const notice={id:'22222222-2222-4222-a222-222222222222',title:'Refund approval needed',
  body:'A refund is waiting.',deepLink:'/admin/finance/refunds/'+uuid,readAt:null,
  createdAt:'2026-12-28T04:00:00Z'};
 const newer={...notice,id:'44444444-4444-4444-a444-444444444444',title:'Newer notice'};
 const older={...notice,id:'33333333-3333-4333-a333-333333333333',title:'Older notice'};
 const page=(items:unknown[],unreadCount:number,nextCursor:string|null=null)=>
  ({data:{items,nextCursor,unreadCount},requestId:'n'});
 function deferred<T>(){let resolve!:(v:T)=>void,reject!:(e:unknown)=>void;
  const promise=new Promise<T>((res,rej)=>{resolve=res;reject=rej;});
  return{promise,resolve,reject};}
 function renderInbox(get:ReturnType<typeof vi.fn>,write?:ReturnType<typeof vi.fn>){
  const onOpen=vi.fn();
  render(<V21ApiProvider client={{get,write:write??vi.fn()} as unknown as V21ApiClient}>
   <AdminInbox administratorId={adminId} role="OWNER" onOpen={onOpen}/></V21ApiProvider>);
  return onOpen;
 }
 function capturePoll(){
  const intervals:{ms:number,cb:()=>void}[]=[];
  const real=window.setInterval;
  window.setInterval=((cb:()=>void,ms:number)=>{intervals.push({ms,cb});
   return real(()=>{},100000);}) as typeof window.setInterval;
  return{poll:()=>intervals.find(i=>i.ms===45000)!.cb(),restore:()=>{window.setInterval=real;}};
 }

 it('slow poll page 1 never overwrites a newer drawer load',async()=>{
  const slow=deferred<ReturnType<typeof page>>();
  let calls=0;
  const get=vi.fn(()=>{calls+=1;
   return calls===1?slow.promise:Promise.resolve(page([newer],5));});
  renderInbox(get);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications'}));
  expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
  slow.resolve(page([notice],3));
  await waitFor(()=>expect(screen.getByRole('button',{name:'Notifications: 5'})).toBeTruthy());
  expect(screen.getByRole('button',{name:/Newer notice/})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
 });
 it('superseded poll failure does not mark fresh data stale',async()=>{
  const slow=deferred<ReturnType<typeof page>>();
  let calls=0;
  const get=vi.fn(()=>{calls+=1;
   return calls===1?slow.promise:Promise.resolve(page([newer],5));});
  renderInbox(get);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications'}));
  expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
  slow.reject(new Error('offline'));
  await waitFor(()=>expect(screen.getByRole('button',{name:'Notifications: 5'})).toBeTruthy());
  expect(screen.queryByText(/may be out of date/)).toBeNull();
 });
 it('load-more success merges but never clears stale page 1',async()=>{
  const timer=capturePoll();
  try{
   let mode:'first'|'fail'|'more'='first';
   const get=vi.fn(async(path:string)=>{
    if(path.includes('cursor='))return page([older],4);
    if(mode==='fail')throw new Error('offline');
    return page([notice],3,'c1');});
   renderInbox(get);
   fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
   expect(await screen.findByRole('button',{name:'Load earlier notifications'})).toBeTruthy();
   mode='fail';timer.poll();
   expect(await screen.findByText(/may be out of date/)).toBeTruthy();
   mode='more';
   fireEvent.click(screen.getByRole('button',{name:'Load earlier notifications'}));
   expect(await screen.findByRole('button',{name:/Older notice/})).toBeTruthy();
   // Older page loaded, but page 1 is still last known: stale retained.
   expect(screen.getByText(/may be out of date/)).toBeTruthy();
   expect(screen.getByRole('button',{name:/Refund approval needed/})).toBeTruthy();
  }finally{timer.restore();}
 });
 it('slow load-more never overwrites a newer page 1',async()=>{
  const slowMore=deferred<ReturnType<typeof page>>();
  let calls=0;
  const get=vi.fn(async(path:string)=>{
   if(path.includes('cursor='))return slowMore.promise;
   calls+=1;
   return calls<=2?page([notice],3,'c1'):page([newer],5,'c9');});
  renderInbox(get);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:'Load earlier notifications'}));
  fireEvent.click(screen.getByRole('button',{name:'Close notifications'}));
  fireEvent.click(screen.getByRole('button',{name:'Notifications: 3'}));
  expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
  slowMore.resolve(page([older],4));
  await waitFor(()=>expect(screen.getByRole('button',{name:'Notifications: 5'})).toBeTruthy());
  expect(screen.queryByRole('button',{name:/Older notice/})).toBeNull();
  expect(screen.getByRole('button',{name:/Newer notice/})).toBeTruthy();
 });
 it('double tap marks read once; pre-mark page 1 cannot resurrect unread',async()=>{
  const slowFirst=deferred<ReturnType<typeof page>>();
  const slowWrite=deferred<{data:unknown,requestId:string}>();
  let calls=0;
  const get=vi.fn(()=>{calls+=1;
   return calls===1?Promise.resolve(page([notice],3)):slowFirst.promise;});
  const write=vi.fn(()=>slowWrite.promise);
  const onOpen=renderInbox(get,write);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  const row=await screen.findByRole('button',{name:/Refund approval needed/});
  fireEvent.click(row);fireEvent.click(row);
  expect(write).toHaveBeenCalledTimes(1);
  slowWrite.resolve({data:{id:notice.id,read:true,unreadCount:2},requestId:'r'});
  await waitFor(()=>expect(onOpen).toHaveBeenCalledTimes(1));
  // The drawer page-1 snapshot started before the mark resolves late with
  // the notice still unread and count 3: it must be discarded.
  slowFirst.resolve(page([notice],3));
  await waitFor(()=>expect(screen.getByRole('button',{name:'Notifications: 2'})).toBeTruthy());
  fireEvent.click(screen.getByRole('button',{name:'Notifications: 2'}));
  const reopened=await screen.findByRole('button',{name:/Refund approval needed/});
  expect(reopened.textContent).not.toContain('New');
 });
 it('stale empty list is last known, never presented as no notifications',async()=>{
  const get=vi.fn(async()=>{throw new Error('offline');});
  renderInbox(get);
  fireEvent.click(await screen.findByRole('button',{name:'Notifications, may be out of date'}));
  expect(await screen.findByText(/No notifications in the last known list/)).toBeTruthy();
  expect(screen.queryByText('No notifications yet.')).toBeNull();
 });

 it('identity change discards the old poll and unlocks the new poll',async()=>{
  const slowOld=deferred<ReturnType<typeof page>>();
  const oldGet=vi.fn(()=>slowOld.promise);
  const newGet=vi.fn(async()=>page([newer],5));
  const onOpen=vi.fn();
  const tree=(get:ReturnType<typeof vi.fn>)=>(
   <V21ApiProvider client={{get,write:vi.fn()} as unknown as V21ApiClient}>
    <AdminInbox administratorId={adminId} role="OWNER" onOpen={onOpen}/></V21ApiProvider>);
  const {rerender}=render(tree(oldGet));
  // Switch admin identity while the old poll is still in flight: the new
  // identity must poll immediately (not wait out the old busy flag) and
  // the old result must never land on the new identity's badge/list.
  rerender(tree(newGet));
  expect(await screen.findByRole('button',{name:'Notifications: 5'})).toBeTruthy();
  slowOld.resolve(page([notice],3));
  await waitFor(()=>expect(screen.getByRole('button',{name:'Notifications: 5'})).toBeTruthy());
  fireEvent.click(screen.getByRole('button',{name:'Notifications: 5'}));
  expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
 });
 it('hidden tab does not poll; returning to visible refreshes',async()=>{
  const timer=capturePoll();
  let hidden=false;
  Object.defineProperty(document,'hidden',{configurable:true,get:()=>hidden});
  try{
   const get=vi.fn(async()=>page([notice],3));
   renderInbox(get);
   expect(await screen.findByRole('button',{name:'Notifications: 3'})).toBeTruthy();
   expect(get).toHaveBeenCalledTimes(1);
   hidden=true;timer.poll();
   document.dispatchEvent(new Event('visibilitychange'));
   expect(get).toHaveBeenCalledTimes(1);
   hidden=false;
   document.dispatchEvent(new Event('visibilitychange'));
   await waitFor(()=>expect(get).toHaveBeenCalledTimes(2));
  }finally{
   timer.restore();
   Object.defineProperty(document,'hidden',{configurable:true,get:()=>false});
  }
 });
});

describe('admin inbox identity change clears state and guards mark/load',()=>{
 const notice={id:'22222222-2222-4222-a222-222222222222',title:'Refund approval needed',
  body:'A refund is waiting.',deepLink:'/admin/finance/refunds/'+uuid,readAt:null,
  createdAt:'2026-12-28T04:00:00Z'};
 const newer={...notice,id:'44444444-4444-4444-a444-444444444444',title:'Newer notice'};
 const older={...notice,id:'33333333-3333-4333-a333-333333333333',title:'Older notice'};
 const page=(items:unknown[],unreadCount:number,nextCursor:string|null=null)=>
  ({data:{items,nextCursor,unreadCount},requestId:'n'});
 function deferred<T>(){let resolve!:(v:T)=>void;
  const promise=new Promise<T>(res=>{resolve=res;});
  return{promise,resolve};}
 const tree=(get:ReturnType<typeof vi.fn>,write:ReturnType<typeof vi.fn>,
  onOpen:ReturnType<typeof vi.fn>)=>(
  <V21ApiProvider client={{get,write} as unknown as V21ApiClient}>
   <AdminInbox administratorId={adminId} role="OWNER" onOpen={onOpen}/></V21ApiProvider>);

 it('clears badge, drawer, list and cursor before the new poll lands',async()=>{
  const onOpen=vi.fn();
  const oldGet=vi.fn(async()=>page([notice],3,'c1'));
  const slowNew=deferred<ReturnType<typeof page>>();
  const newGet=vi.fn(()=>slowNew.promise);
  const {rerender}=render(tree(oldGet,vi.fn(),onOpen));
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  expect(await screen.findByRole('button',{name:/Refund approval needed/})).toBeTruthy();
  expect(screen.getByRole('button',{name:'Load earlier notifications'})).toBeTruthy();
  rerender(tree(newGet,vi.fn(),onOpen));
  // Previous admin's state is gone immediately, not after the poll:
  // no badge count, no open drawer, no list, no load-more cursor.
  expect(screen.getByRole('button',{name:'Notifications'})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
  expect(screen.queryByRole('button',{name:'Load earlier notifications'})).toBeNull();
  slowNew.resolve(page([newer],5));
  expect(await screen.findByRole('button',{name:'Notifications: 5'})).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Notifications: 5'}));
  expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
 });

 it('in-flight mark-read from the old identity never navigates',async()=>{
  const onOpen=vi.fn();
  const oldGet=vi.fn(async()=>page([notice],3));
  const slowWrite=deferred<{data:unknown,requestId:string}>();
  const oldWrite=vi.fn(()=>slowWrite.promise);
  const newGet=vi.fn(async()=>page([newer],5));
  const {rerender}=render(tree(oldGet,oldWrite,onOpen));
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  expect(oldWrite).toHaveBeenCalledTimes(1);
  rerender(tree(newGet,vi.fn(),onOpen));
  expect(await screen.findByRole('button',{name:'Notifications: 5'})).toBeTruthy();
  slowWrite.resolve({data:{id:notice.id,read:true,unreadCount:2},requestId:'r'});
  // Give the stale continuation every chance to navigate/write.
  await new Promise(r=>setTimeout(r,20));
  expect(onOpen).not.toHaveBeenCalled();
  expect(screen.getByRole('button',{name:'Notifications: 5'})).toBeTruthy();
 });

 it('in-flight load-more from the old identity never merges',async()=>{
  const onOpen=vi.fn();
  const slowMore=deferred<ReturnType<typeof page>>();
  const oldGet=vi.fn((path:string)=>path.includes('cursor=')
   ?slowMore.promise:Promise.resolve(page([notice],3,'c1')));
  const newGet=vi.fn(async()=>page([newer],5));
  const {rerender}=render(tree(oldGet,vi.fn(),onOpen));
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:'Load earlier notifications'}));
  rerender(tree(newGet,vi.fn(),onOpen));
  expect(await screen.findByRole('button',{name:'Notifications: 5'})).toBeTruthy();
  slowMore.resolve(page([older],4));
  await new Promise(r=>setTimeout(r,20));
  fireEvent.click(screen.getByRole('button',{name:'Notifications: 5'}));
  expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Older notice/})).toBeNull();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
 });

 it('read overrides from the old identity do not hide New for the next',async()=>{
  const onOpen=vi.fn();
  const oldGet=vi.fn(async()=>page([notice],3));
  const oldWrite=vi.fn(async()=>({data:{id:notice.id,read:true,unreadCount:2},requestId:'r'}));
  // Same notice id is unread for the new admin.
  const newGet=vi.fn(async()=>page([notice],1));
  const {rerender}=render(tree(oldGet,oldWrite,onOpen));
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  fireEvent.click(await screen.findByRole('button',{name:/Refund approval needed/}));
  await waitFor(()=>expect(onOpen).toHaveBeenCalledTimes(1));
  rerender(tree(newGet,vi.fn(),onOpen));
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 1'}));
  const row=await screen.findByRole('button',{name:/Refund approval needed/});
  expect(row.textContent).toContain('New');
 });

 it('swap of administrator id + role on the same Clerk client clears state',async()=>{
  const onOpen=vi.fn();
  // One client object for both admins: the Clerk client is memoised
  // on the token callback and survives an account swap, so identity
  // must come from the administrator id + role, not the client.
  let impl:()=>Promise<ReturnType<typeof page>>=
   async()=>page([notice],3,'c1');
  const get=vi.fn(()=>impl());
  const client={get,write:vi.fn()} as unknown as V21ApiClient;
  const treeFor=(id:string,role:'OWNER'|'CATALOG')=>(
   <V21ApiProvider client={client}>
    <AdminInbox administratorId={id} role={role} onOpen={onOpen}/>
   </V21ApiProvider>);
  const {rerender}=render(treeFor(adminId,'OWNER'));
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  expect(await screen.findByRole('button',{name:/Refund approval needed/})).toBeTruthy();
  expect(screen.getByRole('button',{name:'Load earlier notifications'})).toBeTruthy();
  const slowNew=deferred<ReturnType<typeof page>>();
  impl=()=>slowNew.promise;
  rerender(treeFor('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','CATALOG'));
  // Previous admin's badge, drawer, list and cursor are gone
  // immediately, before the new admin's first poll lands.
  expect(screen.getByRole('button',{name:'Notifications'})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
  expect(screen.queryByRole('button',{name:'Load earlier notifications'})).toBeNull();
  slowNew.resolve(page([newer],5));
  expect(await screen.findByRole('button',{name:'Notifications: 5'})).toBeTruthy();
  fireEvent.click(screen.getByRole('button',{name:'Notifications: 5'}));
  expect(await screen.findByRole('button',{name:/Newer notice/})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
 });

 it('swap of administrator id alone (same role, same client) clears state',async()=>{
  const onOpen=vi.fn();
  let impl:()=>Promise<ReturnType<typeof page>>=
   async()=>page([notice],3,'c1');
  const get=vi.fn(()=>impl());
  const client={get,write:vi.fn()} as unknown as V21ApiClient;
  const treeFor=(id:string)=>(
   <V21ApiProvider client={client}>
    <AdminInbox administratorId={id} role="OWNER" onOpen={onOpen}/>
   </V21ApiProvider>);
  const {rerender}=render(treeFor(adminId));
  fireEvent.click(await screen.findByRole('button',{name:'Notifications: 3'}));
  expect(await screen.findByRole('button',{name:/Refund approval needed/})).toBeTruthy();
  const slowNew=deferred<ReturnType<typeof page>>();
  impl=()=>slowNew.promise;
  rerender(treeFor('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'));
  expect(screen.getByRole('button',{name:'Notifications'})).toBeTruthy();
  expect(screen.queryByRole('button',{name:/Refund approval needed/})).toBeNull();
  expect(screen.queryByRole('button',{name:'Load earlier notifications'})).toBeNull();
  slowNew.resolve(page([newer],5));
  expect(await screen.findByRole('button',{name:'Notifications: 5'})).toBeTruthy();
 });
});
