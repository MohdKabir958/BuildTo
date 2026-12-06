import {chromium} from 'playwright';
import assert from 'node:assert/strict';
import {mkdir} from 'node:fs/promises';
const out='category-browser-evidence';await mkdir(out,{recursive:true});
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:1440,height:1100}});
const url='http://127.0.0.1:4173/scripts/category-browser/index.html';
async function visible(locator){await locator.waitFor({state:'visible',timeout:15000});}
async function action(name){await page.getByRole('button',{name,exact:true}).click();}
async function notice(message){await visible(page.getByRole('status').filter({hasText:message}));}
async function select(name){await page.getByRole('button',{name:new RegExp('^'+name+' ')}).click();await visible(page.getByRole('button',{name:'Save category',exact:true}));}
async function create(name,slug,parent=''){
 await action('New category');await page.getByLabel('Name',{exact:true}).fill(name);await page.getByLabel('Slug',{exact:true}).fill(slug);
 if(parent)await page.getByLabel('Parent category').selectOption({label:parent});
 await action('Create category');await visible(page.getByRole('button',{name:'Activate',exact:true}));
 await action('Activate');await action('Confirm');await notice('Category status updated.');
}
try{
 await page.goto(url);await visible(page.getByRole('button',{name:'New category',exact:true}));
 await create('CI Concrete Materials','ci-concrete-materials');
 await create('CI Cement Bags','ci-cement-bags','CI Concrete Materials (ci-concrete-materials)');
 await page.getByLabel('Popular order (optional)').fill('3');await page.getByLabel('Display order').fill('7');await action('Save category');await notice('Category saved.');
 await page.getByRole('checkbox',{name:/Bag \(BAG\)/i}).check();await action('Save selling units');await notice('Selling units saved.');
 await page.getByLabel('Specification key').fill('strength');await page.getByLabel('Specification label').fill('Strength');await page.getByLabel('Value type').selectOption('DECIMAL');await page.getByLabel('Unit label').fill('MPa');await page.getByLabel('Required',{exact:true}).check();await action('Save specification');await notice('Specification saved.');
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aW4sAAAAASUVORK5CYII=','base64');
 await page.getByLabel('Choose image').setInputFiles({name:'cover.png',mimeType:'image/png',buffer:png});await action('Upload image');await notice('Category image saved.');
 await page.screenshot({path:out+'/01-saved-category.png',fullPage:true});
 await page.reload();await visible(page.getByRole('button',{name:'New category',exact:true}));await select('CI Cement Bags');
 assert.equal(await page.getByLabel('Popular order (optional)').inputValue(),'3');assert.equal(await page.getByLabel('Display order').inputValue(),'7');
 assert(await page.getByRole('checkbox',{name:/Bag \(BAG\)/i}).isChecked());await visible(page.getByText('strength · DECIMAL · MPa · Active · Required',{exact:true}));await visible(page.getByAltText('CI Cement Bags category cover'));
 await page.screenshot({path:out+'/02-reloaded-category.png',fullPage:true});console.log('PASS actual Admin category create, activate, child parent, popular/display order, unit, specification, image, reload.');
 await action('New category');await page.getByLabel('Name',{exact:true}).fill('CI Concrete Materials');await page.getByLabel('Slug',{exact:true}).fill('ci-duplicate-root');await action('Create category');await visible(page.getByRole('alert').filter({hasText:'already exists'}));await page.screenshot({path:out+'/03-duplicate-validation.png',fullPage:true});console.log('PASS duplicate root validation shown.');
 await page.goto(url+'?role=finance');await visible(page.getByRole('alert').filter({hasText:'catalog approval permission'}));assert.equal(await page.getByRole('button',{name:'New category',exact:true}).count(),0);
 await page.screenshot({path:out+'/04-denied-finance.png',fullPage:true});console.log('PASS finance role denied by actual API.');
}catch(e){await page.screenshot({path:out+'/failure.png',fullPage:true}).catch(()=>{});throw e;}finally{await browser.close();}
