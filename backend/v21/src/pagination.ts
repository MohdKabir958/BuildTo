import {ApiError} from './errors';
/** Default cursor pagination (Batch 7): every list returns {items,nextCursor}
 * by default. Legacy page=true is accepted as a no-op; cursor without
 * page=true is accepted. Any other page value is rejected. */
export function assertPageFlag(page:unknown){
 if(page!==undefined&&page!=='true')
  throw new ApiError(400,'INVALID_QUERY','Use page=true.');
}
export function parseLimit(limit:unknown,defaultLimit:number,max:number,label:string){
 if(limit===undefined)return defaultLimit;
 // Query strings only: '0','51','101','abc','1.5','-1','' all fail closed
 // instead of Number() coercions silently paging wrong.
 if((typeof limit!=='string'&&typeof limit!=='number')||!/^[0-9]+$/.test(String(limit)))
  throw new ApiError(400,'INVALID_LIMIT',label+' page size must be 1-'+max+'.');
 const n=Number(limit);
 if(!Number.isSafeInteger(n)||n<1||n>max)
  throw new ApiError(400,'INVALID_LIMIT',label+' page size must be 1-'+max+'.');
 return n;
}
/** Batch 8 bare-cap sweep: shared page-query parsing. Cursor is an opaque
 * row key (usually the last row id); each service anchor-checks it inside
 * its own authorized scope so a foreign cursor cannot skip/leak rows. */
export type PageQuery={page?:unknown;cursor?:unknown;limit?:unknown};
export function parsePageQuery(q:PageQuery|undefined,label:string,
 defaultLimit=50,max=100):{limit:number;cursor:string|undefined}{
 assertPageFlag(q?.page);
 const limit=parseLimit(q?.limit,defaultLimit,max,label);
 if(q?.cursor===undefined)return {limit,cursor:undefined};
 if(typeof q.cursor!=='string'||!q.cursor||q.cursor.length>200||
    /[\x00-\x1f\x7f]/.test(q.cursor))
  throw new ApiError(400,'INVALID_CURSOR','Invalid '+label+' cursor.');
 return {limit,cursor:q.cursor};
}
/** Keyset predicate for orderBy [{field:dir},{id:dir}] given the anchor row.
 * Returns a Prisma where fragment; field values may be Date/string/number. */
export function keysetWhere(field:string,dir:'asc'|'desc',
 anchor:{id:string}&Record<string,unknown>|null|undefined):Record<string,unknown>{
 if(!anchor)return {};
 const op=dir==='desc'?'lt':'gt';
 return {OR:[{[field]:{[op]:anchor[field]}},
  {[field]:anchor[field],id:{[op]:anchor.id}}]};
}
/** Shape a limit+1 fetch into the standard page. hasMore/truncated are the
 * explicit cap signal: a full page never silently pretends to be complete. */
export function pageResult<T,R>(rows:T[],limit:number,map:(row:T)=>R,
 idOf:(row:T)=>string=(row)=>(row as {id:string}).id){
 const page=rows.slice(0,limit),hasMore=rows.length>limit;
 return {items:page.map(map),
  nextCursor:hasMore&&page.length?idOf(page[page.length-1]):null,
  hasMore,truncated:hasMore};
}
/** Typeahead/choice lists: one page of `cap`, with a real nextCursor
 * (the last row's id) whenever more matches exist, so the picker can
 * page to completeness instead of hitting a disclosure-only dead end.
 * Callers anchor-check the cursor inside their own filtered scope and
 * apply the matching keyset predicate. */
export function cappedResult<T,R>(rows:T[],cap:number,map:(row:T)=>R,
 idOf:(row:T)=>string=(row)=>(row as {id:string}).id){
 const truncated=rows.length>cap,page=rows.slice(0,cap);
 return {items:page.map(map),
  nextCursor:truncated&&page.length?idOf(page[page.length-1]):null,
  hasMore:truncated,truncated};
}
/** Choice cursors are row ids (uuids); anything else fails closed. */
export function parseChoiceCursor(cursor:unknown):string|undefined{
 if(cursor===undefined)return undefined;
 if(typeof cursor!=='string'||
  !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
   .test(cursor))
  throw new ApiError(400,'INVALID_CURSOR','Invalid choice cursor.');
 return cursor;
}
/** Escape LIKE/ILIKE wildcards: user "%", "_" and "\" are literal
 * characters, never pattern operators matching the whole table. Prisma
 * `contains` becomes LIKE '%term%', so every search input goes through
 * this before it reaches a contains/ILIKE predicate. */
export function escapeLike(term:string):string{
 return term.replace(/[\\%_]/g,'\\$&');
}
export const containsLiteral=(term:string)=>
 ({contains:escapeLike(term),mode:'insensitive' as const});
