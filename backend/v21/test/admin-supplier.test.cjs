'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const request=require('supertest');
const {PrismaClient}=require('../../generated/buildto-v21');
const {createV21App}=require('../dist/app.js');
const {InMemoryTestLimiter}=require('../dist/rateLimit.js');
const {ApiError}=require('../dist/errors.js');
const {isStagingSupplierTestBypass}=require('../dist/admin-supplier-service.js');

require('./integration-db.cjs').assertIntegrationTestDatabaseFromEnv();
const db=new PrismaClient();
test.after(async()=>db.$disconnect());
const subject=()=> 'user_'+randomUUID().replaceAll('-','');
async function user(label){
 const u=await db.user.create({data:{clerkUserId:subject(),email:label+'-'+randomUUID()+'@example.test',displayName:label,status:'ACTIVE'}});
 return u;
}
const app=tokens=>createV21App({
 db,allowedOrigins:['https://admin.buildto.example'],proxyHops:0,
 limiter:new InMemoryTestLimiter(),log:()=>{},
 identityVerifier:{verify:async token=>{
  if(!tokens[token])throw new ApiError(401,'INVALID_SESSION','Invalid session');
  return {subject:tokens[token],sessionId:'sess_'+token};
 }}
});
const auth=(api,method,path,token,body)=>{
 const r=api[method](path).set('Authorization','Bearer '+token);
 return body===undefined?r:r.send(body);
};
const apply=(applicant)=>({
 slug:'supplier-'+randomUUID().slice(0,8),
 legalName:'Example Materials Pvt Ltd',displayName:'Example Materials',
 contactEmail:applicant.email,contactPhone:'+919876543210',gstRegistration:'UNREGISTERED',
 billingAddress:{line1:'Main Building Road 42',city:'Hyderabad',state:'Telangana',pinCode:'500001'}
});
async function evidence(owner){
 return db.mediaAsset.create({data:{objectKey:'private/suppliers/'+randomUUID(),ownerUserId:owner.id,
  mimeType:'application/pdf',sizeBytes:BigInt(1024),sha256:'a'.repeat(64)}});
}
test('A05: unverified approval bypass is explicitly scoped, expiring, and impossible in production',()=>{
 const now=Date.parse('2026-11-23T10:00:00.000Z');
 const enabled={enabled:true,scope:'SUPPLIER_APPROVAL_WITHOUT_DOCUMENTS_UAT',expiresAt:'2026-11-28T00:00:00.000Z'};
 assert.equal(isStagingSupplierTestBypass(enabled,'staging',now),true);
 assert.equal(isStagingSupplierTestBypass(enabled,'local',now),false);
 assert.equal(isStagingSupplierTestBypass(enabled,'production',now),false);
 assert.equal(isStagingSupplierTestBypass({...enabled,enabled:false},'staging',now),false);
 assert.equal(isStagingSupplierTestBypass({...enabled,scope:'SUPPLIER_APPROVAL_ALWAYS'},'staging',now),false);
 assert.equal(isStagingSupplierTestBypass({...enabled,expiresAt:'2026-11-21T00:00:00.000Z'},'staging',now),false);
 assert.equal(isStagingSupplierTestBypass({...enabled,expiresAt:'2027-01-01T00:00:00.000Z'},'staging',now),false);
});

