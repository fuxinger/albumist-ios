import Foundation

/// Names from the user's own library the parser recognizes: places, countries, merchants,
/// albums, named people and pets, places the user named and every Vision label that occurs.
public struct SearchVocabulary: Sendable {
    struct Name: Sendable {
        var criterion: SearchCriterion
        var kind: SearchToken.Kind
        var german: String
        var english: String
        var dimension: String?
        var importance: Int
        var alsoText = false
    }

    /// Folded key ("new-york") → what it can mean.
    var names: [String: [Name]] = [:]
    /// Vision identifiers that occur in the library, by key ("palm-tree" → "palm_tree"), so
    /// any label the classifier knows can be searched in English.
    var labels: [String: String] = [:]
    var maxWords = 1

    mutating func add(_ key: String, _ name: Name) {
        guard !key.isEmpty else { return }
        names[key, default: []].append(name)
        maxWords = max(maxWords, key.split(separator: "-").count)
    }
}

/// Everything the search needs, prepared once per library state: photos in date order
/// (newest first), calendar fields, posting lists per place, label, document type and so on,
/// and a term index over the recognized text. A search then only combines bitsets, which
/// keeps it far below 100 ms for 50,000 photos.
public struct SearchIndex: Sendable {
    public let calendar: Calendar
    public let count: Int
    let ids: [AssetID]
    /// Photos with a capture date (they come first, newest first; undated photos come last).
    let datedCount: Int
    /// The dated photos' positions in the order of their own clocks (`LocalTime.wallClock`,
    /// review P1-15), and those clocks: "Januar 2026" or "gestern" are the days on the clock where
    /// each photo was taken, also when the iPhone is set to another time zone.
    let wallOrder: [Int32]
    let walls: [Double]
    let years: [Int16]
    let months: [UInt8]
    let days: [UInt8]
    let weekdays: [UInt8]
    let yearRange: ClosedRange<Int>?
    let favorites: Bitset
    let located: Bitset
    let postings: [Key: [Int32]]
    /// Categories at "likely" or better, for ranking.
    let strongCategories: [String: [Int32]]
    /// Sorted folded words of the recognized text and the photos they occur in.
    let terms: [String]
    let termPostings: [[Int32]]
    /// Photos taken in a country that was not home at their date ("Ausland"), by the same
    /// source of truth as trips and suggestions (`HomeSettings.home(at:)` through `HomeContext`).
    let abroad: Bitset
    let vocabulary: SearchVocabulary
    /// The videos (I-12): a count of nothing but videos says "Videos", not "Fotos".
    let videos: Bitset
    /// Autocomplete candidates with their photo counts.
    private(set) var suggestionPool: [SuggestionCandidate] = []

    enum Key: Hashable, Sendable {
        case country(String), place(String), category(String), label(String), document(DocumentType), anyDocument, screenshot(String)
        case merchant(String), orderNumber, invoiceNumber, messenger(MessengerApp), trip, frequent(AlbumistID), group(AlbumistID)
        case album(CollectionID), kind(MediaKind), subtype(UInt32)
    }

    struct SuggestionCandidate: Sendable {
        var keys: [String]          // folded forms the typed prefix is compared with
        var englishKeys: Set<String>
        var german: String
        var english: String
        var kind: SearchToken.Kind
        var count: Int
        /// Offered on the empty search field (`featuredSuggestions`).
        var startingPoint = true
        /// Everything it finds is a video (`SearchSuggestion.videos`, I-12).
        var videos = false
    }

