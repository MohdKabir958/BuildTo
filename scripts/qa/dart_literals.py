"""Hard-coded UI string literal ratchet for the Flutter apps/packages.

Counts English text a user can read that is written directly in Dart
instead of coming from the SplyzoStrings catalog (Hindi / Roman Hinglish /
simple English). The scanner is lexical, not regex-on-lines:

- comments are skipped properly (a `//` inside a string, e.g. a URL,
  cannot hide the rest of the line);
- string interpolation is understood: only the literal text outside
  ${...} / $name counts, so Text('${strings.orders}: $count') is clean
  while Text('Orders: $count') counts once;
- every string inside a UI argument expression counts, so ternary
  branches, ?? fallbacks, adjacent literals ('a' 'b'), '+' concatenation,
  list literals indexed/joined into UI, and nested strings inside
  interpolation are all seen. Index keys (row['subject']) and data lists
  (['a', 'b'].contains(key)) are not display text;
- a single lowercase/camelCase/ALL-CAPS word in a UI position counts
  (Text('orders'), label: 'name', Text('PENDING'),
  Text('OUT_FOR_DELIVERY')): if it is shown raw it is display text.
  The same word as a value/key outside UI stays data;
- Devanagari never hides English: 'Retry / फिर कोशिश करें' and the
  trilingual picker heading count outside the catalog (they belong in
  it as all-language constants); pure Hindi is localized;
- variables and constants are followed across files: label-field
  constructors (AmountRow(this.title) shown as AmountRow('Tax', ...)),
  display-parameter functions (ask(context, 'Required quantity', ...)
  whose body shows title/hint), and top-level/static constants used in
  UI count at their definition, in the defining file's root;
- computed String getters/methods under any name returning display
  literals count (String displayDate(...) => 'Choose date'), while
  slug/storage-key getters ('home.daily-deals') stay data;
- raw month/weekday names in any casing/position ('JAN' list, map
  values, switch returns, 'Mon-Fri' ranges, 'Jan,' punctuation),
  string lists/sets and map keys/values/entries rendered through
  .map/.expand/for-in/index/first/last/elementAt/join (literal,
  variable or alias chain, Text(e) / Text(e.key) / Text('$e') /
  Text.new tear-off), and DateFormat name patterns count in every
  spelling: adjacent or concatenated pattern literals, a pattern
  held in a variable/const/alias, MMM/MMMM, LLL/LLLL, E/EE/EEE/EEEE,
  eee/eeee (local weekday), ccc, QQQ, AM/PM 'a', flexible day
  period 'b'/'B', era 'G', zone names 'z'/'v'/'V'/'O', cyclic year
  'U', quoted literal words, and named skeletons (yMMMd, jm):
  calendar text belongs in the catalog (monthShort/weekdayName);
- map values under lowercase keys ({'vehicle': 'Vehicle class'}),
  record group headings (('Shop by category', items, null)), fallback
  arguments, default parameter values, UI assignments (note = '...'),
  validators and picker helpText count.

Roots scanned: customer app, vendor app, kraveo_ui and splyzo_ui
packages. The one excluded file is the catalog itself,
packages/splyzo_ui/lib/src/splyzo_language.dart: its literals ARE the
translations. Ceilings are exact: growth fails, slack fails (tighten in
the same change), and widening a ceiling versus the base guard file
fails. A root with no ceiling in the base file is a newly scanned root
(scanner widening); its ceiling must still equal the exact actual.
"""
from collections import Counter
from pathlib import Path
import re
import sys

# ---------------------------------------------------------------- lexer
# Token: (kind, value, start, end) kind in ident|string|number|punct.
# For strings, value is the literal text outside interpolation, with
# \x00 marking each interpolation hole.


def _scan_string(s, i):
    """Scan a Dart string starting at quote index i. Returns
    (text_with_holes, end, nested) where nested is a list of
    (text, start, end) string tokens inside interpolation."""
    n = len(s)
    raw = i > 0 and s[i - 1] == 'r' and \
        (i < 2 or not (s[i - 2].isalnum() or s[i - 2] == '_'))
    q = s[i] * 3 if s.startswith(s[i] * 3, i) else s[i]
    j = i + len(q)
    parts = []
    nested = []
    while j < n:
        if s.startswith(q, j):
            return ''.join(parts), j + len(q), nested
        c = s[j]
        if not raw and c == '\\' and j + 1 < n:
            esc = s[j + 1]
            parts.append({'n': '\n', 't': '\t', 'r': '\r'}.get(esc, esc))
            j += 2
            continue
        if not raw and c == '$' and j + 1 < n and \
                (s[j + 1] == '{' or s[j + 1].isalpha() or s[j + 1] == '_'):
            parts.append('\x00')
            if s[j + 1] == '{':
                depth = 1
                k = j + 2
                while k < n and depth:
                    if s.startswith('//', k):
                        e = s.find('\n', k)
                        k = n if e < 0 else e
                        continue
                    if s.startswith('/*', k):
                        k = _skip_block_comment(s, k)
                        continue
                    if s[k] in "'\"":
                        text, k2, inner = _scan_string(s, k)
                        nested.append((text, k, k2))
                        nested.extend(inner)
                        k = k2
                        continue
                    if s[k] == '{':
                        depth += 1
                    elif s[k] == '}':
                        depth -= 1
                    k += 1
                j = k
            else:
                k = j + 1
                while k < n and (s[k].isalnum() or s[k] == '_'):
                    k += 1
                j = k
            continue
        parts.append(c)
        j += 1
    return ''.join(parts), j, nested


def _skip_block_comment(s, i):
    depth = 1
    j = i + 2
    n = len(s)
    while j < n and depth:
        if s.startswith('/*', j):
            depth += 1
            j += 2
        elif s.startswith('*/', j):
            depth -= 1
            j += 2
        else:
            j += 1
    return j


_PUNCT = ['...', '??=', '?.', '??', '=>', '==', '!=', '>=', '<=', '&&',
          '||', '+=', '-=', '*=', '/=', '..', '++', '--', '<<', '>>',
          '~/', '?.[', '?..']


def tokenize(s):
    toks = []
    i, n = 0, len(s)
    while i < n:
        c = s[i]
        if c.isspace():
            i += 1
            continue
        if s.startswith('//', i):
            e = s.find('\n', i)
            i = n if e < 0 else e + 1
            continue
        if s.startswith('/*', i):
            i = _skip_block_comment(s, i)
            continue
        if c in "'\"" or (c == 'r' and i + 1 < n and s[i + 1] in "'\""):
            start = i
            qi = i + 1 if c == 'r' else i
            text, end, nested = _scan_string(s, qi)
            toks.append(('string', text, start, end))
            for t, a, b in nested:
                toks.append(('nested_string', t, a, b))
            i = end
            continue
        if c.isalpha() or c in '_$':
            j = i
            while j < n and (s[j].isalnum() or s[j] in '_$'):
                j += 1
            toks.append(('ident', s[i:j], i, j))
            i = j
            continue
        if c.isdigit():
            j = i
            while j < n and (s[j].isalnum() or s[j] in '._'):
                j += 1
            toks.append(('number', s[i:j], i, j))
            i = j
            continue
        matched = None
        for p in _PUNCT:
            if s.startswith(p, i):
                matched = p
                break
        if matched:
            toks.append(('punct', matched, i, i + len(matched)))
            i += len(matched)
        else:
            toks.append(('punct', c, i, i + 1))
            i += 1
    return toks


# ---------------------------------------------------------------- rules
UI_CALLS = {
    'Text', 'SelectableText', 'ActionButton', 'Section', 'EmptyState',
    'CustomerProblem', 'BuildToPrimaryButton', 'SplyzoPrimaryButton',
    'SplyzoEmptyState', 'SplyzoSectionTitle', 'SplyzoStatusChip',
    'BuildToStatusChip', 'notice', 'showToast', 'toast', 'confirm',
    'RequiredLabel', '_field', '_Field', '_ReviewValue',
}
SECOND_ARG_CALLS = {'notice'}
FROM_SECOND_ARG_CALLS = {'confirm'}
UI_NAMED = {
    'label', 'labelText', 'hintText', 'hint', 'tooltip', 'semanticsLabel',
    'title', 'subtitle', 'message', 'actionLabel', 'helperText', 'helper',
    'errorText', 'text', 'caption', 'heading', 'buttonText', 'emptyText',
    'placeholder', 'content', 'confirmLabel', 'cancelLabel', 'action',
    'empty', 'semanticLabel', 'whatsappMessage', 'helpText',
    'confirmText', 'cancelText', 'searchHint', 'barrierLabel',
    'semanticsHint', 'errorMessage', 'displayName', 'description',
    'validator',
}
UI_VARS = UI_NAMED | {'error', 'statusText', 'emptyMessage', 'note',
                      'notice', '_note', '_notice', '_error', '_message'}
UI_GETTERS = {'label', 'title', 'subtitle', 'message', 'hint', 'helper',
              'heading', 'caption', 'placeholder', 'emptyText'}
# Constructor fields that carry display text positionally. 'action' is
# a callback positionally (ActionButton(this.text, this.action)) and
# 'validator' a function; both still count as named arguments.
LABEL_FIELDS = (UI_NAMED - {'action', 'validator'}) | \
    {'name', 'displayName', 'section'}
UI_PARAM_NAMES = {'label', 'title', 'message', 'hint', 'helper',
                  'heading', 'caption', 'placeholder', 'subtitle',
                  'section', 'text'}
# Acronyms / brand names that read the same in Hindi, Hinglish and
# English. Keep this list tiny and explicit.
ALLOW_WORDS = {
    'Splyzo', 'splyzo', 'COD', 'GST', 'OTP', 'PDF', 'JPG', 'JPEG', 'PNG',
    'GPS', 'PIN', 'UPI', 'MRP', 'EMI', 'INR', 'WhatsApp', 'ID', 'GSTIN',
    'PAN', 'IST', 'kg', 'Google', 'Apple',
}
WORD = re.compile(r"[A-Za-z][A-Za-z'’]*")
# Calendar names are display text in every casing: 'JAN'/'jan' in a data
# position is a raw month, not a code (codes are checked by comparison,
# which the scanner already treats as data). Same for weekdays.
CALENDAR_WORDS = {
    'jan', 'january', 'feb', 'february', 'mar', 'march', 'apr', 'april',
    'may', 'jun', 'june', 'jul', 'july', 'aug', 'august', 'sep', 'sept',
    'september', 'oct', 'october', 'nov', 'november', 'dec', 'december',
    'mon', 'monday', 'tue', 'tues', 'tuesday', 'wed', 'wednesday',
    'thu', 'thur', 'thurs', 'thursday', 'fri', 'friday', 'sat',
    'saturday', 'sun', 'sunday',
}


def _words(text):
    return [w for w in WORD.findall(text.replace('\x00', ' '))
            if len(w) >= 2]


def wordy(text):
    """Display words in a data-ish context: capitalised/spaced phrases
    and hole-plus-word lines count; slugs, paths, codes and single
    lowercase/ALL-CAPS tokens stay data. Devanagari never hides
    English; pure Hindi carries no English words and is clean."""
    words = _words(text)
    if not words or all(w in ALLOW_WORDS for w in words):
        return False
    stripped = text.replace('\x00', ' ').strip()
    if stripped.rstrip('.').lower() in CALENDAR_WORDS:
        return True
    # Calendar ranges/lists with punctuation: 'Mon-Fri', 'Jan,',
    # 'Mon - Fri', 'Jan/Feb'. Every word must be a calendar name, so
    # ordinary hyphenated codes ('well-known') stay data.
    cal_words = [w.lower() for w in WORD.findall(stripped)]
    if cal_words and all(w in CALENDAR_WORDS for w in cal_words) and \
            re.fullmatch(r"[A-Za-z]+(?:\s*[-\u2013\u2014/,]\s*[A-Za-z]+)*\.?,?",
                         stripped):
        return True
    if '/' in stripped or '_' in stripped:
        return False
    if ' ' not in stripped and re.search(
            r'\.[a-z]{2,4}$|[a-z]\.[a-z]|\.$|^\.|[a-z]-', stripped):
        return False
    if ' ' in stripped or '\n' in stripped:
        return True
    if '\x00' in text:
        return True
    return bool(re.fullmatch(r'[A-Z][a-z]+', stripped))


