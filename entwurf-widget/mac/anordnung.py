"""Lays our widgets out on the simulator's Home Screen: writes IconState.plist while the simulator is off.
anordnung.py UDID SEITEN   SEITEN: pages with ';', widgets of a page with ','; sizes m l x (lB: the second kind, the button); an icon count after ':' ("l:8;lB:8;m,mB:8;x:0")
Takes the entry of a widget from the file itself (one was added by hand before), so its form is always this iOS's own."""
import copy, json, os, plistlib, sys, uuid
udid, wish = sys.argv[1], sys.argv[2]
path = os.path.expanduser(f"~/Library/Developer/CoreSimulator/Devices/{udid}/data/Library/SpringBoard/IconState.plist")
state = plistlib.load(open(path, "rb"))
SIZES = {"s": "small", "m": "medium", "l": "large", "x": os.environ.get("VOLL", "extraLargePortrait")}
CELLS = {"s": 4, "m": 8, "l": 16, "x": 24}

def walk(node):
    if isinstance(node, dict):
        yield node
        for v in node.values(): yield from walk(v)
    elif isinstance(node, list):
        for v in node: yield from walk(v)
own = [d for d in walk(state) if d.get("iconType") == "custom" and "widgetprobe" in json.dumps(d, default=str)]
if not own:
    raise SystemExit("no widget of ours on the Home Screen yet")
form = own[0]
print("form:", json.dumps(form, default=str)[:900])
icons = [i for page in state["iconLists"] for i in page if isinstance(i, str)]
first = ["com.apple.mobilecal", "com.apple.mobileslideshow", "com.apple.Maps", "com.apple.reminders", "com.apple.Health", "com.apple.Fitness", "com.apple.Passbook",
         "com.apple.Preferences", "com.apple.DocumentsApp", "com.apple.MobileAddressBook", "com.apple.shortcuts", "com.apple.news", "com.apple.freeform", "com.apple.Passwords"]
icons.sort(key=lambda i: first.index(i) if i in first else 50 + ("widgetprobe" in i) * -20)
pages, left = [], list(icons)
def widget(size):
    entry, kind = copy.deepcopy(form), "Fensterplatz" + ("Knopf" if size.endswith("B") else "")
    entry["gridSize"] = SIZES[size[0]]
    for d in walk(entry):
        if "widgetIdentifier" in d: d["widgetIdentifier"] = kind
    for d in walk(entry):
        for k in ("uniqueIdentifier", "displayIdentifier"):
            if k in d: d[k] = str(uuid.uuid4()).upper()
    return entry
for page in wish.split(";"):
    names, _, count = page.partition(":")
    sizes = [s for s in names.split(",") if s]
    room = 24 - sum(CELLS[s[0]] for s in sizes)
    n = min(int(count) if count else room, room)
    take, left = left[:n], left[n:]
    pages.append([widget(s) for s in sizes] + take)
if left: pages.append(left[:24])
state["iconLists"] = pages
for key in ("listMetadata", "listUniqueIdentifiers"):
    if key in state: del state[key]
plistlib.dump(state, open(path, "wb"), fmt=plistlib.FMT_BINARY)
print("pages:", [len(p) for p in pages])