    /// `namedPlaces`: the places the user named (`NamedPlace.resolve`), found by their names;
    /// frequent places add the name they carry themselves (`FrequentPlace.userName`).
    public init(facts: [AssetFacts], inventory: CollectionInventory = CollectionInventory(), groups: [ObservationGroup] = [],
                frequentPlaces: [FrequentPlace] = [], namedPlaces: [NamedPlace] = [], home: HomeSettings = HomeSettings(),
                calendar: Calendar = .albumistDefault) {
        self.calendar = calendar
        // Newest first, like the photo grid; equal dates by id so the order is stable.
        let sorted = facts.sorted {
            let a = $0.asset.creationDate ?? .distantPast, b = $1.asset.creationDate ?? .distantPast
            return a != b ? a > b : $0.id > $1.id
        }
        count = sorted.count
        ids = sorted.map(\.id)

        // Calendar fields once per day instead of once per photo: Calendar is slow and
        // photos come in bursts. The fields of a photo's own clock (review P1-15).
        var years = [Int16](repeating: 0, count: sorted.count), months = [UInt8](repeating: 0, count: sorted.count)
        var days = [UInt8](repeating: 0, count: sorted.count), weekdays = [UInt8](repeating: 0, count: sorted.count)
        var walls: [(position: Int32, wall: Double)] = []
        walls.reserveCapacity(sorted.count)
        let wallCalendar = LocalTime.wallCalendar(calendar)
        var currentDay: Int?
        var fields: (Int16, UInt8, UInt8, UInt8) = (0, 0, 0, 0)
        var datedCount = 0
        for (i, f) in sorted.enumerated() {
            guard let wall = f.wallClock(or: calendar.timeZone) else { continue }
            datedCount = i + 1
            walls.append((Int32(i), wall.timeIntervalSinceReferenceDate))
            let day = LocalTime.day(wall)
            if currentDay != day {
                currentDay = day
                let c = wallCalendar.dateComponents([.year, .month, .day, .weekday], from: wall)
                // A photo may carry any date (a camera without a clock): a year too large for the index ends no app.
                fields = (Int16(clamping: c.year ?? 0), UInt8(c.month ?? 0), UInt8(c.day ?? 0), UInt8(c.weekday ?? 0))
            }
            (years[i], months[i], days[i], weekdays[i]) = fields
        }
        walls.sort { $0.wall != $1.wall ? $0.wall < $1.wall : $0.position < $1.position }
        self.datedCount = datedCount
        wallOrder = walls.map(\.position)
        self.walls = walls.map(\.wall)
        self.years = years
        self.months = months
        self.days = days
        self.weekdays = weekdays
        let presentYears = years.filter { $0 > 0 }
        yearRange = presentYears.min().map { Int($0)...Int(presentYears.max()!) }

        var postings: [Key: [Int32]] = [:]
        var strong: [String: [Int32]] = [:]
        var favorites = Bitset(count: sorted.count), located = Bitset(count: sorted.count)
        var vocabulary = SearchVocabulary()
        var placeNames: [String: String] = [:]              // key → display name as stored
        var countryNames: [String: [String: Int]] = [:]     // code → display name → photos
        var areaPhotos: [String: Int] = [:]                 // "disputed-<id>" → photos (no country code)
        var merchantNames: [String: String] = [:]
        var termSets: [String: [Int32]] = [:]
        for (i, f) in sorted.enumerated() {
            let p = Int32(i)
            func post(_ key: Key) { postings[key, default: []].append(p) }
            post(.kind(f.asset.kind))
            var bits = f.asset.subtypes.rawValue
            while bits != 0 {
                let bit = bits & (~bits + 1)
                post(.subtype(bit))
                bits &= bits - 1
            }
            if f.asset.isFavorite { favorites.insert(i) }
            if f.asset.usableLocation != nil { located.insert(i) }
            if let place = f.gpsPlace {
                if let code = place.isoCountryCode {
                    post(.country(code))
                    if let name = place.country { countryNames[code, default: [:]][name, default: 0] += 1 }
                } else if let area = place.disputedArea {
                    areaPhotos["disputed-" + area, default: 0] += 1
                }
                var seen = Set<String>()
                // A disputed area ("Krim") has no country code; its name is found like a place's.
                for name in [place.locality, place.subLocality, place.administrativeArea, place.subAdministrativeArea,
                             place.inlandWater, place.ocean, place.areaOfInterest,
                             place.disputedArea != nil ? place.country : nil].compactMap({ $0 }) {
                    let key = SearchText.key(name)
                    guard !key.isEmpty, seen.insert(key).inserted else { continue }
                    post(.place(key))
                    if placeNames[key] == nil { placeNames[key] = name }
                }
            }
            // A category also counts for its parents ("vehicle.car" is a "vehicle").
            var categories = Set<String>(), sure = Set<String>()
            for (id, reliability) in f.categories where reliability >= .plausible {
                var parts = id.split(separator: ".").map(String.init)
                while !parts.isEmpty {
                    let key = parts.joined(separator: ".")
                    categories.insert(key)
                    if reliability >= .likely { sure.insert(key) }
                    parts.removeLast()
                }
            }
            for c in categories { post(.category(c)) }
            for c in sure { strong[c, default: []].append(p) }
            for label in f.keywords { post(.label(label)) }
            // A card or ID without a document type (`.other`) only keeps it out of previews: the
            // search finds it as before, by its text, not as a document.
            if let document = f.document, document.type != .other {
                post(.anyDocument)
                post(.document(document.type))
                if let merchant = document.merchant {
                    let key = SearchText.key(merchant)
                    post(.merchant(key))
                    if merchantNames[key] == nil { merchantNames[key] = merchant }
                }
                if document.orderNumber != nil { post(.orderNumber) }
                if document.invoiceNumber != nil { post(.invoiceNumber) }
            }
            for category in f.textCategories { post(.screenshot(category)) }
            if let messenger = f.messenger, messenger.app != .unknown { post(.messenger(messenger.app)) }
            if f.tripID != nil { post(.trip) }
            if let frequent = f.frequentPlaceID { post(.frequent(frequent)) }
            for group in f.groupIDs { post(.group(group)) }
            for album in f.albumIDs { post(.album(album)) }
            if let text = f.recognizedText, !text.isEmpty {
                for term in Set(SearchText.words(text)) where term.count >= 2 { termSets[term, default: []].append(p) }
            }
        }
        let named = Self.namedPlaces(namedPlaces, frequentPlaces: frequentPlaces, sorted: sorted, postings: &postings)
        self.favorites = favorites
        self.located = located
        self.postings = postings
        videos = Bitset(count: sorted.count, positions: postings[.kind(.video)] ?? [])
        strongCategories = strong
        terms = termSets.keys.sorted()
        termPostings = terms.map { termSets[$0]! }
        // "Ausland": the home country of each photo's date. Where the detection decides, its
        // everyday countries (as for the suggestions, from the photos outside trips); with none
        // known, or with "Kein Zuhause", the country with the most photos, as before.
        // The country the user has moved to is home from that day on, before it is an everyday one (`NewHome`, Z732).
        // A disputed area counts like a country here (second review of 752ba07: a library at
        // home in Taiwan had its photos at home as "Ausland", or none).
        let photosPerCountry = countryNames.keys.map { ($0, postings[.country($0)]?.count ?? 0) } + areaPhotos.map { ($0.key, $0.value) }
        let mostPhotos = photosPerCountry.max { a, b in (a.1, b.0) < (b.1, a.0) }?.0
        let homeContext = HomeContext(settings: home, profile: LibraryProfile(facts: facts.filter { $0.tripID == nil }, trips: []), facts: facts)
        var abroad = Bitset(count: sorted.count)
        var countryKeys: [String: PlaceKey] = [:]
        for (i, f) in sorted.enumerated() {
            guard let place = f.gpsPlace, let code = place.isoCountryCode ?? place.disputedArea.map({ "disputed-" + $0 }) else { continue }
            let key: PlaceKey
            if let known = countryKeys[code] {
                key = known
            } else {
                guard let made = place.key(at: .country) else { continue }
                key = made
                countryKeys[code] = made
            }
            let date = f.asset.creationDate
            let atHome: Bool
            switch home.home(at: date) {
            case .chosen: atHome = homeContext.isHome(key, at: date)
            case .detected where homeContext.isNewHome(key, at: date): atHome = true
            case .detected where !homeContext.profile.everydayPlaces.isEmpty: atHome = homeContext.isHome(key, at: date)
            case .detected, .none: atHome = code == mostPhotos
            }
            if !atHome { abroad.insert(i) }
        }
        self.abroad = abroad

        // MARK: Vocabulary
        func photos(_ key: Key) -> Int { postings[key]?.count ?? 0 }
        let lexicon = SearchLexicon.shared

        // Places, with exonyms in both directions: "Munich" finds München, "Rom" finds Rome
        // when the phone geocoded in English, and mixed-language libraries meet in one name.
        var aliases: [String: Set<String>] = [:]
        for key in placeNames.keys { aliases[key, default: []].insert(key) }
        for group in Exonyms.groups {
            let present = group.filter { placeNames[$0] != nil }
            guard !present.isEmpty else { continue }
            for member in group { aliases[member, default: []].formUnion(present) }
        }
        // "Garmisch" for "Garmisch-Partenkirchen", "Frankfurt" for "Frankfurt am Main".
        for (key, _) in placeNames {
            let parts = key.split(separator: "-").map(String.init)
            guard parts.count > 1, let first = parts.first, first.count >= 4, !SearchLexicon.stopwords.contains(first),
                  placeNames[first] == nil, lexicon.lookup(first).isEmpty else { continue }
            aliases[first, default: []].insert(key)
        }
        for (alias, targets) in aliases {
            let ordered = targets.sorted { photos(.place($0)) > photos(.place($1)) }
            let display = placeNames[alias] ?? placeNames[ordered[0]] ?? alias
            vocabulary.add(alias, .init(criterion: ordered.count == 1 ? .place(ordered[0]) : .any(ordered.map { .place($0) }),
                                        kind: .place, german: display, english: display, dimension: "place", importance: 6))
        }
        // Places the user named (review G1-05), ahead of the albums: an album made with the name
        // later is the same term and keeps it a place, also in a name with a date word ("Haus
        // Sommer" is the place, not a house in summer).
        for (key, ids) in named.ids {
            let name = named.names[key] ?? key
            vocabulary.add(key, .init(criterion: ids.count == 1 ? .frequentPlace(ids[0]) : .any(ids.map { .frequentPlace($0) }),
                                      kind: .place, german: name, english: name, dimension: "place", importance: 6))
        }

        // Countries: the names in the library, all German and English country names, aliases.
        for (code, names) in countryNames {
            let display = names.max { $0.value < $1.value }!.key
            for name in names.keys {
                vocabulary.add(SearchText.key(name), .init(criterion: .country(code), kind: .country, german: display, english: display,
                                                           dimension: "country", importance: 6))
            }
        }
        for (key, code) in CountryNames.all where vocabulary.names[key]?.contains(where: { $0.criterion == .country(code) }) != true {
            let library = countryNames[code]?.max { $0.value < $1.value }?.key
            vocabulary.add(key, .init(criterion: .country(code), kind: .country, german: library ?? CountryNames.name(code, english: false),
                                      english: library ?? CountryNames.name(code, english: true), dimension: "country", importance: 6))
        }

        for (key, name) in merchantNames {
            let display = name.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            vocabulary.add(key, .init(criterion: .merchant(key), kind: .merchant, german: display, english: display, dimension: "merchant",
                                      importance: 4, alsoText: true))
        }
        // "DB" for Deutsche Bahn.
        let rail = ["deutsche-bahn", "db-fernverkehr", "db-regio"].filter { merchantNames[$0] != nil }
        if !rail.isEmpty {
            vocabulary.add("db", .init(criterion: .any(rail.map { .merchant($0) }), kind: .merchant, german: "Deutsche Bahn", english: "Deutsche Bahn",
                                       dimension: "merchant", importance: 4, alsoText: true))
        }
        for album in inventory.albums where !album.title.isEmpty {
            vocabulary.add(SearchText.key(album.title), .init(criterion: .album(album.id), kind: .album, german: album.title, english: album.title, importance: 4))
        }
        for group in groups where group.isConfirmed {
            guard let name = group.confirmedName, !name.isEmpty else { continue }
            vocabulary.add(SearchText.key(name), .init(criterion: .group(group.id), kind: .group, german: name, english: name, importance: 5))
        }
        for case .label(let label) in postings.keys {
            vocabulary.labels[SearchText.key(label.replacingOccurrences(of: "_", with: " "))] = label
        }
        self.vocabulary = vocabulary
        suggestionPool = buildSuggestionPool(placeNames: placeNames, namedPlaces: named.names, countryNames: countryNames,
                                             merchantNames: merchantNames, inventory: inventory)
    }

