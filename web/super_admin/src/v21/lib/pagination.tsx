export type Page<T>={items:T[];nextCursor:string|null};

/** Backend default pagination is {items,nextCursor}; legacy bare arrays are
 * one exhausted page. Anything else is a contract break, not empty data. */
export function asPage<T>(data:unknown):Page<T>{
 if(Array.isArray(data))return{items:data as T[],nextCursor:null};
 if(data&&typeof data==='object'){
  const row=data as {items?:unknown;nextCursor?:unknown};
  if(Array.isArray(row.items)&&(row.nextCursor===null||row.nextCursor===undefined||typeof row.nextCursor==='string'))
   return{items:row.items as T[],nextCursor:typeof row.nextCursor==='string'?row.nextCursor:null};
 }
 throw new Error('Invalid paginated response');
}

/** Append a page: dedupe by id, and a repeated cursor ends paging. */
export function mergePage<T extends {id:string}>(old:T[],page:Page<T>,requestedCursor:string|null):Page<T>{
 const seen=new Set(old.map(x=>x.id));
 return{
  items:[...old,...page.items.filter(x=>!seen.has(x.id)&&seen.add(x.id))],
  nextCursor:page.nextCursor!==null&&page.nextCursor===requestedCursor?null:page.nextCursor,
 };
}

export const badgeLabel=(unread:number):string=>unread<=0?'':unread>99?'99+':String(unread);

/** Some admin endpoints return a bare array silently capped server-side
 * (no cursor). A full-cap page may hide more rows, so flag it instead of
 * presenting the cap as the whole list. Cursor pages pass through. */
export function cappedPage<T>(data:unknown,cap:number):Page<T>&{truncated:boolean}{
 const page=asPage<T>(data);
 return {...page,truncated:page.nextCursor!==null||(Array.isArray(data)&&data.length>=cap)};
}

/** Honest cap notice for lists that cannot page further in this UI.
 * `maybe` = bare-array cap hit, so more rows may (not certainly) exist. */
export function TruncationBanner({shown,label,maybe}:{shown:number;label:string;maybe?:boolean}){
 return <p role="status" className="mt-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-xs font-semibold text-amber-900">
  Showing the first {shown} {label}. {maybe?'More may exist beyond this list':'More exist'} — counts here are not totals.
 </p>;
}
