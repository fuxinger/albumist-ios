# App Store – English (product page)

As of 26 Nov 2026: copyedited for native US English and checked against Apple's limits and
spellings; every claim re-checked against the code; then an independent second review by a US
copy editor was worked in. Replaces the version of 21 Nov.
Since 30 Nov the "Your World" map is in every build (#51), so the no-map lines are gone.
Same rules as the German page (`APP_STORE_DE.md`): Albumist works *for* the Photos
app, never against it; no absolute claims; "your photos" instead of "never a photo"; the developer
speaks as "I"; button names exactly as in the app.

Privacy wording (same as the German page): "Albumist never uploads your photos" or "No photo is
ever uploaded" (the app's words) and "all analysis happens on your iPhone", never "everything
stays on your iPhone" or "no photo ever leaves your iPhone". Place names and trip movies send
coordinates and the language for place names to Apple (on from the start, can be turned off; E30-98), the map loads
map images from Apple, and with iCloud Photos the photos are in iCloud anyway.

Wording check in the code: `Tests/AlbumistCoreTests/PromiseWordingTests.swift` compares the
place-name sentence, "No photo is ever uploaded", and the heading "A FOLDER FOR EVERY COUNTRY" word
for word with the app, and rejects a few wrong words (listed in the test). Change these only together
with the test: `.md`-only changes start no tests, so a mismatch would only show up in the next app
run. Since 21 Dec 2026 (E30-98) the app, this page, the website, and `docs/PRIVACY.md` say the same sentence about photo
locations, without a number: the trip movie may ask Apple's map service about a photo's exact place.

Style: US English (organize, favorite, color), serial comma, curly quotes (“ ” ’), Apple's
spellings and capitalization (iPhone, iPad, Mac, iCloud Photos, Photos app, Lock Screen, Dark
Mode, Reduce Motion, Larger Text, Apple Intelligence, Apple Account). No plural product names
("iPhone models", not "iPhones") and never "IPHONE" in all caps (so no all-caps heading with it).

## Fields

**Name (max 30):** `Albumist – Photo Organizer` (26)
Alternative if search data after launch says "organizer" is too crowded: `Albumist – Trip Photo Albums` (28).

**Subtitle (max 30):** `Real albums for every trip` (26)

**Category:** Photo & Video (primary), Travel (secondary).

**Price:** €9.99 one-time, €6.99 at launch (decided 1 Dec 2026, E30-21, and 2 Dec 2026, E30-28; replaces €6.99 and
€4.99 of 25 Nov 2026). Apple converts the euro price for other storefronts; the price appears only in App Store
Connect.

> As of 9 Dec 2026: since E30-21 the purchase unlocks every trip as a film and unlimited albums; the first 3 trips as
> a film and the first 10 albums stay free. Since 23 Dec 2026 (A191) the launch-week text, the description, and the
> in-app purchase on this page say so too: the description must say what costs extra (App Review Guideline 2.3.2;
> `LaunchTextsTests.storeTextsNameTheFreeMovies`). Nothing of it is in App Store Connect yet; the new store page (A96,
> first as a draft for the owner) takes these sentences over.

**Promotional text (max 170). No price** (the English text shows in dozens of currencies):
- Launch week: `Launch week special: unlimited trip movies and albums for less. Pay once, no subscription. Albumist finds your trips and turns them into real albums in your Photos app.` (168)
- After: `Years of photos, finally in order. Albumist finds your trips and turns them into real albums in your Photos app. Preview first, undo anytime. Analyzed on your iPhone.` (166)

The launch-week text says *what* is cheaper: the app is a free download anyway. Swap in "After"
on the last day of the launch price.

**Keywords (max 100 bytes, no spaces, nothing from name or subtitle):**
```
sort,vacation,holiday,travel,map,countries,places,screenshots,pictures,gallery,memories,folders,city
```
(100) No "clean"/"cleanup" (draws storage-cleaner searches the app does not serve), no "journal"
(misleading). U.K.: same list.

**Description** (max 4,000; this version 3,208 characters, line breaks included):

```
Thousands of photos and not a single album? Albumist finds your trips and turns them into real albums in your Photos app. You preview everything first, and Albumist never uploads your photos.

TRIPS BECOME ALBUMS
Albumist automatically finds your trips — from long vacations to day trips, even ones from years ago — and tells them apart from everyday life at home. Trips get their own albums with clear names, like “Lake Garda, August 2026,” right in Apple’s Photos app and, with iCloud Photos, on your Mac and iPad too.

PREVIEW FIRST, THEN CREATE
Albumist shows you every album and its photos up front. Remove photos, rename albums, and split or merge trips. Nothing changes until you confirm.

CHANGED YOUR MIND?
A list shows exactly what Albumist created, and “Undo” takes it back. If anything stays, the app tells you. Albumist never deletes or edits your photos. Already have albums that fit? Albumist adds to them instead of creating duplicates.

YOUR WORLD
A map of everywhere you’ve taken photos, with countries, trips, and places as pins you can tap. “Play Trip” turns a trip into a calm movie that flies across the map from place to place and shows your photos along the way. Plus your Passport to leaf through: a stamp for every country where you’ve taken photos on a trip, ready to share as an image.

SEARCHES BECOME ALBUMS
Type “dogs Italy 2023” and Albumist shows you the matching photos. On iPhone models with Apple Intelligence, you can also search in natural language, like “the beach in Italy last summer.” Turn any search into an album.

A FOLDER FOR EVERY COUNTRY
In Photos, your trips sit in their country’s folder. Cities you’ve visited more than once get their own album, and whole countries can too, if you like. Albumist also suggests places you visit often, and you choose their names.

MORE THAN TRIPS
You also get albums for:
• Screenshots, sorted by content: orders, tickets, recipes
• Documents like invoices and receipts
• Topics like dogs, beaches, or food
• Months and years, if you want them

PRIVATE BY DESIGN
All analysis happens on your iPhone. No photo is ever uploaded, and there’s no account, no tracking, and no ads. For place names and trip movies, iOS sends photo locations (only coordinates and the language for place names) to Apple’s map service; you can turn this off in Settings.
Map images come from Apple, only for the areas the map and trip movies show. The same switch turns that off, too; then there’s no map and there are no trip movies.

KEEPS WORKING IN THE BACKGROUND
Big libraries take time. You can leave Albumist while it works: as long as iOS allows, it keeps analyzing and shows its progress on your Lock Screen. New photos get suggestions, too, and Siri can start the analysis for you or play the movie of a trip.

PAY ONCE, NO SUBSCRIPTION
Play your first 3 trips as movies and create your first 10 albums for free. Adding to an album you already have counts, too. After that, a one-time purchase unlocks unlimited trip movies and albums.

Albumist supports VoiceOver, Larger Text, Dark Mode, and Reduce Motion.

Albumist is made by an independent developer. Questions or ideas? Get in touch through the support page. I read every message.
```

What changed since 21 Nov (copyedit):
- Phrases that read as translated German were rewritten: "You see everything first", "day
  outings", "keeps them apart", "on its own", "Only for place names, iOS asks Apple, with the
  photo's location", "Then unlock Albumist once, no subscription", "Only when you tap … does
  anything change".
- "Take photos out, rename, split or merge trips" (verb without object) → parallel list.
- "SEARCH THE WAY YOU TALK" did not match the keyword example. Now both: keywords for everyone,
  natural language with Apple Intelligence (the app's own placeholder, `SearchView.swift`). The
  heading is now "SEARCHES BECOME ALBUMS": Photos can search on its own; the album made from the
  results is what Albumist adds.
- "keeps sorting" in the background suggested albums are created without consent; the app only
  analyzes in the background → "keeps analyzing". "add new photos" sounded like importing →
  "sort new photos" (matches the Siri phrase).
- Privacy: "no photo ever leaves your iPhone" → "Albumist never uploads your photos"; "iOS sends
  Apple only the location" → the app's own sentence, word for word (see below).
  "PRIVATE ON YOUR IPHONE" → "PRIVATE BY DESIGN"; "iPhones" → "iPhone models".
- Accessibility moved out of the privacy list into its own line.
- "Reach us … We read every message" → "Get in touch … I read every message", with a line before
  it that says who "I" is (one voice with the website and the press emails).
- Launch-week promo text says what is discounted; "Private on your iPhone" → "Analyzed on your
  iPhone". Keywords use the last 5 bytes (",city").
- Straight quotes → curly quotes; serial comma throughout; Apple's capitalization of Larger Text,
  Dark Mode, and Reduce Motion.

After matching the wording check in the code (26 Nov):
- The 21 Nov version had reworded three things that `PromiseWordingTests` compares word for word
  with the app; the test would have failed in the next app run. Word for word again: "No photo is
  ever uploaded", the place-name sentence (it also names the language for place names; "only
  coordinates" alone was not true), and the heading "CITIES IF YOU LIKE" (city albums only on
  request, `PlaceSettings`).
- So countries and cities get their own section before "MORE THAN TRIPS", and privacy is a short
  paragraph instead of a list, because the app's sentence is a full sentence (the lists have no
  periods).