    /// The places the user named, by folded name: their IDs and the name shown (that of the place
    /// with the most photos). The photos of each are posted under `.frequent(id)`: those whose
    /// facts carry the ID, or else those of its suggestion (a place the user is often at). A
    /// place without a photo in the library is left out.
    private static func namedPlaces(_ namedPlaces: [NamedPlace], frequentPlaces: [FrequentPlace], sorted: [AssetFacts],
                                    postings: inout [Key: [Int32]]) -> (ids: [String: [AlbumistID]], names: [String: String]) {
        var byID: [AlbumistID: NamedPlace] = [:]
        for place in frequentPlaces {
            if let name = place.userName { byID[place.id] = NamedPlace(id: place.id, name: name, assetIDs: Set(place.assetIDs)) }
        }
        for place in namedPlaces { byID[place.id] = place }
        var ids: [String: [AlbumistID]] = [:], names: [String: String] = [:], shown: [String: Int] = [:]
        var position: [AssetID: Int32]?
        for place in byID.values.sorted(by: { $0.id.rawValue < $1.id.rawValue }) {
            let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = SearchText.key(name)
            guard !key.isEmpty else { continue }
            var photos = postings[.frequent(place.id)] ?? []
            if photos.isEmpty, !place.assetIDs.isEmpty {
                if position == nil {
                    var map: [AssetID: Int32] = [:]
                    map.reserveCapacity(sorted.count)
                    for (i, f) in sorted.enumerated() { map[f.id] = Int32(i) }
                    position = map
                }
                photos = place.assetIDs.compactMap { position?[$0] }.sorted()
                if !photos.isEmpty { postings[.frequent(place.id)] = photos }
            }
            guard !photos.isEmpty else { continue }
            ids[key, default: []].append(place.id)
            if photos.count > shown[key, default: 0] {
                shown[key] = photos.count
                names[key] = name
            }
        }
        return (ids, names)
    }

