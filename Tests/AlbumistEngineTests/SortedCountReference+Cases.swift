import Foundation

// Fälle C01–C30 aus REGEL.md Abschnitt 3 als Daten. Kürzel der Flags: H = zu Hause, I = ignoriert, X = ausgeschlossen,
// S = Bildschirmfoto, - = ohne Ort. Nicht genannte Bereiche sind aus. Länder ab Werk als Ordner.
// Ring nur dort, wo REGEL.md ihn eindeutig nennt; bei C22, C27, C28 ist er ungemessen (nil).

struct ReferenceRing: Sendable, Equatable {
    var sorted: Int
    var counted: Int
}

struct ReferenceCase: Sendable {
    var name: String
    var library: ReferenceLibrary
    var expected: [String: ReferenceStatus]
    var ring: ReferenceRing?
    var rule: String
}

private func photo(_ id: String, _ flags: String = "", year: Int? = 2024) -> ReferencePhoto {
    ReferencePhoto(id: id, hasLocation: !flags.contains("-"), atHome: flags.contains("H"), ignored: flags.contains("I"),
                   excluded: flags.contains("X"), isScreenshot: flags.contains("S"), year: year)
}

private func photos(_ ids: String...) -> [ReferencePhoto] { ids.map { photo($0) } }

private func sug(_ id: String, _ area: ReferenceArea, _ ids: Set<String>, _ state: ReferenceSuggestionState,
                 kind: ReferencePlaceKind? = nil) -> ReferenceSuggestion {
    ReferenceSuggestion(id: id, area: area, placeKind: kind, photos: ids, maybePhotos: [], state: state)
}

/// Album, das Albumist für den Vorschlag angelegt hat; Inhalt = was jetzt in Fotos darin liegt.
private func made(_ id: String, for suggestionID: String, _ ids: Set<String>) -> ReferenceAlbum {
    ReferenceAlbum(id: id, photos: ids, editable: true, madeByAlbumistFor: suggestionID, matches: [:], shareOfSuggestion: [:])
}

/// Album des Nutzers mit Abgleich-Status je Vorschlag.
private func user(_ id: String, _ ids: Set<String>, _ matches: [String: ReferenceMatch], editable: Bool = true) -> ReferenceAlbum {
    ReferenceAlbum(id: id, photos: ids, editable: editable, madeByAlbumistFor: nil, matches: matches, shareOfSuggestion: [:])
}

private func counting(_ areas: Set<ReferenceArea>, enabled: Set<ReferenceArea>? = nil) -> ReferenceSettings {
    ReferenceSettings(enabledAreas: enabled ?? areas, countedAreas: areas)
}

private func lib(_ settings: ReferenceSettings, _ photos: [ReferencePhoto], _ suggestions: [ReferenceSuggestion],
                 _ albums: [ReferenceAlbum]) -> ReferenceLibrary {
    ReferenceLibrary(settings: settings, photos: photos, suggestions: suggestions, albums: albums)
}

private func ring(_ sorted: Int, _ counted: Int) -> ReferenceRing { ReferenceRing(sorted: sorted, counted: counted) }

private let so = ReferenceStatus.sorted, ts = ReferenceStatus.partlySorted, ns = ReferenceStatus.unsorted
private let nm = ReferenceStatus.notCounted, ign = ReferenceStatus.ignored, aus = ReferenceStatus.excluded
private let unk = ReferenceStatus.unmeasured

private let rome = photos("f1", "f2", "f3")

private func romeAndCity(_ s1: ReferenceSuggestionState, _ s2: ReferenceSuggestionState,
                         _ s3: ReferenceSuggestionState) -> [ReferenceSuggestion] {
    [sug("V1", .trips, ["f1", "f2"], s1), sug("V2", .trips, ["f3"], s2), sug("V3", .places, ["f1", "f2", "f3"], s3, kind: .town)]
}