- The sentence about photo locations is the app's own, word for word.

Same checks as the German page (Voice Control test, Family Sharing is off today, search examples
"dogs Italy 2023" and "the beach in Italy last summer" tried with the English demo library, the
second on an iPhone with Apple Intelligence; English date format of trip titles).

After matching the app in `main` (29 Nov): there is no “Create Albums Now” button anymore. The
preview says “Create Now”, and “Create” on a single suggestion card makes a new album right away
(with “Undo”). So “Nothing changes until you confirm”: true for both ways, and still true if a
button is renamed again. Siri: the shortcut opens Albumist and starts analyzing new photos
(`Shortcuts.swift`); albums are only created after the user confirms. “Later, sort new photos with
a single tap or with Siri” promised more (senior review, 29 Nov) → “New photos get suggestions,
too, and Siri can start the analysis for you.” Same in the press kit and the nomination (“checks
for new photos”).

Map (29 Nov): in 1.0, “Your World” is Apple’s flat map with pins (`App/Albumist/Map/World/`); the
globe was only in the prototype (map thread, 29 Nov). So “A map of everywhere you’ve taken
photos …” and ““Play Trip” turns a trip into a calm movie” (“Play Trip” is the button’s English
name in `Localizable.xcstrings`; “movie”, not “film”, as the app says since #55, F-09 1 Dec). “Stop by stop” and “share your world as an image” are gone:
the Passport (`Views/Passport/PassportShareView.swift`) and, since A68, a single trip (`Views/TripShare/`) can be shared as an image, not the map. Same wording
in the press kit and the nomination.

Map for everyone (30 Nov, #51): “Your World” opens the map in every build, so there are no
no-map lines or markers anymore. The Passport (the Travel Atlas until 22 Dec, E30-109) is one sentence under
YOUR WORLD: it stands beside the map on the start page, and its pages can be shared as an image (since A68 a trip too; the description does not say so yet).

New defaults for trips and countries (Fuchs, 2 Dec 2026, E30-23, A102): every trip is its own
album in its country’s folder (“Trips › Portugal”). Cities visited more than once get their own
album, never the home town; an album with all photos of a country only comes with the switch
“Countries as Separate Albums” (`PlaceSettings`). “COUNTRIES, AND CITIES IF YOU LIKE” promised the
opposite, so the heading is now “A FOLDER FOR EVERY COUNTRY”, and the website says the same.
`PromiseWordingTests` checks the texts against the app’s defaults. The character count had not been
updated for a few changes; it now counts line breaks, as App Store Connect does.

**What's New:** Not available for the first version ("This property isn’t available for the
first version of the app", App Store Connect Help, Platform version information). Template for
the first update, to be filled with real changes:
> New in this version: [one change people will notice]. Also: [improvement]. Thanks for all your
> messages. Keep them coming through the support page.

**In-app purchase** (`app.albumist.ios.unlock`):
- Display name (max 30): `Unlock Albumist` (15)
- Description (max 45): `Unlimited trip movies and albums. Pay once.` (43)

> Correction 26 Nov: the limits are 30 and 45 characters (App Store Connect Help, In-App Purchase
> information), not 35 and 55. The old description (51 characters) would have been rejected.

## Note on English locales

Enter the text as **English (U.S.)** and copy it to **English (U.K.)**. Some ASO guides say
Apple's German storefront also reads U.K. English keywords; Apple does not say so. Do not bend the
U.K. field for it; check App Analytics after launch.
