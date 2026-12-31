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
  help:string;
  group:'Marketplace'|'Operations'|'Administration';
  icon:LucideIcon;
};

export const SECTIONS:readonly Section[]=[
  {id:'overview',label:'Overview',caption:'Live operational summary',help:'Poore marketplace ka haal ek nazar me — order, supplier aur paisa. Yahan sirf dekho, badlav dusre page se hota hai.',group:'Marketplace',icon:LayoutDashboard},
  {id:'suppliers',label:'Suppliers',caption:'Applications, documents and approval',help:'Supplier ki application, documents aur approval yahan hota hai. Approve kiye bina supplier bech nahi sakta.',group:'Marketplace',icon:Store},
  {id:'catalog',label:'Catalog',caption:'Construction materials and listings',help:'Master catalog yahan banta hai — category, brand, product aur photo. Supplier sirf published product switch-on karta hai.',group:'Marketplace',icon:Package},
  {id:'delivery',label:'Delivery areas',caption:'Cities, PIN codes and seller coverage',help:'Kis city aur PIN code me delivery hogi, ye yahan set hota hai. Area band matlab wahan order nahi jayega.',group:'Marketplace',icon:MapPin},
  {id:'orders',label:'Orders',caption:'Marketplace order and shipment oversight',help:'Saare order aur unki delivery ki haalat yahan dikhti hai. Atka order yahin se pakdo.',group:'Operations',icon:ShoppingCart},
  {id:'support',label:'Customer care',caption:'Support, returns and review moderation',help:'Customer ki shikayat, return aur review ki jaanch yahan hoti hai.',group:'Operations',icon:ClipboardCheck},
  {id:'finance',label:'Finance',caption:'Evidence-based reconciliation',help:'Paisa ka hisaab — supplier ko kitna dena hai, saboot ke saath yahan milta hai.',group:'Operations',icon:Landmark},
  {id:'team',label:'Team & access',caption:'Manage administrator membership',help:'Kaun admin hai aur kisko kya permission hai, ye yahan badla jata hai. Dhyaan se badlo.',group:'Administration',icon:UsersRound},
  {id:'settings',label:'Settings',caption:'Commission, COD, support number, accept time',help:'Commission, COD, support number aur supplier accept time — bina code badle yahan se set hota hai.',group:'Administration',icon:Settings},
  {id:'audit',label:'Audit trail',caption:'Read-only review of access and changes',help:'Kisne kab kya badla, uska record. Ye sirf padhne ke liye hai, yahan kuch badla nahi ja sakta.',group:'Administration',icon:FileClock},
] as const;