enum ReferenceCases {
    static let all: [ReferenceCase] = tripCases + placeCases + homeCases + albumCases + countryCases + otherCases

    static let tripCases: [ReferenceCase] = [
        ReferenceCase(name: "C01 nur Reise, angelegt",
                      library: lib(counting([.trips]), photos("f1", "f2"), [sug("V1", .trips, ["f1", "f2"], .made)],
                                   [made("A1", for: "V1", ["f1", "f2"])]),
                      expected: ["f1": so, "f2": so], ring: ring(2, 2), rule: "R1, R2, R12"),
        ReferenceCase(name: "C02 nur Reise, offen",
                      library: lib(counting([.trips]), photos("f1", "f2"), [sug("V1", .trips, ["f1", "f2"], .open)], []),
                      expected: ["f1": ns, "f2": ns], ring: ring(0, 2), rule: "R1, R4, R24")
    ]

    static let placeCases: [ReferenceCase] = [
        ReferenceCase(name: "C03 Reise + Stadt, beide angelegt",
                      library: lib(counting([.trips, .places]), rome, romeAndCity(.made, .made, .made),
                                   [made("A1", for: "V1", ["f1", "f2"]), made("A2", for: "V2", ["f3"]),
                                    made("A3", for: "V3", ["f1", "f2", "f3"])]),
                      expected: ["f1": so, "f2": so, "f3": so], ring: ring(3, 3), rule: "R1, R10"),
        ReferenceCase(name: "C04 Reise + Stadt, nur Reisen angelegt",
                      library: lib(counting([.trips, .places]), rome, romeAndCity(.made, .made, .open),
                                   [made("A1", for: "V1", ["f1", "f2"]), made("A2", for: "V2", ["f3"])]),
                      expected: ["f1": ts, "f2": ts, "f3": ts], ring: ring(0, 3), rule: "R1, R15"),
        ReferenceCase(name: "C05 gemischt",
                      library: lib(counting([.trips, .places]), rome, romeAndCity(.made, .open, .made),
                                   [made("A1", for: "V1", ["f1", "f2"]), made("A3", for: "V3", ["f1", "f2", "f3"])]),
                      expected: ["f1": so, "f2": so, "f3": ts], ring: ring(2, 3), rule: "R1, R15"),
        ReferenceCase(name: "C06 Stadt ohne eigenes Album",
                      library: lib(counting([.trips, .places]), photos("f1", "f2"), [sug("V1", .trips, ["f1", "f2"], .made)],
                                   [made("A1", for: "V1", ["f1", "f2"])]),
                      expected: ["f1": so, "f2": so], ring: ring(2, 2), rule: "R10, R11")
    ]