    // MARK: Text

    /// Range of terms that start with `prefix`.
    func termRange(prefix: String) -> Range<Int> {
        var low = 0, high = terms.count
        while low < high {
            let mid = (low + high) / 2
            if terms[mid] < prefix { low = mid + 1 } else { high = mid }
        }
        var end = low
        while end < terms.count, terms[end].hasPrefix(prefix) { end += 1 }
        return low..<end
    }

    func hasTerm(_ word: String) -> Bool {
        let range = termRange(prefix: word)
        return !range.isEmpty && terms[range.lowerBound] == word
    }

    /// Whether the recognized text contains the word as a word, a word start or, for longer
    /// words, inside a compound ("Rechnung" in "Stromrechnung").
    func textHits(_ word: String) -> (all: Bitset, strong: Bitset) {
        var all = Bitset(count: count), strong = Bitset(count: count)
        guard word.count >= 2 else { return (all, strong) }
        for i in termRange(prefix: word) {
            for p in termPostings[i] { all.insert(Int(p)) }
            if terms[i] == word { for p in termPostings[i] { strong.insert(Int(p)) } }
        }
        if word.count >= 5 {
            for (i, term) in terms.enumerated() where term.count > word.count && !term.hasPrefix(word) && term.contains(word) {
                for p in termPostings[i] { all.insert(Int(p)) }
            }
        }
        return (all, strong)
    }