test('A05: signed-in applicant cannot use supplier endpoints before independent approval; reviewed evidence unlocks owner',async()=>{
 const applicant=await user('applicant'),operator=await user('operator');
 await db.adminMembership.create({data:{userId:operator.id,role:'OPERATIONS',active:true}});
 const api=request(app({applicant:applicant.clerkUserId,operator:operator.clerkUserId}));
 const submitted=await auth(api,'post','/api/v2/supplier-applications','applicant',apply(applicant));
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 const id=submitted.body.data.id;
 assert.equal(submitted.body.data.approval,'PENDING');
 assert.equal((await auth(api,'get','/api/v2/suppliers/'+id+'/access','applicant')).status,404);
 assert.equal((await auth(api,'get','/api/v2/admin/suppliers','applicant')).status,403);
 const first=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','operator',{decision:'APPROVED',reason:'Verified business identity and records'});
 assert.equal(first.status,409,'Unverified documents must block approval');
 const media=await evidence(applicant);
 const attachment=await auth(api,'post','/api/v2/supplier-applications/'+id+'/documents','applicant',
  {mediaId:media.id,documentType:'BUSINESS_REGISTRATION'});
 assert.equal(attachment.status,201,JSON.stringify(attachment.body));
 const docId=attachment.body.data.id;
 const verified=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/documents/'+docId+'/review','operator',
  {decision:'VERIFIED',reason:'Document checked against registered business'});
 assert.equal(verified.status,200,JSON.stringify(verified.body));
 const approved=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','operator',
  {decision:'APPROVED',reason:'All required verified records checked'});
 assert.equal(approved.status,200,JSON.stringify(approved.body));
 assert.equal(approved.body.data.approval,'APPROVED');
 assert.equal((await auth(api,'get','/api/v2/suppliers/'+id+'/access','applicant')).status,200);
 const details=await auth(api,'get','/api/v2/admin/suppliers/'+id,'operator');
 assert.equal(details.status,200);
 assert.equal(details.body.data.documents[0].digestAvailable,true);
 assert(!JSON.stringify(details.body).includes(media.objectKey),'Do not expose private storage keys');
 const suspended=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','operator',
  {decision:'SUSPENDED',reason:'Verified compliance investigation opened'});
 assert.equal(suspended.status,200);
 assert.equal((await auth(api,'get','/api/v2/suppliers/'+id+'/access','applicant')).status,404);
 const audit=await db.auditEvent.findMany({where:{entityType:'Supplier',entityId:id}});
 assert(audit.some(a=>a.action==='SUPPLIER_APPROVAL_CHANGED'));
});
test('A05: self-review, unrelated evidence and invalid contacts fail closed',async()=>{
 const member=await user('member'),other=await user('other');
 await db.adminMembership.create({data:{userId:member.id,role:'OWNER',active:true}});
 const api=request(app({member:member.clerkUserId,other:other.clerkUserId}));
 const invalid=await auth(api,'post','/api/v2/supplier-applications','member',
  {...apply(member),contactEmail:other.email});
 assert.equal(invalid.status,403);
 const submitted=await auth(api,'post','/api/v2/supplier-applications','member',apply(member));
 assert.equal(submitted.status,201);
 const id=submitted.body.data.id;
 const media=await evidence(other);
 assert.equal((await auth(api,'post','/api/v2/supplier-applications/'+id+'/documents','member',
  {mediaId:media.id,documentType:'BUSINESS_REGISTRATION'})).status,403);
 assert.equal((await auth(api,'post','/api/v2/supplier-applications/'+id+'/documents','other',
  {mediaId:media.id,documentType:'BUSINESS_REGISTRATION'})).status,404);
 assert.equal((await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','member',
  {decision:'REJECTED',reason:'Cannot review own supplier application'})).status,403);
 assert.equal((await auth(api,'get','/api/v2/admin/suppliers','other')).status,403);
});
test('A05: registered GST suppliers require separately verified current GST evidence',async()=>{
 const applicant=await user('gst-applicant'),admin=await user('gst-reviewer');
 await db.adminMembership.create({data:{userId:admin.id,role:'OPERATIONS',active:true}});
 const api=request(app({applicant:applicant.clerkUserId,admin:admin.clerkUserId}));
 const result=await auth(api,'post','/api/v2/supplier-applications','applicant',{
  ...apply(applicant),gstRegistration:'REGULAR',gstin:'36'+randomUUID().replaceAll('-','').slice(0,5).toUpperCase().replace(/[0-9]/g,x=>String.fromCharCode(65+Number(x)))+randomUUID().replaceAll('-','').slice(0,4).replace(/[a-f]/g,x=>String(parseInt(x,16)%10))+'A1Z5'
 });
 assert.equal(result.status,201,JSON.stringify(result.body));
 const id=result.body.data.id;
 const asset=await evidence(applicant);
 const doc=await auth(api,'post','/api/v2/supplier-applications/'+id+'/documents','applicant',
  {mediaId:asset.id,documentType:'BUSINESS_REGISTRATION'});
 assert.equal(doc.status,201);
 const check=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/documents/'+doc.body.data.id+'/review','admin',
  {decision:'VERIFIED',reason:'Government business registration checked'});
 assert.equal(check.status,200);
 const noGst=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','admin',
  {decision:'APPROVED',reason:'Check both verification requirements'});
 assert.equal(noGst.status,409);
});

