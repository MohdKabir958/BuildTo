#!/usr/bin/env node
// Verifies the generated V2.1 client without affecting the old @prisma/client.
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const require=createRequire(import.meta.url);
const root=fileURLToPath(new URL('../../',import.meta.url));
const generated=require(root+'generated/buildto-v21');
const schema=readFileSync(root+'prisma/v21/schema.prisma','utf8');
const datamodel=generated.Prisma.dmmf.datamodel;
const models=datamodel.models.map(x=>x.name);
const declaredModels=[...schema.matchAll(/^model\s+(\w+)\s*\{/gm)].map(x=>x[1]);
const declaredEnums=[...schema.matchAll(/^enum\s+(\w+)\s*\{/gm)].map(x=>x[1]);
assert.equal(declaredModels.length,86,'Reviewed schema must have exactly 86 models');
assert.deepEqual([...models].sort(),declaredModels.sort(),'Generated model names must exactly match the reviewed schema');
if(models.length!==86||!models.includes('SupplierOrder')||!models.includes('CatalogImage')||!models.includes('OutboxEvent')||!models.includes('ProductFamily')||!models.includes('CategoryAllowedUnit')||!models.includes('CategoryAttributeDefinition')||!models.includes('ProductGalleryImage')||!models.includes('SupplierOperatingSchedule')||!models.includes('SupplierOfferDeliverySla')||!models.includes('ProductSourcingRequest')||!models.includes('ProductSourcingHistory')||!models.includes('HomeFeaturedPlacement')||!models.includes('ListingDailyDeal')||!models.includes('ReturnPolicyVersion')||!models.includes('CheckoutDeliveryConfirmation')||!models.includes('RefundProviderReference'))
  throw new Error('V2.1 generated Prisma client model contract mismatch.');
const enums=datamodel.enums.map(x=>x.name);
assert.equal(declaredEnums.length,35,'Reviewed schema must have exactly 35 enums');
assert.deepEqual([...enums].sort(),declaredEnums.sort(),'Generated enum names must exactly match the reviewed schema');
const history=datamodel.models.find(x=>x.name==='RefundProviderReference');
for(const field of ['providerRef','refundId','supersedesRef','reviewerId','reviewNote','createdAt','refund','supersedes','successor'])
 assert(history?.fields.some(x=>x.name===field),'Missing refund reference history field: '+field);
assert(history.fields.some(x=>x.name==='providerRef'&&x.isId),'Provider reference primary key required');
assert(history.fields.some(x=>x.name==='supersedesRef'&&x.isUnique),'Unique predecessor reference required');
console.log('PASS: isolated generated V2.1 client exposes exactly 86 reviewed models and 35 enums, including immutable refund reference history.');
