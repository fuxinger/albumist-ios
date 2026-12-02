"""Fails when a UI string in the app is missing from Localizable.xcstrings, has no
English translation, or breaks an English wording rule (english_rule.py: "Certain", not "Safe";
American spelling; buttons in title case), or when a test of the app target (App/AlbumistTests)
looks up a text by a key the catalog no longer has (second review of P3-09: three Mac tests
still built their expected text from the removed keys "von %lld Fotos", "%lld Orte" and
"%lld Fotos von zu Hause"), or when a footer or note is longer than about two lines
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


LONG_NOTES = '.github/long-notes.json'
# A note's look: what the modifiers right after its `Text("…")` give it.
NOTE_STYLES = ('.foregroundStyle(.noteText)', '.font(.footnote)', '.font(.caption)', '.foregroundStyle(.secondary)')
TEXT_LITERAL = re.compile(r'(?<![A-Za-z_.])Text\(\s*"((?:[^"\\]|\\.)*)"')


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


def _modifiers(src, j):
    """The modifiers of the view that ends at `src[j]`: the rest of its line and every following
    line that starts with `.` (comments and blank lines in between skipped)."""
    lines = src[j:].split('\n')
    chain = lines[0]
    for line in lines[1:]:
        stripped = line.strip()
        if stripped.startswith('.'):
            chain += stripped
        elif not stripped or stripped.startswith('//'):
            continue
        else:
            break
    return chain


def _footers(src):
    """The ranges of the `footer: { … }` closures of `src` (a section's footer)."""
    return [(m.start(), _closing(src, m.end(), '{', '}')) for m in re.finditer(r'footer:\s*\{', src)]


def long_notes(root):
    """Footers and notes longer than about two lines on an iPhone, and stale exceptions.

    Fuchs' iPhone, 2.12.2026 (I-01, I-02, I-10): the hints under a list and on cards were "zu lang
    und unverständlich". Decision 8A: a help text on a page is one or two lines, the rest is one tap
    away behind "Mehr erfahren" (`LearnMore`, whose `full:` text may be long). A note here is a
    `Text("…")` in a section's `footer: { … }`, one whose modifiers give it the note look
    (`NOTE_STYLES`), and the `short:` text of a `LearnMore`. Its length is that of its catalog key
    (each interpolation one character). Texts styled by a stack around them are not seen.

    Returns (problems, stale): problems as (file:line, length, text) beyond the limit and not
    listed in `.github/long-notes.json`; stale as the listed exceptions that no note matches any
    more (the list only shrinks: a shortened text leaves it in the same change)."""
    with open(f'{root}/{LONG_NOTES}', encoding='utf-8') as f:
        config = json.load(f)
    limit = config['limit']
    exceptions = config['exceptions']
    used = set()
    problems = []
    for path in sorted(glob.glob(f'{root}/App/Albumist/**/*.swift', recursive=True)):
        rel = os.path.relpath(path, root)
        with open(path, encoding='utf-8') as f:
            src = one_line(f.read())
        footers = _footers(src)
        for m in TEXT_LITERAL.finditer(src):
            key = key_of(m.group(1))
            if len(key) <= limit:
                continue
            before = src[max(0, m.start() - 12):m.start()]
            if re.search(r'full:\s*$', before):
                continue
            in_footer = any(a <= m.start() < b for a, b in footers)
            short = re.search(r'short:\s*$', before) is not None
            styled = any(style in _modifiers(src, _closing(src, src.index('(', m.start()) + 1)) for style in NOTE_STYLES)
            if not (in_footer or short or styled):
                continue
            listed = [i for i, e in enumerate(exceptions) if e['file'] == rel and key.startswith(e['starts'])]
            if listed:
                used.update(listed)
                continue
            problems.append((f'{rel}:{src.count(chr(10), 0, m.start()) + 1}', len(key), key))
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
          f'{len(in_tests)} missing in tests, {len(untranslated)} without English, {len(style)} English style problems, '
          f'{len(long)} long notes, {len(stale)} stale exceptions')
    return 1 if missing or in_tests or untranslated or style or long or stale else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