test('S03: only applicant sees document review feedback without private media secrets', async()=>{
 const applicant=await user('s03-applicant'),stranger=await user('s03-stranger'),reviewer=await user('s03-operator');
 await db.adminMembership.create({data:{userId:reviewer.id,role:'OPERATIONS',active:true}});
 const api=request(app({applicant:applicant.clerkUserId,stranger:stranger.clerkUserId,reviewer:reviewer.clerkUserId}));
 const submitted=await auth(api,'post','/api/v2/supplier-applications','applicant',apply(applicant));
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 const id=submitted.body.data.id;
 const ownBefore=await auth(api,'get','/api/v2/me/supplier-applications/'+id,'applicant');
 assert.equal(ownBefore.status,200,JSON.stringify(ownBefore.body));
 assert.equal(ownBefore.body.data.approval,'PENDING');
 assert.deepEqual(ownBefore.body.data.documents,[]);
 assert.equal((await auth(api,'get','/api/v2/me/supplier-applications/'+id,'stranger')).status,404);
 assert.equal((await api.get('/api/v2/me/supplier-applications/'+id)).status,401);
 assert.equal((await auth(api,'get','/api/v2/me/supplier-applications/'+randomUUID(),'applicant')).status,404);
 const media=await evidence(applicant);
 const attached=await auth(api,'post','/api/v2/supplier-applications/'+id+'/documents','applicant',
  {mediaId:media.id,documentType:'BUSINESS_REGISTRATION'});
 assert.equal(attached.status,201,JSON.stringify(attached.body));
 const reviewed=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/documents/'+attached.body.data.id+'/review',
  'reviewer',{decision:'REJECTED',reason:'Document is not readable; request updated PDF'});
 assert.equal(reviewed.status,200,JSON.stringify(reviewed.body));
 const detail=await auth(api,'get','/api/v2/me/supplier-applications/'+id,'applicant');
 assert.equal(detail.status,200,JSON.stringify(detail.body));
 assert.equal(detail.body.data.documents.length,1);
 assert.equal(detail.body.data.documents[0].status,'REJECTED');
 assert.match(detail.body.data.documents[0].reviewNote,/not readable/);
 assert(!JSON.stringify(detail.body).includes(media.objectKey));
 assert(!JSON.stringify(detail.body).includes(media.sha256));
 assert(!JSON.stringify(detail.body).includes(media.id),'Media asset ID must stay private');
 assert.equal((await auth(api,'get','/api/v2/me/supplier-applications/'+id,'stranger')).status,404);
});

test('S02: rejection feedback is separate from audit and only the owner can resubmit',async()=>{
 const applicant=await user('retry-applicant'),stranger=await user('retry-stranger'),reviewer=await user('retry-reviewer');
 await db.adminMembership.create({data:{userId:reviewer.id,role:'OPERATIONS',active:true}});
 const api=request(app({applicant:applicant.clerkUserId,stranger:stranger.clerkUserId,reviewer:reviewer.clerkUserId}));
 const submitted=await auth(api,'post','/api/v2/supplier-applications','applicant',apply(applicant));
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 const id=submitted.body.data.id,path='/api/v2/me/supplier-applications/'+id;
 const correction={correctionNote:'Corrected the registration evidence'};
 assert.equal((await auth(api,'post',path,'applicant',correction)).status,409);
 const rejected=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','reviewer',
  {decision:'REJECTED',reason:'Private internal reviewer note',supplierFeedback:'Upload a readable registration certificate'});
 assert.equal(rejected.status,200,JSON.stringify(rejected.body));
 const detail=await auth(api,'get',path,'applicant');
 assert.equal(detail.body.data.supplierFeedback,'Upload a readable registration certificate');
 assert.equal(detail.body.data.canResubmit,true);
 assert(!JSON.stringify(detail.body).includes('Private internal reviewer note'));
 assert.equal((await auth(api,'get',path,'stranger')).status,404);
 assert.equal((await auth(api,'post',path,'stranger',correction)).status,404);
 assert.equal((await auth(api,'post',path,'applicant',{correctionNote:'x'})).status,400);
 const result=await auth(api,'post',path,'applicant',correction);
 assert.equal(result.status,200,JSON.stringify(result.body));
 assert.equal(result.body.data.id,id);
 assert.equal(result.body.data.approval,'PENDING');
 assert.equal((await auth(api,'post',path,'applicant',correction)).status,409);
 assert.equal((await auth(api,'get','/api/v2/suppliers/'+id+'/access','applicant')).status,404);
 const updated=await auth(api,'get',path,'applicant');
 assert.equal(updated.body.data.canResubmit,false);
 assert.equal(updated.body.data.supplierFeedback,null);
 const admin=await auth(api,'get','/api/v2/admin/suppliers/'+id,'reviewer');
 assert.equal(admin.body.data.applicantCorrectionNote,correction.correctionNote);
});

