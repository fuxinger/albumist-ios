"""Fails when a UI string in the app is missing from Localizable.xcstrings, has no
English translation, or breaks an English wording rule (english_rule.py: "Certain", not "Safe";
American spelling; buttons in title case), or when a test of the app target (App/AlbumistTests)
looks up a text by a key the catalog no longer has (second review of P3-09: three Mac tests
still built their expected text from the removed keys "von %lld Fotos", "%lld Orte" and
"%lld Fotos von zu Hause") or expects a text the catalog no longer has for a key (OUTDATED_TEST_STRING,
`outdated_in_tests`), or when a text looks up a number where the catalog has text, or the other way round
(WRONG_KIND, `wrong_kinds`), or when a footer or note is longer than about two lines
(LONG_NOTE, `long_notes`). Usage: python3 check_strings.py <repo root>"""
import json, os, re, sys, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import english_rule

CATALOG = 'App/Albumist/Resources/Localizable.xcstrings'
pat = re.compile(r'(?:(?:Text|Button|Label|Section|navigationTitle|Toggle|TextField|NavigationLink|ContentUnavailableView|Picker|confirmationDialog|LabeledContent|LocalizedStringKey|accessibilityLabel|Link|Tab|alert|IntentDescription)\(|String\(localized: |LocalizedStringResource = |TypeDisplayRepresentation \{ |dialog: |shortTitle: |@Parameter\(title: )\s*"((?:[^"\\]|\\.)*)"')
# In the tests only what they look up in the catalog: `String(localized: "…")`, a `Text("…")`
# (not `recognizedText("…")` or other test data) and `localizedString(forKey: "…")`.
test_pat = re.compile(r'(?:String\(localized: |(?<![A-Za-z_.])Text\()\s*"((?:[^"\\]|\\.)*)"')
test_key_pat = re.compile(r'localizedString\(forKey: "((?:[^"\\]|\\.)*)"')
# A multi-line literal (`"""` on lines of their own), for a text too long for one line of code.
MULTI_LINE = re.compile(r'"""[ \t]*\n(.*?)\n([ \t]*)"""', re.S)
INTERPOLATION = re.compile(r'\\\((?:[^()]|\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\))*\)')


def one_line(src):
    """The source with each multi-line literal written as the one-line literal of the same text.

    Its lines lose the indentation of the closing quotes; a line ending in a backslash goes on
    without a line break (the way a long text is wrapped), any other line ends in `\\n`. The
    newlines it took follow the literal, so the lines after it keep their numbers."""
    def joined(m):
        indent, lines, text = m.group(2), m.group(1).split('\n'), ''
        for number, line in enumerate(lines, 1):
            line = line[len(indent):] if line.startswith(indent) else line.lstrip()
            if (len(line) - len(line.rstrip('\\'))) % 2:
                text += line[:-1]
            else:
                text += line + ('\\n' if number < len(lines) else '')
        return '"' + re.sub(r'(?<!\\)"', '\\"', text) + '"' + '\n' * m.group(0).count('\n')
    return MULTI_LINE.sub(joined, src)


def norm(k):
    k = k.replace('%%', '%')
    k = re.sub(r'%(lld|ld|d|@|f|\.\d+f)', '#', k)
    return k


def load(root):
    return json.load(open(f'{root}/{CATALOG}'))


def key_of(literal):
    """The catalog key a Swift literal stands for, every interpolation as `#`."""
    return INTERPOLATION.sub('#', literal).replace('\\"', '"')


PLACEHOLDER = re.compile(r'%(?:\d+\$)?(lld|@|\.?\d*f)')
# What a source shows of an interpolation's kind. A number is "%lld", formatted text "%@": "%lld von %lld" is another key than
# "%@ von %@", and iOS shows the key itself when it finds none ("9 von 195" in the English passport, Mac run 51079186577).
WHOLE_NUMBER = re.compile(r'(?:\bcount|\w+Count|\.count [+-] \d+|^\d+)$')
SURELY_TEXT = re.compile(r'\.formatted\((?:[^()]|\([^()]*\))*\)$|^String\(|, format: ')
# Names a file declares as text, whatever they are called (`let photoCount: Text`): there the name says nothing.
TEXT_NAME = re.compile(r'\b(?:let|var)\s+(\w+)\s*(?::\s*(?:Text|String)\b|=\s*(?:Text|String)\()')
# "9 von 195" is made of numbers: here a kind that the source does not show counts as wrong, the source has to say `.formatted()`.
OF_NUMBERS = '%@ von %@'


