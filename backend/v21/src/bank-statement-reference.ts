import {Prisma} from '../../generated/buildto-v21';
import {normalizeIdentityText,SQL_FORMAT_CHARS_PATTERN,
 SQL_WHITESPACE_RUN_PATTERN} from './whitespace';

type Tx=Prisma.TransactionClient;

/** One bank-statement reference, one identity — across BOTH attestation
 * paths (settlement approval in finance-service and payout bank-debit
 * attestation in payout-bank-statement). A statement entry attested to a
 * settlement must never be re-attested to a payout (or vice versa), and
 * case/whitespace variants are the same reference everywhere: input
 * validation, the advisory lock, the history lookup and the stored audit
 * value all use this normalized form. Historical audit rows written before
 * normalization (mixed case, padded/collapsed-differently whitespace) are
 * matched by normalizing the stored value in the lookup, so they cannot
 * evade the duplicate check. There is no bankStatementReference entity
 * column anywhere (swept schema + src): the audit afterState is the only
 * stored copy, for both actions below. */
export const BANK_STATEMENT_ACTIONS=[
 'SETTLEMENT_RECONCILIATION_ATTESTED',
 'PAYOUT_BANK_STATEMENT_HUMAN_ATTESTED',
] as const;

/** The one whitespace/case normalization every sibling uses. JS trim()
 * removes tabs/newlines as well as spaces; the SQL history lookup below
 * must collapse whitespace BEFORE btrim for the same reason (Postgres
 * btrim/trim remove spaces only, so a historical value padded with a
 * tab/newline/NBSP would otherwise evade the duplicate check; Postgres
 * regexp \\s is ASCII-only, so the shared Unicode pattern is bound). */
const normalizeLoose=(value:string)=>
 normalizeIdentityText(value).toUpperCase();

/** Normalize + validate a caller-supplied reference. Returns null when the
 * input is not a usable reference (callers throw their own error code). */
export function normalizeBankStatementReference(value:unknown):string|null{
 if(typeof value!=='string')return null;
 const normalized=normalizeLoose(value);
 return /^[A-Z0-9][A-Z0-9_./: -]{11,119}$/.test(normalized)?normalized:null;
}

/** True when a stored (possibly historical, unnormalized) value is the
 * same reference as the normalized one. */
export function bankStatementReferenceMatches(
 stored:unknown,normalized:string):boolean{
 return typeof stored==='string'&&normalizeLoose(stored)===normalized;
}

export const BANK_STATEMENT_LOCK_SEED=73103;
export const bankStatementReferenceLockKey=(normalized:string)=>
 'bank-statement:'+normalized;

/** Serialize every attestation of this reference, whichever path, for the
 * rest of the transaction. Callers must run the history lookup after this
 * lock so concurrent cross-path attestations cannot both pass. */
export async function lockBankStatementReference(
 tx:Tx,normalized:string):Promise<void>{
 await tx.$queryRaw(Prisma.sql`
  SELECT pg_advisory_xact_lock(
   hashtextextended(${bankStatementReferenceLockKey(normalized)},
    ${Prisma.raw(String(BANK_STATEMENT_LOCK_SEED))})) IS NULL AS locked`);
}

export type BankStatementAttestation={
 id:string;entityType:string;entityId:string;action:string;
 storedReference:string|null;
};

/** Every prior attestation of this reference on either path, including
 * historical rows whose stored value was never normalized. The SQL
 * collapses every whitespace run (tabs/newlines included) to one space
 * first and only then btrims: btrim alone removes spaces only, so
 * tab/newline-padded historical values used to evade this lookup. */
export async function findBankStatementAttestations(
 tx:Tx,normalized:string):Promise<BankStatementAttestation[]>{
 return tx.$queryRaw<BankStatementAttestation[]>(Prisma.sql`
  SELECT id::text AS id,"entityType","entityId",action,
   "afterState"->>'bankStatementReference' AS "storedReference"
  FROM "AuditEvent"
  WHERE action IN (${Prisma.join([...BANK_STATEMENT_ACTIONS])})
   AND "afterState"->>'bankStatementReference' IS NOT NULL
   AND upper(btrim(regexp_replace(regexp_replace(regexp_replace(
    normalize("afterState"->>'bankStatementReference','NFKC'),
    ${SQL_WHITESPACE_RUN_PATTERN},' ','g'),
    ${SQL_FORMAT_CHARS_PATTERN},'','g'),
    ${SQL_WHITESPACE_RUN_PATTERN},' ','g')))
    =${normalized}
  ORDER BY "createdAt",id`);
}