test('A05: new supplier applications require a valid mobile number',async()=>{
 const applicant=await user('phone-required');
 const api=request(app({applicant:applicant.clerkUserId}));
 const payload=apply(applicant);
 const missing={...payload};delete missing.contactPhone;
 const absent=await auth(api,'post','/api/v2/supplier-applications','applicant',missing);
 assert.equal(absent.status,400,JSON.stringify(absent.body));
 assert.equal(absent.body.error.code,'PHONE_REQUIRED');
 const invalid=await auth(api,'post','/api/v2/supplier-applications','applicant',{...payload,contactPhone:'1234567890'});
 assert.equal(invalid.status,400);
 const valid=await auth(api,'post','/api/v2/supplier-applications','applicant',payload);
 assert.equal(valid.status,201,JSON.stringify(valid.body));
});

test('Batch3: admin asks correction, supplier edits and resubmits, notifications sent',async()=>{
 const applicant=await user('fix-applicant'),reviewer=await user('fix-reviewer');
 await db.adminMembership.create({data:{userId:reviewer.id,role:'OPERATIONS',active:true}});
 const api=request(app({applicant:applicant.clerkUserId,reviewer:reviewer.clerkUserId}));
 const submitted=await auth(api,'post','/api/v2/supplier-applications','applicant',apply(applicant));
 assert.equal(submitted.status,201,JSON.stringify(submitted.body));
 const id=submitted.body.data.id,path='/api/v2/me/supplier-applications/'+id;
 assert(await db.notification.count({where:{userId:reviewer.id}})>0,'admin notified on submit');
 const noFeedback=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','reviewer',
  {decision:'CHANGES_REQUESTED',reason:'Name spelling mismatch found'});
 assert.equal(noFeedback.status,400);
 const asked=await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','reviewer',
  {decision:'CHANGES_REQUESTED',reason:'Name spelling mismatch found',supplierFeedback:'Dukaan ka sahi naam likho'});
 assert.equal(asked.status,200,JSON.stringify(asked.body));
 assert.equal(asked.body.data.approval,'CHANGES_REQUESTED');
 const detail=await auth(api,'get',path,'applicant');
 assert.equal(detail.body.data.supplierFeedback,'Dukaan ka sahi naam likho');
 assert.equal(detail.body.data.canEdit,true);
 assert(await db.notification.count({where:{userId:applicant.id}})>0,'supplier notified');
 const fixed=await auth(api,'post',path,'applicant',
  {correctionNote:'Naam theek kar diya hai',displayName:'Sahi Dukaan Naam',contactPhone:'+919123456780'});
 assert.equal(fixed.status,200,JSON.stringify(fixed.body));
 assert.equal(fixed.body.data.approval,'PENDING');
 assert.equal(fixed.body.data.displayName,'Sahi Dukaan Naam');
 const queue=await auth(api,'get','/api/v2/admin/suppliers?status=PENDING&limit=100','reviewer');
 assert.equal(queue.status,200);
 const dates=queue.body.data.items.map(x=>x.updatedAt);
 assert.deepEqual(dates,[...dates].sort(),'queue oldest waiting (resubmit time) first');
 assert(queue.body.data.items.every(x=>x.updatedAt&&x.createdAt));
});