def kinds_of(literal, texts=()):
    """Per interpolation of a Swift literal its source and 'lld', '@', or None where the file does not show it."""
    inner = [m.group(0)[2:-1].strip() for m in INTERPOLATION.finditer(literal)]
    return [(i, '@' if SURELY_TEXT.search(i) else 'lld' if WHOLE_NUMBER.search(i) and i not in texts else None) for i in inner]


def fits(literal, catalog_keys, texts=()):
    """Whether one of the catalog's keys of the same words has the kinds the literal shows."""
    kinds = kinds_of(literal, texts)
    for key in catalog_keys:
        there = PLACEHOLDER.findall(key.replace('%%', ''))
        if len(there) != len(kinds): return True
        if OF_NUMBERS in key and any(kind is None and p == '@' for (_, kind), p in zip(kinds, there)): continue
        # The same expression is the same kind wherever it stands in one text.
        same = {}
        if all(kind in (None, p) and same.setdefault(source, p) == p for (source, kind), p in zip(kinds, there)): return True
    return False


def wrong_kinds(root, catalog_keys):
    """Texts of the app and of its unit tests whose words are in the catalog but not with their kinds, as (file:line, key looked up,
    the catalog's keys). Without this iOS shows the German key in English, and no other check sees it."""
    of_words = {}
    for key in catalog_keys: of_words.setdefault(norm(key), []).append(key)
    found = []
    for folder, pattern in (('Albumist', pat), ('AlbumistTests', test_pat)):
        for f in sorted(glob.glob(f'{root}/App/{folder}/**/*.swift', recursive=True)):
            src = one_line(open(f).read())
            texts = set(TEXT_NAME.findall(src))
            for m in pattern.finditer(src):
                keys = of_words.get(norm(key_of(m.group(1))))
                if keys is None or fits(m.group(1), keys, texts): continue
                kinds = iter(kinds_of(m.group(1), texts))
                looked_up = INTERPOLATION.sub(lambda _: '%' + (next(kinds)[1] or '?'), m.group(1)).replace('\\"', '"')
                found.append((f'{os.path.relpath(f, root)}:{src.count(chr(10), 0, m.start(1)) + 1}', looked_up, keys))
    return found


def missing_in_app(root, keys):
    missing = {}
    for f in glob.glob(f'{root}/App/Albumist/**/*.swift', recursive=True):
        src = one_line(open(f).read())
        for m in pat.finditer(src):
            lit = m.group(1)
            if not re.search(r'[A-Za-zÄÖÜäöü]', lit): continue
            k = key_of(lit)
            if norm(k) not in keys:
                missing.setdefault(k, f.split('/')[-1])
    return missing


def missing_in_tests(root, catalog_keys):
    """Keys the app's unit tests look up that are not in the catalog, as (file:line, key).

    A missing key does not fail the lookup: iOS shows the key itself, so the test compares the
    app's text with a German key and fails on the Mac, or (in English) passes for the wrong
    reason."""
    keys = {norm(k) for k in catalog_keys}
    found = []
    for f in sorted(glob.glob(f'{root}/App/AlbumistTests/**/*.swift', recursive=True)):
        src = one_line(open(f).read())
        def where(m):
            return f'{os.path.relpath(f, root)}:{src.count(chr(10), 0, m.start()) + 1}'
        for m in test_pat.finditer(src):
            k = key_of(m.group(1))
            if not re.search(r'[A-Za-zÄÖÜäöü]', k): continue
            if norm(k) not in keys:
                found.append((where(m), k))
        for m in test_key_pat.finditer(src):
            k = m.group(1).replace('\\"', '"')
            # Dotted names are UserDefaults keys, not texts.
            if re.fullmatch(r'[\w.]+', k) and '.' in k: continue
            if k not in catalog_keys:
                found.append((where(m), k))
    return found


# `x.localizedString(forKey: "…", value: nil, table: nil) == "…"`, also with the comparison on the next line.
expected_pat = re.compile(r'localizedString\(forKey: "((?:[^"\\]|\\.)*)", value: nil, table: nil\)\s*==\s*"((?:[^"\\]|\\.)*)"')


