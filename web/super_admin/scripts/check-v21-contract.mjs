#!/usr/bin/env node
// CI-only OpenAPI contract gate. Does not contact or mutate a database.
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
import assert from 'node:assert/strict';
const api=JSON.parse(readFileSync(resolve('../../backend/v21/openapi.json'),'utf8'));
const present=api.paths??{};
const expected={
 '/health':['get'], '/ready':['get'], '/api/v2/system':['get'],
 '/api/v2/me':['get'], '/api/v2/admin/access':['get'],
 '/api/v2/admin/team':['get','post'],
 '/api/v2/admin/team/{userId}':['patch'],
 '/api/v2/admin/team/{userId}/revoke':['post'],
 '/api/v2/admin/overview':['get'],
 '/api/v2/admin/orders':['get'],
 '/api/v2/admin/orders/{orderId}':['get'],
 '/api/v2/admin/suppliers':['get'],
 '/api/v2/admin/suppliers/{supplierId}':['get'],
 '/api/v2/admin/suppliers/{supplierId}/review':['post'],
 '/api/v2/supplier-applications':['post'],
 '/api/v2/admin/catalog/categories':['get','post'],
 '/api/v2/admin/catalog/categories/{categoryId}':['get','patch'],
 '/api/v2/admin/catalog/categories/{categoryId}/units':['put'],
 '/api/v2/admin/catalog/categories/{categoryId}/specifications/{key}':['put'],
 '/api/v2/admin/catalog/categories/{categoryId}/image':['get','post'],
 '/api/v2/admin/catalog/brands':['get','post'],
 '/api/v2/admin/catalog/products':['get','post'],
 '/api/v2/admin/catalog/products/{productId}':['get','patch'],
 '/api/v2/admin/catalog/families':['get','post'],
 '/api/v2/admin/catalog/families/{familyId}':['patch'],
 '/api/v2/admin/catalog/products/{productId}/gallery':["get","put","post"],
 '/api/v2/admin/catalog/photos':["get"],
 '/api/v2/admin/catalog/photos/{imageId}/preview':["get"],
 '/api/v2/admin/catalog/photos/{imageId}/review':["post"],
 '/api/v2/admin/catalog/sourcing':["get"],
 '/api/v2/admin/catalog/sourcing/{id}':["get","patch"],
 '/api/v2/admin/catalog/sourcing/choices/{kind}':["get"],
 '/api/v2/admin/home/featured':["get","post"],
 '/api/v2/admin/home/featured/{id}':["patch"],
 '/api/v2/admin/home/deals':["get","post"],
 '/api/v2/admin/home/deals/{id}':["patch"],
 '/api/v2/admin/home/choices/{kind}':["get"],
 '/api/v2/admin/home/best-selling':["get"],
 '/api/v2/admin/home/best-selling/addresses':["get"],
 '/api/v2/admin/return-policies':["get","post"],
 '/api/v2/admin/return-policies/{id}':["patch"],
 '/api/v2/admin/return-policies/choices/{kind}':["get"],
 '/api/v2/admin/catalog/listings':['get'],
 '/api/v2/admin/catalog/listings/pending':['get'],
 '/api/v2/admin/catalog/listings/{listingId}/review':['post'],
 '/api/v2/admin/availability-review/{kind}':['get'],
 '/api/v2/admin/availability/{kind}/{id}':['patch'],
 '/api/v2/admin/delivery/cities':['get','post'],
 '/api/v2/admin/delivery/areas':['get','post'],
 '/api/v2/admin/promotions':['get','post'],
 '/api/v2/admin/support/cases':['get'],
 '/api/v2/admin/returns':['get'],
 '/api/v2/admin/reviews':['get'],
 '/api/v2/admin/finance/cod':['get'],
 '/api/v2/admin/finance/suppliers':['get'],
 '/api/v2/admin/finance/refund-candidates':['get'],
 '/api/v2/admin/finance/suppliers/{supplierId}/beneficiaries':['get','post'],
 '/api/v2/admin/finance/refunds':['get'],
 '/api/v2/admin/finance/payouts':['get'],
 '/api/v2/admin/audit':['get'],
};
for(const [route,methods] of Object.entries(expected)){
 for(const method of methods)assert.ok(present[route]?.[method],`Missing V2.1 ${method.toUpperCase()} ${route}`);
}
assert.ok(Object.keys(present).length>=119,'Unexpected V2.1 contract shrinkage');
console.log('PASS: BuildTo admin A00 current API/gap matrix remains accurate; no database touched.');