test('Batch3: dynamic settings and commission 0% admin control',async()=>{
 const owner=await user('settings-owner'),ops=await user('settings-ops');
 await db.adminMembership.create({data:{userId:owner.id,role:'OWNER',active:true}});
 await db.adminMembership.create({data:{userId:ops.id,role:'OPERATIONS',active:true}});
 const api=request(app({owner:owner.clerkUserId,ops:ops.clerkUserId}));
 const before=await auth(api,'get','/api/v2/admin/marketplace-settings','owner');
 assert.equal(before.status,200,JSON.stringify(before.body));
 const body={codEnabled:true,codLimitPaise:5000000,supportPhone:'+919876543210',
  supportWhatsapp:'+919876543210',acceptDeadlineMinutes:90,
  expectedVersion:before.body.data.version,reason:'Launch settings set by owner'};
 assert.equal((await auth(api,'put','/api/v2/admin/marketplace-settings','ops',body)).status,403);
 const saved=await auth(api,'put','/api/v2/admin/marketplace-settings','owner',body);
 assert.equal(saved.status,200,JSON.stringify(saved.body));
 assert.equal(saved.body.data.acceptDeadlineMinutes,90);
 // Decode-after-save regression: stored schemaVersion must not be rejected.
 const reread=await auth(api,'get','/api/v2/admin/marketplace-settings','owner');
 assert.equal(reread.status,200,JSON.stringify(reread.body));
 assert.equal(reread.body.data.codLimitPaise,5000000);
 assert.equal(reread.body.data.supportPhone,'+919876543210');
 const contact=await api.get('/api/v2/support/contact');
 assert.equal(contact.status,200,JSON.stringify(contact.body));
 assert.deepEqual(contact.body.data,{configured:true,supportPhone:'+919876543210',supportWhatsapp:'+919876543210'});
 const audit=await db.auditEvent.findFirst({where:{entityId:'marketplace.settings.v1',action:'MARKETPLACE_SETTINGS_UPDATED'},orderBy:{createdAt:'desc'}});
 assert.equal(audit.afterState.codEnabled,true);
 assert.equal(audit.afterState.acceptDeadlineMinutes,90);
 assert('codEnabled' in audit.beforeState||audit.beforeState.configured===false,'audit before must be full or explicit unconfigured');
 assert.equal((await auth(api,'put','/api/v2/admin/marketplace-settings','owner',body)).status,409);
 const commission=await auth(api,'get','/api/v2/admin/finance/commission-policy','owner');
 assert.equal(commission.status,200,JSON.stringify(commission.body));
 const zero=await auth(api,'put','/api/v2/admin/finance/commission-policy','owner',
  {rateBps:0,expectedVersion:commission.body.data.version,reason:'Launch commission zero percent'});
 assert.equal(zero.status,200,JSON.stringify(zero.body));
 assert.equal(zero.body.data.rateBps,0);
 // Commission is FINANCE_MANAGE; marketplace settings stay OWNER (TEAM_MANAGE).
 const fin=await user('settings-finance');
 await db.adminMembership.create({data:{userId:fin.id,role:'FINANCE',active:true}});
 const finApi=request(app({fin:fin.clerkUserId,owner:owner.clerkUserId}));
 assert.equal((await auth(finApi,'get','/api/v2/admin/finance/commission-policy','fin')).status,200);
 assert.equal((await auth(finApi,'put','/api/v2/admin/marketplace-settings','fin',
  {...body,expectedVersion:reread.body.data.version})).status,403);
 // Invalid stored settings fail closed on support contact.
 await db.appSetting.update({where:{key:'marketplace.settings.v1'},data:{value:{schemaVersion:1,codEnabled:'yes'}}});
 assert.equal((await api.get('/api/v2/support/contact')).status,503);
 // Admin settings GET reports corrupt honestly (flag+version only, no raw
 // echo, no fake defaults) so the owner can repair it via PUT.
 const corruptView=await auth(api,'get','/api/v2/admin/marketplace-settings','owner');
 assert.equal(corruptView.status,200);
 assert.equal(corruptView.body.data.corrupt,true);
 assert.equal(corruptView.body.data.configured,true);
 assert.equal(corruptView.body.data.codEnabled,null);
 assert.ok(Number.isInteger(corruptView.body.data.version));
 // Restore unconfigured state: later suites expect fail-closed defaults.
 await db.appSetting.deleteMany({where:{key:{in:['marketplace.settings.v1','marketplace.commission.v1']}}});
 const unconfigured=await api.get('/api/v2/support/contact');
 assert.deepEqual(unconfigured.body.data,{configured:false,supportPhone:null,supportWhatsapp:null});
});

