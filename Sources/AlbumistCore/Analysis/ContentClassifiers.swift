import Foundation

// MARK: - Screenshots by content (prompt §4.6)

public enum ScreenshotCategory: String, Sendable, Codable, CaseIterable {
    case chat, order, invoice, ticket, flight, hotel, recipe, product, offer, coupon, socialMedia, news,
         realEstate, job, manual, qrCode, mapNavigation, note, technical
}

/// Multi-label keyword/structure classifier for screenshot text. Deterministic so that the
/// reason for each category can be shown ("enthält ‚Bestellnummer‘").
public struct ScreenshotClassifier: Sendable {
    public init() {}

    public struct Result: Hashable, Sendable {
        public var categories: [ScreenshotCategory: Reliability]
        public var matchedTerms: [ScreenshotCategory: [String]]
    }

    static let keywords: [ScreenshotCategory: [String]] = [
        .chat: ["online", "zuletzt online", "last seen", "tippt", "typing", "nachricht", "message", "gelesen", "read", "zugestellt", "delivered", "imessage", "heute", "gestern"],
        .order: ["bestellnummer", "bestellung", "order number", "your order", "versandt", "shipped", "lieferung", "zustellung", "sendungsverfolgung", "tracking"],
        .invoice: ["rechnung", "invoice", "rechnungsnummer", "zahlbar", "mwst", "ust", "vat"],
        .ticket: ["ticket", "fahrkarte", "eintritt", "einlass", "sitzplatz", "seat", "gleis", "platform", "qr-code", "barcode"],
        .hotel: ["hotel", "check-in", "check-out", "zimmer", "room", "übernachtung", "nights", "booking.com", "airbnb", "unterkunft"],
        .recipe: ["zutaten", "ingredients", "zubereitung", "preparation", "esslöffel", "teelöffel", "tbsp", "tsp", "backofen", "oven", "minuten garen"],
        .product: ["in den warenkorb", "add to cart", "lieferbar", "in stock", "bewertungen", "reviews", "artikelnummer", "produktdetails"],
        .offer: ["angebot", "sale", "rabatt", "discount", "statt", "nur heute", "% off", "deal"],
        .coupon: ["gutschein", "coupon", "gutscheincode", "promo code", "rabattcode", "voucher", "einlösen", "redeem"],
        .socialMedia: ["gefällt", "likes", "follower", "folgen", "follow", "kommentare", "comments", "teilen", "share", "story", "repost"],
        .news: ["artikel", "redaktion", "eilmeldung", "breaking", "uhr aktualisiert", "updated", "minuten lesezeit", "min read"],
        .realEstate: ["kaltmiete", "warmmiete", "zimmer", "wohnfläche", "m²", "nebenkosten", "kaution", "provisionsfrei", "rent", "sqm"],
        .job: ["stellenangebot", "bewerbung", "vollzeit", "teilzeit", "gehalt", "job", "position", "apply", "karriere", "m/w/d"],
        .manual: ["schritt 1", "step 1", "anleitung", "einstellungen", "settings", "tippe auf", "tap", "so geht", "how to"],
        .mapNavigation: ["route", "km", "min", "abbiegen", "turn", "navigation", "ankunft", "eta", "fahrt starten", "directions"],
        .note: ["notiz", "notes", "erinnerung", "todo", "to-do", "einkaufsliste", "liste"],
        .technical: ["error", "fehler", "exception", "ip-adresse", "seriennummer", "serial", "firmware", "version", "wlan", "bluetooth", "http"],
    ]

    /// Minimum distinct hits for a category; chat UIs share words with other categories,
    /// so weak categories need two hits.
    static let minimumHits: [ScreenshotCategory: Int] = [.chat: 2, .mapNavigation: 3, .manual: 2, .technical: 2, .note: 1, .news: 2, .socialMedia: 2, .offer: 2, .realEstate: 3]