    static let homeCases: [ReferenceCase] = [
        ReferenceCase(name: "C07 Zuhause-Foto",
                      library: lib(counting([.trips, .places]), photos("f1", "f2") + [photo("f3", "H")],
                                   [sug("V1", .trips, ["f1", "f2"], .made)], [made("A1", for: "V1", ["f1", "f2"])]),
                      expected: ["f1": so, "f2": so, "f3": nm], ring: ring(2, 2), rule: "R5, R9"),
        ReferenceCase(name: "C08 Zuhause-Foto, Monate zählen",
                      library: lib(counting([.trips, .chronology]), [photo("f1"), photo("f2", "H")],
                                   [sug("V1", .trips, ["f1"], .made), sug("V2", .chronology, ["f1"], .open),
                                    sug("V3", .chronology, ["f2"], .open)], [made("A1", for: "V1", ["f1"])]),
                      expected: ["f1": ts, "f2": ns], ring: ring(0, 2), rule: "R9, R15, R18"),
        ReferenceCase(name: "C09 Zuhause-Album gewünscht",
                      library: lib(ReferenceSettings(enabledAreas: [.frequentPlaces], countedAreas: [.frequentPlaces],
                                                     homeGetsAlbum: true),
                                   [photo("f1", "H"), photo("f2", "H")], [sug("V1", .frequentPlaces, ["f1", "f2"], .made)],
                                   [made("A1", for: "V1", ["f1"])]),
                      expected: ["f1": so, "f2": ns], ring: ring(1, 2), rule: "R9, R12"),
        ReferenceCase(name: "C10 Zuhause bei Häufige Orte, Schalter aus",
                      library: lib(counting([.frequentPlaces]), [photo("f1", "H"), photo("f2", "H"), photo("f3")],
                                   [sug("V1", .frequentPlaces, ["f3"], .open)], []),
                      expected: ["f1": nm, "f2": nm, "f3": ns], ring: ring(0, 1), rule: "R5, R9"),
        ReferenceCase(name: "C11 ignoriert",
                      library: lib(counting([.trips]), [photo("f1"), photo("f2"), photo("f3", "I"), photo("f4", "I")],
                                   [sug("V1", .trips, ["f1", "f2", "f3"], .made), sug("V2", .trips, ["f4"], .open)],
                                   [made("A1", for: "V1", ["f1", "f2", "f3"])]),
                      expected: ["f1": so, "f2": so, "f3": ign, "f4": ign], ring: ring(2, 2), rule: "R6"),
        ReferenceCase(name: "C12 ausgeschlossen",
                      library: lib(counting([.trips]), [photo("f1"), photo("f2", "X"), photo("f3", "XI")],
                                   [sug("V1", .trips, ["f1", "f2", "f3"], .made)], [made("A1", for: "V1", ["f1", "f2", "f3"])]),
                      expected: ["f1": so, "f2": aus, "f3": aus], ring: ring(1, 1), rule: "R7")
    ]

    static let albumCases: [ReferenceCase] = [
        ReferenceCase(name: "C13 angelegt, dann rückgängig",
                      library: lib(counting([.trips]), photos("f1", "f2"), [sug("V1", .trips, ["f1", "f2"], .undone)], []),
                      expected: ["f1": ns, "f2": ns], ring: ring(0, 2), rule: "R12, R13"),
        ReferenceCase(name: "C14 ergänzt, dann rückgängig",
                      library: lib(counting([.trips]), photos("f1", "f2", "f3", "f4", "f5"),
                                   [sug("V1", .trips, ["f1", "f2", "f3", "f4", "f5"], .undone)],
                                   [user("N1", ["f1", "f2", "f3"], ["V1": .willExtend])]),
                      expected: ["f1": so, "f2": so, "f3": so, "f4": ns, "f5": ns], ring: ring(3, 5), rule: "R13, R14"),
        ReferenceCase(name: "C15 Foto in Fotos aus dem Album genommen",
                      library: lib(counting([.trips]), photos("f1", "f2"), [sug("V1", .trips, ["f1", "f2"], .made)],
                                   [made("A1", for: "V1", ["f1"])]),
                      expected: ["f1": so, "f2": ns], ring: ring(1, 2), rule: "R12"),
        ReferenceCase(name: "C16 Album in Fotos geleert",
                      library: lib(counting([.trips]), photos("f1", "f2"), [sug("V1", .trips, ["f1", "f2"], .made)],
                                   [made("A1", for: "V1", [])]),
                      expected: ["f1": ns, "f2": ns], ring: ring(0, 2), rule: "R12"),
        ReferenceCase(name: "C17 Album des Nutzers schon vollständig",
                      library: lib(counting([.trips]), photos("f1", "f2", "f3"), [sug("V1", .trips, ["f1", "f2", "f3"], .open)],
                                   [user("N1", ["f1", "f2", "f3"], ["V1": .alreadyComplete])]),
                      expected: ["f1": so, "f2": so, "f3": so], ring: ring(3, 3), rule: "R14"),
        ReferenceCase(name: "C18 nur „Ähnliches Album gefunden“",
                      library: lib(counting([.trips]),
                                   photos("f1", "f2", "f3", "f4", "f5") + [photo("g1", "H"), photo("g2", "H"), photo("g3", "H")],
                                   [sug("V1", .trips, ["f1", "f2", "f3", "f4", "f5"], .open)],
                                   [user("N1", ["f1", "f2", "f3", "g1", "g2", "g3"], ["V1": .similar])]),
                      expected: ["f1": ns, "f2": ns, "f3": ns, "f4": ns, "f5": ns, "g1": nm, "g2": nm, "g3": nm],
                      ring: ring(0, 5), rule: "R14"),
        // C19: Abgleich-Status des geteilten Albums nennt REGEL.md nicht; „schon vollständig“ ist der strengste Fall.
        ReferenceCase(name: "C19 nicht bearbeitbares Album",
                      library: lib(counting([.trips]), photos("f1", "f2"), [sug("V1", .trips, ["f1", "f2"], .open)],
                                   [user("N1", ["f1", "f2"], ["V1": .alreadyComplete], editable: false)]),
                      expected: ["f1": ns, "f2": ns], ring: ring(0, 2), rule: "R14")
    ]

