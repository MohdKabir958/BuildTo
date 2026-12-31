import {chromium} from 'playwright';
import assert from 'node:assert/strict';
import {mkdir} from 'node:fs/promises';
const out='category-browser-evidence';await mkdir(out,{recursive:true});
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:1440,height:1100}});
 page.on('response',r=>{if(r.url().includes(':4174/api/v2/')&&r.status()>=400)console.log('API response',r.status(),r.request().method(),new URL(r.url()).pathname);});
 async function reloadAndOpen(tab){
  const [system]=await Promise.all([page.waitForResponse(r=>r.url().endsWith('/api/v2/system')&&r.request().method()==='GET'),page.reload()]);
  assert.equal(system.status(),200,await system.text());
  await page.getByRole('tab',{name:tab,exact:true}).click();
 }
const url='http://127.0.0.1:4173/scripts/category-browser/index.html';
async function visible(locator){await locator.waitFor({state:'visible',timeout:15000});}
async function action(name){await page.getByRole('button',{name,exact:true}).click();}
async function notice(message){await visible(page.getByRole('status').filter({hasText:message}));}
async function select(name){await page.getByLabel('Search categories',{exact:true}).fill(name);await page.getByRole('button',{name:'Edit '+name,exact:true}).click();await visible(page.getByRole('button',{name:'Save category',exact:true}));}
async function closePopup(){await action('Cancel');}
async function expandSpecifications(){await page.getByText('Advanced: product specification definitions',{exact:true}).click();}
async function openProduct(name){await page.getByLabel('Search products',{exact:true}).fill(name);await page.getByRole('button',{name:'Edit '+name,exact:true}).click();await notice('Product loaded.');}
async function create(name,slug,parent=''){
 await action('New category');await page.getByLabel('Name',{exact:true}).fill(name);await page.getByLabel('Category code (URL slug, auto-filled)',{exact:true}).fill(slug);
 if(parent)await page.getByLabel('Parent category').selectOption({label:parent});
 await action('Create category');await visible(page.getByRole('button',{name:'Activate',exact:true}));
 await action('Activate');await action('Confirm');await notice('Category status updated.');
 await closePopup();
}
const legacy=process.env.CATEGORY_BROWSER_BACKEND==='old';
async function legacyCase(){
 const unsupported=[];page.on('request',r=>{const p=new URL(r.url()).pathname;if(p.includes('/admin/catalog/families')||(r.method()==='GET'&&/^\/api\/v2\/admin\/catalog\/products\/[^/]+$/.test(p)))unsupported.push(r.method()+' '+p);if(/^\/api\/v2\/admin\/catalog\/categories\/[^/]+(?:\/.*)?$/.test(p)&&!(r.method()==='PATCH'&&p.split('/').length===7))unsupported.push(r.method()+' '+p);});
 const cap=await page.goto(url);assert(cap?.ok());
 await visible(page.getByText(/Advanced category setup is not enabled/));
 const name='CI Legacy Category',slug='ci-legacy-category';
 assert.equal(await page.getByRole('button',{name:'New category',exact:true}).count(),0);
 assert.equal(await page.getByLabel('Category setup').count(),0);
 await action('+ Add category');
 await page.getByLabel('Name',{exact:true}).fill(name);await page.getByLabel('Code (URL slug, auto-filled)',{exact:true}).fill(slug);
 const [created]=await Promise.all([page.waitForResponse(r=>r.request().method()==='POST'&&r.url().endsWith('/admin/catalog/categories')),action('Create category')]);assert.equal(created.status(),201,await created.text());assert.deepEqual(created.request().postDataJSON(),{name,slug,displayOrder:0});
 await notice('Inactive category created; publish it explicitly.');
 await page.getByLabel('Search categories',{exact:true}).fill(slug);
 const row=()=>page.getByRole('row').filter({hasText:slug});
 await visible(row().getByText('Inactive',{exact:true}));
 await page.screenshot({path:out+'/01-legacy-created.png',fullPage:true});
 async function toggle(active){
  await row().getByRole('button',{name:active?'Activate':'Deactivate',exact:true}).click();
  const [saved]=await Promise.all([page.waitForResponse(r=>r.request().method()==='PATCH'&&r.url().includes('/admin/catalog/categories/')),action('Confirm')]);assert.equal(saved.status(),200,await saved.text());assert.deepEqual(saved.request().postDataJSON(),{active});
  await notice('Category status updated.');await visible(row().getByText(active?'Active':'Inactive',{exact:true}));
 }
 await toggle(true);await page.reload();await page.getByLabel('Search categories',{exact:true}).fill(slug);await visible(row().getByText('Active',{exact:true}));
 await page.screenshot({path:out+'/02-legacy-activated-reloaded.png',fullPage:true});
 await toggle(false);await page.reload();await page.getByLabel('Search categories',{exact:true}).fill(slug);await visible(row().getByText('Inactive',{exact:true}));
 await page.screenshot({path:out+'/03-legacy-deactivated-reloaded.png',fullPage:true});
 assert.equal(await page.getByLabel('Popular order (optional)').count(),0);
 assert.equal(await page.getByRole('button',{name:'Save selling units',exact:true}).count(),0);
 assert.equal(await page.getByRole('button',{name:'Save specification',exact:true}).count(),0);
 await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();
 await visible(page.getByText(/Advanced product setup is not enabled/));
 await page.getByLabel('Search products',{exact:true}).fill('CI-LEGACY-REVIEW');
 const productRow=()=>page.getByRole('row').filter({hasText:'CI-LEGACY-REVIEW'});
 await productRow().getByRole('button',{name:'Publish',exact:true}).click();await action('Confirm');await visible(productRow().getByText('Published',{exact:true}));
 await page.reload();await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();await page.getByLabel('Search products',{exact:true}).fill('CI-LEGACY-REVIEW');await visible(productRow().getByText('Published',{exact:true}));
 await productRow().getByRole('button',{name:'Deactivate',exact:true}).click();await action('Confirm');await visible(productRow().getByText('Not published',{exact:true}));
 assert.equal(await page.getByLabel('Product setup').count(),0);await page.getByRole('tab',{name:/Gallery and photos/}).click();await visible(page.getByText(/The photo gallery is not enabled/));assert.equal(await page.getByRole('tab',{name:'Supplier offers',exact:true}).count(),0);assert.deepEqual(unsupported,[]);
 await page.screenshot({path:out+'/07-legacy-product-review.png',fullPage:true});console.log('PASS legacy product review publish/deactivate/reload and no advanced product setup.');
 await page.goto(url+'?role=finance');await visible(page.getByRole('alert').filter({hasText:'catalog approval permission'}));assert.equal(await page.getByRole('button',{name:'Create category',exact:true}).count(),0);
 await page.screenshot({path:out+'/04-legacy-denied.png',fullPage:true});
 await page.goto(url+'?role=operations&panel=delivery');await visible(page.getByRole('tab',{name:'Cities',exact:true}));assert.equal(await page.getByRole('tab',{name:'Supplier availability'}).count(),0);
 console.log('PASS exact old backend: list/create/activate/deactivate/reload; exact legacy payloads; no advanced endpoint requests; denied finance role.');
}
try{
 if(legacy){await legacyCase();}else{
 await page.goto(url);await visible(page.getByRole('button',{name:'New category',exact:true}));
 await create('CI Concrete Materials','ci-concrete-materials');
 await create('CI Cement Bags','ci-cement-bags','CI Concrete Materials (ci-concrete-materials)');
 await select('CI Cement Bags');
 await page.getByLabel('Popular order (optional)').fill('3');await page.getByLabel('Display order').fill('7');await action('Save category');await notice('Category saved.');
 await page.getByRole('checkbox',{name:/\(BAG\)/i}).check();await action('Save selling units');await notice('Selling units saved.');
 await expandSpecifications();
 await page.getByLabel('Specification code (e.g. bag_weight)').fill('strength');await page.getByLabel('Customer-facing specification name').fill('Strength');await page.getByLabel('Value format').selectOption('DECIMAL');await page.getByLabel('Measurement unit (e.g. kg)').fill('MPa');await page.getByRole('checkbox',{name:/^Required\b/}).check();await action('Save specification');await notice('Specification saved.');
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=','base64');
 await page.getByLabel('Choose image').setInputFiles({name:'cover.png',mimeType:'image/png',buffer:png});await action('Upload image');await notice('Category image saved.');
 await page.screenshot({path:out+'/01-saved-category.png',fullPage:true});
 await page.reload();await visible(page.getByRole('button',{name:'New category',exact:true}));await select('CI Cement Bags');
 assert.equal(await page.getByLabel('Popular order (optional)').inputValue(),'3');assert.equal(await page.getByLabel('Display order').inputValue(),'7');
 assert(await page.getByRole('checkbox',{name:/\(BAG\)/i}).isChecked());await expandSpecifications();await visible(page.getByText('strength · Decimal · MPa · Active · Required',{exact:true}));await visible(page.getByAltText('CI Cement Bags category cover'));
 await page.screenshot({path:out+'/02-reloaded-category.png',fullPage:true});console.log('PASS actual Admin category create, activate, child parent, popular/display order, unit, specification, image, reload.');
 // Editing a reloaded API row must never send categoryId/key or other server metadata.
 async function saveDefinition(expected){
  const response=page.waitForResponse(r=>r.request().method()==='PUT'&&r.url().endsWith('/specifications/strength'));
  await action('Save specification');const saved=await response;
  assert.equal(saved.status(),200,await saved.text());
  assert.deepEqual(saved.request().postDataJSON(),expected);
  await notice('Specification saved.');
 }
 await action('Edit Strength');
 assert(await page.getByLabel('Specification code (e.g. bag_weight)').isDisabled());
 assert(await page.getByLabel('Value format').isDisabled());
 assert(await page.getByLabel('Measurement unit (e.g. kg)').isDisabled());
 await page.getByLabel('Customer-facing specification name').fill('Compressive strength');
 const expected={label:'Compressive strength',valueType:'DECIMAL',unitLabel:'MPa',choices:null,required:true,active:true,displayOrder:0};
 await saveDefinition(expected);
 await page.reload();await visible(page.getByRole('button',{name:'New category',exact:true}));await select('CI Cement Bags');await expandSpecifications();
 await action('Edit Compressive strength');assert.equal(await page.getByLabel('Customer-facing specification name').inputValue(),expected.label);
 assert.equal(await page.getByLabel('Value format').inputValue(),'DECIMAL');assert.equal(await page.getByLabel('Measurement unit (e.g. kg)').inputValue(),'MPa');
 await page.screenshot({path:out+'/05-edited-specification.png',fullPage:true});
 await page.getByRole('checkbox',{name:/^Active definition\b/}).uncheck();
 await saveDefinition({...expected,active:false});
 await page.reload();await visible(page.getByRole('button',{name:'New category',exact:true}));await select('CI Cement Bags');
 await expandSpecifications();await visible(page.getByText('strength · Decimal · MPa · Archived · Required',{exact:true}));
 await action('Edit Compressive strength');assert.equal(await page.getByLabel('Customer-facing specification name').inputValue(),expected.label);
 assert.equal(await page.getByRole('checkbox',{name:/^Active definition\b/}).isChecked(),false);
 assert.equal(await page.getByLabel('Value format').inputValue(),'DECIMAL');assert.equal(await page.getByLabel('Measurement unit (e.g. kg)').inputValue(),'MPa');
 await page.screenshot({path:out+'/06-archived-specification-reloaded.png',fullPage:true});
 console.log('PASS specification create, reload, label edit, reload, archive, reload; exact allowed PUT fields and immutable type/unit preserved.');
 await closePopup();
 await action('New category');await page.getByLabel('Name',{exact:true}).fill('CI Concrete Materials');await page.getByLabel('Category code (URL slug, auto-filled)',{exact:true}).fill('ci-duplicate-root');await action('Create category');await visible(page.getByRole('alert').filter({hasText:'already exists'}));await page.screenshot({path:out+'/03-duplicate-validation.png',fullPage:true});console.log('PASS duplicate root validation shown.');await closePopup();
 // Create typed category definitions using the existing authorized category API.
 const headers={Authorization:'Bearer category-fixture-catalog'};
 const catList=await page.request.get('http://127.0.0.1:4174/api/v2/admin/catalog/categories?limit=50',{headers});const cat=(await catList.json()).data.items.find(x=>x.slug==='ci-cement-bags');
 const definition=await page.request.put('http://127.0.0.1:4174/api/v2/admin/catalog/categories/'+cat.id+'/specifications/grade',{headers,data:{label:'Cement grade',valueType:'CHOICE',unitLabel:null,choices:['43','53'],required:true,active:true,displayOrder:0}});assert.equal(definition.status(),200);
 await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();await page.getByText('Advanced: product families (optional)',{exact:true}).click();await visible(page.getByRole('button',{name:'New family',exact:true}));
 await action('New family');await page.getByLabel('Family name').fill('CI Cement family');await page.getByLabel('Family code').fill('CI-CEMENT-FAMILY');await page.getByLabel('Family category').selectOption(cat.id);await action('Save family');await notice('Family saved.');
 await action('Activate family');await action('Confirm status');await notice('Master status saved.');await closePopup();
 async function option(kg){
  await action('New master product');await page.getByLabel('Product name').fill('CI Cement '+kg+' kg');await page.getByLabel('Product code (auto-filled)',{exact:true}).fill('CI-CEMENT-'+kg);await page.getByLabel('Product family (optional)',{exact:true}).selectOption({label:'CI Cement family (CI-CEMENT-FAMILY)'});
  await page.getByLabel('Net weight (kg)').fill(String(kg));await page.getByLabel('Option key').fill(kg+'-kg');await page.getByLabel('Option label').fill(kg+' kg');await page.getByRole('region',{name:'Product setup'}).getByRole('textbox',{name:'Description',exact:true}).fill('Cement usage '+kg);
  if(kg===25){
   const grade=page.getByLabel('Cement grade *',{exact:true});await visible(grade);
   assert.equal(await grade.evaluate(e=>e.validity.valueMissing),true);
   const missing=await page.request.post('http://127.0.0.1:4174/api/v2/admin/catalog/products',{headers,data:{name:'Invalid fixture',code:'CI-INVALID-MASTER',categoryId:cat.id,specification:{}}});assert.equal(missing.status(),422);assert.equal((await missing.json()).error.code,'REQUIRED_SPECIFICATION');
   const invalid=await page.request.post('http://127.0.0.1:4174/api/v2/admin/catalog/products',{headers,data:{name:'Invalid fixture',code:'CI-INVALID-MASTER',categoryId:cat.id,specification:{grade:'99'}}});assert.equal(invalid.status(),422);assert.equal((await invalid.json()).error.code,'INVALID_TYPED_SPECIFICATION');
   await page.screenshot({path:out+'/10-required-product-spec.png',fullPage:true});
  }
  await page.getByLabel('Cement grade *',{exact:true}).selectOption('53');await action('Save master product');await notice('Product saved.');
  // Publish gate (Batch 9): add the approved gallery photo before publish.
  const productList=await page.request.get('http://127.0.0.1:4174/api/v2/admin/catalog/products?limit=50',{headers});
  const savedProduct=(await productList.json()).data.items.find(x=>x.code==='CI-CEMENT-'+kg);assert(savedProduct,'saved product option must be listed');
  const galleryUpload=await page.request.post('http://127.0.0.1:4174/api/v2/admin/catalog/products/'+savedProduct.id+'/gallery',{headers:{...headers,'Content-Type':'image/png'},data:png});
  assert.equal(galleryUpload.status(),201,await galleryUpload.text());
  await action('Publish product');await action('Confirm status');await notice('Master status saved.');await closePopup();
 }
 await option(25);await option(50);
 await page.reload();await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();
 await openProduct('CI Cement 25 kg');assert.equal(await page.getByLabel('Net weight (kg)').inputValue(),'25');assert.equal(await page.getByLabel('Cement grade *',{exact:true}).inputValue(),'53');
 await page.getByRole('region',{name:'Product setup'}).getByRole('textbox',{name:'Description',exact:true}).fill('Updated 25 kg description');await action('Save master product');await notice('Product saved.');
 await closePopup();await openProduct('CI Cement 50 kg');assert.equal(await page.getByLabel('Net weight (kg)').inputValue(),'50');
 await page.screenshot({path:out+'/08-distinct-product-options.png',fullPage:true});
 await page.reload();await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();await openProduct('CI Cement 25 kg');assert.equal(await page.getByRole('region',{name:'Product setup'}).getByRole('textbox',{name:'Description',exact:true}).inputValue(),'Updated 25 kg description');
 await action('Unpublish product');await action('Confirm status');await notice('Master status saved.');
 await page.reload();await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();await page.getByLabel('Search products',{exact:true}).fill('CI-CEMENT-25');const unpublishedRow=page.getByRole('row').filter({hasText:'CI-CEMENT-25'});await visible(unpublishedRow.getByText('Not published',{exact:true}));await visible(unpublishedRow.getByRole('button',{name:'Edit CI Cement 25 kg',exact:true}));await page.screenshot({path:out+'/09-option-archived-reloaded.png',fullPage:true});
 console.log('PASS actual product family and distinct 25/50 kg options, typed choice, description save/reload, archive/reload.');
 await openProduct('CI Listed cement 50 kg');
 await visible(page.getByText(/Physical identity locked by a supplier listing/));
 assert(await page.getByLabel('Net weight (kg)').isDisabled());assert(await page.getByLabel('Option key').isDisabled());assert(await page.getByLabel('Option label').isDisabled());assert(await page.getByLabel('Listed grade *',{exact:true}).isDisabled());
 assert.equal(await page.getByLabel('Net weight (kg)').inputValue(),'50');
 await page.getByRole('region',{name:'Product setup'}).getByRole('textbox',{name:'Description',exact:true}).fill('Reviewed instructions for listed 50 kg cement');await action('Save master product');await notice('Product saved.');
 await page.reload();await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();await openProduct('CI Listed cement 50 kg');
 assert.equal(await page.getByRole('region',{name:'Product setup'}).getByRole('textbox',{name:'Description',exact:true}).inputValue(),'Reviewed instructions for listed 50 kg cement');assert(await page.getByLabel('Net weight (kg)').isDisabled());
 await page.screenshot({path:out+'/11-listed-option-locked.png',fullPage:true});
 console.log('PASS missing/invalid required specifications rejected by real API, listed physical fields disabled, listed description persists.');await closePopup();
 for(const kind of ['INVALID','MISSING']){
  const description=()=>page.getByRole('region',{name:'Product setup'}).getByRole('textbox',{name:'Description',exact:true});
  await openProduct('CI Listed legacy '+kind);
  const grade=page.getByLabel('Legacy grade *',{exact:true});await visible(grade);assert(await grade.isDisabled());assert.equal(await grade.inputValue(),'53');
  if(kind==='MISSING'){const missing=page.getByLabel('Legacy strength *',{exact:true});await visible(missing);assert.equal(await missing.inputValue(),'');assert.equal(await missing.evaluate(e=>e.validity.valueMissing),false);}
  const value='Updated legacy '+kind+' description';
  await description().fill(value);
  const [saved]=await Promise.all([page.waitForResponse(r=>r.request().method()==='PATCH'&&r.url().includes('/admin/catalog/products/')),action('Save master product')]);
  assert.equal(saved.status(),200,await saved.text());assert.deepEqual(saved.request().postDataJSON(),{description:value});
  assert.deepEqual((await saved.json()).data.specification,{grade:'53'});await notice('Product saved.');
  await page.reload();await page.getByRole('tab',{name:'3 · Master product',exact:true}).click();await openProduct('CI Listed legacy '+kind);await visible(grade);
  assert.equal(await description().inputValue(),value);assert.equal(await grade.inputValue(),'53');assert(await grade.isDisabled());
  if(kind==='MISSING')assert.equal(await page.getByLabel('Legacy strength *',{exact:true}).inputValue(),'');
  const detail=await page.request.get(saved.url(),{headers});assert.equal(detail.status(),200);assert.deepEqual((await detail.json()).data.specification,{grade:'53'});
  await page.screenshot({path:out+'/12-legacy-'+kind.toLowerCase()+'-description.png',fullPage:true});
  console.log('PASS listed legacy '+kind+' description-only PATCH and reload; specifications unchanged.');await closePopup();
 }
 await page.getByRole('tab',{name:/Gallery and photos/}).click();
 const gallery=page.getByRole('region',{name:'Product gallery'});
 async function galleryMore(n,name){const btn=page.getByRole('button',{name,exact:true}); // More menu is portalled to body, outside the gallery regionif(!await btn.isVisible())await page.getByRole('button',{name:'More actions for photo '+n,exact:true}).click();await btn.click();}
 // Batch 9: no supplier-photo review queue in the Admin UI any more.
 assert.equal(await page.getByLabel('Photo review queue').count(),0);
 await page.getByLabel('Gallery product',{exact:true}).selectOption({label:'CI Listed cement 50 kg (CI-LOCKED-50) · CI Product Review'});
 await visible(gallery.getByText(/No gallery photos yet/));
 const pending=await page.request.get('http://127.0.0.1:4174/api/v2/admin/catalog/photos',{headers});
 const pendingItems=(await pending.json()).data.items;assert.equal(pendingItems.length,2);
 const first=pendingItems[0].id,second=pendingItems[1].id;
 const publicPhoto=id=>page.request.get('http://127.0.0.1:4174/api/v2/catalog/images/'+id);
 assert.equal((await publicPhoto(first)).status(),404);
 // Legacy pending photos are still moderated through the admin API:
 // approval attaches the photo to its proposed product gallery.
 const approveLegacy=await page.request.post('http://127.0.0.1:4174/api/v2/admin/catalog/photos/'+first+'/review',{headers,data:{decision:'APPROVED'}});
 assert.equal(approveLegacy.status(),200,await approveLegacy.text());
 assert.equal((await publicPhoto(first)).status(),200);
 const rejectLegacy=await page.request.post('http://127.0.0.1:4174/api/v2/admin/catalog/photos/'+second+'/review',{headers,data:{decision:'REJECTED'}});
 assert.equal(rejectLegacy.status(),200,await rejectLegacy.text());
 assert.equal((await publicPhoto(second)).status(),404);
 await gallery.getByRole('button',{name:'Reload gallery (discard edits)',exact:true}).click();
 await visible(gallery.getByText('1 / 12 photos'));
 await gallery.getByRole('button',{name:'Preview photo 1',exact:true}).click();await visible(page.getByAltText('Selected catalog photo'));await action('Close photo preview');
 for(let i=0;i<2;i++){await page.getByLabel('Gallery photo file').setInputFiles({name:'gallery.png',mimeType:'image/png',buffer:png});await action('Upload gallery photo (approved immediately)');await notice('Gallery photo uploaded and approved.');}
 await visible(gallery.getByText('3 / 12 photos'));
 const galleryPath='http://127.0.0.1:4174/api/v2/admin/catalog/products/'+pendingItems[0].proposedProductId+'/gallery';
 const readGallery=async()=>{const r=await page.request.get(galleryPath,{headers});assert.equal(r.status(),200);return (await r.json()).data.items.map(x=>x.imageId);};
 const before=await readGallery();assert.equal(before.length,3);assert.equal(before[0],first);
 await gallery.getByRole('button',{name:'Set cover photo 3'}).click();await action('Save gallery order');await notice('Gallery saved.');
 const order=[before[2],before[0],before[1]];assert.deepEqual(await readGallery(),order);
 await page.reload();await page.getByRole('tab',{name:/Gallery and photos/}).click();await page.getByLabel('Gallery product',{exact:true}).selectOption({label:'CI Listed cement 50 kg (CI-LOCKED-50) · CI Product Review'});await visible(gallery.getByText('3 / 12 photos'));
 assert.deepEqual(await readGallery(),order);
 await galleryMore(2,'Remove photo 2');await action('Save gallery order');await action('Confirm gallery save');await notice('Gallery saved.');
 assert.deepEqual(await readGallery(),[order[0],order[2]]);assert.equal((await publicPhoto(first)).status(),404);
 await page.screenshot({path:out+'/13-gallery-reloaded.png',fullPage:true});console.log('PASS Admin private preview, independent approval/rejection, 3 ordered photos, cover reorder, reload and detach.');
 await page.getByLabel('Gallery product',{exact:true}).selectOption({label:'CI Shared photo A (CI-SHARED-A) · CI Shared gallery'});
 await visible(gallery.getByText('1 / 12 photos'));
 const sharedProductId=await page.getByLabel('Gallery product',{exact:true}).inputValue();
 const sharedPath='http://127.0.0.1:4174/api/v2/admin/catalog/products/'+sharedProductId+'/gallery';
 const shared=(await (await page.request.get(sharedPath,{headers})).json()).data.items[0].imageId;
 assert.equal((await publicPhoto(shared)).status(),200);
 await galleryMore(1,'Revoke approval for photo 1');await action('Cancel');assert.equal((await publicPhoto(shared)).status(),200);
 await galleryMore(1,'Revoke approval for photo 1');
 const [revoked]=await Promise.all([page.waitForResponse(r=>r.request().method()==='POST'&&r.url().endsWith('/photos/'+shared+'/review')),action('Confirm photo decision')]);
 assert.equal(revoked.status(),200,await revoked.text());assert.deepEqual(revoked.request().postDataJSON(),{decision:'REJECTED',expectedReviewStatus:'APPROVED'});
 await notice('Photo approval revoked.');await visible(gallery.getByText(/No gallery photos yet/));
 assert.equal((await publicPhoto(shared)).status(),404);
 await page.reload();await page.getByRole('tab',{name:/Gallery and photos/}).click();
 await page.getByLabel('Gallery product',{exact:true}).selectOption({label:'CI Shared photo B (CI-SHARED-B) · CI Shared gallery'});await visible(gallery.getByText(/No gallery photos yet/));
 assert.equal((await publicPhoto(shared)).status(),404);
 await page.screenshot({path:out+'/14-gallery-revoked-shared.png',fullPage:true});console.log('PASS revoke approval across shared product galleries and category cover, public photo unavailable after reload.');
 await page.getByRole('tab',{name:'Supplier offers',exact:true}).click();
 const offer=()=>page.getByRole('row').filter({hasText:'CI-MODERATION-PENDING'});
 await visible(offer());await visible(offer().getByText('INR 351.125 / BAG',{exact:true}));
 await page.goto(url+'?role=linked');await page.getByRole('tab',{name:'Supplier offers',exact:true}).click();await visible(offer());
 assert(await offer().getByRole('button',{name:'Approve offer'}).isDisabled());assert(await offer().getByRole('button',{name:'Reject offer'}).isDisabled());
 await page.goto(url);await page.getByRole('tab',{name:'Supplier offers',exact:true}).click();await visible(offer());
 await offer().getByRole('button',{name:'Approve offer'}).click();await action('Cancel offer review');await visible(offer());
 await offer().getByRole('button',{name:'Approve offer'}).click();await action('Confirm offer review');await notice('Offer approved.');
 await page.getByLabel('Offer status filter').selectOption('APPROVED');await visible(offer());
 await offer().getByRole('button',{name:'Suspend offer'}).click();await action('Confirm offer review');await notice('Offer suspended.');
 await page.getByLabel('Offer status filter').selectOption('SUSPENDED');await visible(offer());
 await page.reload();await page.getByRole('tab',{name:'Supplier offers',exact:true}).click();await page.getByLabel('Offer status filter').selectOption('SUSPENDED');await visible(offer());
 await offer().getByRole('button',{name:'Approve offer'}).click();await action('Confirm offer review');await notice('Offer approved.');
 await page.getByLabel('Offer status filter').selectOption('APPROVED');await visible(offer());
 await page.goto(url+'?role=linked');await page.getByRole('tab',{name:'Supplier offers',exact:true}).click();await page.getByLabel('Offer status filter').selectOption('APPROVED');await visible(offer());assert(await offer().getByRole('button',{name:'Suspend offer'}).isDisabled());
 await page.screenshot({path:out+'/15-linked-offer.png',fullPage:true});await page.goto(url);
 await page.getByRole('tab',{name:'Supplier offers',exact:true}).click();await page.getByLabel('Offer status filter').selectOption('APPROVED');await visible(offer());
 await page.screenshot({path:out+'/15-offer-moderation.png',fullPage:true});console.log('PASS supplier offer approval, suspension, reload and reapproval.');
 await page.getByRole('tab',{name:'Product suggestions',exact:true}).click();
 await page.getByRole('button',{name:/CI Unavailable cement/}).click();await visible(page.getByLabel('Sourcing status'));
 await page.getByLabel('Sourcing status').selectOption('UNDER_REVIEW');await action('Save sourcing review');await notice('Sourcing review saved.');
 await page.getByLabel('Sourcing queue status').selectOption('UNDER_REVIEW');await page.getByRole('button',{name:/CI Unavailable cement/}).click();await visible(page.getByLabel('Sourcing status'));
 await page.getByLabel('Sourcing status').selectOption('DECLINED');await page.getByLabel('Resolution note').fill('Material unavailable in service area');await action('Save sourcing review');await notice('Sourcing review saved.');
 await reloadAndOpen('Product suggestions');const [savedQueue]=await Promise.all([page.waitForResponse(r=>r.url().includes('/admin/catalog/sourcing?status=DECLINED')&&r.request().method()==='GET'),page.getByLabel('Sourcing queue status').selectOption('DECLINED')]);assert.equal(savedQueue.status(),200,await savedQueue.text());assert((await savedQueue.json()).data.items.some(x=>x.materialName==='CI Unavailable cement'),'Declined request absent from server queue');await page.getByRole('button',{name:/CI Unavailable cement/}).click();await visible(page.getByText('Material unavailable in service area',{exact:true}));
 await page.screenshot({path:out+'/17-sourcing.png',fullPage:true});console.log('PASS sourcing review and terminal resolution persisted after reload.');
 await page.goto(url+'?role=finance');await visible(page.getByRole('alert').filter({hasText:'catalog approval permission'}));assert.equal(await page.getByRole('button',{name:'New category',exact:true}).count(),0);assert.equal(await page.getByLabel('Product setup').count(),0);
 await page.screenshot({path:out+'/04-denied-finance.png',fullPage:true});console.log('PASS finance role denied by actual API.');
 await page.goto(url+'?role=linked&panel=delivery');await page.getByRole('tab',{name:'Supplier availability',exact:true}).click();
 const linkedAvailability=page.getByRole('region',{name:'Supplier availability review'});await visible(linkedAvailability.getByText('CI locked supplier',{exact:true}));assert(await linkedAvailability.getByRole('button',{name:'Approve availability'}).isDisabled());assert(await linkedAvailability.getByRole('button',{name:'Reject availability'}).isDisabled());
 await page.getByLabel('Availability type').selectOption('slas');await visible(linkedAvailability.getByText(/CI-AVAILABILITY/));assert(await linkedAvailability.getByRole('button',{name:'Approve availability'}).isDisabled());assert(await linkedAvailability.getByRole('button',{name:'Reject availability'}).isDisabled());
 await page.screenshot({path:out+'/16-linked-availability.png',fullPage:true});
 await page.goto(url+'?role=operations&panel=delivery');await page.getByRole('tab',{name:'Supplier availability',exact:true}).click();
 const availability=page.getByRole('region',{name:'Supplier availability review'});
 await visible(availability.getByText('CI locked supplier',{exact:true}));
 await visible(availability.getByText('09:00–18:00',{exact:true}).first());
 await visible(availability.getByText('Closed',{exact:true}));
 await action('Approve availability');await action('Cancel availability review');
 await action('Approve availability');await action('Confirm availability review');await notice('Availability approved.');
 await page.getByLabel('Availability status filter').selectOption('APPROVED');await visible(availability.getByText('CI locked supplier',{exact:true}));
 await reloadAndOpen('Supplier availability');await page.getByLabel('Availability status filter').selectOption('APPROVED');await visible(availability.getByText('CI locked supplier',{exact:true}));
 await page.getByLabel('Availability type').selectOption('slas');await page.getByLabel('Availability status filter').selectOption('DRAFT');
 await visible(availability.getByText(/CI-AVAILABILITY/));await visible(availability.getByText(/15–30 minutes/));await action('Approve availability');await action('Confirm availability review');await notice('Availability approved.');
 await page.getByLabel('Availability status filter').selectOption('APPROVED');await visible(availability.getByText(/CI-AVAILABILITY/));await page.screenshot({path:out+'/16-availability-review.png',fullPage:true});
 console.log('PASS operations schedule and delivery SLA approval, actual persisted history, closure and exact terms.');
 await page.getByRole('tab',{name:'Featured and deals',exact:true}).click();await visible(page.getByLabel('Featured product',{exact:true}));
 await page.getByLabel('Search Featured product').fill('CI-LOCKED-50');await page.getByLabel('Featured product',{exact:true}).locator('option').filter({hasText:'CI Listed cement 50 kg · CI-LOCKED-50'}).waitFor({state:'attached'});
 await page.getByLabel('Featured product',{exact:true}).selectOption({label:'CI Listed cement 50 kg · CI-LOCKED-50'});await page.getByLabel('Display order').fill('7');await action('Save featured draft');await notice('Featured placement saved.');
 await visible(page.getByRole('heading',{name:'CI Listed cement 50 kg · CI-LOCKED-50',exact:true}));await action('Activate featured');await action('Confirm merchandising change');await notice('Featured placement updated.');
 await reloadAndOpen('Featured and deals');await visible(page.getByRole('button',{name:'Disable featured'}));
 const featuredUrl='http://127.0.0.1:4174/api/v2/admin/home/featured',opsHeaders={Authorization:'Bearer category-fixture-operations'};
 const featuredRow=(await (await page.request.get(featuredUrl,{headers:opsHeaders})).json()).data.items.find(x=>x.displayOrder===7);
 const startsAt=new Date(Date.now()+86400000+12345).toISOString(),endsAt=new Date(Date.now()+172800000+23456).toISOString();
 const scheduled=await page.request.patch(featuredUrl+'/'+featuredRow.id,{headers:opsHeaders,data:{expectedUpdatedAt:featuredRow.updatedAt,startsAt,endsAt}});assert.equal(scheduled.status(),200,await scheduled.text());
 await action('Reload merchandising');await page.getByRole('button',{name:'Edit featured',exact:true}).click();await page.getByLabel('Display order').fill('8');
 const [reordered]=await Promise.all([page.waitForResponse(r=>r.request().method()==='PATCH'&&r.url().endsWith('/featured/'+featuredRow.id)),action('Save featured changes')]);
 assert.equal(reordered.status(),200,await reordered.text());assert.deepEqual(Object.keys(reordered.request().postDataJSON()).sort(),['displayOrder','expectedUpdatedAt']);const changed=(await reordered.json()).data;assert.equal(changed.startsAt,startsAt);assert.equal(changed.endsAt,endsAt);await notice('Featured placement saved.');
 await action('Disable featured');await action('Confirm merchandising change');await notice('Featured placement updated.');
 await page.getByLabel('Merchandising type').selectOption('deals');await page.getByLabel('Search Deal offer').fill('CI-AVAILABILITY');const dealSelect=page.getByLabel('Deal offer',{exact:true}),dealOption=dealSelect.locator('option').filter({hasText:'CI-AVAILABILITY'});await dealOption.waitFor({state:'attached'});await dealSelect.selectOption({value:await dealOption.getAttribute('value')});
 const tomorrow=new Date(Date.now()+330*60000+86400000).toISOString().slice(0,10);
 await page.getByLabel('Start (IST)').fill(tomorrow+'T09:00');await page.getByLabel('End (IST)').fill(tomorrow+'T18:00');await page.getByLabel('Deal price').fill('300');await page.getByLabel('Maximum per order').fill('2');await action('Create deal draft');await notice('Deal draft created.');
 await action('Approve deal');await action('Confirm merchandising change');await notice('Deal reviewed.');await action('Revoke deal');await action('Confirm merchandising change');await notice('Deal reviewed.');
 await page.screenshot({path:out+'/18-merchandising.png',fullPage:true});console.log('PASS featured placement and exact-offer deal lifecycle.');
 await page.getByRole('tab',{name:'Best selling',exact:true}).click();await visible(page.getByText('No saved delivery addresses for this administrator.',{exact:false}));
 await page.getByRole('tab',{name:'Return policies',exact:true}).click();await page.getByLabel('Policy title').fill('CI Platform policy');
 await page.getByLabel('Returns allowed').check();await page.getByLabel('Return window days').fill('7');await page.getByLabel('Conditions').fill('Unopened material');await page.getByLabel('Exclusions').fill('Custom mixed material');await page.getByLabel('Support instructions').fill('Contact support with order ID');await action('Create policy draft');await notice('Return policy draft created.');
 await visible(page.getByText('Needs another reviewer',{exact:true}));assert.equal(await page.getByRole('button',{name:'Approve policy',exact:true}).count(),0);assert.equal(await page.getByRole('button',{name:'Reject policy',exact:true}).count(),0);
 await page.goto(url+'?role=reviewer&panel=delivery');await page.getByRole('tab',{name:'Return policies',exact:true}).click();await visible(page.getByText('CI Platform policy',{exact:true}));
 await action('Approve policy');await action('Confirm policy review');await notice('Return policy reviewed.');
 await page.reload();await page.getByRole('tab',{name:'Return policies',exact:true}).click();await visible(page.getByRole('button',{name:'Revoke policy'}));await action('Revoke policy');await action('Confirm policy review');await notice('Return policy reviewed.');
 // A04: load a second real API page, review a new draft, and prove the
 // post-write refresh requests page zero and removes previously appended rows.
 await visible(page.getByRole('button',{name:'Load more policies',exact:true}));
 const [olderPage]=await Promise.all([page.waitForResponse(r=>r.request().method()==='GET'&&new URL(r.url()).pathname.endsWith('/admin/return-policies')&&new URL(r.url()).searchParams.get('page')==='1'),action('Load more policies')]);
 assert.equal(olderPage.status(),200,await olderPage.text());
 const older=(await olderPage.json()).data.items[0];assert(older);
 await visible(page.getByRole('heading',{name:older.title,exact:true}));
 await page.getByLabel('Policy title').fill('CI paging reset draft');
 await page.getByLabel('Conditions').fill('Unused return terms for a pagination regression');
 await page.getByLabel('Exclusions').fill('No real order is affected');
 await page.getByLabel('Support instructions').fill('Contact isolated support');
 const [reset]=await Promise.all([page.waitForResponse(r=>r.request().method()==='GET'&&new URL(r.url()).pathname.endsWith('/admin/return-policies')&&new URL(r.url()).searchParams.get('page')==='0'),action('Create policy draft')]);
 assert.equal(reset.status(),200,await reset.text());
 await notice('Return policy draft created.');
 await visible(page.getByRole('heading',{name:'CI paging reset draft',exact:true}));
 await page.getByRole('heading',{name:older.title,exact:true}).waitFor({state:'detached'});
 await visible(page.getByRole('button',{name:'Load more policies',exact:true}));
 console.log('PASS A04: real page-one append followed by mutation resets queue to page zero.');
 await page.screenshot({path:out+'/19-return-policy.png',fullPage:true});console.log('PASS independent return policy review, persisted version and revocation; best selling clean empty address state.');
 }
 // U06: exercise the actual catalog form at narrow width and 200% root text.
 await page.setViewportSize({width:320,height:760});
 await page.goto(url);
 await visible(page.getByRole('tab',{name:'1 · Categories',exact:true}));
 await page.evaluate(()=>{document.documentElement.style.fontSize='200%';});
 const tabs=page.getByRole('tab',{name:'1 · Categories',exact:true});
 const bounds=await tabs.boundingBox();assert(bounds&&bounds.height>=44,'Category tab must remain a usable target');
 await action(legacy?'+ Add category':'New category');
 const nameField=page.getByLabel('Name',{exact:true});
 await visible(nameField);await nameField.fill('Accessibility fixture');
 const box=await nameField.boundingBox();assert(box&&box.height>=44,'Name field touch target');
 assert(box.x>=0&&box.x+box.width<=320,'Name input must fit viewport: '+JSON.stringify(box));
 assert.equal(await nameField.inputValue(),'Accessibility fixture');
 await page.screenshot({path:out+'/20-narrow-large-text.png',fullPage:true});
 console.log('PASS U06 Admin narrow viewport, enlarged text and editable category controls.');
}catch(e){await page.screenshot({path:out+'/failure.png',fullPage:true}).catch(()=>{});throw e;}finally{await browser.close();}