def wordy_ui(text):
    """Literal already in a UI position: any non-allowlisted word
    counts, including a single lowercase or ALL-CAPS word."""
    words = _words(text)
    return bool(words) and not all(w in ALLOW_WORDS for w in words)


def date_pattern_renders_names(pattern):
    """True when a DateFormat pattern renders locale names outside
    the catalog: month/weekday/quarter names (MMM+, LLL+, E+, eee+
    local weekday, ccc+, QQQ+), AM/PM (a), flexible day period
    (b/B), era (G), zone names (z/v/V/O), cyclic year name (U), or
    a quoted literal word ('Jan' dd). Numeric patterns (dd/MM/yyyy,
    HH:mm, e/ee/cc local weekday numbers) are clean."""
    quoted = []
    rest = []
    i = 0
    while i < len(pattern):
        if pattern[i] == "'":
            if pattern.startswith("''", i):
                rest.append("'")
                i += 2
                continue
            j = pattern.find("'", i + 1)
            if j < 0:
                quoted.append(pattern[i + 1:])
                break
            quoted.append(pattern[i + 1:j])
            i = j + 1
        else:
            rest.append(pattern[i])
            i += 1
    if any(wordy(q) or len(_words(q)) > 1
           or q.strip().rstrip('.').lower() in CALENDAR_WORDS
           for q in quoted):
        return True
    return bool(re.search(r'M{3,}|L{3,}|E+|e{3,}|c{3,}|Q{3,}|[abGBzvVOU]',
                          ''.join(rest)))


def is_date_pattern_text(text):
    """A const/variable that plausibly holds a DateFormat pattern
    (pattern letters and separators only, quoted literals aside) and
    renders names. Plain words containing a pattern letter by chance
    ('Splyzo' has a z) are not patterns."""
    if not date_pattern_renders_names(text):
        return False
    unquoted = re.sub(r"'[^']*'", '', text)
    return bool(re.fullmatch(
        r"[dDyYMmLlEeCcQqAaBbHhKkSsFfwWzZGBXxVvOUg\s/\-:.,()0-9]*",
        unquoted)) and bool(unquoted.strip() or "'" in text)


def _matching(toks, i):
    pairs = {'(': ')', '[': ']', '{': '}'}
    open_v = toks[i][1]
    close_v = pairs[open_v]
    depth = 0
    for j in range(i, len(toks)):
        if toks[j][0] == 'punct':
            if toks[j][1] == open_v:
                depth += 1
            elif toks[j][1] == close_v:
                depth -= 1
                if depth == 0:
                    return j
    return len(toks) - 1


def _split_args(toks, lo, hi):
    args = []
    depth = 0
    start = lo
    for j in range(lo, hi):
        if toks[j][0] != 'punct':
            continue
        v = toks[j][1]
        if v in '([{':
            depth += 1
        elif v in ')]}':
            depth -= 1
        elif v == ',' and depth == 0:
            args.append((start, j))
            start = j + 1
    if start < hi:
        args.append((start, hi))
    return [(a, b) for a, b in args if a < b]


def _arg_name(toks, a, b):
    if b - a >= 2 and toks[a][0] == 'ident' and toks[a + 1][1] == ':':
        return toks[a][1]
    return None


def _expr_end(toks, start, stops=(';', ',')):
    depth = 0
    j = start
    while j < len(toks):
        if toks[j][0] == 'punct':
            v = toks[j][1]
            if v in '([{':
                depth += 1
            elif v in ')]}':
                if depth == 0:
                    break
                depth -= 1
            elif v in stops and depth == 0:
                break
        j += 1
    return j


# ------------------------------------------------------------- registry
# Cross-file facts: label-field constructors, display-parameter
# functions and display constants, extracted from every scanned file
# and merged. Ambiguous names (same function/constant declared with a
# different shape in another file) are dropped from the shared
# registry; the declaring file still applies its own local facts.

def _ctor_label_idxs(toks, lo, hi):
    """Positional indexes of label fields in a constructor param list."""
    idxs = []
    pos = 0
    for a, b in _split_args(toks, lo, hi):
        seg = [t[1] for t in toks[a:b]]
        if '{' in seg or '[' in seg:
            break
        if len(seg) >= 3 and seg[-3] == 'this' and seg[-2] == '.' \
                and seg[-1] in LABEL_FIELDS:
            idxs.append(pos)
        pos += 1
    return idxs


def extract_registry(s, path='<src>'):
    toks = tokenize(s)
    label_ctors = {}
    enum_bodies = []
    display_funcs = {}
    func_names = set()
    consts = {}

    def line_of(pos):
        return s.count('\n', 0, pos) + 1

    # Classes / enums and their constructors (incl. named constructors).
    i = 0
    while i < len(toks):
        if toks[i][1] in ('class', 'enum') and i + 1 < len(toks) \
                and toks[i + 1][0] == 'ident':
            name = toks[i + 1][1]
            if toks[i][1] == 'enum':
                for j in range(i + 2, len(toks)):
                    if toks[j][1] == '{':
                        enum_bodies.append((name, j, _matching(toks, j)))
                        break
                    if toks[j][1] == ';':
                        break
            for j in range(i + 2, min(len(toks), i + 600)):
                if toks[j][0] == 'ident' and toks[j][1] == name:
                    k = j + 1
                    ctor_name = name
                    if k + 1 < len(toks) and toks[k][1] == '.' \
                            and toks[k + 1][0] == 'ident':
                        ctor_name = name + '.' + toks[k + 1][1]
                        k += 2
                    if k < len(toks) and toks[k][1] == '(':
                        close = _matching(toks, k)
                        idxs = _ctor_label_idxs(toks, k + 1, close)
                        if idxs:
                            label_ctors.setdefault(ctor_name, idxs)
                if toks[j][1] == 'class' and j > i + 2:
                    break
        i += 1

    # Display-parameter functions: declaration preceded by a return
    # type/modifier (not call punctuation or a keyword), with String
    # parameters the body actually shows.
    keywords = {'await', 'return', 'if', 'else', 'for', 'while', 'switch',
                'case', 'throw', 'yield', 'assert', 'new', 'const'}
    i = 0
    while i < len(toks):
        open_i = None
        if toks[i][0] == 'ident' and i + 1 < len(toks) and i > 0:
            if toks[i + 1][1] == '(':
                open_i = i + 1
            elif toks[i + 1][1] == '<':
                # Generic declaration: read<T>(String section, ...)
                d = 0
                for j in range(i + 1, min(len(toks), i + 12)):
                    if toks[j][1] == '<':
                        d += 1
                    elif toks[j][1] == '>':
                        d -= 1
                        if d == 0 and j + 1 < len(toks) \
                                and toks[j + 1][1] == '(':
                            open_i = j + 1
                        break
        if open_i is not None:
            prev = toks[i - 1]
            name_i = i
            is_decl = (prev[0] == 'ident' and prev[1] not in keywords) or prev[1] == '>'
            if is_decl:
                close = _matching(toks, open_i)
                k = close + 1
                if k < len(toks) and toks[k][1] in ('async', 'sync'):
                    k += 1
                    if k < len(toks) and toks[k][1] == '*':
                        k += 1
                if k < len(toks) and toks[k][1] in ('=>', '{'):
                    func_names.add(toks[name_i][1])
                    params = []
                    pos = 0
                    for a, b in _split_args(toks, open_i + 1, close):
                        seg = [t for t in toks[a:b] if t[0] == 'ident']
                        if not seg:
                            continue
                        pname = seg[-1][1]
                        ptype = [t[1] for t in seg[:-1]]
                        if 'String' in ptype or pname in UI_PARAM_NAMES:
                            params.append((pos, pname))
                        pos += 1
                    if params:
                        if toks[k][1] == '=>':
                            body = (k + 1, _expr_end(toks, k + 1, (';',)))
                        else:
                            body = (k + 1, _matching(toks, k))
                        shown = []
                        for pos, pname in params:
                            if pname == 'section':
                                shown.append(pos)
                                continue
                            for j in range(body[0], body[1]):
                                if toks[j][0] == 'ident' \
                                        and toks[j][1] in (
                                            'Text', 'SelectableText',
                                            'RequiredLabel') \
                                        and j + 2 < body[1] \
                                        and toks[j + 1][1] == '(' \
                                        and toks[j + 2][1] == pname:
                                    shown.append(pos)
                                    break
                                if toks[j][0] == 'ident' \
                                        and toks[j][1] in UI_NAMED \
                                        and j + 2 < body[1] \
                                        and toks[j + 1][1] == ':' \
                                        and toks[j + 2][1] == pname:
                                    shown.append(pos)
                                    break
                        if shown:
                            display_funcs.setdefault(
                                toks[name_i][1], sorted(set(shown)))
        i += 1

    # Top-level and static display constants.
    depth = 0
    i = 0
    while i < len(toks):
        t = toks[i]
        if t[0] == 'punct' and t[1] == '{':
            depth += 1
        elif t[0] == 'punct' and t[1] == '}':
            depth -= 1
        if t[0] == 'ident' and t[1] in ('const', 'final') \
                and i + 2 < len(toks) and toks[i + 1][0] == 'ident' \
                and toks[i + 2][1] == '=':
            # Qualified name when static inside a class: find class name
            # by scanning backwards for the nearest 'class X'.
            qname = toks[i + 1][1]
            if depth > 0:
                if i == 0 or toks[i - 1][1] != 'static':
                    i += 1
                    continue
                cls = None
                d = depth
                for j in range(i - 1, -1, -1):
                    if toks[j][1] == '}':
                        d += 1
                    elif toks[j][1] == '{':
                        d -= 1
                        if d == 0:
                            for k in range(j - 1, max(-1, j - 8), -1):
                                if toks[k][1] == 'class' \
                                        and toks[k + 1][0] == 'ident':
                                    cls = toks[k + 1][1]
                                    break
                            break
                if cls:
                    qname = cls + '.' + qname
            end = _expr_end(toks, i + 3)
            # Skip call/index/map RHS: data plumbing, not a label const.
            rhs = toks[i + 3:end]
            if not any(x[1] == '(' for x in rhs):
                hits = []
                for x in rhs:
                    if x[0] in ('string', 'nested_string') \
                            and (wordy(x[1])
                                 or (len(x[1].strip()) >= 3
                                     and is_date_pattern_text(x[1]))):
                        hits.append((path, line_of(x[2]), x[1],
                                     'ui-constant', x[2], x[3]))
                if hits:
                    consts.setdefault(qname, hits)
            i = end
            continue
        i += 1

    return {'label_ctors': label_ctors, 'enum_bodies': enum_bodies,
            'display_funcs': display_funcs, 'func_names': func_names,
            'consts': consts}


