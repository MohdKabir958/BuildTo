/** Deep links stored on notifications are internal app paths only.
 * Length-capped and allowlisted by prefix so a crafted payload can never
 * turn an inbox notice into an external/open-redirect or oversized row. */
export const MAX_DEEP_LINK_LENGTH=200;
const ALLOWED_PREFIXES=[
 '/admin/','/supplier/','/supplier-applications/','/orders/','/checkouts/',
 '/support/','/product-suggestions/','/rfqs/','/catalog/','/me/',
] as const;
export function isValidDeepLink(value:unknown):value is string{
 return typeof value==='string'&&value.length>0&&
  value.length<=MAX_DEEP_LINK_LENGTH&&
  ALLOWED_PREFIXES.some(p=>value.startsWith(p))&&
  !value.includes('://')&&!value.startsWith('//')&&
  !/[\x00-\x1f\x7f\s\\]/.test(value)&&!value.includes('..');
}
export function assertDeepLink(value:unknown):string{
 if(!isValidDeepLink(value))throw new Error('INVALID_DEEP_LINK');
 return value;
}