def outdated_in_tests(root, strings):
    """Texts the app's unit tests expect for a key and that the catalog no longer has, as (file:line, key, expected, there).

    These tests run on a Mac only, at night: #276 (28.12.2026) wrote "Don’t set a home" with a real apostrophe, the test
    still expected "Don't", and nothing before main said so (Mac proof 52301634833)."""
    found = []
    for f in sorted(glob.glob(f'{root}/App/AlbumistTests/**/*.swift', recursive=True)):
        src = one_line(open(f).read())
        for m in expected_pat.finditer(src):
            key, expected = (g.replace('\\"', '"') for g in m.groups())
            if key not in strings: continue
            # A text in German is its key, unless the catalog says otherwise.
            units = {lang: entry.get('stringUnit', {}).get('value')
                     for lang, entry in strings[key].get('localizations', {}).items()}
            there = {units.get('de') or key, units.get('en')} - {None}
            if expected not in there:
                found.append((f'{os.path.relpath(f, root)}:{src.count(chr(10), 0, m.start()) + 1}', key, expected, sorted(there)))
    return found


LONG_NOTES = '.github/long-notes.json'
# A note's look, given by the modifiers right after its text or after a stack or group around it:
# the footnote and caption fonts (also with a weight) and the grey of notes.
NOTE_STYLE = re.compile(r'\.font\(\.(?:footnote|caption2?)\b|\.foregroundStyle\((?:Theme)?\.(?:noteText|secondary)\)')
TEXT_LITERAL = re.compile(r'(?<![A-Za-z_.])(?:Text|LocalizedStringKey)\(\s*"((?:[^"\\]|\\.)*)"')
# A stack or group: the modifiers after its closing brace style every text in it.
CONTAINER = re.compile(r'\b(?:Group|[HVZ]Stack|Lazy[HV]Stack)\s*(?:\((?:[^()]|\([^()]*\))*\))?\s*$')
# Texts that are no part of what a note shows: the sheet behind "Mehr erfahren" and its title,
# and what VoiceOver says.
NOT_SHOWN = re.compile(r'(?:\bfull:|\btitle:|\.accessibility\w*\()\s*$')


def _closing(src, i, open_char='(', close_char=')'):
    """The index after the bracket that closes the one opened just before `src[i]`, strings skipped."""
    depth, j, in_string = 1, i, False
    while j < len(src) and depth:
        c = src[j]
        if in_string:
            if c == '\\':
                j += 2
                continue
            if c == '"':
                in_string = False
        elif c == '"':
            in_string = True
        elif c == open_char:
            depth += 1
        elif c == close_char:
            depth -= 1
        j += 1
    return j


def _string_end(src, i):
    """The index after the string literal that starts at `src[i]` (a quote)."""
    j = i + 1
    while j < len(src):
        if src[j] == '\\':
            j += 2
            continue
        if src[j] == '"':
            return j + 1
        j += 1
    return j


def _skip_comment(src, i):
    """The end of the line comment at `src[i]`, or `i` when none starts there."""
    if not src.startswith('//', i):
        return i
    end = src.find('\n', i)
    return len(src) if end < 0 else end


def _blocks(src):
    """Every `{ … }` of `src`: the index of its opening brace to that of its closing one."""
    blocks, stack, i = {}, [], 0
    while i < len(src):
        c = src[i]
        if c == '"':
            i = _string_end(src, i)
            continue
        if _skip_comment(src, i) != i:
            i = _skip_comment(src, i)
            continue
        if c == '{':
            stack.append(i)
        elif c == '}' and stack:
            blocks[stack.pop()] = i
        i += 1
    return blocks


def _head(src, k):
    """What a block that opens at `src[k]` belongs to: the call before its brace with all its
    arguments (`VStack(alignment: .leading)`, over lines), else the line before the brace."""
    j = k
    while j > 0 and src[j - 1] in ' \t\n':
        j -= 1
    start = j
    if j > 0 and src[j - 1] == ')':
        depth, start = 0, j - 1
        while start >= 0:
            if src[start] == ')':
                depth += 1
            elif src[start] == '(':
                depth -= 1
                if depth == 0:
                    break
            start -= 1
    return src[src.rfind('\n', 0, max(start, 0)) + 1:j]