def merge_registries(registries):
    label_ctors = {}
    display_funcs = {}
    func_names = set()
    consts = {}
    ambiguous_funcs = set()
    ambiguous_consts = set()
    for reg in registries:
        for name, idxs in reg['label_ctors'].items():
            if name in label_ctors and label_ctors[name] != idxs:
                label_ctors[name] = sorted(set(label_ctors[name]) | set(idxs))
            else:
                label_ctors.setdefault(name, idxs)
        func_names |= reg['func_names']
        for name, idxs in reg['display_funcs'].items():
            if name in display_funcs and display_funcs[name] != idxs:
                ambiguous_funcs.add(name)
            else:
                display_funcs.setdefault(name, idxs)
        for name, hits in reg['consts'].items():
            texts = [h[2] for h in hits]
            if name in consts and [h[2] for h in consts[name]] != texts:
                ambiguous_consts.add(name)
            else:
                consts.setdefault(name, hits)
    # A name declared as a plain function somewhere else is ambiguous:
    # read(section) in finance must not taint read(kind) elsewhere.
    declared_display = set()
    for reg in registries:
        declared_display |= set(reg['display_funcs'])
    for name in list(display_funcs):
        declaring = sum(1 for reg in registries
                        if name in reg['func_names'])
        display_declaring = sum(1 for reg in registries
                                if name in reg['display_funcs'])
        if declaring > display_declaring:
            ambiguous_funcs.add(name)
    for name in ambiguous_funcs:
        display_funcs.pop(name, None)
    for name in ambiguous_consts:
        consts.pop(name, None)
    return {'label_ctors': label_ctors, 'display_funcs': display_funcs,
            'func_names': func_names, 'consts': consts}