    /// Short keywords count only as whole words: as parts of words they were everywhere
    /// ("ust" in "August" and "Zustellung" made order screenshots invoices, "eta" in "Details",
    /// "min" in "Admin", "read" in "already"). Longer ones still match inside compounds
    /// ("rechnung" in "Rechnungsnummer").
    static func contains(_ keyword: String, lower: String, tokens: Set<String>) -> Bool {
        if keyword.count <= 4, keyword.allSatisfy(\.isLetter) { return tokens.contains(keyword) }
        return lower.contains(keyword)
    }

    public func classify(text: String, barcodePayloads: [String] = [], imageLabels: Set<String> = []) -> Result {
        let lower = text.lowercased()
        let tokens = Set(lower.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty })
        var categories: [ScreenshotCategory: Reliability] = [:]
        var terms: [ScreenshotCategory: [String]] = [:]
        for (category, words) in Self.keywords {
            let hits = words.filter { Self.contains($0, lower: lower, tokens: tokens) }
            let needed = Self.minimumHits[category] ?? 1
            guard hits.count >= needed else { continue }
            terms[category] = hits
            categories[category] = hits.count >= needed + 2 ? .likely : .plausible
        }
        if !barcodePayloads.isEmpty {
            categories[.qrCode] = .certain
            terms[.qrCode] = ["QR/Barcode"]
        }
        if imageLabels.contains("map") {
            categories[.mapNavigation] = max(categories[.mapNavigation] ?? .plausible, .likely)
        }
        if let flight = Self.flight(in: text) {
            categories[.flight] = flight.reliability
            terms[.flight] = flight.terms
        }
        // A flight is also a ticket (prompt example: flight booking appears in several places).
        if categories[.flight] != nil, categories[.ticket] == nil, lower.contains("boarding") {
            categories[.ticket] = .plausible
        }
        return Result(categories: categories, matchedTerms: terms)
    }
}

// MARK: - Flights

