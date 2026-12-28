"""Lays our widgets out on the simulator's Home Screen: writes IconState.plist while the simulator is off.
anordnung.py UDID SEITEN   SEITEN: pages with ';', widgets of a page with ','; sizes m l x (lB: the second kind, the button); an icon count after ':' ("l:8;lB:8;m,mB:8;x:0")
The entry has the form iOS 27.2 gives its own widgets on the first page (read 28.12.2026)."""
import os, plistlib, sys, uuid
udid, wish = sys.argv[1], sys.argv[2]
path = udid if udid.endswith(".plist") else os.path.expanduser(f"~/Library/Developer/CoreSimulator/Devices/{udid}/data/Library/SpringBoard/IconState.plist")
state = plistlib.load(open(path, "rb"))
SIZES = {"m": "medium", "l": "large", "x": os.environ.get("VOLL", "extraLargePortrait")}
CELLS = {"m": 8, "l": 16, "x": 24}
FIRST = ["com.apple.mobilecal", "com.apple.mobileslideshow", "com.apple.Maps", "com.apple.reminders", "com.apple.Health", "com.apple.Passbook", "com.apple.Preferences",
         "app.albumist.widgetprobe", "com.apple.Fitness", "com.apple.news", "com.apple.DocumentsApp", "com.apple.MobileAddressBook"]
icons = [i for page in state["iconLists"] for i in page if isinstance(i, str)]
icons.sort(key=lambda i: FIRST.index(i) if i in FIRST else 50)


def widget(size):
    return {"allowsExternalSuggestions": True, "allowsSuggestions": True, "bundleIdentifier": "app.albumist.widgetprobe.widget",
            "containerBundleIdentifier": "app.albumist.widgetprobe", "displayIdentifier": str(uuid.uuid4()).upper(), "elementType": "widget",
            "gridSize": SIZES[size[0]], "iconType": "custom", "uniqueIdentifier": str(uuid.uuid4()).upper(),
            "widgetIdentifier": "Fensterplatz" + ("Knopf" if size.endswith("B") else "")}


pages, left = [], icons
for page in wish.split(";"):
    names, _, count = page.partition(":")
    sizes = [s for s in names.split(",") if s]
    room = 24 - sum(CELLS[s[0]] for s in sizes)
    n = min(int(count) if count else room, room)
    pages.append([widget(s) for s in sizes] + left[:n])
    left = left[n:]
if left:
    pages.append(left[:24])
state["iconLists"] = pages
state["listUniqueIdentifiers"] = [str(uuid.uuid4()).upper() for _ in pages]
plistlib.dump(state, open(path, "wb"), fmt=plistlib.FMT_BINARY)
print("pages:", [len(p) for p in pages])
