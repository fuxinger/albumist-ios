import Foundation

// Sollwert-Referenz für die Zahl „sortiert“ (B11), allein aus REGEL.md (Stand 17.12.2026) umgesetzt, ohne App-Code.
// Offene Fragen F1–F5: Die Funktion rechnet jedes Foto unter allen Antworten auf F1, F2, F4 und F5; hängt sein Status von
// der Antwort ab, ist er `.unmeasured`. F3 lässt sich mit diesen Eingaben nicht rechnen (keine Ordner), betroffene Fotos
// sind direkt `.unmeasured`. Nie eine eigene Entscheidung. R17: Bildschirmfotos haben keine eigene Regel (`isScreenshot`
// wird darum nicht gelesen). Nicht abgebildet, weil die Typen es nicht tragen: R16 (Labels), „Analyse läuft“, R24 (Anzeige).

enum ReferenceArea: String, CaseIterable, Sendable {
    case trips, places, frequentPlaces, chronology, screenshots, themes, documents, mediaTypes, people, messenger
}

/// Nur für Vorschläge von `places` (R10, R11).
enum ReferencePlaceKind: String, Sendable { case town, country, region, other }

/// offen, angelegt, rückgängig gemacht, „Nicht jetzt“, abgelehnt/„nicht mehr anbieten“ (R13, R20).
enum ReferenceSuggestionState: String, Sendable { case open, made, undone, notNow, declined }

/// „Schon vollständig vorhanden“, „wird ergänzt“, „Mehrere passende Alben“, „Ähnliches Album gefunden“ (R14).
enum ReferenceMatch: String, Sendable { case alreadyComplete, willExtend, severalFitting, similar }

struct ReferencePhoto: Sendable {
    var id: String
    var hasLocation: Bool
    var atHome: Bool
    var ignored: Bool
    var excluded: Bool
    var isScreenshot: Bool
    var year: Int?
}

struct ReferenceSuggestion: Sendable {
    var id: String
    var area: ReferenceArea
    var placeKind: ReferencePlaceKind?
    var photos: Set<String>
    var maybePhotos: Set<String>
    var state: ReferenceSuggestionState
}

struct ReferenceAlbum: Sendable {
    var id: String
    /// Was jetzt wirklich in Fotos darin liegt (R12).
    var photos: Set<String>
    var editable: Bool
    var madeByAlbumistFor: String?
    var matches: [String: ReferenceMatch]
    var shareOfSuggestion: [String: Double]
    /// R12: Fotos, bei denen unklar ist, ob der Schritt in Fotos geklappt hat; sie gelten als nicht erledigt. Ergänzt.
    var unverifiedPhotos: Set<String> = []
}

struct ReferenceSettings: Sendable {
    var enabledAreas: Set<ReferenceArea>
    var countedAreas: Set<ReferenceArea>
    var onlyYear: Int?
    /// R11: „Länder als eigene Alben“; aus = das Land ist nur ein Ordner (ab Werk). Ergänzt, nötig für F3 und F4.
    var countriesAsAlbums: Bool = false
    /// R9: „Album fürs Zuhause vorschlagen“ an (oder Zuhause benannt, gewählt oder hat schon sein Album). Ergänzt.
    var homeGetsAlbum: Bool = false
}

struct ReferenceLibrary: Sendable {
    var settings: ReferenceSettings
    var photos: [ReferencePhoto]
    var suggestions: [ReferenceSuggestion]
    var albums: [ReferenceAlbum]
}

enum ReferenceStatus: String, Sendable {
    case sorted, partlySorted, unsorted, notCounted, ignored, excluded, unmeasured
}

struct ReferenceCount: Sendable, Equatable {
    var perPhoto: [String: ReferenceStatus]
    var sorted: Int
    var counted: Int
    var ignored: Int
    var excluded: Int
    var unmeasured: Int
}

/// Ein Album, in das ein Foto gehört: ein Vorschlag eines zählenden Bereichs (R2) und ob das Foto dafür erledigt ist.
struct ReferenceMembership: Sendable, Equatable {
    var suggestionID: String
    var area: ReferenceArea
    var done: Bool
}

/// Eine mögliche Antwort auf die offenen Fragen. Jede Kombination wird gerechnet.
struct ReferenceReading: Sendable {
    /// F1: „alle Alben“ je Bereich statt je Album.
    var perArea: Bool
    /// F2: „vielleicht“-Fotos gehören in das Album des Vorschlags.
    var maybeBelongs: Bool
    /// F5: Ein Vorschlag mit „Nicht jetzt“ behält seine Fotos.
    var notNowBelongs: Bool
    /// F5: Ein abgelehnter Vorschlag („nicht mehr anbieten“) behält seine Fotos.
    var declinedBelongs: Bool
    /// F4: Fotos von zu Hause gehören in das Länder-Album des Heimatlands.
    var homeInCountry: Bool