extension ScreenshotClassifier {
    /// Whole words that hint at a flight. Single substrings were far too loose (first device
    /// test 15.11.: "Flugbuchungen falsch erkannt"): "flug" is in "Flugmodus" and "Ausflug",
    /// "gate" in "Navigate", "boarding" in "Snowboarding" and "Onboarding".
    static let flightWords = ["flug", "flight", "flüge", "flights", "boarding", "gate", "abflug", "departure", "ankunft",
                              "arrival", "terminal", "sitzplatz", "seat", "gepäck", "baggage", "lufthansa", "ryanair",
                              "eurowings", "easyjet", "condor", "discover", "tuifly", "wizz", "klm", "swiss", "austrian",
                              "flughafen", "airport"]
    /// Only a flight booking or boarding pass says these.
    static let flightPhrases = ["boarding pass", "bordkarte", "flugnummer", "flight number", "buchungsbestätigung flug",
                                "flugbuchung", "flight booking"]
    /// Hotels, trains and concerts say these too: a sign of a flight only beside one that nothing else has, or beside two words of an airport.
    /// A hotel's confirmation with „Booking reference“ and „Arrival“, and a train ticket with „Buchungscode“, „Ankunft“ and „Sitzplatz“, were
    /// flights (Z836).
    static let bookingPhrases = ["booking reference", "buchungscode", "e-ticket", "check-in schließt"]
    static let airportWords: Set<String> = ["boarding", "gate", "terminal", "airport", "flughafen", "gepäck", "baggage"]
    /// Words nothing but a flight has. „Swiss“, „Austrian“ and „Discover“ are ordinary words too.
    static let anchors: Set<String> = ["flug", "flight", "flüge", "flights", "abflug", "lufthansa", "ryanair", "eurowings", "easyjet", "condor",
                                       "tuifly", "wizz", "klm"]
    static let flightNumber = try? NSRegularExpression(pattern:
        #"\b(LH|FR|EW|U2|DE|X3|4U|TK|BA|AF|KL|LX|OS|SN|IB|VY|W6|EK|QR|UA|AA|DL|AZ|SK|AY|TP|EI|PC|HV|LO|A3|EY|SQ|CX)\s?\d{2,4}\b"#)
    static let airportPair = try? NSRegularExpression(pattern: #"\b[A-Z]{3}\s*(→|->|–|-|>|✈)\s*[A-Z]{3}\b"#)
    /// Settings and Control Center show "Flugmodus" / "Airplane Mode": never a booking.
    static let notFlight = ["flugmodus", "airplane mode", "flugzeugmodus"]

    /// Needs a strong sign (flight number, route like "MUC → BCN", "Bordkarte") plus a flight
    /// word, a boarding pass with a second strong sign (Z836: „Bordkarte“ with a route and no flight word was nothing), or several
    /// different flight words that include an airline or the word flight.
    static func flight(in text: String) -> (reliability: Reliability, terms: [String])? {
        let lower = text.lowercased()
        let range = NSRange(text.startIndex..., in: text)
        let passes = flightPhrases.filter { lower.contains($0) }
        var strong = passes
        if let match = flightNumber?.firstMatch(in: text, range: range), let r = Range(match.range, in: text) { strong.append(String(text[r])) }
        if let match = airportPair?.firstMatch(in: text, range: range), let r = Range(match.range, in: text) { strong.append(String(text[r])) }
        var cleaned = lower
        for phrase in notFlight { cleaned = cleaned.replacingOccurrences(of: phrase, with: " ") }
        let words = Set(cleaned.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty })
        let hits = flightWords.filter { words.contains($0) }
        // A ferry has a „Bordkarte“ and a „Buchungscode“ as well: only a number or a route makes a flight of the two words alone.
        let isPassWithProof = !passes.isEmpty && strong.count > 1
        if !strong.isEmpty || hits.contains(where: anchors.contains) || hits.filter(airportWords.contains).count >= 2 {
            strong += bookingPhrases.filter { lower.contains($0) }
        }
        if !strong.isEmpty && (!hits.isEmpty || isPassWithProof) {
            return (strong.count + hits.count >= 4 ? .likely : .plausible, strong + hits)
        }
        if strong.isEmpty, hits.count >= 3, hits.contains(where: anchors.contains) {
            return (.plausible, hits)
        }
        return nil
    }
}

// MARK: - Messenger hints (prompt §4.5)

public enum MessengerApp: String, Sendable, Codable, CaseIterable {
    case whatsApp, iMessage, telegram, signal, unknown
}

/// Strength of evidence for a messenger origin. Ordered weakest → strongest.
public enum MessengerEvidence: Int, Sendable, Codable, Comparable {
    case unknownOrigin = 0        // nothing points to a messenger
    case plausibleHint = 1        // file name or format pattern
    case existingAlbum = 2        // asset is in a user album named after the messenger
    case recognizedScreenshot = 3 // screenshot showing the messenger UI

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct MessengerAssessment: Hashable, Sendable, Codable {
    public var app: MessengerApp
    public var evidence: MessengerEvidence
    public var signals: [String]

    /// Uncertain origins are never applied automatically (prompt §4.5).
    public var allowsAutomaticAssignment: Bool { evidence >= .existingAlbum }
}

public struct MessengerClassifier: Sendable {
    public init() {}

    static let uiTerms: [MessengerApp: [String]] = [
        .whatsApp: ["whatsapp", "ende-zu-ende-verschlüsselt", "end-to-end encrypted", "zuletzt online", "last seen", "sprachnachricht"],
        .iMessage: ["imessage", "textnachricht", "text message", "zugestellt", "delivered", "gelesen"],
        .telegram: ["telegram", "abonnenten", "subscribers", "zuletzt kürzlich", "last seen recently"],
        .signal: ["signal", "sicherheitsnummer", "safety number", "verschwindende nachrichten", "disappearing messages"],
    ]

