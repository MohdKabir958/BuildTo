'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const express=require('express'),request=require('supertest');
const {registerContentDevices,registerPublicContent}=require('../dist/content-devices');
const stored={slug:'privacy-policy',title:'Policy fixture',body:'Draft text',published:false,version:7,updatedAt:new Date('2026-12-01')};
let reads=0;
const db={
 adminMembership:{findUnique:async({where})=>({role:where.userId==='support'?'SUPPORT':'CATALOG',active:true,revokedAt:null})},
 contentPage:{
  findUnique:async({where})=>{reads++;return where.slug===stored.slug?stored:null;},
  findFirst:async({where})=>where.slug===stored.slug&&stored.published?stored:null,
 },
};
const app=express();
const auth=(req,res,next)=>{const actor=req.header('x-test-actor');if(!actor)return res.sendStatus(401);res.locals.principal={id:actor};next();};
registerPublicContent(app,db);
registerContentDevices(app,db,auth);
app.use((err,_req,res,_next)=>res.status(err.status||500).json({error:{code:err.code}}));
const api=request(app),root='/api/v2/admin/content/';
test('anonymous and unrelated admin cannot read unpublished policy',async()=>{
 assert.equal((await api.get(root+'privacy-policy')).status,401);
 assert.equal((await api.get(root+'privacy-policy').set('x-test-actor','catalog')).status,403);
 assert.equal(reads,0);
 assert.equal((await api.get('/api/v2/content/privacy-policy')).status,404);
});
test('authorized admin reads exact draft and explicit absent record',async()=>{
 const draft=await api.get(root+'privacy-policy').set('x-test-actor','support');
 assert.equal(draft.status,200);assert.equal(draft.body.data.version,7);assert.equal(draft.body.data.published,false);assert.equal(draft.body.data.body,'Draft text');
 const absent=await api.get(root+'return-refund-policy').set('x-test-actor','support');
 assert.equal(absent.status,200);assert.equal(absent.body.data,null);
});