    static let all: [ReferenceReading] = (0..<32).map { bits in
        ReferenceReading(perArea: bits & 1 != 0, maybeBelongs: bits & 2 != 0, notNowBelongs: bits & 4 != 0,
                         declinedBelongs: bits & 8 != 0, homeInCountry: bits & 16 != 0)
    }
}

enum SortedCountReference {
    static func count(_ library: ReferenceLibrary) -> ReferenceCount {
        var perPhoto: [String: ReferenceStatus] = [:]
        for photo in library.photos {
            perPhoto[photo.id] = status(of: photo, in: library)
        }
        return tally(perPhoto)
    }

    static func status(of photo: ReferencePhoto, in library: ReferenceLibrary) -> ReferenceStatus {
        // R7: ausgeschlossen geht vor ignoriert.
        if photo.excluded { return .excluded }
        // R6, R21 („Ignoriert“ zeigt alle Jahre).
        if photo.ignored { return .ignored }
        let settings = library.settings
        // R21: Zeitraum „Nur JJJJ“. Ein Foto ohne Jahr regelt REGEL.md nicht: ungemessen (NOTIZEN.md).
        if let onlyYear = settings.onlyYear {
            guard let year = photo.year else { return .unmeasured }
            if year != onlyYear { return .notCounted }
        }
        let counting = countingAreas(settings)
        // R8: Kein Bereich zählt.
        if counting.isEmpty { return .notCounted }
        // F3: Land als Ordner, LO zählt, Reisen nicht.
        if landFolderQuestion(photo, settings: settings, counting: counting) { return .unmeasured }
        let results = Set(ReferenceReading.all.map { status(of: photo, in: library, reading: $0) })
        if results.count == 1, let only = results.first { return only }
        return .unmeasured
    }

    /// Status unter einer Antwort auf die offenen Fragen (R1, R4, R5, R15).
    static func status(of photo: ReferencePhoto, in library: ReferenceLibrary, reading: ReferenceReading) -> ReferenceStatus {
        let memberships = albumsBelongedTo(photo: photo, in: library, reading: reading)
        // R4, R5: gehört in kein Album eines zählenden Bereichs.
        if memberships.isEmpty { return .notCounted }
        if reading.perArea { return judgePerArea(memberships) }
        return judge(memberships.map(\.done))
    }

    /// R3: Ein Bereich zählt nur, wenn er gewählt und eingeschaltet ist.
    static func countingAreas(_ settings: ReferenceSettings) -> Set<ReferenceArea> {
        settings.enabledAreas.intersection(settings.countedAreas)
    }

    /// R2: die Vorschläge der zählenden Bereiche, in denen das Foto ein sicheres Foto ist, ein Album je Vorschlag.
    static func albumsBelongedTo(photo: ReferencePhoto, in library: ReferenceLibrary,
                                 reading: ReferenceReading) -> [ReferenceMembership] {
        let counting = countingAreas(library.settings)
        var result: [ReferenceMembership] = []
        for suggestion in library.suggestions where counting.contains(suggestion.area) {
            guard belongs(photo, to: suggestion, library: library, reading: reading) else { continue }
            let done = isDone(photo.id, for: suggestion, albums: library.albums)
            result.append(ReferenceMembership(suggestionID: suggestion.id, area: suggestion.area, done: done))
        }
        if needsMissingHomeCountry(photo, library: library, reading: reading, counting: counting) {
            // F4 „ja“: das Album des Heimatlands fehlt als Vorschlag, also ist das Foto dafür nicht erledigt.
            result.append(ReferenceMembership(suggestionID: "F4-home-country", area: .places, done: false))
        }
        return result
    }

    static func belongs(_ photo: ReferencePhoto, to suggestion: ReferenceSuggestion, library: ReferenceLibrary,
                        reading: ReferenceReading) -> Bool {
        let settings = library.settings, albums = library.albums
        let sure = suggestion.photos.contains(photo.id)
        // R19, F2: „vielleicht“-Fotos.
        let maybe = !sure && suggestion.maybePhotos.contains(photo.id)
        guard sure || (maybe && reading.maybeBelongs) else { return false }
        // R20, F5: beiseitegelegte und abgelehnte Vorschläge. R14, R20: Ein zählendes Album, das einen Vorschlag mit
        // „Nicht jetzt“ ganz enthält, gehört ihm trotzdem; dann ist die Zugehörigkeit nicht offen.
        if suggestion.state == .notNow && !reading.notNowBelongs && !wholeInCountingAlbum(suggestion, albums: albums) {
            return false
        }
        if suggestion.state == .declined && !reading.declinedBelongs { return false }
        return homeAllows(photo, suggestion, settings: settings, reading: reading)
    }

    static func wholeInCountingAlbum(_ suggestion: ReferenceSuggestion, albums: [ReferenceAlbum]) -> Bool {
        albums.contains { album in
            counts(album, for: suggestion, among: albums)
                && suggestion.photos.isSubset(of: album.photos.subtracting(album.unverifiedPhotos))
        }
    }

