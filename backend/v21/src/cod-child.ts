/** Per-child COD view shared by customer child, supplier list, admin detail
 * and reject/cancel responses. Obligation = child total the COD selection
 * covered; due = still to collect (0 once cancelled/rejected: supplier must
 * not collect a dead child). Voided COD attempts (FAILED/CANCELLED) do not
 * count as a COD selection. */
export function codChildFields(child:{status:string;totalPaise:bigint;
 codRecordedPaise?:bigint;codVerifiedPaise?:bigint},
 payments:readonly {provider:string;paymentMethod:string;status:string}[]){
 const cod=payments.some(p=>p.provider==='MANUAL'&&p.paymentMethod==='COD'&&
  !['FAILED','CANCELLED'].includes(p.status));
 if(!cod)return {codObligationAmountPaise:null,codCollectionDuePaise:null,
  codStatus:'NOT_COD' as const};
 const dead=['CANCELLED','REJECTED'].includes(child.status);
 const recorded=child.codRecordedPaise??0n,verified=child.codVerifiedPaise??0n;
 const due=dead?0n:(child.totalPaise>recorded?child.totalPaise-recorded:0n);
 return {codObligationAmountPaise:child.totalPaise.toString(),
  codCollectionDuePaise:due.toString(),
  codStatus:dead?'VOID' as const:verified>=child.totalPaise&&child.totalPaise>0n
   ?'VERIFIED' as const:recorded>0n?'RECORDED_UNVERIFIED' as const:'DUE' as const};
}
