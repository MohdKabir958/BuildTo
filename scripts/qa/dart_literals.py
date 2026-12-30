"""Hard-coded UI string literal ratchet for the Flutter apps/packages.

Counts English text a user can read that is written directly in Dart
instead of coming from the SplyzoStrings catalog (Hindi / Roman Hinglish /
simple English). The scanner is lexical, not regex-on-lines:

- comments are skipped properly (a `//` inside a string, e.g. a URL or
  'Retry // फिर कोशिश करें', cannot hide the rest of the line);
- string interpolation is understood: only the literal text outside
  ${...} / $name counts, so Text('${strings.orders}: $count') is clean
  while Text('Orders: $count') counts once;
- every string inside a UI argument expression counts, so ternary
  branches, ?? fallbacks, adjacent literals ('a' 'b'), '+' concatenation
  and nested strings inside interpolation are all seen;
- variables and constants are followed: `final msg = '...'; Text(msg)`,
  `static const label = '...'` used in a UI call, and string-list
  constants iterated into dropdown/chip labels count at the definition;
- fallback arguments (field(map, 'name', 'Your account')), default
  parameter values for UI-named parameters, assignments to UI-named
  variables (error = '...'), and label/title/message getters or switch
  arms returning literals count;
- ALL-CAPS headings count ('BUILDING MATERIAL', 'ALL'); only a small
  explicit acronym/brand allowlist (COD, GST, OTP, Splyzo, ...) and
  strings already containing Devanagari (the trilingual language picker)
  are exempt. Status/API codes with underscores (OUT_FOR_DELIVERY) are
  data, not display text, and stay exempt here; displaying them raw is
  covered by the statusLabel/roleLabel humanisers and their tests.

Roots scanned: customer app, vendor app, kraveo_ui and splyzo_ui
packages. The one excluded file is the catalog itself,
packages/splyzo_ui/lib/src/splyzo_language.dart: its literals ARE the
translations. Ceilings are exact: growth fails, slack fails (tighten in
the same change), and widening a ceiling versus the base guard file
fails. A root with no ceiling in the base file is a newly scanned root
(scanner widening); its ceiling must still equal the exact actual.
"""
from pathlib import Path
import re
import sys

# ---------------------------------------------------------------- lexer
# Token: (kind, value, start, end) kind in ident|string|number|punct.
# For strings, value is the literal text outside interpolation, with
# \x00 marking each interpolation hole, plus the raw source slice is
# recoverable from start/end.

def _scan_string(s, i):
    """Scan a Dart string starting at quote index i (raw prefix handled
    by caller via start offset). Returns (text_with_holes, end, nested)
    where nested is a list of (text, start, end) string tokens found
    inside interpolation expressions."""
    n = len(s)
    raw = i > 0 and s[i - 1] == 'r' and (i < 2 or not (s[i - 2].isalnum() or s[i - 2] == '_'))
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
        if not raw and c == '$' and j + 1 < n and (s[j + 1] == '{' or s[j + 1].isalpha() or s[j + 1] == '_'):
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
# notice(context, 'message'): message is the second positional argument.
# confirm(context, 'title', 'body'): title and body both display.
SECOND_ARG_CALLS = {'notice'}
FROM_SECOND_ARG_CALLS = {'confirm'}
UI_NAMED = {
    'label', 'labelText', 'hintText', 'hint', 'tooltip', 'semanticsLabel',
    'title', 'subtitle', 'message', 'actionLabel', 'helperText', 'helper',
    'errorText', 'text', 'caption', 'heading', 'buttonText', 'emptyText',
    'placeholder', 'content', 'confirmLabel', 'cancelLabel', 'action',
    'empty', 'semanticLabel', 'whatsappMessage',
}
UI_VARS = UI_NAMED | {'error', 'statusText', 'emptyMessage'}
UI_GETTERS = {'label', 'title', 'subtitle', 'message', 'hint', 'helper',
              'heading', 'caption', 'placeholder', 'emptyText'}
