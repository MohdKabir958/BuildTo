'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const spec=require('../openapi.json');
const route=spec.paths['/api/v2/suppliers/{supplierId}/listings'].post;
const schema=route.requestBody.content['application/json'].schema;
// Dependency-free evaluator for the small OAS 3.0 schema subset used here.
// Unknown validation keywords fail rather than silently weakening coverage.
function accepts(s,v){
 if(s.$ref)return accepts(spec.components.schemas[s.$ref.split('/').pop()],v);
 const known=new Set(['type','format','description','default','nullable','oneOf','required','properties','additionalProperties','maxProperties','maxLength','pattern','minimum','maximum']);
 for(const k of Object.keys(s))assert(known.has(k),'Unsupported schema keyword: '+k);
 if(s.oneOf)return s.oneOf.filter(x=>accepts(x,v)).length===1;
 if(v===null)return s.nullable===true||(!s.type&&!s.pattern);
 if(s.type==='object'){
  if(typeof v!=='object'||Array.isArray(v))return false;
  if(s.maxProperties!==undefined&&Object.keys(v).length>s.maxProperties)return false;
  if((s.required||[]).some(k=>!Object.hasOwn(v,k)))return false;
  return Object.entries(v).every(([k,x])=>Object.hasOwn(s.properties||{},k)?accepts(s.properties[k],x):s.additionalProperties===false?false:typeof s.additionalProperties==='object'?accepts(s.additionalProperties,x):true);
 }
 if(s.type==='integer'&&!Number.isInteger(v))return false;
 if(s.type==='number'&&(typeof v!=='number'||!Number.isFinite(v)))return false;
 if(['string','boolean'].includes(s.type)&&typeof v!==s.type)return false;
 if(s.pattern&&!new RegExp(s.pattern).test(v))return false;
 if(s.maxLength!==undefined&&v.length>s.maxLength)return false;
 if(s.minimum!==undefined&&v<s.minimum)return false;
 if(s.maximum!==undefined&&v>s.maximum)return false;
 return true;
}
const id='11111111-1111-4111-8111-111111111111';
const common={unitCode:'BAG',unitPrice:'300.0000'};
const existing={...common,productId:id,sku:'CEMENT-53'};
const proposal={...common,productName:'Cement 53'};
test('listing create contract uses two exclusive closed OAS 3.0.3 shapes',()=>{
 assert.equal(spec.openapi,'3.0.3');
 assert.equal(schema.$ref,'#/components/schemas/ListingCreate');
 const branches=spec.components.schemas.ListingCreate.oneOf;
 assert.equal(branches.length,2);
 for(const branch of branches)assert.equal(spec.components.schemas[branch.$ref.split('/').pop()].additionalProperties,false);
 for(const value of [existing,proposal,{...existing,categoryId:null},{...proposal,categoryId:id,sku:' CEMENT ',description:' A material ',specification:{grade:'53',mass:50,waterproof:false},imageUrl:'/api/v2/catalog/images/'+id,maxOrderQty:null,mrpPaise:null},{...proposal,mrpPaise:'9223372036854775807',unitPrice:'0.0001'}]){
  assert(accepts(schema,value),JSON.stringify(value));
  assert.equal(branches.filter(b=>accepts(b,value)).length,1);
 }
});
test('listing create contract rejects mixed identity, master edits and invalid exact fields',()=>{
 const invalid=[{...existing,productName:'Another'},{...existing,description:'Overwrite'},{...existing,specification:{}},{...existing,sku:undefined},{...common},{...proposal,productName:'   '},{...proposal,categoryId:'bad'},{...proposal,sku:'lowercase'},{...proposal,description:''},{...proposal,description:'x'.repeat(3001)},{...proposal,specification:{nested:{value:1}}},{...proposal,specification:{a:null}},{...proposal,specification:{a:'x'.repeat(241)}},{...proposal,specification:Object.fromEntries(Array.from({length:25},(_,i)=>['a'+i,i]))},{...proposal,expectedVersion:0},{...proposal,imageUrl:'https://example.com/photo'},{...proposal,imageUrl:'/api/v2/catalog/images/'+id+'?q=1'},{...proposal,imageUrl:null},{...proposal,mrpPaise:'9223372036854775808'},{...proposal,mrpPaise:'01'},{...proposal,taxRateBps:10001},{...proposal,taxInclusive:'true'},{...proposal,packSize:'0'},{...proposal,minOrderQty:'1.0001'},{...proposal,stepQty:1},...['0','0.0000','01','1e2','1.00001','100000000000000',1].map(unitPrice=>({...proposal,unitPrice}))];
 for(const value of invalid)assert(!accepts(schema,value),JSON.stringify(value));
});
test('documented shapes agree with runtime parser on representative bodies',()=>{
 const {listingFields}=require('../dist/catalog-validation.js');
 for(const value of [existing,proposal,{...existing,categoryId:null},{...proposal,categoryId:id,description:'Material',specification:{grade:'53',mass:50,waterproof:false},imageUrl:'/api/v2/catalog/images/'+id,mrpPaise:null}]){
  assert(accepts(schema,value));assert.doesNotThrow(()=>listingFields(value));
 }
 for(const value of [{...existing,productName:'Other'},{...existing,description:'Other'},{...existing,specification:{}},{...proposal,specification:{a:[]}},{...proposal,unitPrice:'0'},{...proposal,unitPrice:'01'},{...proposal,imageUrl:'https://example.com/photo'}]){
  assert(!accepts(schema,value));assert.throws(()=>listingFields(value));
 }
 // Category-dependent keys and cross-field quantities are runtime-only checks.
 assert.throws(()=>listingFields({...proposal,specification:{'bad-key':1}}));
 assert.throws(()=>listingFields({...proposal,minOrderQty:'2',maxOrderQty:'1'}));
});