test('Neo fix: identity/GST edit invalidates verified docs; notifications paginate by owned cursor',async()=>{
 const applicant=await user('invalidate-applicant'),reviewer=await user('invalidate-reviewer');
 await db.adminMembership.create({data:{userId:reviewer.id,role:'OPERATIONS',active:true}});
 const api=request(app({applicant:applicant.clerkUserId,reviewer:reviewer.clerkUserId}));
 const submitted=await auth(api,'post','/api/v2/supplier-applications','applicant',apply(applicant));
 const id=submitted.body.data.id,path='/api/v2/me/supplier-applications/'+id;
 const media=await evidence(applicant);
 const doc=await auth(api,'post','/api/v2/supplier-applications/'+id+'/documents','applicant',
  {mediaId:media.id,documentType:'BUSINESS_REGISTRATION'});
 assert.equal((await auth(api,'post','/api/v2/admin/suppliers/'+id+'/documents/'+doc.body.data.id+'/review',
  'reviewer',{decision:'VERIFIED',reason:'Business registration checked'})).status,200);
 await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','reviewer',
  {decision:'CHANGES_REQUESTED',reason:'Legal name mismatch',supplierFeedback:'Sahi legal naam likho'});
 // Display-name-only edit keeps verified doc; legal-name edit invalidates it.
 const fixed=await auth(api,'post',path,'applicant',
  {correctionNote:'Legal naam theek kiya',legalName:'Corrected Materials Pvt Ltd',
   contactPhone:'+919123456781',gstRegistration:'UNREGISTERED',gstin:null,
   billingAddress:{line1:'New Road 10',city:'Prayagraj',state:'Uttar Pradesh',pinCode:'211001'}});
 assert.equal(fixed.status,200,JSON.stringify(fixed.body));
 const detail=await auth(api,'get',path,'applicant');
 assert.equal(detail.body.data.contactPhone,'+919123456781');
 assert.equal(detail.body.data.billingAddress.city,'Prayagraj');
 assert.equal(detail.body.data.documents[0].status,'PENDING','verified doc invalidated on identity change');
 assert.equal((await auth(api,'post','/api/v2/admin/suppliers/'+id+'/review','reviewer',
  {decision:'APPROVED',reason:'Try approve with invalidated doc'})).status,409);
 // Notifications: owned timestamp cursor, limit, foreign cursor rejected.
 for(let i=0;i<3;i++)await db.notification.create({data:{userId:applicant.id,kind:'SYSTEM',
  title:'Notice '+i,body:'Body '+i}});
 const page1=await auth(api,'get','/api/v2/me/notifications?limit=2','applicant');
 assert.equal(page1.status,200,JSON.stringify(page1.body));
 assert.equal(page1.body.data.items.length,2);assert(page1.body.data.nextCursor.includes('|'));
 const page2=await auth(api,'get','/api/v2/me/notifications?limit=2&cursor='+
  encodeURIComponent(page1.body.data.nextCursor),'applicant');
 assert.equal(page2.status,200,JSON.stringify(page2.body));
 const ids=new Set([...page1.body.data.items,...page2.body.data.items].map(x=>x.id));
 assert.equal(ids.size,page1.body.data.items.length+page2.body.data.items.length,'no duplicates across pages');
 assert.equal((await auth(api,'get','/api/v2/me/notifications?cursor='+
  encodeURIComponent(page1.body.data.nextCursor),'reviewer')).status,400,'foreign cursor rejected');
 assert.equal((await auth(api,'get','/api/v2/me/notifications?limit=99','applicant')).status,400);
 const firstId=page1.body.data.items[0].id;
 assert.equal((await auth(api,'post','/api/v2/me/notifications/'+firstId+'/read','reviewer',{})).status,404);
 assert.equal((await auth(api,'post','/api/v2/me/notifications/'+firstId+'/read','applicant',{})).status,200);
});