# Acronyms / brand names that read the same in Hindi, Hinglish and
# English. Keep this list tiny and explicit; anything else in ALL CAPS
# is display text and counts.
ALLOW_WORDS = {
    'Splyzo', 'COD', 'GST', 'OTP', 'PDF', 'JPG', 'JPEG', 'PNG', 'GPS',
    'PIN', 'UPI', 'MRP', 'EMI', 'INR', 'WhatsApp', 'ID', 'GSTIN', 'PAN',
    'IST',  # timezone suffix in formatted dates, not translatable text
}
DEVANAGARI = re.compile(r'[\u0900-\u097F]')
WORD = re.compile(r"[A-Za-z][A-Za-z'’]*")


def wordy(text):
    """True when literal text (holes removed) carries display words."""
    if DEVANAGARI.search(text):
        return False  # already localized / trilingual picker label
    words = WORD.findall(text.replace('\x00', ' '))
    words = [w for w in words if len(w) >= 2]
    if not words:
        return False
    if all(w in ALLOW_WORDS for w in words):
        return False
    # Pure API/status code: OUT_FOR_DELIVERY, PLACED_X, A1_B2.
    stripped = text.replace('\x00', '').strip()
    if re.fullmatch(r'[A-Z][A-Z0-9]*(_[A-Z0-9]+)+', stripped):
        return False
    # Single lowercase/camelCase token is a key/code ('name',
    # 'phoneE164', 'line1'), not display text; display labels are
    # capitalised or multi-word.
    if re.fullmatch(r'[a-z][a-zA-Z0-9_]*', stripped):
        return False
    return True


def _matching(toks, i):
    """Index of the bracket matching toks[i] ('(', '[' or '{')."""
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
    """Split token range (lo, hi) exclusive into top-level comma args.
    Returns list of (start, end) token index ranges."""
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
    """Named-argument name for arg range, or None for positional."""
    if b - a >= 2 and toks[a][0] == 'ident' and toks[a + 1][1] == ':':
        return toks[a][1]
    return None


