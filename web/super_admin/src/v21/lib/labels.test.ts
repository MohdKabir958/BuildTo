import {describe,expect,it} from 'vitest';
import {humanEnumLabel,roleLabel,ROLE_LABELS} from './labels';

describe('human role and enum labels',()=>{
 it('labels every admin role for display',()=>{
  expect(ROLE_LABELS).toEqual({OWNER:'Owner',OPERATIONS:'Operations',
   CATALOG:'Catalog',FINANCE:'Finance',SUPPORT:'Support',AUDITOR:'Auditor'});
  expect(roleLabel('OPERATIONS')).toBe('Operations');
 });
 it('labels prefixed audit actor roles, never raw',()=>{
  expect(roleLabel('ADMIN_OWNER')).toBe('Owner');
  expect(roleLabel('ADMIN_AUDITOR')).toBe('Auditor');
  expect(roleLabel('SUPPLIER_MANAGER')).toBe('Supplier manager');
  expect(roleLabel('CLERK_SIGNED_WEBHOOK')).toBe('Clerk signed webhook');
  expect(roleLabel('CUSTOMER')).toBe('Customer');
  expect(roleLabel('ADMIN_SOMETHING_NEW')).toBe('Admin something new');
 });
 it('humanises enum values but keeps acronyms',()=>{
  expect(humanEnumLabel('MANUAL_REVIEW')).toBe('Manual review');
  expect(humanEnumLabel('NOT_DISBURSED')).toBe('Not disbursed');
  expect(humanEnumLabel('AdminMembership')).toBe('Admin membership');
  expect(humanEnumLabel('codVerify')).toBe('COD verify');
  expect(humanEnumLabel('COD')).toBe('COD');
  expect(humanEnumLabel('finance')).toBe('Finance');
 });
});