def scan_source(s, path='<src>', registry=None):
    """Return hits: (path, line, text, kind, start, end). Cross-file
    constant hits carry the defining file's path/line."""
    toks = tokenize(s)
    local = extract_registry(s, path)
    label_ctors = dict(local['label_ctors'])
    display_funcs = dict(local['display_funcs'])
    consts = dict(local['consts'])
    if registry:
        for k, v in registry['label_ctors'].items():
            label_ctors.setdefault(k, v)
        for k, v in registry['display_funcs'].items():
            display_funcs.setdefault(k, v)
        for k, v in registry['consts'].items():
            consts.setdefault(k, v)
    hits = {}

    def line_of(pos):
        return s.count('\n', 0, pos) + 1

    def add(tok, kind, ui=False):
        if tok[0] in ('string', 'nested_string') and \
                (wordy_ui(tok[1]) if ui else wordy(tok[1])):
            hits.setdefault((path, tok[2], tok[3]),
                            (path, line_of(tok[2]), tok[1], kind,
                             tok[2], tok[3]))

    def add_hit(hit):
        hits.setdefault((hit[0], hit[4], hit[5]), hit)

    # Bracket classification: for each '[' whether it is a list literal
    # or an index, and whether a list feeds a data method.
    bracket_kind = {}
    for j, t in enumerate(toks):
        if t[1] == '[':
            prev = toks[j - 1] if j > 0 else None
            if prev and prev[1] == 'const':
                bracket_kind[j] = 'list'
            elif prev and ((prev[0] in ('ident', 'string', 'number')
                            and prev[1] not in ('const', 'return'))
                           or prev[1] in (')', ']', '?.[')
                           or (prev[1] in ('!', '?')
                               and prev[3] == t[2])):
                bracket_kind[j] = 'index'
            else:
                bracket_kind[j] = 'list'
                close = _matching(toks, j)
                if close + 2 < len(toks) and toks[close + 1][1] == '.' \
                        and toks[close + 2][1] in (
                            'contains', 'map', 'where', 'any', 'every',
                            'indexOf', 'expand', 'fold'):
                    bracket_kind[j] = 'data-list'

    def add_expr(a, b, kind, ui=True):
        """Count display strings in token range [a, b): top level,
        ternary/??/switch branches, list-literal elements, map values
        under lowercase keys. Index keys, comparison operands, switch
        patterns and inner-call arguments are data."""
        stack = []  # (bracket, kind)
        ternary = set()
        j = a
        while j < b:
            t = toks[j]
            if t[0] == 'punct' and t[1] in '([{':
                stack.append((t[1], bracket_kind.get(j, t[1])))
                j += 1
                continue
            if t[0] == 'punct' and t[1] in ')]}':
                if stack:
                    stack.pop()
                ternary.discard(len(stack))
                j += 1
                continue
            if t[0] == 'punct' and t[1] in (',', ';'):
                ternary.discard(len(stack))
                j += 1
                continue
            if t[0] == 'punct' and t[1] == '?':
                # Null-aware index ?[ is not a ternary.
                if not (j + 1 < b and toks[j + 1][1] == '['
                        and toks[j + 1][2] == t[3]):
                    ternary.add(len(stack))
                j += 1
                continue
            if t[0] in ('string', 'nested_string'):
                prev = toks[j - 1][1] if j > a else ''
                nxt = toks[j + 1][1] if j + 1 < b else ''
                if prev in ('==', '!=', '||', 'case') or \
                        nxt in ('==', '!=', '=>', '||'):
                    j += 1
                    continue
                if t[0] == 'nested_string':
                    src_prev = s[:t[2]].rstrip()
                    if src_prev.endswith(('?', ':', '??', '=>')) or (
                            src_prev.endswith(',')
                            and (' ' in t[1].strip()
                                 or t[1].strip()[:1].isupper())):
                        add(t, kind, ui=ui)
                    j += 1
                    continue
                depth = len(stack)
                branch = prev in ('?', '??', '=>') or \
                    (prev == ':' and depth in ternary)
                in_list = stack and stack[-1][1] == 'list'
                in_index = stack and stack[-1][1] in ('index', 'data-list')
                map_value = prev == ':' and depth not in ternary \
                    and stack and stack[-1][0] == '{'
                if in_index and not branch:
                    j += 1
                    continue
                if depth > 0 and not (branch or in_list or map_value):
                    j += 1
                    continue
                chain = [t]
                k = j + 1
                while k < b and toks[k][0] == 'string':
                    chain.append(toks[k])
                    k += 1
                while (k + 1 < b and toks[k][1] == '+'
                       and toks[k + 1][0] == 'string'):
                    chain.append(toks[k + 1])
                    k += 2
                    while k < b and toks[k][0] == 'string':
                        chain.append(toks[k])
                        k += 1
                merged = ''.join(x[1] for x in chain)
                check = wordy_ui if ui and not map_value else wordy
                if check(merged):
                    hits.setdefault(
                        (path, chain[0][2], chain[-1][3]),
                        (path, line_of(chain[0][2]), merged, kind,
                         chain[0][2], chain[-1][3]))
                j = k
                continue
            j += 1

    # Variable definitions followed into UI use.
    defs = {}
    list_defs = {}
    i = 0
    while i < len(toks):
        if toks[i][0] == 'ident' and i + 2 < len(toks) \
                and toks[i + 1][1] == '=' and toks[i][1] != 'if':
            name = toks[i][1]
            j = _expr_end(toks, i + 2)
            rhs = toks[i + 2:j]
            lits = [t for t in rhs
                    if t[0] in ('string', 'nested_string') and wordy(t[1])]
            # Literal / ternary-of-literals / list definitions only;
            # call, index and map RHS are data plumbing.
            has_call = any(rhs[k][1] == '(' and k > 0
                           and rhs[k - 1][0] == 'ident'
                           for k in range(len(rhs)))
            has_index = any(bracket_kind.get(i + 2 + k) == 'index'
                            for k in range(len(rhs)))
            has_map = any(t[1] == '{' for t in rhs)
            if lits and not (has_call or has_index or has_map):
                defs.setdefault(name, []).extend(lits)
                plain_list = rhs and (rhs[0][1] == '[' or
                                      (rhs[0][1] == 'const'
                                       and len(rhs) > 1
                                       and rhs[1][1] == '['))
                if plain_list:
                    list_defs.setdefault(name, []).extend(lits)
            i = j
            continue
        i += 1

    # Raw string/list/map definitions (all elements, not only wordy
    # ones): a lowercase list ['orders', 'pending'] is data until it
    # is rendered, and a DateFormat pattern variable is data until
    # it reaches DateFormat. Rendering sites below decide.
    def string_chain(a, b):
        chain = [t for t in toks[a:b] if t[0] == 'string']
        others = [t for t in toks[a:b]
                  if t[0] not in ('string', 'nested_string')
                  and t[1] != '+']
        if not chain or others:
            return None
        return (''.join(c[1] for c in chain), chain[0], chain[-1])

    def string_elements(a, b):
        elements = []
        for x, y in _split_args(toks, a, b):
            element = string_chain(x, y)
            if element is None:
                return None
            elements.append(element)
        return elements or None

    string_defs = {}
    list_string_defs = {}
    map_string_defs = {}
    join_defs = {}
    # name -> (keys, values) for `final es = m.entries;` aliases.
    entries_defs = {}
    assignments = []
    i = 0
    while i < len(toks):
        if toks[i][0] == 'ident' and i + 2 < len(toks) \
                and toks[i + 1][1] == '=' and toks[i][1] != 'if':
            j = _expr_end(toks, i + 2)
            assignments.append((toks[i][1], i + 2, j))
            i = j
            continue
        i += 1
    for name, a, b in assignments:
        chain = string_chain(a, b)
        if chain:
            string_defs[name] = chain
        start = a + 1 if a < b and toks[a][1] == 'const' else a
        if start < b and toks[start][1] == '[' \
                and _matching(toks, start) == b - 1:
            elements = string_elements(start + 1, b - 1)
            if elements:
                list_string_defs[name] = elements
        if start < b and toks[start][1] == '{' \
                and _matching(toks, start) == b - 1:
            keys, values = [], []
            for x, y in _split_args(toks, start + 1, b - 1):
                colon = next((k for k in range(x, y)
                              if toks[k][1] == ':'), None)
                if colon is None:
                    # Set literal: elements render like a list.
                    elements = string_elements(start + 1, b - 1)
                    if elements:
                        list_string_defs[name] = elements
                    keys, values = [], []
                    break
                key = string_chain(x, colon)
                value = string_chain(colon + 1, y)
                if key is not None:
                    keys.append(key)
                if value is not None:
                    values.append(value)
            if keys or values:
                map_string_defs[name] = (keys, values)
    for name, a, b in assignments:
        for k in range(a, b - 2):
            if toks[k][1] == '.' and toks[k + 1][1] == 'join' \
                    and toks[k + 2][1] == '(':
                if k > a and toks[k - 1][0] == 'ident' \
                        and toks[k - 1][1] in list_string_defs:
                    join_defs[name] = list_string_defs[toks[k - 1][1]]
                elif k > a and toks[k - 1][1] == ']':
                    depth = 0
                    for m in range(k - 1, a - 1, -1):
                        if toks[m][1] == ']':
                            depth += 1
                        elif toks[m][1] == '[':
                            depth -= 1
                            if depth == 0:
                                elements = string_elements(m + 1, k - 1)
                                if elements:
                                    join_defs[name] = elements
                                break
                break

    # Alias definitions: `final b = a;`, `const b = a;`,
    # `final b = (a);`, `final b = Foo.label;` and the derived
    # `final ks = m.keys;` / `final es = m.entries;`. An alias is
    # data until rendered, exactly like its source; rendering sites
    # below decide. Propagate to a fixpoint for chains (c = b = a).
    alias_defs = {}
    for name, a, b in assignments:
        rhs = [(t[0], t[1]) for t in toks[a:b]]
        if rhs and rhs[0][1] == '(' and rhs[-1][1] == ')':
            rhs = rhs[1:-1]
        if len(rhs) == 1 and rhs[0][0] == 'ident':
            if rhs[0][1] != name:
                alias_defs[name] = rhs[0][1]
        elif len(rhs) == 3 and rhs[0][0] == 'ident' \
                and rhs[1][1] == '.' and rhs[2][0] == 'ident':
            source, member = rhs[0][1], rhs[2][1]
            if member in ('keys', 'values') \
                    and source in map_string_defs:
                keys, values = map_string_defs[source]
                list_string_defs[name] = \
                    keys if member == 'keys' else values
            elif member == 'entries' and source in map_string_defs:
                entries_defs[name] = map_string_defs[source]
            elif member not in ('keys', 'values', 'entries'):
                alias_defs[name] = source + '.' + member
    for _ in range(len(alias_defs) + 1):
        changed = False
        for name, source in alias_defs.items():
            for table in (string_defs, list_string_defs,
                          map_string_defs, join_defs, entries_defs):
                if name not in table and source in table:
                    table[name] = table[source]
                    changed = True
            for table in (defs, list_defs):
                if source in table and table.get(name) != table[source]:
                    table[name] = list(table[source])
                    changed = True
        # .keys/.values/.entries of an aliased map.
        for name, a, b in assignments:
            rhs = [(t[0], t[1]) for t in toks[a:b]]
            if len(rhs) == 3 and rhs[1][1] == '.' \
                    and rhs[0][1] in map_string_defs:
                keys, values = map_string_defs[rhs[0][1]]
                if rhs[2][1] in ('keys', 'values') \
                        and name not in list_string_defs:
                    list_string_defs[name] = \
                        keys if rhs[2][1] == 'keys' else values
                    changed = True
                elif rhs[2][1] == 'entries' \
                        and name not in entries_defs:
                    entries_defs[name] = (keys, values)
                    changed = True
        if not changed:
            break

    used_in_ui = set()

    def note_ui_idents(a, b):
        for j in range(a, b):
            t = toks[j]
            if t[0] != 'ident':
                continue
            prev = toks[j - 1][1] if j > a else ''
            nxt = toks[j + 1][1] if j + 1 < b else ''
            if nxt in ('==', '!=', '<', '>', '<=', '>=', '&&', '||',
                       '('):
                continue
            if j == a or prev in ('?', ':', '=>', '??', '[', ',',
                                  'return'):
                used_in_ui.add(t[1])
                if nxt == '.' and j + 2 < b and toks[j + 2][0] == 'ident':
                    used_in_ui.add(t[1] + '.' + toks[j + 2][1])

    def call_args(open_i):
        close = _matching(toks, open_i)
        args = _split_args(toks, open_i + 1, close)
        positional = [r for r in args if _arg_name(toks, *r) is None]
        return close, args, positional

    i = 0
    while i < len(toks):
        kind, val = toks[i][0], toks[i][1]
        # Label-field constructor call (incl. named constructors).
        ctor_name = None
        open_i = None
        if kind == 'ident' and val in label_ctors and i + 1 < len(toks) \
                and toks[i + 1][1] == '(':
            ctor_name, open_i = val, i + 1
        elif kind == 'ident' and i + 3 < len(toks) \
                and toks[i + 1][1] == '.' and toks[i + 2][0] == 'ident' \
                and toks[i + 3][1] == '(' \
                and val + '.' + toks[i + 2][1] in label_ctors:
            ctor_name = val + '.' + toks[i + 2][1]
            open_i = i + 3
        if ctor_name and (i == 0 or toks[i - 1][1] not in ('class', 'enum')):
            close, args, positional = call_args(open_i)
            seg = [t[1] for t in toks[open_i + 1:close]]
            if 'this' not in seg:
                for idx in label_ctors[ctor_name]:
                    if idx < len(positional):
                        a, b = positional[idx]
                        add_expr(a, b, 'label-ctor')
                        note_ui_idents(a, b)
            i += 1
            continue
        # UI constructor/function call.
        if kind == 'ident' and val in UI_CALLS and i + 1 < len(toks) \
                and toks[i + 1][1] == '(':
            close, args, positional = call_args(i + 1)
            want = 1 if val in SECOND_ARG_CALLS or \
                val in FROM_SECOND_ARG_CALLS else 0
            chosen = positional[want:] if val in FROM_SECOND_ARG_CALLS \
                else positional[want:want + 1]
            for a, b in chosen:
                add_expr(a, b, 'ui-call')
                note_ui_idents(a, b)
            i += 1
            continue
        # Display-parameter function call.
        if kind == 'ident' and val in display_funcs and i + 1 < len(toks) \
                and toks[i + 1][1] == '(':
            close, args, positional = call_args(i + 1)
            seg = [t[1] for t in toks[i + 2:close]]
            if 'String' not in seg:
                for idx in display_funcs[val]:
                    if idx < len(positional):
                        a, b = positional[idx]
                        add_expr(a, b, 'ui-function')
                        note_ui_idents(a, b)
            i += 1
            continue
        # Switch-arm display literal.
        if val == '=>' and i + 1 < len(toks):
            j = i + 1
            if toks[j][1] == '(':
                j += 1
            if j < len(toks) and toks[j][0] == 'string' \
                    and '(' not in toks[j][1] and wordy(toks[j][1]):
                add(toks[j], 'switch-arm')
            i += 1
            continue
        # Return display literal (validators/helpers).
        if val == 'return':
            j = _expr_end(toks, i + 1, (';',))
            depth = 0
            for k in range(i + 1, j):
                t = toks[k]
                if t[0] == 'punct' and t[1] in '([{':
                    depth += 1
                elif t[0] == 'punct' and t[1] in ')]}':
                    depth -= 1
                elif t[0] == 'string' and depth == 0 and wordy(t[1]) \
                        and ' ' in t[1].replace('\x00', ' ').strip():
                    add(t, 'return-literal')
            i += 1
            continue
        # field(map, 'key', 'Fallback words').
        if kind == 'ident' and val == 'field' and i + 1 < len(toks) \
                and toks[i + 1][1] == '(':
            close, args, positional = call_args(i + 1)
            if len(positional) >= 3:
                a, b = positional[2]
                if not (b - a == 1 and toks[a][0] == 'string' and
                        re.fullmatch(r'[A-Z][A-Z0-9_]*',
                                     toks[a][1].strip())):
                    add_expr(a, b, 'fallback-arg')
                note_ui_idents(a, b)
            i += 1
            continue
        # Named UI argument.
        if kind == 'ident' and val in UI_NAMED and i + 1 < len(toks) \
                and toks[i + 1][1] == ':' \
                and (i == 0 or toks[i - 1][1] != '.'):
            j = _expr_end(toks, i + 2)
            add_expr(i + 2, j, 'named-arg')
            note_ui_idents(i + 2, j)
            i += 1
            continue
        # Assignment to UI-named variable.
        if kind == 'ident' and (val in UI_VARS or val.endswith(
                ('Error', 'Message', 'Title', 'Label', 'Hint',
                 'Subtitle', 'Note', 'Notice'))) and i + 1 < len(toks) \
                and toks[i + 1][1] == '=':
            j = _expr_end(toks, i + 2)
            add_expr(i + 2, j, 'ui-assignment', ui=False)
            note_ui_idents(i + 2, j)
            i += 1
            continue
        # Default parameter value.
        if kind == 'ident' and val in UI_NAMED and i + 1 < len(toks) \
                and toks[i + 1][1] == '=' and i > 0 \
                and toks[i - 1][1] in ('(', ',', '{', 'String', '.'):
            if i + 2 < len(toks) and toks[i + 2][0] == 'string':
                add(toks[i + 2], 'default-param', ui=True)
            i += 1
            continue
        # Computed String getter/method under any name, in arrow
        # and block form; single-word returns count, switch
        # patterns (incl. 'A' || 'B' and case 'A':) are codes,
        # and a returned const variable counts at its definition
        # (note_ui_idents below).
        if kind == 'ident' and val == 'String' and i + 2 < len(toks):
            name_i = None
            body_i = None
            if toks[i + 1][1] == 'get' and toks[i + 2][0] == 'ident' \
                    and i + 3 < len(toks) and toks[i + 3][1] in ('=>', '{'):
                name_i, body_i = i + 2, i + 3
            elif toks[i + 1][0] == 'ident' and toks[i + 2][1] == '(':
                close = _matching(toks, i + 2)
                k = close + 1
                if k < len(toks) and toks[k][1] == 'async':
                    k += 1
                if k < len(toks) and toks[k][1] in ('=>', '{'):
                    name_i, body_i = i + 1, k
            if name_i is not None and toks[name_i][1] != 'toString':
                if toks[body_i][1] == '=>':
                    end = _expr_end(toks, body_i + 1, (';',))
                    rng = (body_i + 1, end)
                else:
                    rng = (body_i + 1, _matching(toks, body_i))
                ternary = set()
                depth = 0
                exc_depth = None
                for j in range(rng[0], rng[1]):
                    t = toks[j]
                    if t[0] == 'ident' and t[1] in (
                            'FormatException', 'StateError',
                            'ArgumentError', 'UnsupportedError') \
                            and j + 1 < rng[1] and toks[j + 1][1] == '(':
                        exc_depth = depth
                        continue
                    if exc_depth is not None:
                        if t[0] == 'punct' and t[1] in '([{':
                            depth += 1
                        elif t[0] == 'punct' and t[1] in ')]}':
                            depth -= 1
                            if depth <= exc_depth:
                                exc_depth = None
                        continue
                    if t[0] == 'punct' and t[1] in '([{':
                        depth += 1
                    elif t[0] == 'punct' and t[1] in ')]}':
                        ternary.discard(depth)
                        depth -= 1
                    elif t[0] == 'punct' and t[1] in (',', ';'):
                        ternary.discard(depth)
                    elif t[0] == 'punct' and t[1] == '?':
                        ternary.add(depth)
                    elif t[0] in ('string', 'nested_string'):
                        prev = toks[j - 1][1] if j > rng[0] else ''
                        nxt = toks[j + 1][1] if j + 1 < rng[1] else ''
                        if prev in ('==', '!=', '||', 'case') or \
                                nxt in ('==', '!=', '=>', '||'):
                            continue
                        if nxt == ':' and depth not in ternary:
                            continue  # map key
                        add(t, 'computed-getter')
                note_ui_idents(rng[0], rng[1])
                i = rng[1]
                continue
        # Fallback: label/title/... getter or method declared
        # without a String return type (get label, String? get
        # label, static label()) returning literals, in
        # every body form: String get label => '...' / switch arms /
        # { return '...'; } / String label() { return '...'; }.
        # Block bodies and single-word returns count too: a getter
        # returning 'Waiting' is display text exactly like the arrow
        # form, and a getter returning a const variable counts that
        # variable's literal at its definition (note_ui_idents).
        if kind == 'ident' and (val in UI_GETTERS or val.endswith(
                ('Label', 'Title', 'Message', 'Hint', 'Subtitle',
                 'Heading', 'Caption'))) and i + 1 < len(toks) \
                and toks[i + 1][1] in ('=>', '{', '('):
            # Only when declared as a getter/method (preceded by type,
            # get, or start) -- a call site label(...) is not a decl.
            prev = toks[i - 1][1] if i > 0 else ''
            if prev in ('get', 'String', 'static', '}') or \
                    (i > 1 and toks[i - 2][1] == 'get'):
                body = None  # (start, end) token range of the body
                if toks[i + 1][1] == '=>':
                    depth = 0
                    j = i + 2
                    while j < len(toks):
                        if toks[j][0] == 'punct':
                            v = toks[j][1]
                            if v in '([{':
                                depth += 1
                            elif v in ')]}':
                                if depth == 0:
                                    break
                                depth -= 1
                            elif v == ';' and depth == 0:
                                break
                        j += 1
                    body = (i + 2, j)
                    i = j
                elif toks[i + 1][1] == '{':
                    close = _matching(toks, i + 1)
                    body = (i + 2, close)
                    i = close
                else:  # method: label(...) => ... / label(...) { ... }
                    close = _matching(toks, i + 1)
                    if close + 1 < len(toks) and \
                            toks[close + 1][1] == '{':
                        end = _matching(toks, close + 1)
                        body = (close + 2, end)
                        i = end
                    elif close + 1 < len(toks) and \
                            toks[close + 1][1] == '=>':
                        depth = 0
                        j = close + 2
                        while j < len(toks):
                            if toks[j][0] == 'punct':
                                v = toks[j][1]
                                if v in '([{':
                                    depth += 1
                                elif v in ')]}':
                                    if depth == 0:
                                        break
                                    depth -= 1
                                elif v == ';' and depth == 0:
                                    break
                            j += 1
                        body = (close + 2, j)
                        i = j
                if body is not None:
                    # Counting every wordy literal in the body except
                    # switch scrutinee patterns (codes) is right:
                    # patterns are ALL_CAPS codes or enum idents,
                    # values are display text.
                    for k in range(body[0], body[1]):
                        t = toks[k]
                        if t[0] in ('string', 'nested_string'):
                            # Switch scrutinee patterns are codes, not
                            # display text: 'CANCELLED' => msg, or
                            # 'PLANNED' || 'PACKED' => msg, case 'X':
                            nxt = toks[k + 1][1] if k + 1 < body[1] else ''
                            prv = toks[k - 1][1] if k > body[0] else ''
                            if nxt in ('=>', '||') or prv in ('||', 'case'):
                                continue
                        add(t, 'ui-getter')
                    note_ui_idents(body[0], body[1])
                    continue
        i += 1

    # Enum values carrying a label field.
    for name, lo, hi in local['enum_bodies']:
        idxs = label_ctors.get(name)
        if not idxs:
            continue
        j = lo
        while j < hi:
            if toks[j][1] == ';':
                break
            if toks[j][0] == 'ident' and j + 1 < hi \
                    and toks[j + 1][1] == '(':
                close, args, positional = call_args(j + 1)
                for idx in idxs:
                    if idx < len(positional):
                        a, b = positional[idx]
                        add_expr(a, b, 'label-ctor')
                j = close
            j += 1
    # Record group headings: ('Shop by category', items, null).
    for j in range(len(toks) - 2):
        if toks[j][1] == '(' and toks[j + 1][0] == 'string' \
                and wordy(toks[j + 1][1]):
            prev = toks[j - 1][1] if j > 0 else ''
            if prev not in ('=', 'return', '[', ',', '=>', '(', ':',
                            'add'):
                continue
            close = _matching(toks, j)
            args = _split_args(toks, j + 1, close)
            if len(args) >= 2:
                add(toks[j + 1], 'record-label')
    # Map entries: {'label': '...'} and lowercase-key display values
    # {'vehicle': 'Vehicle class'}.
    for j in range(len(toks) - 2):
        if toks[j][0] == 'string' and toks[j + 1][1] == ':':
            key = toks[j][1]
            if key in UI_NAMED or re.fullmatch(r'[a-z][a-zA-Z0-9]*', key):
                # Value expression to top-level comma / closing brace.
                end = _expr_end(toks, j + 2)
                # Adjacent literal chain only.
                k = j + 2
                chain = []
                while k < end and toks[k][0] == 'string':
                    chain.append(toks[k])
                    k += 1
                if chain:
                    merged = ''.join(x[1] for x in chain)
                    if wordy(merged):
                        hits.setdefault(
                            (path, chain[0][2], chain[-1][3]),
                            (path, line_of(chain[0][2]), merged,
                             'map-value', chain[0][2], chain[-1][3]))
                elif k < end and toks[k][0] == 'ident' \
                        and key in UI_NAMED:
                    note_ui_idents(k, k + 1)

    # String lists/maps rendered into UI: .map/.expand (literal or
    # variable list, map keys/values), for-in, index and join. The
    # element strings are display text even when lowercase/calendar
    # data-shaped; a transform that never shows the element (no
    # Text/label of it) stays data.
    def add_elements(elements, kind):
        for text, first, last in elements:
            if wordy_ui(text):
                hits.setdefault(
                    (path, first[2], last[3]),
                    (path, line_of(first[2]), text, kind,
                     first[2], last[3]))

    def element_shown(a, b):
        """Map/expand callback range [a, b) shows its element."""
        for k in range(a, b - 2):
            if toks[k][1] in ('Text', 'SelectableText',
                              'RequiredLabel') \
                    and toks[k + 1][1] == '.' \
                    and toks[k + 2][1] == 'new':
                return True
        param = None
        for k in range(a, b):
            if toks[k][1] in ('=>', '{'):
                break
            if toks[k][0] == 'ident':
                param = toks[k][1]
        if not param:
            return False
        for k in range(a, b - 1):
            if toks[k][1] in ('Text', 'SelectableText',
                              'RequiredLabel') \
                    and toks[k + 1][1] == '(':
                close = _matching(toks, k + 1)
                # Direct argument only: Text(e), Text('' + e) and
                # Text(e.toUpperCase()) show the raw element, while
                # Text(statusLabel(v)) localizes it first.
                depth = 1
                for m in range(k + 2, close):
                    if toks[m][1] in '([{':
                        depth += 1
                    elif toks[m][1] in ')]}':
                        depth -= 1
                    elif depth == 1 and toks[m][0] == 'ident' \
                            and toks[m][1] == param:
                        return True
                # Text('$e') / Text('${e}'): the hole hides the name
                # in the token text, so check the source slice. A
                # wrapped interpolation ('${statusLabel(v)}') is
                # localized, not raw.
                if re.search(r'\$\{?\s*' + re.escape(param) +
                             r'(?:\.[A-Za-z]+(?:\([^)]*\))?)?\s*\}?',
                             s[toks[k][2]:toks[close][3]]):
                    return True
            if toks[k][1] in UI_NAMED and toks[k + 1][1] == ':' \
                    and k + 2 < b and toks[k + 2][1] == param:
                return True
        return False

    def rendered_via_map(close):
        """close is the ']' / ident index before '.map'/'.expand'."""
        if close + 3 < len(toks) and toks[close + 1][1] == '.' \
                and toks[close + 2][1] in ('map', 'expand') \
                and toks[close + 3][1] == '(':
            return element_shown(close + 4,
                                 _matching(toks, close + 3))
        return False

    def _callback_params(a, b):
        if a < b and toks[a][1] == '(':
            # Parameter list only: (e), (MapEntry e), (String k, v).
            b = _matching(toks, a)
            a += 1
        params = []
        depth = 0
        seg = []
        for k in range(a, b):
            if toks[k][1] in ('=>', '{') and depth == 0:
                break
            if toks[k][0] == 'punct' and toks[k][1] in '([{':
                depth += 1
            elif toks[k][0] == 'punct' and toks[k][1] in ')]}':
                depth -= 1
            elif toks[k][1] == ',' and depth == 0:
                if seg:
                    params.append(seg[-1])
                seg = []
                continue
            if toks[k][0] == 'ident':
                seg.append(toks[k][1])
        if seg:
            params.append(seg[-1])
        return params

    def entry_shown(a, b):
        """MapEntry callback range [a, b): which sides are shown
        raw -- Text(e.key), Text('${e.value}'), label: e.key count
        that side; Text('$e') shows both; a localized wrapper
        Text(statusLabel(e.key)) shows neither."""
        params = _callback_params(a, b)
        if not params:
            return set()
        param = params[0]
        sides = set()
        for k in range(a, b - 1):
            if toks[k][1] in ('Text', 'SelectableText',
                              'RequiredLabel') \
                    and toks[k + 1][1] == '(':
                close = _matching(toks, k + 1)
                depth = 1
                for m in range(k + 2, close):
                    if toks[m][1] in '([{':
                        depth += 1
                    elif toks[m][1] in ')]}':
                        depth -= 1
                    elif depth == 1 and toks[m][0] == 'ident' \
                            and toks[m][1] == param:
                        if m + 2 < close and toks[m + 1][1] == '.' \
                                and toks[m + 2][1] in ('key', 'value'):
                            sides.add(toks[m + 2][1])
                        else:
                            sides.update(('key', 'value'))
                for hit in re.finditer(
                        r'\$\{?\s*' + re.escape(param) +
                        r'(?:\.(key|value))?(?:\.[A-Za-z]+'
                        r'(?:\([^)]*\))?)?\s*\}?',
                        s[toks[k][2]:toks[close][3]]):
                    if hit.group(1):
                        sides.add(hit.group(1))
                    else:
                        sides.update(('key', 'value'))
            if toks[k][1] in UI_NAMED and toks[k + 1][1] == ':' \
                    and k + 2 < b and toks[k + 2][1] == param:
                if k + 4 < b and toks[k + 3][1] == '.' \
                        and toks[k + 4][1] in ('key', 'value'):
                    sides.add(toks[k + 4][1])
                else:
                    sides.update(('key', 'value'))
        return sides

    def rendered_via_entries(close):
        """close is the 'entries' / ident index before
        '.map'/'.expand'; returns the shown sides."""
        if close + 3 < len(toks) and toks[close + 1][1] == '.' \
                and toks[close + 2][1] in ('map', 'expand') \
                and toks[close + 3][1] == '(':
            return entry_shown(close + 4,
                               _matching(toks, close + 3))
        return set()

    def add_entry_sides(keys, values, sides, kind='ui-map-entries'):
        if 'key' in sides:
            add_elements(keys, kind)
        if 'value' in sides:
            add_elements(values, kind)

    def parse_map_literal(j, close):
        keys, values = [], []
        for x, y in _split_args(toks, j + 1, close):
            colon = next((k for k in range(x, y)
                          if toks[k][1] == ':'), None)
            if colon is None:
                return [], []
            key = string_chain(x, colon)
            value = string_chain(colon + 1, y)
            if key is not None:
                keys.append(key)
            if value is not None:
                values.append(value)
        return keys, values

    for j, t in enumerate(toks):
        if t[1] == '[' and bracket_kind.get(j) == 'data-list':
            close = _matching(toks, j)
            if rendered_via_map(close):
                # Only direct string elements count: index keys and
                # nested data inside a rendered row list are not
                # display text.
                elements = [e for e in
                            (string_chain(x, y) for x, y in
                             _split_args(toks, j + 1, close))
                            if e is not None]
                add_elements(elements, 'ui-list-map')
        if t[0] == 'ident' and t[1] in list_string_defs \
                and rendered_via_map(j):
            add_elements(list_string_defs[t[1]], 'ui-list-map')
        elif t[0] == 'ident' and rendered_via_map(j):
            # Rendered list defined in another file (or through an
            # alias of one): its const definition counts there.
            used_in_ui.add(t[1])
        if t[0] == 'ident' and t[1] in entries_defs:
            sides = rendered_via_entries(j)
            if sides:
                add_entry_sides(*entries_defs[t[1]], sides)
        if t[0] == 'ident' and t[1] in map_string_defs \
                and j + 2 < len(toks) and toks[j + 1][1] == '.' \
                and toks[j + 2][1] == 'entries':
            sides = rendered_via_entries(j + 2)
            if sides:
                add_entry_sides(*map_string_defs[t[1]], sides)
        if t[0] == 'ident' and t[1] in map_string_defs \
                and j + 2 < len(toks) and toks[j + 1][1] == '.' \
                and toks[j + 2][1] == 'map' and j + 3 < len(toks) \
                and toks[j + 3][1] == '(':
            # Map.map((k, v) => ... Text(k) / Text(v))
            close = _matching(toks, j + 3)
            params = _callback_params(j + 4, close)
            keys, values = map_string_defs[t[1]]
            for param, elements in zip(params, (keys, values)):
                # Reuse entry_shown by treating the param as an
                # entry whose shown side is this one: check raw
                # Text(param) / label: param directly.
                shown = False
                for k in range(j + 4, close - 1):
                    if toks[k][1] in ('Text', 'SelectableText',
                                      'RequiredLabel') \
                            and toks[k + 1][1] == '(':
                        tclose = _matching(toks, k + 1)
                        depth = 1
                        for m in range(k + 2, tclose):
                            if toks[m][1] in '([{':
                                depth += 1
                            elif toks[m][1] in ')]}':
                                depth -= 1
                            elif depth == 1 and toks[m][0] == 'ident' \
                                    and toks[m][1] == param:
                                shown = True
                        if re.search(r'\$\{?\s*' + re.escape(param) +
                                     r'(?:\.[A-Za-z]+'
                                     r'(?:\([^)]*\))?)?\s*\}?',
                                     s[toks[k][2]:toks[tclose][3]]):
                            shown = True
                    if toks[k][1] in UI_NAMED \
                            and toks[k + 1][1] == ':' \
                            and k + 2 < close \
                            and toks[k + 2][1] == param:
                        shown = True
                if shown:
                    add_elements(elements, 'ui-map-entries')
        if t[0] == 'ident' and t[1] in map_string_defs \
                and j + 2 < len(toks) and toks[j + 1][1] == '.' \
                and toks[j + 2][1] in ('keys', 'values') \
                and rendered_via_map(j + 2):
            keys, values = map_string_defs[t[1]]
            add_elements(keys if toks[j + 2][1] == 'keys' else values,
                         'ui-list-map')
        if t[1] == '{':
            close = _matching(toks, j)
            if close + 2 < len(toks) and toks[close + 1][1] == '.' \
                    and toks[close + 2][1] in ('keys', 'values') \
                    and rendered_via_map(close + 2):
                keys, values = parse_map_literal(j, close)
                if keys or values:
                    add_elements(
                        keys if toks[close + 2][1] == 'keys' else values,
                        'ui-list-map')
            elif close + 2 < len(toks) and toks[close + 1][1] == '.' \
                    and toks[close + 2][1] == 'entries':
                sides = rendered_via_entries(close + 2)
                if sides:
                    add_entry_sides(*parse_map_literal(j, close), sides)
            elif rendered_via_map(close):
                # Set literal {'orders', 'pending'}.map(...)
                elements = string_elements(j + 1, close)
                if elements:
                    add_elements(elements, 'ui-list-map')
    # for (final e in ['Jan', 'Feb'] / labels / m.entries /
    # m.keys) Text(e) / Text(e.key)
    for j in range(len(toks) - 1):
        if toks[j][1] != 'in' or j == 0:
            continue
        var = toks[j - 1][1]
        shown_raw = any(
            toks[k][1] in ('Text', 'SelectableText')
            and toks[k + 1][1] == '('
            and (toks[k + 2][1] == var
                 or re.search(r'\$\{?\s*' + re.escape(var) +
                              r'(?:\.[A-Za-z]+(?:\([^)]*\))?)?\s*\}?',
                              s[toks[k][2]:
                                toks[_matching(toks, k + 1)][3]]))
            for k in range(len(toks) - 2))
        # Entry sides shown anywhere as Text(var.key/value),
        # Text('${var.key}') or label: var.key. Only an entries
        # source can produce them, so skip the scan otherwise.
        entry_sides = set()
        src0 = j + 1
        entries_source = (
            toks[src0][0] == 'ident' and (
                toks[src0][1] in entries_defs
                or (src0 + 2 < len(toks)
                    and toks[src0 + 1][1] == '.'
                    and toks[src0 + 2][1] == 'entries'
                    and toks[src0][1] in map_string_defs))
            or (toks[src0][1] == '{'
                and _matching(toks, src0) + 2 < len(toks)
                and toks[_matching(toks, src0) + 1][1] == '.'
                and toks[_matching(toks, src0) + 2][1] == 'entries'))
        for k in range(len(toks) - 2) if entries_source else []:
            if toks[k][1] in ('Text', 'SelectableText') \
                    and toks[k + 1][1] == '(':
                close = _matching(toks, k + 1)
                for hit in re.finditer(
                        r'\b' + re.escape(var) + r'\.(key|value)\b',
                        s[toks[k][2]:toks[close][3]]):
                    entry_sides.add(hit.group(1))
            if toks[k][1] in UI_NAMED and toks[k + 1][1] == ':' \
                    and toks[k + 2][1] == var and k + 4 < len(toks) \
                    and toks[k + 3][1] == '.' \
                    and toks[k + 4][1] in ('key', 'value'):
                entry_sides.add(toks[k + 4][1])
        if not shown_raw and not entry_sides:
            continue
        src = j + 1
        if toks[src][1] == '[':
            close = _matching(toks, src)
            elements = [e for e in
                        (string_chain(x, y) for x, y in
                         _split_args(toks, src + 1, close))
                        if e is not None]
            add_elements(elements, 'ui-list')
        elif toks[src][1] == '{':
            close = _matching(toks, src)
            if close + 2 < len(toks) and toks[close + 1][1] == '.' \
                    and toks[close + 2][1] == 'entries' \
                    and entry_sides:
                add_entry_sides(*parse_map_literal(src, close),
                                entry_sides, 'ui-list')
            elif close + 2 < len(toks) and toks[close + 1][1] == '.' \
                    and toks[close + 2][1] in ('keys', 'values'):
                keys, values = parse_map_literal(src, close)
                add_elements(
                    keys if toks[close + 2][1] == 'keys' else values,
                    'ui-list')
            else:
                elements = string_elements(src + 1, close)
                if elements:
                    add_elements(elements, 'ui-list')
        elif toks[src][0] == 'ident' \
                and src + 2 < len(toks) and toks[src + 1][1] == '.' \
                and toks[src + 2][1] in ('entries', 'keys', 'values') \
                and toks[src][1] in map_string_defs:
            keys, values = map_string_defs[toks[src][1]]
            if toks[src + 2][1] == 'entries':
                if entry_sides:
                    add_entry_sides(keys, values, entry_sides,
                                    'ui-list')
            else:
                add_elements(
                    keys if toks[src + 2][1] == 'keys' else values,
                    'ui-list')
        elif toks[src][0] == 'ident' \
                and toks[src][1] in entries_defs and entry_sides:
            add_entry_sides(*entries_defs[toks[src][1]], entry_sides,
                            'ui-list')
        elif toks[src][0] == 'ident' \
                and toks[src][1] in list_string_defs:
            add_elements(list_string_defs[toks[src][1]], 'ui-list')
    # Text(labels[i]) / label: labels[i] / Text(labels.join(', '))
    ui_ranges = []
    for j in range(len(toks) - 1):
        if toks[j][1] in UI_CALLS and toks[j + 1][1] == '(':
            ui_ranges.append((j + 2, _matching(toks, j + 1)))
        if toks[j][1] in UI_NAMED and toks[j + 1][1] == ':':
            ui_ranges.append((j + 2, _expr_end(toks, j + 2)))
    for a, b in ui_ranges:
        for k in range(a, b - 1):
            if toks[k][0] != 'ident':
                continue
            name = toks[k][1]
            seq = [t[1] for t in toks[k + 1:b]]
            pick = ('first', 'last', 'single', 'elementAt')
            if name in list_string_defs and (
                    toks[k + 1][1] == '['
                    or (len(seq) >= 2 and seq[0] == '.'
                        and seq[1] in pick + ('join',))):
                add_elements(list_string_defs[name], 'ui-list')
            if name in map_string_defs and len(seq) >= 4 \
                    and seq[0] == '.' \
                    and seq[1] in ('keys', 'values') \
                    and seq[2] == '.' \
                    and seq[3] in pick + ('join',):
                keys, values = map_string_defs[name]
                add_elements(keys if seq[1] == 'keys' else values,
                             'ui-list')
            # Text(m.entries.first.key) /
            # Text(m.entries.elementAt(i).value) /
            # Text(m.entries.toList()[i].key) / es.first.key
            entry_pair = None
            rest = seq
            if name in map_string_defs and len(seq) >= 2 \
                    and seq[0] == '.' and seq[1] == 'entries':
                entry_pair = map_string_defs[name]
                rest = seq[2:]
            elif name in entries_defs:
                entry_pair = entries_defs[name]
            if entry_pair and rest:
                side = next((x for x in rest
                             if x in ('key', 'value')), None)
                picked = any(x in pick + ('toList',) for x in rest)
                if side and picked:
                    add_entry_sides(*entry_pair, {side}, 'ui-list')
    # DateFormat patterns/named constructors that render locale names
    # produce text outside the catalog. The pattern may be adjacent
    # or concatenated literals ('dd ' 'MMM', 'dd ' + 'MMM'), nested
    # in interpolation, or held in a variable/const. Numeric
    # patterns are clean; use strings.monthShort/weekdayName.
    for j in range(len(toks) - 2):
        if toks[j][1] != 'DateFormat':
            continue
        if toks[j + 1][1] == '(':
            close = _matching(toks, j + 1)
            args = _split_args(toks, j + 2, close)
            if not args:
                continue
            a, b = args[0]
            chain = string_chain(a, b)
            if chain and date_pattern_renders_names(chain[0]):
                hits.setdefault(
                    (path, chain[1][2], chain[2][3]),
                    (path, line_of(chain[1][2]), chain[0],
                     'date-format-names', chain[1][2], chain[2][3]))
                continue
            for k in range(a, b):
                if toks[k][0] == 'nested_string' \
                        and date_pattern_renders_names(toks[k][1]):
                    add(toks[k], 'date-format-names', ui=True)
                if toks[k][0] == 'ident':
                    name = toks[k][1]
                    defined = string_defs.get(name)
                    if defined and is_date_pattern_text(defined[0]):
                        hits.setdefault(
                            (path, defined[1][2], defined[2][3]),
                            (path, line_of(defined[1][2]), defined[0],
                             'date-format-names', defined[1][2],
                             defined[2][3]))
                    # Cross-file const pattern: counted at its
                    # definition through the registry.
                    used_in_ui.add(name)
        elif toks[j + 1][1] == '.' and toks[j + 2][0] == 'ident':
            skeleton = toks[j + 2][1]
            if re.search(r'M{3,}|L{3,}|E|c{3,}|Q{3,}', skeleton) \
                    or skeleton in ('jm', 'jms', 'jmv', 'jmz', 'j',
                                    'jv', 'jz'):
                tok = toks[j + 2]
                hits.setdefault(
                    (path, tok[2], tok[3]),
                    (path, line_of(tok[2]), tok[1],
                     'date-format-names', tok[2], tok[3]))

    for _ in range(len(alias_defs) + 1):
        added = {alias_defs[n] for n in list(used_in_ui)
                 if n in alias_defs}
        if added <= used_in_ui:
            break
        used_in_ui |= added
    ident_counts = Counter(t[1] for t in toks if t[0] == 'ident')
    referenced = {name for name, n in ident_counts.items() if n > 1}
    for name in used_in_ui:
        for tok in defs.get(name, []):
            add(tok, 'ui-variable')
        for hit in consts.get(name, []):
            add_hit(hit)
    for name, lits in list_defs.items():
        if name in referenced:
            for tok in lits:
                add(tok, 'ui-variable')
    for name in used_in_ui:
        if name in join_defs:
            add_elements(join_defs[name], 'ui-list')

    return sorted(hits.values(), key=lambda h: (h[0], h[4]))