def _chain(src, j):
    """The modifiers of the view that ends just before `src[j]`: each `.name(…)` that follows,
    over lines, comments skipped. A closure after one (`.sheet { … }`) is passed over: what is
    in it is another view."""
    chain = ''
    while True:
        k = j
        while True:
            while k < len(src) and src[k] in ' \t\n':
                k += 1
            if _skip_comment(src, k) == k:
                break
            k = _skip_comment(src, k)
        m = re.compile(r'\.[A-Za-z_]\w*').match(src, k)
        if not m:
            return chain
        end = m.end()
        if src.startswith('(', end):
            end = _closing(src, end + 1)
        chain += src[k:end]
        after = end
        while after < len(src) and src[after] in ' \t':
            after += 1
        if src.startswith('{', after):
            end = _closing(src, after + 1, '{', '}')
        j = end


def _cases(src, a, b):
    """The parts of a `switch` between `src[a]` and `src[b]`: what each `case …:` and
    `default:` shows."""
    labels, depth, i = [], 0, a
    while i < b:
        c = src[i]
        if c == '"':
            i = _string_end(src, i)
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        elif depth == 0 and re.match(r'(?:case|default)\b', src[i:i + 8]) and not re.match(r'[\w.]', src[i - 1]):
            colon = i
            while colon < b and src[colon] != ':':
                colon = _closing(src, colon + 1) if src[colon] == '(' else colon + 1
            labels.append((i, colon + 1))
            i = colon + 1
            continue
        i += 1
    return [(labels[n][1], labels[n + 1][0] if n + 1 < len(labels) else b) for n in range(len(labels))] or [(a, b)]


def _shown(src, a, b, blocks):
    """The most characters the texts between `src[a]` and `src[b]` show at once, and where the
    first of them starts: their keys added up (each interpolation one character), of a `switch`
    only its longest case, of an `if` only its longest branch."""
    total, first, i = 0, None, a
    while i < b:
        c = src[i]
        m = TEXT_LITERAL.match(src, i) if c in 'TL' else None
        if m:
            if not NOT_SHOWN.search(src[max(0, i - 200):i]):
                total += len(key_of(m.group(1)))
                first = i if first is None else first
            i = m.end()
            continue
        if c == '"':
            i = _string_end(src, i)
            continue
        if _skip_comment(src, i) != i:
            i = _skip_comment(src, i)
            continue
        if c != '{' or i not in blocks:
            i += 1
            continue
        head = _head(src, i)
        if re.search(r'\bswitch\b', head):
            parts = [_shown(src, x, y, blocks) for x, y in _cases(src, i + 1, blocks[i])]
            i = blocks[i] + 1
        elif re.search(r'\bif\b', head):
            parts = [_shown(src, i + 1, blocks[i], blocks)]
            i = blocks[i] + 1
            while True:
                other = re.compile(r'\s*else\b[^{]*\{').match(src, i)
                if not other or other.end() - 1 not in blocks:
                    break
                brace = other.end() - 1
                parts.append(_shown(src, brace + 1, blocks[brace], blocks))
                i = blocks[brace] + 1
        else:
            parts = [_shown(src, i + 1, blocks[i], blocks)]
            i = blocks[i] + 1
        length, start = max(parts, key=lambda part: part[0])
        total += length
        first = start if first is None else first
    return total, first


def _notes(src, blocks):
    """The blocks of `src` that are notes, outermost only: a section's `footer: { … }`, and a
    stack or group whose modifiers give it the note look."""
    found = []
    for o in sorted(blocks):
        if any(a < o < b for a, b in found):
            continue
        head = _head(src, o)
        if re.search(r'\bfooter:\s*$', head) or (CONTAINER.search(head) and NOTE_STYLE.search(_chain(src, blocks[o] + 1))):
            found.append((o, blocks[o]))
    return found


