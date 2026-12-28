// @vitest-environment jsdom
import React from 'react';
import {afterEach,describe,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {ContentAdminPanel} from './ContentAdminPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import {V21ApiError,type V21ApiClient} from '../../lib/apiClient';
afterEach(()=>{cleanup();vi.restoreAllMocks();});
const slug='privacy-policy';
const page={slug,title:'Reviewed privacy policy',body:'Reviewed fixture text',version:2,published:false};
function setup(mode:'missing'|'existing'|'denied'|'legacy'|'conflict'='missing'){
 let current=mode==='missing'?null:page;
 const get=vi.fn(async(_path:string)=>{
  if(mode==='denied')throw new V21ApiError(403,'FORBIDDEN','Denied');
  if(mode==='legacy')throw new V21ApiError(404,'NOT_FOUND','Route missing');
  return {data:current,requestId:'read'};
 });
 const write=vi.fn(async(_method:string,_path:string,body:{title:string;body:string;published:boolean;expectedVersion:number})=>{
  if(mode==='conflict')throw new V21ApiError(409,'CONTENT_VERSION_CONFLICT','Changed');
  current={slug,title:body.title,body:body.body,version:body.expectedVersion+1,published:body.published};
  return {data:current,requestId:'written'};
 });
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><ContentAdminPanel/></V21ApiProvider>);
 return {get,write};
}
async function fill(){
 fireEvent.change(await screen.findByLabelText('Title'),{target:{value:'Reviewed privacy policy'}});
 fireEvent.change(screen.getByLabelText('Plain-text content'),{target:{value:'Reviewed fixture text'}});
 fireEvent.change(screen.getByLabelText('Audit reason'),{target:{value:'Independent content review'}});
}
describe('authorized customer content editor',()=>{
 it('creates unpublished content only after explicit confirmation, then publishes exact next version',async()=>{
  const api=setup();await screen.findByText('Not created yet · No public content');await fill();
  const button=screen.getByRole('button',{name:'Save unpublished content'}) as HTMLButtonElement;
  expect(button.disabled).toBe(true);
  fireEvent.click(screen.getByLabelText(/I confirm the reviewed text/));expect(button.disabled).toBe(false);
  fireEvent.click(button);await screen.findByText('Version 1 · Unpublished');
  expect(api.write).toHaveBeenCalledWith('PUT','/api/v2/admin/content/'+slug,{title:'Reviewed privacy policy',body:'Reviewed fixture text',published:false,expectedVersion:0,reason:'Independent content review'});
  fireEvent.click(screen.getByLabelText('Make this version public'));
  fireEvent.change(screen.getByLabelText('Audit reason'),{target:{value:'Approved for publication'}});
  fireEvent.click(screen.getByLabelText(/I confirm the reviewed text/));fireEvent.click(screen.getByRole('button',{name:'Publish content'}));
  await screen.findByText('Version 2 · Published');
  expect(api.write.mock.calls[1][2]).toMatchObject({published:true,expectedVersion:1});
 });
 it('loads current draft version and refuses to resubmit a stale update',async()=>{
  const api=setup('conflict');await screen.findByText('Version 2 · Unpublished');await fill();
  fireEvent.click(screen.getByLabelText(/I confirm the reviewed text/));
  fireEvent.click(screen.getByRole('button',{name:'Save unpublished content'}));
  await screen.findByText(/server version changed/);
  expect((screen.getByRole('button',{name:'Save unpublished content'}) as HTMLButtonElement).disabled).toBe(true);
  expect(api.write.mock.calls).toHaveLength(1);
 });
 for(const mode of ['legacy','denied'] as const)it('fails closed when '+mode,async()=>{
  const api=setup(mode);await screen.findByRole('alert');
  expect(screen.queryByLabelText('Title')).toBeNull();expect(api.write).not.toHaveBeenCalled();
 });
});