    static let countryCases: [ReferenceCase] = [
        ReferenceCase(name: "C20 Länder als Ordner",
                      library: lib(counting([.trips, .places]), rome,
                                   [sug("V1", .trips, ["f1", "f2"], .made), sug("V2", .trips, ["f3"], .made)],
                                   [made("A1", for: "V1", ["f1", "f2"]), made("A2", for: "V2", ["f3"])]),
                      expected: ["f1": so, "f2": so, "f3": so], ring: ring(3, 3), rule: "R11"),
        ReferenceCase(name: "C21 Länder als Alben",
                      library: lib(ReferenceSettings(enabledAreas: [.trips, .places], countedAreas: [.trips, .places],
                                                     countriesAsAlbums: true), rome,
                                   [sug("V1", .trips, ["f1", "f2"], .made), sug("V2", .trips, ["f3"], .open),
                                    sug("V3", .places, ["f1", "f2", "f3"], .made, kind: .country)],
                                   [made("A1", for: "V1", ["f1", "f2"]), made("A3", for: "V3", ["f1", "f2", "f3"])]),
                      expected: ["f1": so, "f2": so, "f3": ts], ring: ring(2, 3), rule: "R11, R15"),
        ReferenceCase(name: "C22 Land + Stadt im selben Bereich",
                      library: lib(ReferenceSettings(enabledAreas: [.trips, .places], countedAreas: [.trips, .places],
                                                     countriesAsAlbums: true), photos("f1", "f2"),
                                   [sug("V1", .trips, ["f1"], .made), sug("V2", .trips, ["f2"], .made),
                                    sug("V3", .places, ["f1", "f2"], .made, kind: .town),
                                    sug("V4", .places, ["f1", "f2"], .open, kind: .country)],
                                   [made("A1", for: "V1", ["f1"]), made("A2", for: "V2", ["f2"]), made("A3", for: "V3", ["f1", "f2"])]),
                      expected: ["f1": unk, "f2": unk], ring: nil, rule: "F1")
    ]