def long_notes(root):
    """Footers and notes longer than about two lines on an iPhone, and stale exceptions.

    Fuchs' iPhone, 2.12.2026 (I-01, I-02, I-10): the hints under a list and on cards were "zu lang
    und unverständlich". Decision 8A: a help text on a page is one or two lines, the rest is one tap
    away behind "Mehr erfahren" (`LearnMore`, whose `full:` text may be long). A note is a section's
    `footer: { … }`, a stack or group whose modifiers give it the note look (`NOTE_STYLE`, as the
    old card "Zuhause geändert" had, I-10), a `Text("…")` with that look of its own, and the
    `short:` text of a `LearnMore`. Its length is what it shows at once: the keys of its texts added
    up (each interpolation one character), of a `switch` the longest case, of an `if` the longest
    branch. The limit is about two lines of a footer on the smallest iPhone (13 pt, 311 pt wide).
    A text worked out in code (`Text(explanation.full)`) has no length here: the tests of its place
    keep it short (`ShortHintsSourceTests` for "Sortiert", I-02).

    Returns (problems, stale): problems as (file:line, length, text of the note's first literal)
    beyond the limit and not listed in `.github/long-notes.json`; stale as the listed exceptions
    that no note matches any more (the list only shrinks: a shortened text leaves it in the same
    change)."""
    with open(f'{root}/{LONG_NOTES}', encoding='utf-8') as f:
        config = json.load(f)
    limit = config['limit']
    exceptions = config['exceptions']
    used = set()
    problems = []

    def check(rel, src, length, at):
        key = key_of(TEXT_LITERAL.match(src, at).group(1))
        listed = [i for i, e in enumerate(exceptions) if e['file'] == rel and key.startswith(e['starts'])]
        if listed:
            used.update(listed)
        elif length > limit:
            problems.append((f'{rel}:{src.count(chr(10), 0, at) + 1}', length, key))

    for path in sorted(glob.glob(f'{root}/App/Albumist/**/*.swift', recursive=True)):
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8') as f:
            src = one_line(f.read())
        blocks = _blocks(src)
        notes = _notes(src, blocks)
        for o, c in notes:
            length, first = _shown(src, o + 1, c, blocks)
            if first is not None and length > limit:
                check(rel, src, length, first)
        for m in TEXT_LITERAL.finditer(src):
            if any(o < m.start() < c for o, c in notes):
                continue
            length = len(key_of(m.group(1)))
            before = src[max(0, m.start() - 200):m.start()]
            if length <= limit or NOT_SHOWN.search(before):
                continue
            short = re.search(r'\bshort:\s*$', before) is not None
            if short or NOTE_STYLE.search(_chain(src, _closing(src, src.index('(', m.start()) + 1))):
                check(rel, src, length, m.start())
    stale = [e for i, e in enumerate(exceptions) if i not in used]
    return problems, stale


def main(root):
    cat = load(root)
    keys = {norm(k): k for k in cat['strings']}
    missing = missing_in_app(root, keys)
    for k, f in sorted(missing.items(), key=lambda x: x[1]):
        print(f'MISSING_STRING {f} | {k}')
    in_tests = missing_in_tests(root, set(cat['strings']))
    for place, k in in_tests:
        print(f'MISSING_TEST_STRING {place} | {k}')
    outdated = outdated_in_tests(root, cat['strings'])
    for place, k, expected, there in outdated:
        print(f'OUTDATED_TEST_STRING {place} | expects „{expected}“ for „{k}“, the catalog has '
              f'{", ".join(f"„{t}“" for t in there)}')
    wrong = wrong_kinds(root, cat['strings'])
    for place, k, there in wrong:
        print(f'WRONG_KIND {place} | looks up „{k}“, the catalog has {", ".join(f"„{t}“" for t in there)}: a number is %lld, '
              f'with .formatted() it is %@')
    # Every catalog entry needs English; German plural forms are optional.
    untranslated = [k for k, v in cat['strings'].items()
                    if v.get('shouldTranslate', True) and 'en' not in v.get('localizations', {})]
    for k in untranslated:
        print(f'NO_ENGLISH | {k}')
    style = english_rule.offenders(root)
    for k, v, problem in style:
        print(f'ENGLISH_STYLE | {k} | {v} | {problem}')
    long, stale = long_notes(root)
    for place, length, k in long:
        print(f'LONG_NOTE {place} | {length} characters: say it in one or two lines, the rest behind „Mehr erfahren“ '
              f'(LearnMore) | {k}')
    for e in stale:
        print(f'LONG_NOTE_STALE {e["file"]} | no long note starts with „{e["starts"]}“ any more: '
              f'remove it from {LONG_NOTES}')
    print(f'STRINGS_CHECKED {len(cat["strings"])} catalog entries, {len(missing)} missing, '
          f'{len(in_tests)} missing in tests, {len(outdated)} outdated in tests, {len(wrong)} of the wrong kind, {len(untranslated)} without English, {len(style)} English style problems, '
          f'{len(long)} long notes, {len(stale)} stale exceptions')
    return 1 if missing or in_tests or outdated or wrong or untranslated or style or long or stale else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