    func hasText(_ word: String) -> Bool {
        guard word.count >= 2 else { return false }
        if !termRange(prefix: word).isEmpty { return true }
        return word.count >= 5 && terms.contains { $0.count > word.count && $0.contains(word) }
    }

    /// The closest word of the recognized text within the typing tolerance.
    func closestTerm(_ word: String) -> String? {
        let limit = SearchText.allowedTypos(word)
        guard limit > 0 else { return nil }
        var best: (term: String, distance: Int, photos: Int)?
        for (i, term) in terms.enumerated() where abs(term.count - word.count) <= limit && term.first == word.first {
            guard let d = SearchText.isTypo(word, of: term) else { continue }
            if best == nil || d < best!.distance || (d == best!.distance && termPostings[i].count > best!.photos) {
                best = (term, d, termPostings[i].count)
            }
        }
        return best?.term
    }

    // MARK: Evaluation

    struct Evaluator {
        let index: SearchIndex
        let statuses: [AssetID: OverallStatus]

        func bits(_ key: SearchIndex.Key) -> Bitset {
            Bitset(count: index.count, positions: index.postings[key] ?? [])
        }

        func scan(_ test: (Int) -> Bool) -> Bitset {
            var b = Bitset(count: index.count)
            for i in 0..<index.datedCount where test(i) { b.insert(i) }
            return b
        }

        /// Photos taken within the days of `interval` (instants in the index calendar's zone) on
        /// their own clocks (review P1-15).
        func photos(within interval: DateInterval) -> Bitset {
            let wall = LocalTime.wallClock(interval, in: index.calendar.timeZone)
            let start = wall.start.timeIntervalSinceReferenceDate, end = wall.end.timeIntervalSinceReferenceDate
            func firstIndex(notBefore value: Double) -> Int {   // first clock >= value
                var low = 0, high = index.walls.count
                while low < high {
                    let mid = (low + high) / 2
                    if index.walls[mid] < value { low = mid + 1 } else { high = mid }
                }
                return low
            }
            let from = firstIndex(notBefore: start), to = firstIndex(notBefore: end)
            var b = Bitset(count: index.count)
            for i in from..<max(from, to) { b.insert(Int(index.wallOrder[i])) }
            return b
        }

        func clause(_ clause: SearchClause) -> (all: Bitset, strong: Bitset) {
            union(clause.alternatives.map(evaluate))
        }


        func union(_ parts: [(all: Bitset, strong: Bitset)]) -> (all: Bitset, strong: Bitset) {
            var all = Bitset(count: index.count), strong = Bitset(count: index.count)
            for p in parts { all.formUnion(p.all); strong.formUnion(p.strong) }
            return (all, strong)
        }