    static let otherCases: [ReferenceCase] = [
        ReferenceCase(name: "C23 ein Bereich ausgeschaltet",
                      library: lib(counting([.trips, .themes], enabled: [.trips]), [photo("f1"), photo("f2", "H")],
                                   [sug("V1", .trips, ["f1"], .made)], [made("A1", for: "V1", ["f1"])]),
                      expected: ["f1": so, "f2": nm], ring: ring(1, 1), rule: "R3"),
        ReferenceCase(name: "C24 kein Bereich zählt",
                      library: lib(counting([], enabled: [.trips, .places]),
                                   [photo("f1"), photo("f2"), photo("f3", "I"), photo("f4", "X")],
                                   [sug("V1", .trips, ["f1"], .made), sug("V2", .trips, ["f2"], .open)],
                                   [made("A1", for: "V1", ["f1"])]),
                      expected: ["f1": nm, "f2": nm, "f3": ign, "f4": aus], ring: ring(0, 0), rule: "R8"),
        ReferenceCase(name: "C25 Monate zählen",
                      library: lib(counting([.chronology]), [photo("f1", "H"), photo("f2"), photo("f3", "-")],
                                   [sug("V1", .chronology, ["f1", "f2"], .made), sug("V2", .chronology, ["f3"], .open)],
                                   [made("A1", for: "V1", ["f1", "f2"])]),
                      expected: ["f1": so, "f2": so, "f3": ns], ring: ring(2, 3), rule: "R18"),
        ReferenceCase(name: "C26a Bildschirmfoto, SC zählt nicht",
                      library: screenshotLibrary(counted: [.trips]),
                      expected: ["f1": so, "f2": nm], ring: ring(1, 1), rule: "R3, R17"),
        ReferenceCase(name: "C26b Bildschirmfoto, SC zählt",
                      library: screenshotLibrary(counted: [.trips, .screenshots]),
                      expected: ["f1": so, "f2": so], ring: ring(2, 2), rule: "R17"),
        ReferenceCase(name: "C27 „vielleicht“-Foto",
                      library: lib(counting([.trips]), [photo("f1"), photo("f2"), photo("f3", "-")],
                                   [ReferenceSuggestion(id: "V1", area: .trips, placeKind: nil, photos: ["f1", "f2"],
                                                        maybePhotos: ["f3"], state: .made)],
                                   [made("A1", for: "V1", ["f1", "f2"])]),
                      expected: ["f1": so, "f2": so, "f3": unk], ring: nil, rule: "R19, F2"),
        ReferenceCase(name: "C28 abgelehnter Vorschlag",
                      library: lib(counting([.trips]), photos("f1", "f2", "f3", "f4", "f5"),
                                   [sug("V1", .trips, ["f1", "f2"], .made), sug("V2", .trips, ["f3", "f4"], .notNow),
                                    sug("V3", .trips, ["f5"], .declined)],
                                   [made("A1", for: "V1", ["f1", "f2"])]),
                      expected: ["f1": so, "f2": so, "f3": unk, "f4": unk, "f5": unk], ring: nil, rule: "R20, F5"),
        ReferenceCase(name: "C29 zwei Bereiche, einer erledigt",
                      library: lib(counting([.trips, .themes]), [photo("f1"), photo("f2"), photo("f3", "H")],
                                   [sug("V1", .trips, ["f1", "f2"], .made), sug("V2", .themes, ["f1", "f3"], .open)],
                                   [made("A1", for: "V1", ["f1", "f2"])]),
                      expected: ["f1": ts, "f2": so, "f3": ns], ring: ring(1, 3), rule: "R15"),
        ReferenceCase(name: "C30 Zeitraum „Nur 2026“",
                      library: lib(ReferenceSettings(enabledAreas: [.trips], countedAreas: [.trips], onlyYear: 2026),
                                   [photo("f1", year: 2026), photo("f2", year: 2025)],
                                   [sug("V1", .trips, ["f1"], .made), sug("V2", .trips, ["f2"], .open)],
                                   [made("A1", for: "V1", ["f1"])]),
                      expected: ["f1": so, "f2": nm], ring: ring(1, 1), rule: "R21")
    ]

    /// C26a/C26b: f2 ist ein Bildschirmfoto ohne Ort außerhalb jeder Reise; SC ist eingeschaltet.
    static func screenshotLibrary(counted: Set<ReferenceArea>) -> ReferenceLibrary {
        lib(counting(counted, enabled: [.trips, .screenshots]), [photo("f1"), photo("f2", "S-")],
            [sug("V1", .trips, ["f1"], .made), sug("V2", .screenshots, ["f2"], .made)],
            [made("A1", for: "V1", ["f1"]), made("A2", for: "V2", ["f2"])])
    }
}