def scan_source(s, path='<src>'):
    """Return list of hits: (path, line, text, kind)."""
    toks = tokenize(s)
    hits = {}  # (start,end) -> (text, kind); dedupe by literal span

    def line_of(pos):
        return s.count('\n', 0, pos) + 1

    def add(tok, kind):
        if tok[0] in ('string', 'nested_string') and wordy(tok[1]):
            hits.setdefault((tok[2], tok[3]), (tok[1], kind))

    def add_expr(a, b, kind):
        """Count wordy strings in token range [a, b) that are display
        values: at the top level of the expression, in ternary/??/switch
        branches at any depth, or nested in interpolation as a branch.
        Strings passed as arguments to an inner call (field(o, 'name'))
        are keys, not display text; the fallback-argument rule covers
        field()'s display fallback separately. Adjacent / '+'-joined
        literal chains count once (one message)."""
        depth = 0
        ternary = set()
        j = a
        while j < b:
            t = toks[j]
            if t[0] == 'punct' and t[1] in '([{':
                depth += 1
                j += 1
                continue
            if t[0] == 'punct' and t[1] in ')]}':
                ternary.discard(depth)
                depth -= 1
                j += 1
                continue
            if t[0] == 'punct' and t[1] == '?':
                ternary.add(depth)
                j += 1
                continue
            if t[0] in ('string', 'nested_string'):
                prev = toks[j - 1][1] if j > a else ''
                nxt = toks[j + 1][1] if j + 1 < b else ''
                if prev in ('==', '!=') or nxt in ('==', '!='):
                    j += 1
                    continue
                branch = prev in ('?', '??', '=>') or \
                    (prev == ':' and depth in ternary)
                if t[0] == 'nested_string':
                    # Inside ${...}: only branch values are display
                    # text; call arguments there are keys/codes.
                    src_prev = s[:t[2]].rstrip()
                    if src_prev.endswith(('?', ':', '??', '=>')) or (
                            src_prev.endswith(',')
                            and (' ' in t[1].strip()
                                 or t[1].strip()[:1].isupper())):
                        # Branch value, or fallback argument inside
                        # interpolation: field(a, 'locality', 'your site')
                        add(t, kind)
                    j += 1
                    continue
                if depth > 0 and not branch:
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
                if wordy(merged):
                    hits.setdefault((chain[0][2], chain[-1][3]),
                                    (merged, kind))
                j = k
                continue
            j += 1

    # -- variable / constant definitions: name -> literal token ranges
    defs = {}
    list_defs = {}
    i = 0
    while i < len(toks):
        # (final|const|var|late|String|static const ...) name = expr;
        if toks[i][0] == 'ident' and i + 2 < len(toks) \
                and toks[i + 1][1] == '=' and toks[i][1] not in ('if',):
            name = toks[i][1]
            # expression runs to ';' or ',' at depth 0, or closing bracket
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
                    elif v in (';', ',') and depth == 0:
                        break
                j += 1
            lits = [t for t in toks[i + 2:j]
                    if t[0] in ('string', 'nested_string') and wordy(t[1])]
            # Only plain literal / literal-list / ternary-of-literals
            # definitions are followed; computed values are not.
            others = [t for t in toks[i + 2:j]
                      if t[0] == 'ident' and t[1] not in
                      ('const', 'final', 'String', 'List', 'true', 'false')]
            if lits and not others:
                defs.setdefault(name, []).extend(lits)
                if any(t[1] == '[' for t in toks[i + 2:j]):
                    list_defs.setdefault(name, []).extend(lits)
            i = j
            continue
        i += 1

    used_in_ui = set()

    def note_ui_idents(a, b):
        for t in toks[a:b]:
            if t[0] == 'ident':
                used_in_ui.add(t[1])

    # -- label-field constructors: class _Metric { const _Metric(
    # this.label, ...); } then _Metric('Orders', ...) and enum values
    # add('Add stock', ...) carry display text positionally.
    label_ctors = {}
    enum_bodies = []
    i = 0
    while i < len(toks):
        if toks[i][1] in ('class', 'enum') and i + 1 < len(toks) \
                and toks[i + 1][0] == 'ident':
            name = toks[i + 1][1]
            # constructor declaration: name '(' params ')' within class
            for j in range(i + 2, min(len(toks), i + 400)):
                if toks[j][0] == 'ident' and toks[j][1] == name \
                        and j + 1 < len(toks) and toks[j + 1][1] == '(':
                    close = _matching(toks, j + 1)
                    params = _split_args(toks, j + 2, close)
                    idxs = []
                    pos = 0
                    for a, b in params:
                        seg = [t[1] for t in toks[a:b]]
                        if '{' in seg or '[' in seg:
                            break
                        for ui in UI_NAMED:
                            if seg[-2:] == ['this', '.'] or \
                                    (len(seg) >= 3 and seg[-3] == 'this'
                                     and seg[-1] == ui):
                                idxs.append(pos)
                        pos += 1
                    if idxs:
                        label_ctors[name] = idxs
                    break
                if toks[j][1] == '{' and toks[i][1] == 'enum' \
                        and not any(n == name for n, _, _ in enum_bodies):
                    enum_bodies.append((name, j, _matching(toks, j)))
        i += 1

    # -- main pass: calls, named args, assignments, getters, defaults
    i = 0
    while i < len(toks):
        kind, val = toks[i][0], toks[i][1]
        # label-field constructor call: _Metric('Orders', ...)
        if kind == 'ident' and val in label_ctors and i + 1 < len(toks) \
                and toks[i + 1][1] == '(' and (i == 0 or toks[i - 1][1]
                                               not in ('class', 'enum')):
            # skip the constructor declaration itself (params contain
            # this.label); declarations are preceded by const/class name
            close = _matching(toks, i + 1)
            args = _split_args(toks, i + 2, close)
            positional = [r for r in args if _arg_name(toks, *r) is None]
            seg = [t[1] for t in toks[i + 2:close]]
            if 'this' not in seg:
                for idx in label_ctors[val]:
                    if idx < len(positional):
                        a, b = positional[idx]
                        add_expr(a, b, 'label-ctor')
                        note_ui_idents(a, b)
            i += 1
            continue
        # UI constructor/function call
        if kind == 'ident' and val in UI_CALLS and i + 1 < len(toks) \
                and toks[i + 1][1] == '(':
            close = _matching(toks, i + 1)
            args = _split_args(toks, i + 2, close)
            positional = [r for r in args if _arg_name(toks, *r) is None]
            want = 1 if val in SECOND_ARG_CALLS or \
                    val in FROM_SECOND_ARG_CALLS else 0
            chosen = positional[want:] if val in FROM_SECOND_ARG_CALLS \
                else positional[want:want + 1]
            for a, b in chosen:
                add_expr(a, b, 'ui-call')
                note_ui_idents(a, b)
            i += 1
            continue
        # switch-arm display literal: 'OPEN' => 'Open now' /
        # Status.draft => ('Draft', tone). A result string with a
        # space or a Capitalised word is display text; ALL-CAPS codes
        # ('BUSINESS_REGISTRATION') and slugs stay data.
        if val == '=>' and i + 1 < len(toks):
            j = i + 1
            if toks[j][1] == '(':
                j += 1
            if j < len(toks) and toks[j][0] == 'string':
                text = toks[j][1].replace('\x00', ' ').strip()
                if '(' not in text and re.search(r'[A-Z][a-z]', text) and \
                        not re.fullmatch(r'[A-Z0-9_ ]+', text):
                    add(toks[j], 'switch-arm')
            i += 1
            continue
        # return display literal: validators/helpers returning a
        # sentence ('Enter a valid mobile number'). Interpolation-only
        # and code/slug returns stay data.
        if val == 'return':
            depth = 0
            j = i + 1
            while j < len(toks):
                if toks[j][0] == 'punct':
                    if toks[j][1] in '([{':
                        depth += 1
                    elif toks[j][1] in ')]}':
                        if depth == 0:
                            break
                        depth -= 1
                    elif toks[j][1] == ';' and depth == 0:
                        break
                elif toks[j][0] == 'string':
                    text = toks[j][1].replace('\x00', ' ').strip()
                    if ' ' in text and re.search(
                            r'[A-Za-z]{2,}\s+[A-Za-z]{2,}', text):
                        add(toks[j], 'return-literal')
                j += 1
            i += 1
            continue
        # field(map, 'key', 'Fallback words') fallback argument
        if kind == 'ident' and val == 'field' and i + 1 < len(toks) \
                and toks[i + 1][1] == '(':
            close = _matching(toks, i + 1)
            args = _split_args(toks, i + 2, close)
            positional = [r for r in args if _arg_name(toks, *r) is None]
            if len(positional) >= 3:
                a, b = positional[2]
                # A fallback that is a bare ALL-CAPS code ('ACTIVE') is
                # a data value, not display text.
                if not (b - a == 1 and toks[a][0] == 'string' and
                        re.fullmatch(r'[A-Z][A-Z0-9_]*', toks[a][1].strip())):
                    add_expr(a, b, 'fallback-arg')
                note_ui_idents(a, b)
            i += 1
            continue
        # named UI argument: label: <expr> (not a map key / case label:
        # require the value not to be a single ident followed by , or })
        if kind == 'ident' and val in UI_NAMED and i + 1 < len(toks) \
                and toks[i + 1][1] == ':':
            # value expression until top-level ',' or closing bracket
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
                    elif v == ',' and depth == 0:
                        break
                j += 1
            add_expr(i + 2, j, 'named-arg')
            note_ui_idents(i + 2, j)
            i += 1
            continue
        # assignment to UI-named variable: error = '...' / message = ...
        if kind == 'ident' and (val in UI_VARS or val.endswith(
                ('Error', 'Message', 'Title', 'Label', 'Hint',
                 'Subtitle'))) and i + 1 < len(toks) \
                and toks[i + 1][1] == '=':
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
                    elif v in (';', ',') and depth == 0:
                        break
                j += 1
            add_expr(i + 2, j, 'ui-assignment')
            note_ui_idents(i + 2, j)
            i += 1
            continue
        # default parameter value: this.title = '...' / {String label = '...'}
        if kind == 'ident' and val in UI_NAMED and i + 1 < len(toks) \
                and toks[i + 1][1] == '=' and i > 0 \
                and toks[i - 1][1] in ('(', ',', '{', 'String', '.'):
            if i + 2 < len(toks) and toks[i + 2][0] == 'string':
                add(toks[i + 2], 'default-param')
            i += 1
            continue
        # label/title/... getter or method returning literals, in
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

    # Enum values carrying a label field: add('Add stock', 'RECEIPT').
    for name, lo, hi in enum_bodies:
        idxs = label_ctors.get(name)
        if not idxs:
            continue
        j = lo
        while j < hi:
            if toks[j][1] == ';':
                break
            if toks[j][0] == 'ident' and j + 1 < hi \
                    and toks[j + 1][1] == '(':
                close = _matching(toks, j + 1)
                args = _split_args(toks, j + 2, close)
                positional = [r for r in args
                              if _arg_name(toks, *r) is None]
                for idx in idxs:
                    if idx < len(positional):
                        a, b = positional[idx]
                        add_expr(a, b, 'label-ctor')
                j = close
            j += 1
    # Record label pairs: ('Reference', 'publicNumber') displayed via $1.
    for j in range(len(toks) - 4):
        if toks[j][1] == '(' and toks[j + 1][0] == 'string' \
                and toks[j + 2][1] == ',' and toks[j + 3][0] == 'string' \
                and re.fullmatch(r'[a-z][a-zA-Z0-9]*', toks[j + 3][1]):
            add(toks[j + 1], 'record-label')
    # Map entries with UI string keys: {'label': 'Address label'}.
    for j in range(len(toks) - 2):
        if toks[j][0] == 'string' and toks[j][1] in UI_NAMED \
                and toks[j + 1][1] == ':':
            add_expr(j + 2, j + 3, 'named-arg')

    # -- variables/constants used in UI contexts count at definition.
    # String-list constants (dropdown topics, filter labels) count when
    # referenced anywhere else in the file: they are iterated or mapped
    # into widgets, which a name-only UI scan cannot follow.
    from collections import Counter
    ident_counts = Counter(t[1] for t in toks if t[0] == 'ident')
    referenced = {name for name, n in ident_counts.items() if n > 1}
    for name in used_in_ui:
        for tok in defs.get(name, []):
            add(tok, 'ui-variable')
    for name, lits in list_defs.items():
        if name in referenced:
            for tok in lits:
                add(tok, 'ui-variable')

    out = []
    for (a, b), (text, kind) in sorted(hits.items()):
        out.append((path, line_of(a), text, kind, a, b))
    return out


