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

/** Invisible format characters (zero-width space/joiners, word joiner,
 * soft hyphen, Mongolian vowel separator). They are not whitespace in
 * JS or Postgres, so 'UTR\u200B123' used to be a different identity
 * from 'UTR123' on both sides. Identity comparisons strip them. */
export const SQL_FORMAT_CHARS_PATTERN=
 '[\u00AD\u180E\u200B-\u200D\u2060\uFEFF]+';
const FORMAT_CHARS=/[\u00AD\u180E\u200B-\u200D\u2060\uFEFF]+/g;

/** Trim and collapse every whitespace run (NBSP included) to one space. */
export const collapseWhitespace=(value:string)=>
 value.trim().replace(/\s+/g,' ');

/** One identity normalization for JS, mirrored in SQL as
 * regexp_replace(regexp_replace(regexp_replace(normalize(x,NFKC),
 *   SQL_WHITESPACE_RUN_PATTERN,' ','g'),
 *   SQL_FORMAT_CHARS_PATTERN,'','g'), SQL_WHITESPACE_RUN_PATTERN,' ','g')
 * then btrim. NFKC folds fullwidth letters/digits and NBSP variants to
 * ASCII (a fullwidth bank reference is the same reference); format
 * characters are stripped; whitespace runs collapse. Every identity
 * comparison (bank reference, beneficiary name, category name) must use
 * this on the JS side and the mirrored expression on the SQL side, or
 * a Unicode variant evades the duplicate/match check. In Postgres the
 * normalize() form is a bare keyword: normalize(x,NFKC) is valid,
 * normalize(x,'NFKC') is a runtime syntax error. */
export const normalizeIdentityText=(value:string)=>
 // Collapse first: U+FEFF is both a format char and JS whitespace, and
 // historical rows normalized it to a space; stripping first would
 // join the words and let a FEFF variant evade those rows.
 collapseWhitespace(collapseWhitespace(value.normalize('NFKC'))
  .replace(FORMAT_CHARS,''));