        func evaluate(_ criterion: SearchCriterion) -> (all: Bitset, strong: Bitset) {
            func same(_ b: Bitset) -> (all: Bitset, strong: Bitset) { (b, b) }
            switch criterion {
            case .country(let code): return same(bits(.country(code)))
            case .countries(let codes): return union(codes.map { same(bits(.country($0))) })
            case .outsideHome:
                // Photos with GPS but no country yet are not known to be abroad.
                return same(index.abroad)
            case .place(let key): return same(bits(.place(key)))
            case .year(let y): return same(scan { Int(index.years[$0]) == y })
            case .month(let m): return same(scan { Int(index.months[$0]) == m })
            case .monthDay(let m, let d): return same(scan { Int(index.months[$0]) == m && Int(index.days[$0]) == d })
            case .weekday(let w): return same(scan { Int(index.weekdays[$0]) == w })
            case .dateRange(let interval):
                return same(photos(within: interval))
            case .holiday(let holiday, let years):
                var b = Bitset(count: index.count)
                let span = years.isEmpty ? (index.yearRange.map { Array(($0.lowerBound - 1)...$0.upperBound) } ?? []) : years.sorted()
                for y in span {
                    if let window = holiday.window(year: y, calendar: index.calendar) { b.formUnion(photos(within: window)) }
                }
                for label in holiday.labels {
                    for p in index.postings[.label(label)] ?? [] where years.isEmpty || years.contains(Int(index.years[Int(p)])) {
                        b.insert(Int(p))
                    }
                }
                return same(b)
            case .mediaKind(let kind): return same(bits(.kind(kind)))
            case .subtype(let subtypes):
                var b = Bitset(count: index.count, filled: true)
                var raw = subtypes.rawValue
                while raw != 0 {
                    let bit = raw & (~raw + 1)
                    b.formIntersection(bits(.subtype(bit)))
                    raw &= raw - 1
                }
                return same(b)
            case .favorite: return same(index.favorites)
            case .category(let id):
                return (bits(.category(id)), Bitset(count: index.count, positions: index.strongCategories[id] ?? []))
            case .label(let id):
                // Labels carry no confidence in the facts; they never count as "sure".
                return (bits(.label(id)), Bitset(count: index.count))
            case .documentType(let type): return same(bits(.document(type)))
            case .anyDocument: return same(bits(.anyDocument))
            case .screenshotCategory(let category): return same(bits(.screenshot(category)))
            case .merchant(let key): return same(bits(.merchant(key)))
            case .orderNumber: return same(bits(.orderNumber))
            case .invoiceNumber: return same(bits(.invoiceNumber))
            case .messenger(let app): return same(bits(.messenger(app)))
            case .trip: return same(bits(.trip))
            case .frequentPlace(let id): return same(bits(.frequent(id)))
            case .group(let id): return same(bits(.group(id)))
            case .album(let id): return same(bits(.album(id)))
            case .hasLocation(let value): return same(value ? index.located : index.located.inverted())
            case .status(let wanted):
                var b = Bitset(count: index.count)
                for (i, id) in index.ids.enumerated() where statuses[id].map(wanted.contains) == true { b.insert(i) }
                return same(b)
            case .text(let word): return index.textHits(word)
            case .any(let list): return union(list.map(evaluate))
            case .all(let list):
                var all = Bitset(count: index.count, filled: true), strong = Bitset(count: index.count, filled: true)
                for part in list.map(evaluate) { all.formIntersection(part.all); strong.formIntersection(part.strong) }
                return (all, strong)
            }
        }
    }

    /// Photos matching a criterion alone (counts for suggestions and chips).
    func count(of criterion: SearchCriterion) -> Int {
        photos(of: criterion).cardinality
    }

    func photos(of criterion: SearchCriterion) -> Bitset {
        Evaluator(index: self, statuses: [:]).evaluate(criterion).all
    }

    // MARK: Search

    /// Parses and runs a query. `statuses` is only needed for "nicht sortiert"; see
    /// `SearchQuery.usesStatus`.
    public func search(_ text: String, now: Date = Date(), statuses: [AssetID: OverallStatus] = [:]) -> SearchResult {
        SearchEngine().run(parse(text, now: now), in: self, statuses: statuses)
    }

    public func parse(_ text: String, now: Date = Date()) -> SearchQuery {
        QueryParser(index: self, now: now).parse(text)
    }

    // MARK: Suggestions

    private func buildSuggestionPool(placeNames: [String: String], namedPlaces: [String: String], countryNames: [String: [String: Int]],
                                     merchantNames: [String: String], inventory: CollectionInventory) -> [SuggestionCandidate] {
        var pool: [SuggestionCandidate] = []
        for (key, name) in placeNames {
            pool += named([key], name, .place, postings[.place(key)])
        }
        // Places the user named: one entry for the place and an album made with its name, with
        // the photos the search then finds; a town of the same name stands for it. Not offered on
        // the empty search field, which starts from the library's towns and topics.
        for (key, name) in namedPlaces where placeNames[key] == nil {
            guard let names = vocabulary.names[key] else { continue }
            pool += named([key], name, .place, photos(of: .any(names.map(\.criterion))), startingPoint: false)
        }
        for (code, names) in countryNames {
            let display = names.max { $0.value < $1.value }!.key
            let keys = Set(names.keys.map(SearchText.key) + [SearchText.key(CountryNames.name(code, english: false)), SearchText.key(CountryNames.name(code, english: true))])
            pool += named(keys.sorted(), display, .country, postings[.country(code)])
        }
        for (key, name) in merchantNames {
            let display = name.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            pool += named([key], display, .merchant, postings[.merchant(key)])
        }
        for album in inventory.albums where !album.title.isEmpty && namedPlaces[SearchText.key(album.title)] == nil {
            pool += named([SearchText.key(album.title)], album.title, .album, postings[.album(album.id)])
        }
        // Topics, documents and media types that occur, under all their forms.
        let lexicon = SearchLexicon.shared
        var formsByEntry: [Int: [(String, SearchLexicon.Language)]] = [:]
        for (key, forms) in lexicon.forms { for f in forms { formsByEntry[f.entry, default: []].append((key, f.language)) } }
        let evaluator = Evaluator(index: self, statuses: [:])
        for (i, entry) in lexicon.entries.enumerated() where entry.suggest && entry.kind != .status && entry.kind != .field {
            let found = evaluator.evaluate(entry.criterion).all
            let n = found.cardinality
            guard n > 0, let forms = formsByEntry[i] else { continue }
            pool.append(.init(keys: forms.map(\.0).sorted(), englishKeys: Set(forms.filter { $0.1 == .english }.map(\.0)),
                              german: entry.german, english: entry.english, kind: entry.kind, count: n, videos: onlyVideos(found)))
        }
        for year in yearRange.map(Array.init) ?? [] {
            pool += named([String(year)], String(year), .year, evaluator.evaluate(.year(year)).all)
        }
        return pool.sorted { $0.count != $1.count ? $0.count > $1.count : $0.german < $1.german }
    }