ROOTS = [
    ('customer', 'apps/customer_app/lib'),
    ('vendor', 'apps/vendor_app/lib'),
    ('kraveo', 'packages/kraveo_ui/lib'),
    ('splyzo', 'packages/splyzo_ui/lib'),
]
EXCLUDE = {'packages/splyzo_ui/lib/src/splyzo_language.dart'}


def ui_literal_counts():
    """Scan every root with one shared cross-file registry. Hits are
    attributed to the root of the file that defines the literal."""
    files = []
    for app, root in ROOTS:
        for f in sorted(Path(root).rglob('*.dart')):
            if str(f) in EXCLUDE:
                continue
            files.append((app, str(f), f.read_text(errors='ignore')))
    registry = merge_registries(
        [extract_registry(s, path) for _, path, s in files])
    root_of = {}
    for app, root in ROOTS:
        root_of[root] = app
    counts = {app: 0 for app, _ in ROOTS}
    hits = {app: [] for app, _ in ROOTS}
    seen = set()
    for app, path, s in files:
        for hit in scan_source(s, path, registry=registry):
            key = (hit[0], hit[4], hit[5])
            if key in seen:
                continue
            seen.add(key)
            owner = app
            for root, name in root_of.items():
                if hit[0].startswith(root + '/'):
                    owner = name
                    break
            counts[owner] += 1
            hits[owner].append(
                f"{hit[0]}:{hit[1]}:{hit[3]}:{hit[2][:70]!r}")
    return counts, hits


