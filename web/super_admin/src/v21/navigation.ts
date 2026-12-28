import {
  ClipboardCheck, FileClock, LayoutDashboard, Landmark,
  MapPin, Package, Settings, ShoppingCart, Store, UsersRound,
} from 'lucide-react';
import type {LucideIcon} from 'lucide-react';

export type SectionId =
  | 'overview' | 'suppliers' | 'catalog' | 'delivery' | 'orders'
  | 'support' | 'finance' | 'team' | 'audit' | 'settings';

export type Section = {
  id:SectionId;
  label:string;
  caption:string;
  group:'Marketplace'|'Operations'|'Administration';
  icon:LucideIcon;
};

export const SECTIONS:readonly Section[]=[
  {id:'overview',label:'Overview',caption:'Live operational summary',group:'Marketplace',icon:LayoutDashboard},
  {id:'suppliers',label:'Suppliers',caption:'Applications, documents and approval',group:'Marketplace',icon:Store},
  {id:'catalog',label:'Catalog',caption:'Construction materials and listings',group:'Marketplace',icon:Package},
  {id:'delivery',label:'Delivery areas',caption:'Cities, PIN codes and seller coverage',group:'Marketplace',icon:MapPin},
  {id:'orders',label:'Orders',caption:'Marketplace order and shipment oversight',group:'Operations',icon:ShoppingCart},
  {id:'support',label:'Customer care',caption:'Support, returns and review moderation',group:'Operations',icon:ClipboardCheck},
  {id:'finance',label:'Finance',caption:'Evidence-based reconciliation',group:'Operations',icon:Landmark},
  {id:'team',label:'Team & access',caption:'Manage administrator membership',group:'Administration',icon:UsersRound},
  {id:'settings',label:'Settings',caption:'Commission, COD, support number, accept time',group:'Administration',icon:Settings},
  {id:'audit',label:'Audit trail',caption:'Read-only review of access and changes',group:'Administration',icon:FileClock},
] as const;
