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