    /// R9: Zuhause; F4: Zuhause im Länder-Album. R18: Monate und Themen nehmen Fotos von zu Hause auf.
    static func homeAllows(_ photo: ReferencePhoto, _ suggestion: ReferenceSuggestion, settings: ReferenceSettings,
                           reading: ReferenceReading) -> Bool {
        guard photo.atHome else { return true }
        switch (suggestion.area, suggestion.placeKind) {
        case (.frequentPlaces, _): return settings.homeGetsAlbum
        case (.places, .town?): return false
        case (.places, .country?): return reading.homeInCountry
        default: return true
        }
    }

    static func needsMissingHomeCountry(_ photo: ReferencePhoto, library: ReferenceLibrary, reading: ReferenceReading,
                                        counting: Set<ReferenceArea>) -> Bool {
        guard reading.homeInCountry, photo.atHome, library.settings.countriesAsAlbums, counting.contains(.places) else {
            return false
        }
        return !library.suggestions.contains { $0.area == .places && $0.placeKind == .country && $0.photos.contains(photo.id) }
    }

    /// F3: Land als Ordner, „Länder und Orte“ zählt, „Reisen“ nicht. Ordner trägt die Eingabe nicht: ungemessen.
    static func landFolderQuestion(_ photo: ReferencePhoto, settings: ReferenceSettings, counting: Set<ReferenceArea>) -> Bool {
        counting.contains(.places) && !counting.contains(.trips) && !settings.countriesAsAlbums && photo.hasLocation
    }

    /// R12, R14: Das Foto liegt jetzt wirklich in Fotos in einem zählenden Album des Vorschlags; eines genügt.
    static func isDone(_ photoID: String, for suggestion: ReferenceSuggestion, albums: [ReferenceAlbum]) -> Bool {
        albums.contains { album in
            album.photos.contains(photoID) && !album.unverifiedPhotos.contains(photoID) && counts(album, for: suggestion, among: albums)
        }
    }

    static func counts(_ album: ReferenceAlbum, for suggestion: ReferenceSuggestion, among albums: [ReferenceAlbum]) -> Bool {
        // R12: das Album, das Albumist für diesen Vorschlag angelegt hat.
        if album.madeByAlbumistFor == suggestion.id { return true }
        // R14: nicht bearbeitbare Alben (geteilte, Smart-Alben) zählen nie; ohne Abgleich-Status kein Bezug.
        guard album.editable, let match = album.matches[suggestion.id] else { return false }
        // R14: Albumists Album eines anderen Vorschlags zählt nur, wenn es diesen Vorschlag schon ganz enthält.
        if album.madeByAlbumistFor != nil && !suggestion.photos.isSubset(of: album.photos) { return false }
        switch match {
        case .alreadyComplete, .willExtend: return true
        case .severalFitting: return isBestFitting(album, for: suggestion, among: albums)
        case .similar: return false
        }
    }

    /// R14: „Mehrere passende Alben“: nur Alben mit ≥ 80 % aus dem Vorschlag, das beste und die gleich guten.
    static func isBestFitting(_ album: ReferenceAlbum, for suggestion: ReferenceSuggestion, among albums: [ReferenceAlbum]) -> Bool {
        let share = album.shareOfSuggestion[suggestion.id] ?? 0
        let best = albums
            .filter { $0.editable && $0.matches[suggestion.id] == .severalFitting }
            .compactMap { $0.shareOfSuggestion[suggestion.id] }
            .max() ?? 0
        return share >= 0.8 && share >= best
    }

    /// R1: in allen → sortiert, in einem Teil → teilweise, in keinem → nicht sortiert.
    static func judge(_ done: [Bool]) -> ReferenceStatus {
        if done.allSatisfy({ $0 }) { return .sorted }
        if done.contains(true) { return .partlySorted }
        return .unsorted
    }

    /// F1 „je Bereich“: ein Bereich ist erledigt, wenn eines seiner Alben das Foto enthält.
    static func judgePerArea(_ memberships: [ReferenceMembership]) -> ReferenceStatus {
        let areas = Set(memberships.map(\.area))
        return judge(areas.map { area in memberships.contains { $0.area == area && $0.done } })
    }

    /// R4, R22: X = sortiert; Y = sortiert + teilweise + nicht sortiert; ungemessene stehen nur in `unmeasured`.
    static func tally(_ perPhoto: [String: ReferenceStatus]) -> ReferenceCount {
        let values = Array(perPhoto.values)
        func number(_ wanted: Set<ReferenceStatus>) -> Int { values.filter { wanted.contains($0) }.count }
        return ReferenceCount(perPhoto: perPhoto, sorted: number([.sorted]),
                              counted: number([.sorted, .partlySorted, .unsorted]), ignored: number([.ignored]),
                              excluded: number([.excluded]), unmeasured: number([.unmeasured]))
    }
}
