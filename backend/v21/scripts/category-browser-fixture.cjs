'use strict';
// CI-only isolated harness, not used by production startup or bundled portal.
const assert=require('node:assert/strict');
assert.equal(process.env.CI,'true');
assert.equal(process.env.NODE_ENV,'test');
assert.equal(process.env.DATABASE_URL,'postgresql://postgres:postgres@127.0.0.1:5432/buildto_v21_test');
const {PrismaClient}=require('../../generated/buildto-v21'),{createV21App}=require('../dist/app'),{ApiError}=require('../dist/errors'),{InMemoryTestLimiter}=require('../dist/rateLimit');
const db=new PrismaClient();
async function main(){
 const identities={};
 for(const [token,role] of [['category-fixture-catalog','CATALOG'],['category-fixture-finance','FINANCE'],['category-fixture-linked','OWNER'],['category-fixture-operations','OPERATIONS'],['category-fixture-reviewer','OPERATIONS']]){
  const u=await db.user.create({data:{clerkUserId:'user_'+token.replaceAll('-','_'),displayName:role,status:'ACTIVE'}});
  await db.adminMembership.create({data:{userId:u.id,role,active:true}});identities[token]=u.clerkUserId;
 }
 const legacyCategory=await db.category.create({data:{slug:'ci-product-review',name:'CI Product Review',active:true}});
 const legacyProduct=await db.product.create({data:{code:'CI-LEGACY-REVIEW',name:'CI Legacy Review Product',categoryId:legacyCategory.id,active:false}});
 // Publish gate (Batch 9): the review product needs an approved gallery
 // photo before the Admin UI will publish it, on new and old backends alike.
 if(db.catalogImage&&db.productGalleryImage){
  const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=','base64');
  const photo=await db.catalogImage.create({data:{mimeType:'image/png',bytes:png,reviewStatus:'APPROVED',decodeVerifiedAt:new Date()}});
  await db.productGalleryImage.create({data:{productId:legacyProduct.id,imageId:photo.id,position:0}});
  await db.product.update({where:{id:legacyProduct.id},data:{imageUrl:'/api/v2/catalog/images/'+photo.id}});
 }
 // The older deployed schema intentionally has no family/definition delegates.
 if(db.productFamily&&db.categoryAttributeDefinition&&db._runtimeDataModel?.models?.Product?.fields?.some(f=>f.name==='physicalIdentityLocked')){
  const family=await db.productFamily.create({data:{code:'CI-LOCKED-FAMILY',name:'CI Listed cement family',categoryId:legacyCategory.id,active:true}});
  await db.categoryAttributeDefinition.create({data:{categoryId:legacyCategory.id,key:'grade',label:'Listed grade',valueType:'CHOICE',choices:['43','53'],required:true}});
  const product=await db.product.create({data:{code:'CI-LOCKED-50',name:'CI Listed cement 50 kg',categoryId:legacyCategory.id,familyId:family.id,optionKey:'50-kg',optionLabel:'50 kg',netWeightKg:'50',specification:{grade:'53'},active:true}});
  const supplier=await db.supplier.create({data:{slug:'ci-locked-supplier',legalName:'CI locked supplier',displayName:'CI locked supplier',approval:'APPROVED'}});
  const linked=await db.user.findUniqueOrThrow({where:{clerkUserId:identities['category-fixture-linked']}});
  await db.supplierMember.create({data:{supplierId:supplier.id,userId:linked.id,role:'OWNER',active:true}});
  await db.supplierListing.create({data:{supplierId:supplier.id,productId:product.id,sku:'CI-LOCKED-SKU',unitCode:'BAG',unitPrice:'350'}});
  const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=','base64');
  const uploader=await db.user.create({data:{clerkUserId:'user_ci_gallery_supplier',displayName:'Gallery supplier',status:'ACTIVE'}});
  for(let i=0;i<2;i++)await db.catalogImage.create({data:{mimeType:'image/png',bytes:png,uploadedByUserId:uploader.id,uploadedBySupplierId:supplier.id,proposedProductId:product.id,reviewStatus:'DRAFT'}});
  // Approved historical shared image, on two products and a category cover.
  const shared=await db.catalogImage.create({data:{mimeType:'image/png',bytes:png,reviewStatus:'APPROVED',decodeVerifiedAt:new Date()}});
  const sharedCategory=await db.category.create({data:{slug:'ci-shared-gallery',name:'CI Shared gallery',active:true,imageId:shared.id}});
  for(const suffix of ['A','B']){
   const item=await db.product.create({data:{code:'CI-SHARED-'+suffix,name:'CI Shared photo '+suffix,categoryId:sharedCategory.id,active:true,imageUrl:'/api/v2/catalog/images/'+shared.id}});
   await db.productGalleryImage.create({data:{productId:item.id,imageId:shared.id,position:0}});
  }
  await db.supplierListing.create({data:{supplierId:supplier.id,productId:product.id,sku:'CI-MODERATION-PENDING',unitCode:'BAG',unitPrice:'351.125',status:'PENDING',active:false}});
  if(db.supplierOperatingSchedule&&db.supplierOfferDeliverySla){
   // Own master product: one visible offer per supplier+product means
   // approving CI-MODERATION-PENDING collapses any visible sibling on the
   // locked product, which would disable this SLA/deal listing.
   const availProduct=await db.product.create({data:{code:'CI-AVAILABILITY-50',name:'CI Availability cement 50 kg',categoryId:legacyCategory.id,netWeightKg:'50',specification:{grade:'53'},active:true}});
   const availPhoto=await db.catalogImage.create({data:{mimeType:'image/png',bytes:png,reviewStatus:'APPROVED',decodeVerifiedAt:new Date()}});
   await db.productGalleryImage.create({data:{productId:availProduct.id,imageId:availPhoto.id,position:0}});
   await db.product.update({where:{id:availProduct.id},data:{imageUrl:'/api/v2/catalog/images/'+availPhoto.id}});
   const listing=await db.supplierListing.create({data:{supplierId:supplier.id,productId:availProduct.id,sku:'CI-AVAILABILITY',unitCode:'BAG',unitPrice:'350',status:'APPROVED',active:true,publishedAt:new Date(Date.now()-1000)}});
   const city=await db.city.create({data:{code:'CI-AVAIL',name:'CI Availability City',stateCode:'TG',countryCode:'IN',active:true}});
   const area=await db.serviceArea.create({data:{cityId:city.id,name:'CI Delivery Zone',postalCodes:['500001'],active:true}});
   await db.supplierServiceArea.create({data:{supplierId:supplier.id,areaId:area.id,active:true}});
   const rate=await db.supplierDeliveryRate.create({data:{supplierId:supplier.id,areaId:area.id,active:true,effectiveFrom:new Date(Date.now()-1000)}});
   const today=new Date(Date.now()+330*60000).toISOString().slice(0,10);
   await db.supplierOperatingSchedule.create({data:{supplierId:supplier.id,revision:1,timezone:'Asia/Kolkata',weeklyHours:Array.from({length:7},()=>[[540,1080]]),exceptions:{[today]:[]}}});
   await db.supplierOfferDeliverySla.create({data:{supplierId:supplier.id,listingId:listing.id,rateId:rate.id,revision:1,saleUnitCode:'BAG',packSize:'1',maxQuantity:'5',dispatchMinMinutes:15,dispatchMaxMinutes:30,transitMinMinutes:20,transitMaxMinutes:60,validFrom:new Date(Date.now()-1000),validUntil:new Date(Date.now()+86400000)}});
  }
  if(db.productSourcingRequest){
   const customer=await db.user.create({data:{clerkUserId:'user_ci_sourcing_customer',displayName:'CI sourcing customer',status:'ACTIVE'}});
   // Use the real service so version-zero history and notifications follow the production contract.
   await require('../dist/sourcing-service').submitSuggestion(db,customer.id,'ci-sourcing-request-001',{materialName:'CI Unavailable cement',brandText:'CI brand',sizeText:'50 kg',quantityText:'10 bags',notes:'CI sourcing request'});
  }
  // Real legacy state: define valid rules first, list the option, then evolve the category.
  for(const kind of ['INVALID','MISSING']){
   const category=await db.category.create({data:{slug:'ci-legacy-'+kind.toLowerCase(),name:'CI Legacy '+kind,active:true}});
   const grade=await db.categoryAttributeDefinition.create({data:{categoryId:category.id,key:'grade',label:'Legacy grade',valueType:'CHOICE',choices:['43','53'],required:true}});
   const item=await db.product.create({data:{code:'CI-LEGACY-'+kind,name:'CI Listed legacy '+kind,categoryId:category.id,netWeightKg:'50',specification:{grade:'53'},active:true}});
   await db.supplierListing.create({data:{supplierId:supplier.id,productId:item.id,sku:'CI-LEGACY-SKU-'+kind,unitCode:'BAG',unitPrice:'350'}});
   if(kind==='INVALID')await db.categoryAttributeDefinition.update({where:{categoryId_key:{categoryId:category.id,key:grade.key}},data:{choices:['43']}});
   else await db.categoryAttributeDefinition.create({data:{categoryId:category.id,key:'strength',label:'Legacy strength',valueType:'DECIMAL',required:true}});
  }
 }
 // A04: real audited rejected policies make the queue exceed its page size,
 // while not adding unrelated approval buttons to the initial tests.
 if(db.returnPolicyVersion){
  const {createReturnPolicy,reviewReturnPolicy}=require('../dist/return-policy');
  const maker=await db.user.findUniqueOrThrow({where:{clerkUserId:identities['category-fixture-operations']}});
  const reviewer=await db.user.findUniqueOrThrow({where:{clerkUserId:identities['category-fixture-reviewer']}});
  for(let i=0;i<51;i++){
   const row=await createReturnPolicy(db,maker.id,{scope:'PLATFORM',title:'CI paging archived '+String(i).padStart(2,'0'),returnsAllowed:false,exchangeAllowed:false,windowDays:null,conditions:'Unused test-only archived terms',exclusions:'Not applicable to customer orders',supportInstructions:'Contact the isolated test support team'});
   await reviewReturnPolicy(db,reviewer.id,row.id,{decision:'REJECTED'});
  }
 }
 // CI-only bounded read budget; production and write limits unchanged.
 const baseLimiter=new InMemoryTestLimiter();
 const limiter={check:(subject,max,seconds)=>baseLimiter.check(subject,subject.startsWith('api:')&&subject.endsWith(':GET')&&max===300?1200:max,seconds)};
 const app=createV21App({db,allowedOrigins:['http://127.0.0.1:4173'],proxyHops:0,limiter,log:()=>{},identityVerifier:{verify:async token=>{if(!identities[token])throw new ApiError(401,'INVALID_SESSION','Test identity required');return {subject:identities[token],sessionId:'sess_category_browser_fixture'};}}});
 app.listen(4174,'127.0.0.1',()=>console.log('Isolated category API ready'));
}
main().catch(e=>{console.error(e);process.exit(1);});