    /// The messenger words of `uiTerms` in `text` (lower case), nil for none: what a text that is
    /// not stored keeps, so that `assess` still sees the messenger in it.
    public static func uiTermsFound(in text: String) -> [String]? {
        let lower = text.lowercased()
        let found = uiTerms.values.flatMap { $0 }.filter { lower.contains($0) }.sorted()
        return found.isEmpty ? nil : found
    }

    public func assess(asset: AssetSnapshot, recognizedText: String?, albumTitles: [String]) -> MessengerAssessment {
        var best = MessengerAssessment(app: .unknown, evidence: .unknownOrigin, signals: [])

        func consider(_ app: MessengerApp, _ evidence: MessengerEvidence, _ signal: String) {
            if evidence > best.evidence || (evidence == best.evidence && best.app == .unknown) {
                best = MessengerAssessment(app: app, evidence: evidence, signals: best.signals + [signal])
            } else {
                best.signals.append(signal)
            }
        }

        // 1. Screenshot with messenger UI text (strongest).
        if asset.subtypes.contains(.screenshot), let text = recognizedText?.lowercased() {
            for (app, words) in Self.uiTerms {
                let hits = words.filter { text.contains($0) }
                if hits.count >= 2 || (hits.contains(app.rawValue.lowercased()) && hits.count >= 1) {
                    consider(app, .recognizedScreenshot, "ui:\(hits.joined(separator: ","))")
                }
            }
        }
        // 2. Existing album named after a messenger.
        for title in albumTitles {
            let t = title.lowercased()
            if t.contains("whatsapp") { consider(.whatsApp, .existingAlbum, "album:\(title)") }
            else if t.contains("telegram") { consider(.telegram, .existingAlbum, "album:\(title)") }
            else if t.contains("signal") { consider(.signal, .existingAlbum, "album:\(title)") }
        }
        // 3. File name patterns – only a hint (Scenario H).
        if let name = asset.originalFilename {
            if name.range(of: #"^(IMG|VID|AUD)-\d{8}-WA\d{4}"#, options: .regularExpression) != nil
                || name.hasPrefix("WhatsApp Image") || name.hasPrefix("WhatsApp Video") {
                consider(.whatsApp, .plausibleHint, "filename")
            } else if name.hasPrefix("photo_") && name.range(of: #"photo_\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
                consider(.telegram, .plausibleHint, "filename")
            } else if name.hasPrefix("signal-") {
                consider(.signal, .plausibleHint, "filename")
            }
        }
        // Missing GPS or a small JPEG alone is deliberately *not* used as evidence.
        return best
    }
}

// MARK: - Image category taxonomy (prompt §4.7)

/// Hierarchical image categories with German and English names and the Vision
/// classification identifiers that map to them. Identifiers are validated against
/// `ClassifyImageRequest.supportedIdentifiers` by an on-device test in the app target;
/// unknown identifiers are ignored at runtime, never guessed.
public struct ImageCategory: Hashable, Sendable, Codable, Identifiable {
    public var id: String          // "vehicle.car"
    public var german: String
    public var english: String
    public var visionIdentifiers: [String]
    /// Minimum classifier confidence to accept. Tuned per category, documented in AI_PIPELINE.md.
    public var minimumConfidence: Double

