// @vitest-environment jsdom
import React from 'react';
import {afterEach,expect,it,vi} from 'vitest';
import {cleanup,fireEvent,render,screen,waitFor} from '@testing-library/react';
import {PolicyContentPanel} from './PolicyContentPanel';
import {V21ApiProvider} from '../../lib/ApiProvider';
import {V21ApiError} from '../../lib/apiClient';
import type {V21ApiClient} from '../../lib/apiClient';
afterEach(()=>{cleanup();vi.restoreAllMocks();});
const root='/api/v2/admin/content/privacy-policy';
function setup({supported=true,page=null,conflict=false}:{supported?:boolean;page?:Record<string,unknown>|null;conflict?:boolean}={}){
 const get=vi.fn(async(path:string)=>({data:path==='/api/v2/system'?{apiVersion:'v2',capabilities:supported?['content.admin-editor']:[]}:page,requestId:'read'}));
 const write=vi.fn(async(_method:string,_path:string,body:Record<string,unknown>)=>{
  if(conflict)throw new V21ApiError(409,'CONTENT_VERSION_CONFLICT','Conflict');
  return {data:{...body,slug:'privacy-policy',version:Number(body.expectedVersion)+1},requestId:'saved'};
 });
 render(<V21ApiProvider client={{get,write} as unknown as V21ApiClient}><PolicyContentPanel/></V21ApiProvider>);
 return {get,write};
}
const enter=(label:string,value:string)=>fireEvent.change(screen.getByLabelText(label),{target:{value}});
const disabled=(name:string)=>(screen.getByRole('button',{name}) as HTMLButtonElement).disabled;
it('never assumes a missing policy is published and saves an explicit draft with version zero',async()=>{
 const {write}=setup();
 await screen.findByText('Not created');
 expect(disabled('Save draft')).toBe(true);
 enter('Approved policy text','Reviewed policy for test only.');
 enter('Audit reason','Independent review of wording');
 fireEvent.click(screen.getByRole('button',{name:'Save draft'}));
 await waitFor(()=>expect(write).toHaveBeenCalledWith('PUT',root,{title:'Privacy policy',body:'Reviewed policy for test only.',published:false,expectedVersion:0,reason:'Independent review of wording'}));
 await screen.findByText('Draft saved. It is not visible to customers.');
 expect(write.mock.calls).toHaveLength(1);
});
it('loads an unpublished saved version and requires approval before publishing',async()=>{
 const {write}=setup({page:{slug:'privacy-policy',title:'Privacy',body:'Existing draft',version:7,published:false}});
 await screen.findByText('Version 7');
 expect((screen.getByLabelText('Approved policy text') as HTMLTextAreaElement).value).toBe('Existing draft');
 fireEvent.click(screen.getByLabelText(/Publish to customers on save/));
 enter('Audit reason','Approved reviewed policy');
 expect(disabled('Publish approved policy')).toBe(true);
 fireEvent.click(screen.getByLabelText(/I confirm that this exact wording/));
 fireEvent.click(screen.getByRole('button',{name:'Publish approved policy'}));
 await waitFor(()=>expect(write).toHaveBeenCalledWith('PUT',root,{title:'Privacy',body:'Existing draft',published:true,expectedVersion:7,reason:'Approved reviewed policy'}));
 await screen.findByText('Published successfully. The customer app can read this policy.');
});
it('does not expose editing or attempt a private content read on an older backend',async()=>{
 const {get,write}=setup({supported:false});
 await screen.findByText(/Policy editing is not supported/);
 expect(screen.queryByLabelText('Approved policy text')).toBeNull();
 expect(get.mock.calls.map(c=>c[0])).toEqual(['/api/v2/system']);
 expect(write).not.toHaveBeenCalled();
});
it('blocks subsequent writes on a version conflict until the authoritative document reloads',async()=>{
 const {write}=setup({conflict:true});
 await screen.findByText('Not created');
 enter('Approved policy text','New text');
 enter('Audit reason','Independent approval');
 fireEvent.click(screen.getByRole('button',{name:'Save draft'}));
 await screen.findByRole('alert');
 expect(screen.getByRole('alert').textContent).toContain('Another administrator changed');
 expect(disabled('Save draft')).toBe(true);
 expect(write.mock.calls).toHaveLength(1);
});
