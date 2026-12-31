'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const express=require('express');
const request=require('supertest');
const {randomUUID}=require('node:crypto');
const {PrivateS3MediaStore,privateS3MediaStore}=require('../dist/media-s3');
const {registerMedia}=require('../dist/media');

test('private S3 adapter uses immutable keys and returns bytes without public ACLs',async()=>{
 const calls=[];
 const client={send:async command=>{calls.push(command);return {Body:{transformToByteArray:async()=>Buffer.from('private')}};}};
 const store=new PrivateS3MediaStore(client,'private-media');const key=randomUUID();
 await store.put(key,Buffer.from('private'));
 assert.equal(calls[0].input.IfNoneMatch,'*');assert.equal(calls[0].input.ACL,undefined);
 assert.equal(calls[0].input.Bucket,'private-media');
 assert.equal((await store.get(key)).toString(),'private');await store.remove(key);
 await assert.rejects(store.get('../secret'),/INVALID_STORAGE_KEY/);
 assert.equal(calls.length,3);
});
test('S3 configuration rejects partial credentials and insecure endpoints',()=>{
 assert.equal(privateS3MediaStore({}),undefined);
 assert.throws(()=>privateS3MediaStore({BUILDTO_V21_MEDIA_S3_BUCKET:'private'}),/CONFIG_INCOMPLETE/);
 const env={BUILDTO_V21_MEDIA_S3_ENDPOINT:'http://storage.example',BUILDTO_V21_MEDIA_S3_REGION:'us-east-2',BUILDTO_V21_MEDIA_S3_BUCKET:'private',BUILDTO_V21_MEDIA_S3_ACCESS_KEY_ID:'test',BUILDTO_V21_MEDIA_S3_SECRET_ACCESS_KEY:'test'};
 assert.throws(()=>privateS3MediaStore(env),/ENDPOINT_INVALID/);
});
test('legacy catalog media: real registerMedia has no public route and PUT is 410, no APPROVED claim',async()=>{
 // Real handler, not a self-registered stub: registerMedia must not
 // serve /api/v2/catalog/images/* (gallery readProductPhoto does),
 // and the legacy admin link must fail 410 without mutating media.
 let mutations=0;
 const db={adminMembership:{findUnique:async()=>({role:'OWNER',active:true,revokedAt:null})},
  mediaAsset:{update:async()=>{mutations++;},updateMany:async()=>{mutations++;return {count:1};}}};
 const app=express();app.use(express.json());
 const auth=(req,res,next)=>{res.locals.principal={id:randomUUID()};res.locals.requestId='test';next();};
 registerMedia(app,db,auth,{put:async()=>{},get:async()=>Buffer.from('x'),remove:async()=>{}});
 app.use((err,_req,res,_next)=>res.status(err.status||500).json({error:{code:err.code}}));
 const productId=randomUUID(),mediaId=randomUUID();
 const direct=await request(app).get('/api/v2/catalog/images/'+mediaId);
 assert.equal(direct.status,404,'registerMedia serves no catalog image route');
 const put=await request(app)
  .put('/api/v2/admin/catalog/products/'+productId+'/images/'+mediaId)
  .send({position:0});
 assert.equal(put.status,410,JSON.stringify(put.body));
 assert.equal(put.body.error.code,'LEGACY_CATALOG_MEDIA_GONE');
 assert.equal(mutations,0,'legacy link must not mark media APPROVED');
});