    /// The candidate of one name (a place, a country, a shop, an album), none without a photo.
    private func named(_ keys: [String], _ name: String, _ kind: SearchToken.Kind, _ positions: [Int32]?) -> [SuggestionCandidate] {
        guard let positions, !positions.isEmpty else { return [] }
        return [SuggestionCandidate(keys: keys, englishKeys: [], german: name, english: name, kind: kind, count: positions.count,
                                    videos: onlyVideos(positions))]
    }

    /// The same for the photos a criterion finds (a place the user named, a year).
    private func named(_ keys: [String], _ name: String, _ kind: SearchToken.Kind, _ found: Bitset,
                       startingPoint: Bool = true) -> [SuggestionCandidate] {
        let count = found.cardinality
        guard count > 0 else { return [] }
        return [SuggestionCandidate(keys: keys, englishKeys: [], german: name, english: name, kind: kind, count: count,
                                    startingPoint: startingPoint, videos: onlyVideos(found))]
    }

    /// Whether everything in `found` is a video (I-12): its count says "Videos", not "Fotos".
    func onlyVideos(_ found: Bitset) -> Bool {
        !found.isEmpty && found.isSubset(of: videos)
    }

    /// Whether every photo at these positions is a video; `false` for none.
    func onlyVideos(_ positions: [Int32]) -> Bool {
        !positions.isEmpty && positions.allSatisfy { videos.contains(Int($0)) }
    }

    /// Completions for the word being typed, from the user's own library, most photos first.
    /// Nothing is offered once the word is complete, so the results stay in view.
    public func suggestions(for text: String, limit: Int = 6) -> [SearchSuggestion] {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard let last = words.last, text.last?.isWhitespace != true else { return [] }
        let prefix = SearchText.key(String(last))
        guard prefix.count >= 2 else { return [] }
        var seen = Set<String>()
        var result: [SearchSuggestion] = []
        for candidate in suggestionPool {
            let matching = candidate.keys.filter { key in
                key.hasPrefix(prefix) || key.split(separator: "-").contains { $0.hasPrefix(prefix) }
            }
            guard !matching.isEmpty, !candidate.keys.contains(prefix) else { continue }
            // Words typed before the last one that begin the name as well ("Mein Klein" for "Mein
            // Kleingarten") are replaced by it instead of being written twice; a name of several
            // words typed in full is complete.
            var start = last.startIndex, complete = false
            let longest = matching.map { $0.split(separator: "-").count }.max() ?? 1
            for n in stride(from: min(words.count, longest), through: 2, by: -1) {
                let typed = SearchText.key(words.suffix(n).joined(separator: " "))
                if candidate.keys.contains(typed) { complete = true; break }
                if matching.contains(where: { $0.hasPrefix(typed) }) { start = words[words.count - n].startIndex; break }
            }
            guard !complete else { continue }
            let english = matching.allSatisfy(candidate.englishKeys.contains)
            let label = english ? candidate.english : candidate.german
            guard seen.insert(label.lowercased()).inserted else { continue }
            result.append(SearchSuggestion(completion: String(text[..<start]) + label, label: label, kind: candidate.kind, count: candidate.count,
                                           videos: candidate.videos))
            if result.count == limit { break }
        }
        return result
    }

    /// Starting points for an empty search field: the user's most photographed places and
    /// topics, the newest year, and screenshots and videos when there are any; in the
    /// language of the app, since the parser understands both.
    public func featuredSuggestions(limit: Int = 6, english: Bool = false) -> [SearchSuggestion] {
        func take(_ kinds: Set<SearchToken.Kind>, _ n: Int) -> [SearchSuggestion] {
            suggestionPool.filter { kinds.contains($0.kind) && $0.startingPoint }.prefix(n).map {
                let label = english ? $0.english : $0.german
                return SearchSuggestion(completion: label, label: label, kind: $0.kind, count: $0.count, videos: $0.videos)
            }
        }
        var result = take([.place], 2) + take([.category], 2)
        if let year = yearRange?.upperBound, count(of: .year(year)) > 0 {
            let found = photos(of: .year(year))
            result.append(SearchSuggestion(completion: String(year), label: String(year), kind: .year, count: found.cardinality,
                                           videos: onlyVideos(found)))
        }
        result += take([.mediaType], 2) + take([.document], 1)
        return Array(result.prefix(limit))
    }
}