    public var parentID: String? {
        guard let dot = id.lastIndex(of: ".") else { return nil }
        return String(id[..<dot])
    }
}

/// Vision identifiers checked against `VNClassifyImageRequest.supportedIdentifiers`: 1303 labels counted on the iOS 26
/// simulator; that every identifier used here also exists on the current iOS is checked by the app test
/// `taxonomyUsesKnownIdentifiers` on the simulator of the build pipeline (`.github/toolchain.json`).
public enum ImageTaxonomy {
    public static let all: [ImageCategory] = {
        func c(_ id: String, _ de: String, _ en: String, _ ids: [String] = [], _ min: Double = 0.35) -> ImageCategory {
            ImageCategory(id: id, german: de, english: en, visionIdentifiers: ids, minimumConfidence: min)
        }
        return [
            c("vehicle", "Fahrzeuge", "Vehicles", ["vehicle"]),
            c("vehicle.car", "Autos", "Cars", ["car", "automobile", "sportscar", "convertible", "suv"]),
            c("vehicle.motorcycle", "Motorräder", "Motorcycles", ["motorcycle", "scooter"]),
            c("vehicle.bicycle", "Fahrräder", "Bicycles", ["bicycle"]),
            c("vehicle.airplane", "Flugzeuge", "Airplanes", ["airplane", "aircraft"]),
            c("vehicle.train", "Züge", "Trains", ["train", "train_real", "train_station", "tramway", "railroad", "monorail"]),
            c("vehicle.boat", "Boote", "Boats", ["boat", "sailboat", "speedboat", "rowboat", "cruise_ship", "yacht", "kayak", "canoe"]),
            c("animal", "Tiere", "Animals", ["animal"]),
            c("animal.dog", "Hunde", "Dogs", ["dog"]),
            c("animal.cat", "Katzen", "Cats", ["cat", "kitten"]),
            c("animal.horse", "Pferde", "Horses", ["horse"]),
            c("animal.bird", "Vögel", "Birds", ["bird", "parrot", "gull", "swan", "hummingbird"]),
            c("animal.wildlife", "Wildtiere", "Wildlife", ["deer", "fox", "bear", "elephant", "giraffe", "zebra", "lion", "squirrel"]),
            c("food", "Essen", "Food", ["food"]),
            c("food.restaurant", "Restaurantbesuche", "Restaurants", ["restaurant", "dining_room"]),
            c("food.dish", "Gerichte", "Dishes", ["pizza", "pasta", "hamburger", "salad", "sushi", "steak", "soup", "sandwich", "cake", "dessert"]),
            c("food.drink", "Getränke", "Drinks", ["drink", "coffee", "wine", "beer", "cocktail", "tea_drink"]),
            c("nature", "Natur", "Nature", []),
            c("nature.mountain", "Berge", "Mountains", ["mountain", "hill", "cliff", "glacier"]),
            c("nature.lake", "Seen", "Lakes", ["lake"]),
            c("nature.sea", "Meer", "Sea", ["ocean", "beach", "shore"]),
            c("nature.forest", "Wald", "Forest", ["forest", "jungle"]),
            c("nature.flower", "Blumen", "Flowers", ["flower", "blossom", "rose", "tulip", "sunflower"]),
            c("nature.sunset", "Sonnenuntergänge", "Sunsets", ["sunset_sunrise"]),
            c("nature.landscape", "Landschaften", "Landscapes", ["grass", "rice_field", "desert"]),
            c("sport", "Sport", "Sports", ["sport"]),
            c("sport.football", "Fußball", "Football", ["soccer", "football"]),
            c("sport.fitness", "Fitness", "Fitness", ["dumbbell", "treadmill", "yoga", "gymnastics"]),
            c("sport.hiking", "Wandern", "Hiking", ["hiking", "trail", "backpack"]),
            c("sport.winter", "Wintersport", "Winter sports", ["skiing", "snowboarding", "ski_equipment", "snow"]),
            c("sport.motorsport", "Motorsport", "Motorsport", ["motorsport", "formula_one_car", "nascar"]),
            c("home", "Wohnen", "Home", []),
            c("home.furniture", "Möbel", "Furniture", ["furniture", "sofa", "chair", "table", "bed", "bookshelf"]),
            c("home.interior", "Einrichtung", "Interior", ["interior_room", "living_room", "kitchen", "bedroom", "bathroom"]),
            c("home.garden", "Garten", "Garden", ["garden", "plant", "decorative_plant", "greenhouse"]),
            c("home.renovation", "Renovierung", "Renovation", ["paintbrush", "toolbox", "power_saw", "brick"]),
            c("home.realEstate", "Immobilien", "Real estate", ["house_single", "building", "apartment"]),
            c("work", "Beruf und Projekte", "Work and projects", []),
            c("work.construction", "Baustellen", "Construction sites", ["crane_construction", "bulldozer", "tractor"]),
            c("work.tools", "Werkzeuge", "Tools", ["tool", "hammer", "screwdriver", "wrench", "chainsaw", "power_saw", "toolbox"]),
            c("work.documentation", "Technische Dokumentationen", "Technical documentation", ["document", "diagram", "whiteboard"]),
            c("misc", "Weitere Bereiche", "More", []),
            c("misc.clothing", "Kleidung", "Clothing", ["clothing", "jacket", "shoes", "wedding_dress", "scarf"]),
            c("misc.shopping", "Shopping", "Shopping", ["storefront", "interior_shop", "shopping_cart"]),
            c("misc.technology", "Technik", "Technology", ["computer", "laptop", "phone", "television", "camera", "consumer_electronics"]),
            c("misc.event", "Veranstaltungen", "Events", ["concert", "wedding", "fireworks", "carnival", "parade", "celebration"]),
            c("misc.architecture", "Architektur", "Architecture", ["skyscraper", "bridge", "tower", "castle", "fountain"]),
            c("misc.landmark", "Sehenswürdigkeiten", "Landmarks", ["monument", "statue", "ruins"]),
            c("misc.art", "Kunst", "Art", ["art", "painting", "museum", "graffiti"]),
            c("misc.collection", "Sammlungen", "Collections", ["watch", "coin", "figurine", "toy"]),
        ]
    }()

