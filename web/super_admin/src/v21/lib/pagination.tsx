export type Page<T>={items:T[];nextCursor:string|null;hasMore:boolean;truncated:boolean};

/** Backend pagination is {items,nextCursor,hasMore,truncated} (Batch 8);
 * legacy bare arrays below the server cap are one exhausted page (at or
 * above the cap they are truncated and asPage throws; cappedPage is the
 * disclosure path), and older {items,nextCursor} pages still parse.
 * Missing nextCursor meta is a contract break, not end-of-list. Anything else is a contract break, not empty data.
 * hasMore/truncated, when present, must be booleans; a cursor or an
 * explicit flag means more rows exist even if the other signal is absent
 * (capped typeaheads report truncated:true with nextCursor:null). */
export const BARE_ARRAY_CAP=100;
export function asPage<T>(data:unknown,cap:number=BARE_ARRAY_CAP):Page<T>{
 if(Array.isArray(data)){
  // A bare array at/above the server cap may hide more rows; treating
  // it as exhausted would silently truncate. Callers that disclose
  // truncation use cappedPage instead.
  if(data.length>=cap)throw new Error('Truncated paginated response');
  return{items:data as T[],nextCursor:null,hasMore:false,truncated:false};
 }
 if(data&&typeof data==='object'){
  const row=data as {items?:unknown;nextCursor?:unknown;hasMore?:unknown;truncated?:unknown};
  const flag=(v:unknown):boolean|undefined|null=>
   v===undefined?undefined:typeof v==='boolean'?v:null;
  const hasMore=flag(row.hasMore),truncated=flag(row.truncated);
  if(Array.isArray(row.items)&&hasMore!==null&&truncated!==null&&
   'nextCursor' in row&&
   (row.nextCursor===null||
    (typeof row.nextCursor==='string'&&row.nextCursor.length>0))){
   const nextCursor=typeof row.nextCursor==='string'?row.nextCursor:null;
   const more=hasMore===true||truncated===true||nextCursor!==null;
   return{items:row.items as T[],nextCursor,hasMore:more,truncated:more};
  }
 }
 throw new Error('Invalid paginated response');
}

/** A repeated cursor is a contract break, not end-of-list. Callers that
 * merge inside a setState updater must run this check first, inside their
 * try block, so the failure surfaces as an error and the loaded rows and
 * cursor are retained instead of the list silently truncating. */
export function assertNotRepeatedCursor(nextCursor:string|null,requestedCursor:string|null):void{
 if(nextCursor!==null&&requestedCursor!==null&&nextCursor===requestedCursor)
  throw new Error('Repeated pagination cursor');
}

/** A-B-A guard: a nextCursor seen earlier in this paging sequence (not
 * just the immediately requested one) is a loop, not progress. Call
 * before any setState updater, inside the try, with the panel's seen
 * set (reset when the first page / filter changes). Records the
 * requested and next cursors so the first hop is covered too. */
export function assertFreshCursor(nextCursor:string|null,seen:Set<string>,requestedCursor:string|null):void{
 assertNotRepeatedCursor(nextCursor,requestedCursor);
 if(nextCursor!==null&&seen.has(nextCursor))
  throw new Error('Repeated pagination cursor');
 if(requestedCursor!==null)seen.add(requestedCursor);
 if(nextCursor!==null)seen.add(nextCursor);
}

/** Append a page: dedupe by id. A repeated cursor throws (see above);
 * truncated/hasMore with no cursor still reports more rows exist. */
export function mergePage<T extends {id:string}>(old:T[],rawPage:{items:T[];nextCursor:string|null;truncated?:boolean;hasMore?:boolean},requestedCursor:string|null):Page<T>{
 // Strict shape first: a bare array or a page missing nextCursor meta
 // is a contract break, never a silently complete list.
 if(Array.isArray(rawPage))throw new Error('Invalid paginated response');
 const page=asPage<T>(rawPage);
 assertNotRepeatedCursor(page.nextCursor,requestedCursor);
 const seen=new Set(old.map(x=>x.id));
 const more=page.nextCursor!==null||page.truncated===true||page.hasMore===true;
 return{
  items:[...old,...page.items.filter(x=>!seen.has(x.id)&&seen.add(x.id))],
  nextCursor:page.nextCursor,hasMore:more,truncated:more,
 };
}

export const badgeLabel=(unread:number):string=>unread<=0?'':unread>99?'99+':String(unread);

/** Lists that cannot page further in this UI: a paged response reports
 * truncation exactly (truncated/hasMore/cursor); a legacy bare array at
 * the server cap may hide more rows, flagged `maybe` instead of certain. */
export function cappedPage<T>(data:unknown,cap:number):Page<T>&{maybe:boolean}{
 if(Array.isArray(data)){
  const maybe=data.length>=cap;
  return {items:data as T[],nextCursor:null,hasMore:maybe,truncated:maybe,maybe};
 }
 return {...asPage<T>(data,cap),maybe:false};
}

/** Honest cap notice for lists that cannot page further in this UI.
 * `maybe` = bare-array cap hit, so more rows may (not certainly) exist. */
export function TruncationBanner({shown,label,maybe}:{shown:number;label:string;maybe?:boolean}){
 return <p role="status" className="mt-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-xs font-semibold text-amber-900">
  Showing the first {shown} {label}. {maybe?'More may exist beyond this list':'More exist'} — counts here are not totals.
 </p>;
}
