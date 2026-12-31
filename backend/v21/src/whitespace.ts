import {Prisma} from '../../generated/buildto-v21';

/** One whitespace definition for JS and Postgres.
 *
 * JS `\s` / trim() treat NBSP and the other Unicode spaces below as
 * whitespace; Postgres regexp `\s` matches only ASCII whitespace
 * ([ \t\n\r\f\v]). A historical value padded with NBSP therefore
 * normalized one way in JS and evaded the SQL duplicate lookup that
 * used '\\s+'. Every SQL whitespace collapse must use this pattern
 * (bound as a parameter, so the Unicode characters reach Postgres
 * verbatim) and every JS collapse must use collapseWhitespace, so the
 * two sides can never drift apart again. */
export const SQL_WHITESPACE_RUN_PATTERN=
 '[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029'+
 '\u202F\u205F\u3000\uFEFF]+';

/** Invisible format characters: the whole Unicode Cf category (soft
 * hyphen, Arabic/Syriac format marks, Mongolian vowel separator,
 * zero-width space/joiners, bidi marks/embeddings/isolates, word
 * joiner, U+2061-U+2064 invisible operators, deprecated format
 * controls, BOM, interlinear annotation anchors, tag characters),
 * plus invisible non-Cf siblings (combining grapheme joiner, Hangul
 * fillers, Khmer inherent vowels, braille blank, variation
 * selectors). Listing only ZWSP/ZWNJ/ZWJ/word-joiner/soft-hyphen let
 * 'UTR\u2061123' (function application) mint a second identity from
 * 'UTR123' on both sides. Identity comparisons strip them all.
 * JS regex and SQL pattern are built from this one range table so
 * they cannot drift; a unit test pins every range endpoint. */
const FORMAT_RANGES:readonly (readonly [number,number])[]=[
 [0x00AD,0x00AD],[0x034F,0x034F],[0x0600,0x0605],[0x061C,0x061C],
 [0x06DD,0x06DD],[0x070F,0x070F],[0x0890,0x0891],[0x08E2,0x08E2],
 [0x115F,0x1160],[0x17B4,0x17B5],[0x180E,0x180E],[0x200B,0x200F],
 [0x202A,0x202E],[0x2060,0x2064],[0x2066,0x206F],[0x2800,0x2800],
 [0x3164,0x3164],[0xFE00,0xFE0F],[0xFEFF,0xFEFF],[0xFFA0,0xFFA0],
 [0xFFF9,0xFFFB],[0x110BD,0x110BD],[0x110CD,0x110CD],
 [0x13430,0x1343F],[0x1BCA0,0x1BCA3],[0x1D173,0x1D17A],
 [0xE0001,0xE0001],[0xE0020,0xE007F],[0xE0100,0xE01EF],
];
const rangeText=(escape:(cp:number)=>string)=>FORMAT_RANGES.map(
 ([lo,hi])=>lo===hi?escape(lo):escape(lo)+'-'+escape(hi)).join('');
export const SQL_FORMAT_CHARS_PATTERN='['+rangeText(
 cp=>String.fromCodePoint(cp))+']+';
const FORMAT_CHARS=new RegExp('['+rangeText(
 cp=>'\\u{'+cp.toString(16)+'}')+']+','gu');

/** Trim and collapse every whitespace run (NBSP included) to one space. */
export const collapseWhitespace=(value:string)=>
 value.trim().replace(/\s+/g,' ');

/** One identity normalization for JS, mirrored in SQL by
 * sqlNormalizedIdentity below. NFKC folds fullwidth letters/digits
 * and NBSP variants to ASCII (a fullwidth bank reference is the same
 * reference); format characters are stripped; whitespace runs
 * collapse. Every identity comparison (bank reference, beneficiary
 * name, category name, product option label, spec choice) must use
 * this on the JS side and the mirrored expression on the SQL side,
 * or a Unicode variant evades the duplicate/match check. */
export const normalizeIdentityText=(value:string)=>
 // Collapse first: U+FEFF is both a format char and JS whitespace, and
 // historical rows normalized it to a space; stripping first would
 // join the words and let a FEFF variant evade those rows.
 collapseWhitespace(collapseWhitespace(value.normalize('NFKC'))
  .replace(FORMAT_CHARS,''));

/** SQL mirror of normalizeIdentityText, case-folded. In Postgres the
 * normalize() form is a bare keyword: normalize(x,NFKC) is valid,
 * normalize(x,'NFKC') is a runtime syntax error — mocked-tx unit
 * tests cannot catch that, so the real-DB parity test executes this
 * exact expression. Pass a column as Prisma.sql`name` or a bound
 * value as Prisma.sql`${value}`. */
export const sqlNormalizedIdentity=
 (value:Prisma.Sql,fold:'lower'|'upper'='lower')=>Prisma.sql`
  ${Prisma.raw(fold)}(btrim(regexp_replace(regexp_replace(regexp_replace(
   normalize(${value},NFKC),
   ${SQL_WHITESPACE_RUN_PATTERN},' ','g'),
   ${SQL_FORMAT_CHARS_PATTERN},'','g'),
   ${SQL_WHITESPACE_RUN_PATTERN},' ','g')))`;