def ui_literal_count(root):
    counts, hits = ui_literal_counts()
    for app, r in ROOTS:
        if r == root:
            return counts[app], hits[app]
    return 0, []


def parse_ceilings(text):
    out = {}
    for m in re.finditer(
            r'dart_literals\.py\s+(?:\$[\w{}]+\s+)?((?:\w+=\d+\s*)+)', text):
        out = {k: int(v) for k, v in
               re.findall(r'(\w+)=(\d+)', m.group(1))}
    return out


def ratchet_errors(actuals, ceilings, base=None):
    errors = []
    for app, n in actuals.items():
        c = ceilings.get(app)
        if c is None:
            errors.append(
                f'ERROR: no ceiling given for {app}; pass {app}=<count>')
            continue
        if n > c:
            errors.append(
                f'ERROR: {app} has {n} hard-coded UI literals, '
                f'above ceiling {c}')
        if n < c:
            errors.append(
                f'ERROR: {app} ceiling {c} has slack (actual {n}); '
                f'tighten it to {n} in splyzo-ui-guard.yml')
        if base and app in base and c > base[app]:
            errors.append(
                f'ERROR: {app} ceiling widened {base[app]}->{c}; '
                f'ceilings only shrink')
    return errors


def _self_test():
    assert ratchet_errors({'customer': 5, 'vendor': 7},
                          {'customer': 5, 'vendor': 7},
                          {'customer': 9, 'vendor': 7}) == []
    assert ratchet_errors({'customer': 5}, {'customer': 6})
    assert ratchet_errors({'customer': 6}, {'customer': 5})
    assert ratchet_errors({'customer': 5}, {'customer': 5},
                          {'customer': 4})
    assert ratchet_errors({'customer': 5}, {})
    assert ratchet_errors({'kraveo': 3}, {'kraveo': 3},
                          {'customer': 9}) == []
    assert parse_ceilings(
        'python3 scripts/qa/dart_literals.py $base_arg customer=1 vendor=2 '
        'kraveo=3 splyzo=0') == {
            'customer': 1, 'vendor': 2, 'kraveo': 3, 'splyzo': 0}

    def count(src):
        return len(scan_source(src))

    assert count("Text('Hello user')") == 1
    assert count('Text("World")') == 1
    assert count("Text(strings.ok)") == 0
    assert count("label: 'Name'") == 1
    assert count("tooltip: 'Help'") == 1
    assert count("TextSpan(text: 'Span words')") == 1
    assert count("hint: 'Type here'") == 1
    assert count("// Text('commented out')") == 0
    assert count("/* Text('blocked') */ Text('Real words')") == 1
    assert count("Text('See https://x.example now')") == 1
    assert count("final u = 'https://x.example'; Text('After url')") == 1
    assert count("Text('Orders: $count')") == 1
    assert count("Text('${strings.orders}: $count')") == 0
    assert count("Text('$count')") == 0
    assert count("Text('${ok ? 'Yes please' : 'No thanks'}')") == 2
    assert count("Text(ok ? 'Accepted now' : 'Not accepted')") == 2
    assert count("Text(name ?? 'Your account')") == 1
    assert count("label: name ?? 'Shop name'") == 1
    assert count("Text('Hello ' 'there user')") == 1
    assert count("Text('Hello ' + 'there user')") == 1
    assert count("final msg = 'Something failed'; Text(msg)") == 1
    assert count("static const label = 'Shop open'; Text(label)") == 1
    assert count("const topics = ['Order issue', 'Refund'];"
                 "for (final t in topics) Text(t)") == 2
    assert count("final route = '/orders'; Text(strings.orders)") == 0
    assert count("Text(field(user, 'name', 'Your account'))") == 1
    assert count("class W { const W({this.title = 'Hello there'}); }") == 1
    assert count("error = 'Describe the problem.';") == 1
    assert count("setState(() => error = 'Try again please');") == 1
    assert count("offersError = 'Could not verify offers.';") == 1
    assert count("Text('Delivering to ${field(a, 'locality', 'your site')}')") == 2
    assert count("String get label => 'Waiting now';") == 1
    assert count("String get label => switch (this) {"
                 " S.a => 'Waiting now', S.b => 'Done now' };") == 2
    # Block-bodied getters/methods count in every form, including
    # single-word returns and const variables returned by a getter;
    # none of these may hide behind the arrow-only form.
    assert count("String get label { return 'Waiting'; }") == 1
    assert count("String get label { return 'Waiting now'; }") == 1
    assert count("String label() { return 'Waiting'; }") == 1
    assert count("String label() => 'Waiting';") == 1
    assert count("String get statusLabel { return 'Waiting'; }") == 1
    assert count("class A { static const _l = 'Waiting now';"
                 " String get label => _l; }") == 1
    assert count("class A { static const _l = 'Waiting now';"
                 " String get label { return _l; } }") == 1
    assert count("String get label => strings.waiting;") == 0
    assert count("String get label { return strings.waiting; }") == 0
    # Switch patterns are codes even inside a getter/method body.
    assert count("String get label { return switch (s) {"
                 " 'CANCELLED' => strings.done,"
                 " 'PLANNED' || 'PACKED' => strings.waiting,"
                 " _ => strings.unknown }; }") == 0
    assert count("String dateLabel(DateTime v) =>"
                 " '${v.day} IST';") == 0
    assert count("get label { return 'Waiting'; }") == 1
    assert count("String? get label => 'Waiting';") == 1
    assert count("Text(switch (s) { 'PLANNED' || 'PACKED' =>"
                 " strings.waiting, _ => strings.done })") == 0
    # ALL CAPS headings count; acronyms, brand, API codes do not.
    # ALL-CAPS / lowercase words in UI positions are display text.
    assert count("Text('BUILDING MATERIAL')") == 1
    assert count("Text('ALL')") == 1
    assert count("Text('COD')") == 0
    assert count("Text('Splyzo')") == 0
    assert count("Text('OUT_FOR_DELIVERY')") == 1
    assert count("Text('PENDING')") == 1
    assert count("Text('orders')") == 1
    assert count("label: 'name'") == 1
    assert count("DropdownMenuItem(value: 'pending',"
                 " child: Text(strings.pending))") == 0
    assert count("Text(row['subject'] ?? strings.requestUpdates)") == 0
    assert count("Text(request?['subject'] ?? strings.x)") == 0
    # Devanagari never hides English; pure Hindi is localized.
    assert count(r"Text('Choose language\nभाषा चुनें\nBhasha chunein')") == 1
    assert count("Text('Retry / फिर कोशिश करें')") == 1
    assert count("Text('फिर कोशिश करें')") == 0
    assert count("Text('GST नंबर')") == 0
    # Label-field constructors and enum values.
    assert count("class _M { const _M(this.label, this.n);"
                 " final String label; } _M('Orders today', 3);") == 1
    assert count("enum D { add('Add stock', 'RECEIPT');"
                 " const D(this.label, this.kind);"
                 " final String label, kind; }") == 1
    assert count("final f = {'label': 'Address label'};") == 1
    assert count("final f = [('Reference', 'publicNumber')];") == 1
    assert count("Text(status == 'FAILED' ? 'Not done' : 'Done now')") == 2
    assert count("DropdownMenuItem(value: 'DAMAGED', child: Text('Damaged'))") == 1
    assert count("final x = 'some internal value'; print(x);") == 0
    assert count("call('GET', '/v1/orders');") == 0
    assert count("confirm(c, 'Sign out?', 'Orders stay saved.');") == 2
    assert count("confirm(c, strings.signOut, strings.saved);") == 0
    assert count("notice(c, 'Saved now');") == 1
    assert count("switch (s) { 'OPEN' => 'Open now', _ => 'Closed' }") == 2
    assert count("switch (s) { a => ('Draft', tone) }") == 1
    assert count("switch (s) { a => 'BUSINESS_REGISTRATION' }") == 0
    assert count("switch (s) { a => 'pack' }") == 0
    assert count("String toString() => 'Thing($x, status=$y)';") == 0
    assert count("if (v.isEmpty) return 'This field is required';") == 1
    assert count("return '₹$amount';") == 0
    assert count("return 'some-code';") == 0
    assert count("return 'Use a positive decimal (up to 3 places).';") == 1
    assert count("RequiredLabel('Delivery city')") == 1
    assert count("_field('Product name', controller)") == 1
    assert count("action: 'Clear filter'") == 1
    assert count("empty: 'No materials available right now.'") == 1
    assert count("return ok ? null : 'Choose your city';") == 1
    # helpText / validator / note-notice assignments.
    assert count("showTimePicker(helpText: 'Choose opening time')") == 1
    assert count("validator: (v) => v.isEmpty ? 'Enter a reason.' : null") == 1
    assert count("note = 'Cannot confirm. Refresh before retrying.';") == 1
    assert count("error = 'load';") == 0
    # Map entries with lowercase keys, record group headings.
    assert count("final f = {'vehicle': 'Vehicle class'};") == 1
    assert count("final f = {'description': 'Construction materials'};") == 1
    assert count("final f = {'status': 'PENDING', 'img': 'cement.png'};") == 0
    assert count("groups.add(('Shop by category', items, null));") == 1
    # List literals indexed/joined into UI; contains-lists are data.
    assert count("Text(const ['Your business', 'Billing address'][step])") == 2
    assert count("Text(['Version $v', 'Updated $d'].join(' · '))") == 2
    assert count("Text(['Monday', 'Tuesday'][i])") == 2
    # Raw calendar names count in every casing/position: a month list
    # is display text, not codes. Comparisons stay data.
    assert count("final months = ['JAN', 'FEB'];"
                 " Widget w() => Text(months[m]);") == 2
    assert count("final months = ['jan', 'feb'];"
                 " Widget w() => Text(months[m]);") == 2
    assert count("final months = {1: 'JAN', 2: 'FEB'};"
                 " Widget w() => Text(months[m]!);") == 2
    assert count("String f(int m) => switch (m) {"
                 " 1 => 'JAN', _ => 'FEB' };") == 2
    assert count("final days = ['MON', 'TUE'];"
                 " Widget w() => Text(days[m]);") == 2
    assert count("if (code == 'JAN') return strings.x;") == 0
    # List literal rendered through .map into Text/dropdown items.
    assert count("children: ['Jan', 'Feb'].map((e) => Text(e)).toList()") == 2
    assert count("items: ['Jan', 'Feb'].map((e) =>"
                 " DropdownMenuItem(value: e, child: Text(e))).toList()") == 2
    assert count("final codes = ['jan', 'feb'].map((e) => e.toUpperCase());") == 0
    # DateFormat month/weekday-name patterns render outside the catalog.
    assert count("Text(DateFormat('dd MMM yyyy').format(d))") == 1
    assert count("Text(DateFormat('MMMM').format(d))") == 1
    assert count("Text(DateFormat.yMMMd().format(d))") == 1
    assert count("Text(DateFormat('dd/MM/yyyy').format(d))") == 0
    # Calendar ranges/punctuation, adjacent/concatenated/variable
    # DateFormat patterns, and every name-rendering pattern letter.
    assert count("final x = 'Mon-Fri'; Text(x)") == 1
    assert count("final x = 'Jan,'; Text(x)") == 1
    assert count("final x = 'well-known'; Text(x)") == 0
    assert count("Text(DateFormat('dd ' 'MMM yyyy').format(d))") == 1
    assert count("Text(DateFormat('dd ' + 'MMM yyyy').format(d))") == 1
    assert count("const p = 'dd MMM yyyy';"
                 " Text(DateFormat(p).format(d))") == 1
    assert count("final p = 'dd MMM yyyy';"
                 " Text(DateFormat(p).format(d))") == 1
    assert count("Text(DateFormat('E dd/MM').format(d))") == 1
    assert count("Text(DateFormat('EE dd').format(d))") == 1
    assert count("Text(DateFormat('LLL yyyy').format(d))") == 1
    assert count("Text(DateFormat('ccc dd').format(d))") == 1
    assert count("Text(DateFormat('hh:mm a').format(d))") == 1
    assert count("Text(DateFormat(\"'Jan' dd\").format(d))") == 1
    assert count("Text(DateFormat('HH:mm:ss').format(d))") == 0
    assert count("Text(DateFormat.jm().format(d))") == 1
    assert count("Text(DateFormat.Hm().format(d))") == 0
    assert count("Text(DateFormat.yMd().format(d))") == 0
    # .map/.expand/for-in/index/join rendering variants, literal and
    # variable lists, map keys/values; data transforms stay clean.
    assert count("children: ['orders', 'pending']"
                 ".map((e) => Text('$e')).toList()") == 2
    assert count("children: ['orders', 'pending']"
                 ".expand((e) => [Text(e)]).toList()") == 2
    assert count("children: ['orders', 'pending']"
                 ".map(Text.new).toList()") == 2
    assert count("const labels = ['orders', 'pending'];"
                 " children: labels.map((e) => Text(e)).toList()") == 2
    assert count("final labels = ['orders', 'pending'];"
                 " children: [for (final e in labels) Text(e)]") == 2
    assert count("final labels = ['orders', 'pending'];"
                 " Text(labels[i])") == 2
    assert count("final labels = ['orders', 'pending'];"
                 " Text(labels.join(', '))") == 2
    assert count("final x = ['Jan', 'Feb'].join(', '); Text(x)") == 2
    assert count("final m = {'Jan': 1, 'Feb': 2};"
                 " children: m.keys.map((e) => Text(e)).toList()") == 2
    assert count("children: {'Jan': 1, 'Feb': 2}.keys"
                 ".map((e) => Text(e)).toList()") == 2
    assert count("final labels = ['orders', 'pending'];"
                 " final x = labels[0]; print(x);") == 0
    assert count("children: ['Jan' 'uary', 'Feb']"
                 ".map((e) => Text(e)).toList()") == 2
    # DateFormat local-weekday 'eee' and sibling name patterns;
    # numeric local weekday e/ee/cc stays clean.
    assert count("Text(DateFormat('eee dd').format(d))") == 1
    assert count("Text(DateFormat('eeee').format(d))") == 1
    assert count("const p = 'eee'; Text(DateFormat(p).format(d))") == 1
    assert count("Text(DateFormat('ee dd').format(d))") == 0
    assert count("Text(DateFormat('e dd').format(d))") == 0
    assert count("Text(DateFormat('cc dd').format(d))") == 0
    assert count("Text(DateFormat('HH:mm v').format(d))") == 1
    assert count("Text(DateFormat('hh:mm b').format(d))") == 1
    # Map entries rendering: key/value sides, literal/variable/
    # alias maps, .map/.expand/for-in, interpolation and label:.
    # A localized wrapper or a data transform stays clean, and
    # single-letter map keys are data, not date patterns.
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " children: m.entries.map((e) => Text(e.key))"
                 ".toList()") == 2
    assert count("final m = {'a': 'orders', 'b': 'pending'};"
                 " children: m.entries.map((e) => Text(e.value))"
                 ".toList()") == 2
    assert count("children: {'orders': 1, 'pending': 2}.entries"
                 ".map((e) => Text(e.key)).toList()") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " children: m.entries.expand((e) => [Text(e.key)])"
                 ".toList()") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " children: [for (final e in m.entries)"
                 " Text(e.key)]") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " children: m.entries.map((e) => Text('${e.key}'))"
                 ".toList()") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " children: m.entries.map((e) =>"
                 " Chip(label: e.key)).toList()") == 2
    assert count("final m = {'orders': 'pending'};"
                 " children: m.entries.map((e) => Text('$e'))"
                 ".toList()") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " final es = m.entries;"
                 " children: es.map((e) => Text(e.key)).toList()") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " final ks = m.keys;"
                 " children: ks.map((e) => Text(e)).toList()") == 2
    assert count("final m = {'orders': 1};"
                 " children: m.entries.map((e) =>"
                 " Text(statusLabel(e.key))).toList()") == 0
    assert count("final m = {'orders': 1};"
                 " final x = m.entries.map((e) =>"
                 " e.key.toUpperCase());") == 0
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " final x = m.map((k, v) => MapEntry(k, Text(k)));"
                 ) == 2
    assert count("final m = {'a': 'orders', 'b': 'pending'};"
                 " final x = m.map((k, v) => MapEntry(k, Text(v)));"
                 ) == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " Text(m.entries.first.key)") == 2
    assert count("final m = {'a': 'orders', 'b': 'pending'};"
                 " Text(m.entries.elementAt(i).value)") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " children: [for (final e in m.keys) Text(e)]") == 2
    # Alias chains: c = b = a renders exactly like a, for lists,
    # maps, strings, joins and DateFormat patterns. An alias that
    # is only read as data stays clean.
    assert count("const a = ['orders', 'pending']; final b = a;"
                 " children: b.map((e) => Text(e)).toList()") == 2
    assert count("const a = ['orders', 'pending']; final b = a;"
                 " final c = b;"
                 " children: c.map((e) => Text(e)).toList()") == 2
    assert count("const a = ['orders', 'pending']; final b = (a);"
                 " Text(b[i])") == 2
    assert count("const a = ['orders', 'pending']; final b = a;"
                 " children: [for (final e in b) Text(e)]") == 2
    assert count("final m = {'orders': 1, 'pending': 2};"
                 " final n = m;"
                 " children: n.entries.map((e) => Text(e.key))"
                 ".toList()") == 2
    assert count("const a = 'Open now'; final b = a; Text(b)") == 1
    assert count("const p = 'eee'; final q = p;"
                 " Text(DateFormat(q).format(d))") == 1
    assert count("final labels = ['orders', 'pending'];"
                 " final x = labels.join(', '); final y = x;"
                 " Text(y)") == 2
    assert count("const a = ['orders', 'pending']; final b = a;"
                 " final x = b[0]; print(x);") == 0
    # Set literals and first/last/elementAt picks render too.
    assert count("children: {'orders', 'pending'}"
                 ".map((e) => Text(e)).toList()") == 2
    assert count("final s = {'orders', 'pending'};"
                 " children: s.map((e) => Text(e)).toList()") == 2
    assert count("final l = ['orders', 'pending'];"
                 " Text(l.first)") == 2
    assert count("final l = ['orders', 'pending'];"
                 " Text(l.elementAt(i))") == 2
    # A localized wrapper around the element is not raw display.
    assert count("children: ['ACTIVE', 'ON_HOLD'].map((v) =>"
                 " DropdownMenuItem(value: v,"
                 " child: Text(statusLabel(v)))).toList()") == 0
    assert count("const name = 'Splyzo'; Text(name)") == 0
    assert count("text: ['vehicle', 'base'].contains(key) ? '' : '0'") == 0
    # Computed definitions and computed getters/methods, any name.
    assert count("final msg = ok ? 'Open now' : 'Closed'; Text(msg)") == 2
    assert count("String displayDate(DateTime? d) =>"
                 " d == null ? 'Choose date' : fmt(d);") == 1
    assert count("String get capability => 'home.daily-deals';") == 0
    assert count("String get nextStep => switch (this) {"
                 " a => 'pack', _ => null };") == 0
    assert count("final label = ok ? '${name} avatar' : strings.x;") == 1
    assert count("String get key => 'splyzo.shopping.v1.$id';") == 0
    assert count("String stamp() => '$d, $t IST';") == 0
    # Display-parameter functions declared in the same file.
    assert count("Widget field(String label, TextEditingController c) =>"
                 " TextField(decoration: InputDecoration(labelText: label));"
                 " field('Holiday closures', holidays);") == 1
    assert count("void _notice(String message) =>"
                 " ScaffoldMessenger.of(c).showSnackBar("
                 "SnackBar(content: Text(message)));"
                 " _notice('Document issued.');") == 1
    assert count("String _uuid(Object? v, String label) {"
                 " throw FormatException('Invalid $label'); }"
                 " _uuid(x, 'Order ID');") == 0

    def cross(decl, use):
        reg = merge_registries([extract_registry(decl, 'a.dart')])
        return len(scan_source(use, 'b.dart', registry=reg))

    assert cross("class AmountRow { const AmountRow(this.title, this.amount);"
                 " final String title; }",
                 "AmountRow('Tax', p['taxPaise'])") == 1
    assert cross("class CatalogUnit { const CatalogUnit(this.code, this.name);"
                 " final String code, name; }",
                 "const units = [CatalogUnit('BAG', 'Bag')];") == 1
    assert cross("Future<String?> ask(BuildContext c, String title,"
                 " String hint) async => showDialog(builder: (x) =>"
                 " AlertDialog(title: Text(title),"
                 " content: TextField(decoration:"
                 " InputDecoration(label: RequiredLabel(hint)))));",
                 "ask(c, 'Required quantity', 'Quantity in $unit')") == 2
    assert cross("const shopLabel = 'Shop open';", "Text(shopLabel)") == 1
    assert cross("const shopLabel = 'Shop open';",
                 "final b = shopLabel; Text(b)") == 1
    assert cross("const labels = ['Orders today', 'Pending now'];",
                 "children: labels.map((e) => Text(e)).toList()") == 2
    assert cross("class Foo { static const label = 'Shop open'; }",
                 "Text(Foo.label)") == 1
    reg = merge_registries([
        extract_registry(
            "Future<void> read<T>(String section, Future<T> Function() r)"
            " async { errors[section] = 'x'; }", 'a.dart'),
        extract_registry(
            "Future<void> read(String kind) async => load(kind);",
            'b.dart'),
    ])
    assert len(scan_source("read('refunds')", 'b.dart',
                           registry=reg)) == 0
    print('ratchet self-test ok')


if __name__ == '__main__':
    if '--self-test' in sys.argv:
        _self_test()
        sys.exit(0)
    ceilings = {}
    base = None
    args = sys.argv[1:]
    if '--base-guard' in args:
        i = args.index('--base-guard')
        base = parse_ceilings(Path(args[i + 1]).read_text(errors='ignore'))
        if not base:
            print('ERROR: --base-guard file has no dart_literals '
                  'ceilings; widening cannot be checked')
            sys.exit(1)
        args = args[:i] + args[i + 2:]
    for a in args:
        if '=' in a:
            k, v = a.split('=', 1)
            ceilings[k] = int(v)
    actuals, hits = ui_literal_counts()
    for app, _ in ROOTS:
        print(f'{app} hard-coded UI literals: {actuals[app]} '
              f'(ceiling {ceilings.get(app)})')
    errors = ratchet_errors(actuals, ceilings, base)
    for e in errors:
        print(e)
    for app in actuals:
        if ceilings.get(app) is not None and actuals[app] > ceilings[app]:
            print('\n'.join(hits[app][:60]))
    sys.exit(1 if errors else 0)