ROOTS = [
    ('customer', 'apps/customer_app/lib'),
    ('vendor', 'apps/vendor_app/lib'),
    ('kraveo', 'packages/kraveo_ui/lib'),
    ('splyzo', 'packages/splyzo_ui/lib'),
]
EXCLUDE = {'packages/splyzo_ui/lib/src/splyzo_language.dart'}


def ui_literal_count(root):
    total = 0
    hits = []
    for f in sorted(Path(root).rglob('*.dart')):
        if str(f) in EXCLUDE:
            continue
        s = f.read_text(errors='ignore')
        for path, line, text, kind, a, b in scan_source(s, str(f)):
            total += 1
            hits.append(f"{path}:{line}:{kind}:{text[:70]!r}")
    return total, hits


def parse_ceilings(text):
    out = {}
    for m in re.finditer(r'dart_literals\.py\s+(?:\$[\w{}]+\s+)?((?:\w+=\d+\s*)+)', text):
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
    # Ratchet: exact passes; slack, growth, widening, missing all fail.
    assert ratchet_errors({'customer': 5, 'vendor': 7},
                          {'customer': 5, 'vendor': 7},
                          {'customer': 9, 'vendor': 7}) == []
    assert ratchet_errors({'customer': 5}, {'customer': 6})
    assert ratchet_errors({'customer': 6}, {'customer': 5})
    assert ratchet_errors({'customer': 5}, {'customer': 5},
                          {'customer': 4})
    assert ratchet_errors({'customer': 5}, {})
    # Newly scanned root absent from base is not widening.
    assert ratchet_errors({'kraveo': 3}, {'kraveo': 3},
                          {'customer': 9}) == []
    assert parse_ceilings(
        'python3 scripts/qa/dart_literals.py $base_arg customer=1 vendor=2 '
        'kraveo=3 splyzo=0') == {
            'customer': 1, 'vendor': 2, 'kraveo': 3, 'splyzo': 0}

    def count(src):
        return len(scan_source(src))

    # Basic UI call + named arg; localized strings are clean.
    assert count("Text('Hello user')") == 1
    assert count('Text("World")') == 1
    assert count("Text(strings.ok)") == 0
    assert count("label: 'Name'") == 1
    assert count("tooltip: 'Help'") == 1
    assert count("TextSpan(text: 'Span words')") == 1
    assert count("hint: 'Type here'") == 1
    # Comments never count, and // inside a string hides nothing.
    assert count("// Text('commented out')") == 0
    assert count("/* Text('blocked') */ Text('Real words')") == 1
    assert count("Text('See https://x.example now')") == 1
    assert count("final u = 'https://x.example'; Text('After url')") == 1
    # Interpolation: words count once, holes alone are clean, nested
    # literal inside interpolation counts.
    assert count("Text('Orders: $count')") == 1
    assert count("Text('${strings.orders}: $count')") == 0
    assert count("Text('$count')") == 0
    assert count("Text('${ok ? 'Yes please' : 'No thanks'}')") == 2
    # Ternary and ?? fallback branches both count.
    assert count("Text(ok ? 'Accepted now' : 'Not accepted')") == 2
    assert count("Text(name ?? 'Your account')") == 1
    assert count("label: name ?? 'Shop name'") == 1
    # Adjacent and concatenated literals are one message.
    assert count("Text('Hello ' 'there user')") == 1
    assert count("Text('Hello ' + 'there user')") == 1
    # Variables and constants followed into UI use.
    assert count("final msg = 'Something failed'; Text(msg)") == 1
    assert count("static const label = 'Shop open'; Text(label)") == 1
    assert count("const topics = ['Order issue', 'Refund'];"
                 "for (final t in topics) Text(t)") == 2
    assert count("final route = '/orders'; Text(strings.orders)") == 0
    # Fallback argument, default param, UI assignment.
    assert count("Text(field(user, 'name', 'Your account'))") == 1
    assert count("class W { const W({this.title = 'Hello there'}); }") == 1
    assert count("error = 'Describe the problem.';") == 1
    assert count("setState(() => error = 'Try again please');") == 1
    assert count("offersError = 'Could not verify offers.';") == 1
    assert count("Text('Delivering to ${field(a, 'locality', 'your site')}')") == 2
    # Label getter / switch arms.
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
    # ALL CAPS headings count; acronyms, brand, API codes do not.
    assert count("Text('BUILDING MATERIAL')") == 1
    assert count("Text('ALL')") == 1
    assert count("Text('COD')") == 0
    assert count("Text('Splyzo')") == 0
    assert count("Text('OUT_FOR_DELIVERY')") == 0
    # Trilingual picker label and Devanagari are already localized.
    assert count(r"Text('Choose language\nभाषा चुनें')") == 0
    # Label-field constructors and enum values.
    assert count("class _M { const _M(this.label, this.n);"
                 " final String label; } _M('Orders today', 3);") == 1
    assert count("enum D { add('Add stock', 'RECEIPT');"
                 " const D(this.label, this.kind);"
                 " final String label, kind; }") == 1
    assert count("final f = {'label': 'Address label'};") == 1
    assert count("final f = [('Reference', 'publicNumber')];") == 1
    # Comparison operands and dropdown values are data, not display.
    assert count("Text(status == 'FAILED' ? 'Not done' : 'Done now')") == 2
    assert count("DropdownMenuItem(value: 'DAMAGED', child: Text('Damaged'))") == 1
    # Non-UI literals are not counted.
    assert count("final x = 'some internal value'; print(x);") == 0
    assert count("call('GET', '/v1/orders');") == 0
    # confirm(context, title, body): both display strings count.
    assert count("confirm(c, 'Sign out?', 'Orders stay saved.');") == 2
    assert count("confirm(c, strings.signOut, strings.saved);") == 0
    assert count("notice(c, 'Saved now');") == 1
    # Switch-arm display literals count; codes/slugs do not.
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
    actuals = {}
    hits = {}
    for app, root in ROOTS:
        n, h = ui_literal_count(root)
        actuals[app] = n
        hits[app] = h
        print(f'{app} hard-coded UI literals: {n} '
              f'(ceiling {ceilings.get(app)})')
    errors = ratchet_errors(actuals, ceilings, base)
    for e in errors:
        print(e)
    for app in actuals:
        if ceilings.get(app) is not None and actuals[app] > ceilings[app]:
            print('\n'.join(hits[app][:40]))
    sys.exit(1 if errors else 0)