    public static let byID: [String: ImageCategory] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// Reverse index Vision identifier → category ids.
    public static let byVisionIdentifier: [String: [String]] = {
        var index: [String: [String]] = [:]
        for category in all {
            for identifier in category.visionIdentifiers { index[identifier, default: []].append(category.id) }
        }
        return index
    }()

    /// Maps raw classifier observations to Albumist categories (multi-label, §4.7). The one place that decides what a photo shows:
    /// albums, search and status all go by it. The learned rule decides 16 motifs (`AlbumRule`, E30-149): what it takes is
    /// `.likely`, also without the motif's own label; what it leaves is as its own labels say, but never more than
    /// `.plausible`, so the search still finds it. The other categories go by their own labels alone.
    public static func categories(from observations: [(identifier: String, confidence: Double)]) -> [String: Reliability] {
        let rule = AlbumRule.learned, motifs = rule.motifs(of: observations)
        var bands = bandsOfOwnLabels(observations)
        for (id, band) in bands where rule.decides(id) && !motifs.contains(id) { bands[id] = min(band, .plausible) }
        for id in motifs { bands[id] = .likely }
        return withParents(bands)
    }

    /// The rule of every category until E30-149: its own highest label. The diagnostic report counts it beside the learned one.
    static func categoriesByOwnLabels(from observations: [(identifier: String, confidence: Double)]) -> [String: Reliability] {
        withParents(bandsOfOwnLabels(observations))
    }

    /// Confidence → Reliability bands are explicit and conservative.
    private static func bandsOfOwnLabels(_ observations: [(identifier: String, confidence: Double)]) -> [String: Reliability] {
        var result: [String: Reliability] = [:]
        for observation in observations {
            for categoryID in byVisionIdentifier[observation.identifier] ?? [] {
                guard let category = byID[categoryID], observation.confidence >= category.minimumConfidence else { continue }
                let reliability: Reliability = observation.confidence >= 0.8 ? .likely : (observation.confidence >= 0.55 ? .plausible : .uncertain)
                result[categoryID] = max(result[categoryID] ?? .uncertain, reliability)
            }
        }
        return result
    }

    /// A parent category is at least as sure as the surest of its own.
    private static func withParents(_ bands: [String: Reliability]) -> [String: Reliability] {
        var result = bands
        for (id, band) in bands {
            if let parent = byID[id]?.parentID { result[parent] = max(result[parent] ?? .uncertain, band) }
        }
        return result
    }
}
