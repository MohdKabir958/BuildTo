import React from 'react';
import {createRoot} from 'react-dom/client';
import '../../src/index.css';
import {CatalogAdminPanel} from '../../src/v21/features/catalog/CatalogAdminPanel';
import {DeliveryAdminPanel} from '../../src/v21/features/delivery/DeliveryAdminPanel';
import {V21ApiProvider} from '../../src/v21/lib/ApiProvider';
import {V21ApiClient} from '../../src/v21/lib/apiClient';
// Only served on loopback by the CI browser job. No production auth change.
if(location.hostname!=='127.0.0.1'||location.port!=='4173')throw new Error('CI loopback only');
const params=new URLSearchParams(location.search),role=params.get('role')==='finance'?'finance':params.get('role')==='linked'?'linked':params.get('role')==='operations'?'operations':params.get('role')==='reviewer'?'reviewer':'catalog';
const client=new V21ApiClient('http://127.0.0.1:4174',async()=> 'category-fixture-'+role);
createRoot(document.getElementById('root')!).render(<V21ApiProvider client={client}><main className="v21-admin mx-auto max-w-7xl p-3 sm:p-6"><p className="mb-3 text-sm font-bold">Isolated test — {role.toUpperCase()} role</p>{params.get('panel')==='delivery'?<DeliveryAdminPanel/>:<CatalogAdminPanel/>}</main></V21ApiProvider>);