/// Country names in German and English for every ISO region, from the system, so any
/// country can be searched even when the library has no photos there yet.
enum CountryNames {
    static let all: [String: String] = {
        var table: [String: String] = [:]
        let german = Locale(identifier: "de_DE"), english = Locale(identifier: "en_US")
        for region in Locale.Region.isoRegions where region.identifier.count == 2 && region.identifier.allSatisfy(\.isLetter) {
            let code = region.identifier
            for locale in [german, english] {
                if let name = locale.localizedString(forRegionCode: code) {
                    let key = SearchText.key(name)
                    if !key.isEmpty, table[key] == nil { table[key] = code }
                }
            }
        }
        return table
    }()

    static func name(_ code: String, english: Bool) -> String {
        Locale(identifier: english ? "en_US" : "de_DE").localizedString(forRegionCode: code) ?? code
    }
}

/// Place names in other languages. Photos are geocoded in the phone's language, people type
/// in theirs: each group lists one place's names, folded.
enum Exonyms {
    static let groups: [[String]] = [
        ["munchen", "munich", "monaco-di-baviera"], ["koln", "cologne"], ["nurnberg", "nuremberg"], ["wien", "vienna"], ["rom", "rome", "roma"],
        ["mailand", "milan", "milano"], ["venedig", "venice", "venezia"], ["florenz", "florence", "firenze"], ["neapel", "naples", "napoli"],
        ["turin", "torino"], ["genua", "genoa", "genova"], ["padua", "padova"], ["lissabon", "lisbon", "lisboa"], ["prag", "prague", "praha"],
        ["warschau", "warsaw", "warszawa"], ["krakau", "krakow", "cracow"], ["kopenhagen", "copenhagen", "kobenhavn"],
        ["brussel", "brussels", "bruxelles", "brussel"], ["athen", "athens", "athina"], ["moskau", "moscow", "moskva"], ["genf", "geneva", "geneve"],
        ["luttich", "liege"], ["antwerpen", "antwerp"], ["den-haag", "the-hague"], ["belgrad", "belgrade", "beograd"], ["bukarest", "bucharest"],
        ["sevilla", "seville"], ["saragossa", "zaragoza"], ["peking", "beijing"], ["kapstadt", "cape-town"], ["mexiko-stadt", "mexico-city"],
        ["kairo", "cairo"], ["bayern", "bavaria"], ["toskana", "tuscany", "toscana"], ["sizilien", "sicily", "sicilia"],
        ["sardinien", "sardinia", "sardegna"], ["korsika", "corsica", "corse"], ["kreta", "crete"], ["zypern", "cyprus"], ["mallorca", "majorca"],
        ["teneriffa", "tenerife"], ["kanaren", "kanarische-inseln", "canary-islands", "islas-canarias"],
        ["balearen", "balearische-inseln", "balearic-islands", "islas-baleares", "illes-balears"], ["gardasee", "lake-garda", "lago-di-garda"],
        ["bodensee", "lake-constance"], ["comer-see", "comersee", "lake-como", "lago-di-como"], ["genfersee", "genfer-see", "lake-geneva", "lac-leman"],
        ["schwarzwald", "black-forest"], ["lombardei", "lombardy", "lombardia"], ["venetien", "veneto"], ["latium", "lazio"],
        ["kampanien", "campania"], ["apulien", "apulia", "puglia"], ["sudtirol", "south-tyrol", "alto-adige", "trentino-sudtirol", "trentino-alto-adige"],
        ["tirol", "tyrol"], ["katalonien", "catalonia", "catalunya", "cataluna"], ["andalusien", "andalusia", "andalucia"],
        ["bretagne", "brittany"], ["normandie", "normandy"], ["kalifornien", "california"], ["new-york", "nyc", "new-york-city"],
        ["niedersachsen", "lower-saxony"], ["nordrhein-westfalen", "north-rhine-westphalia", "nrw"], ["hessen", "hesse"], ["sachsen", "saxony"],
        ["thuringen", "thuringia"], ["rheinland-pfalz", "rhineland-palatinate"], ["steiermark", "styria"], ["karnten", "carinthia"],
        ["oberbayern", "upper-bavaria"], ["nordsee", "north-sea"], ["ostsee", "baltic-sea"], ["mittelmeer", "mediterranean", "mediterranean-sea"],
        ["adria", "adriatic", "adriatisches-meer", "adriatic-sea"], ["atlantik", "atlantic", "atlantic-ocean", "atlantischer-ozean"],
        ["pazifik", "pacific", "pacific-ocean", "pazifischer-ozean"], ["dolomiten", "dolomites", "dolomiti"], ["alpen", "alps"],
    ]
}
