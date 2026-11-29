import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine

/// The fixed analysis results of the UI tests' demo library (`DemoAnalysis`, rebuild stage S4,
/// `-AlbumistUITestAnalysedLibrary`): which photo is a demo photo, what each kind gets, and that
/// the results reach the facts the way Vision's do (the rest of the analysis is the real one).
@Suite("Analysed demo library: fixed results")
struct DemoAnalysisTests {
    static let day = Date(timeIntervalSince1970: 1_700_000_000)
    static let order = ["Bestellung bestätigt", "Bestellnummer 304-1188274", "Wanderschuhe, Größe 43", "Lieferung: Donnerstag",
                        "Gesamtbetrag: 89,90 €"]
    static let bill = ["Rechnung Nr. 2024-118", "Stadtwerke Musterstadt", "Abrechnungszeitraum 01.01.–31.12.2024", "Strom 2.340 kWh",
                       "Rechnungsbetrag 812,40 €"]
    static let table = DemoAnalysis.Table([
        DemoAnalysis.Entry(index: 0, name: "IMG_1001.JPG", date: day, kind: .photo),
        DemoAnalysis.Entry(index: 1, name: "IMG_1002.JPG", date: day.addingTimeInterval(60), kind: .photo),
        DemoAnalysis.Entry(index: 2, name: "IMG_1003.PNG", date: day.addingTimeInterval(120), kind: .screenshot(order)),
        DemoAnalysis.Entry(index: 3, name: "IMG_1004.JPG", date: day.addingTimeInterval(180), kind: .document(bill)),
    ])
    static let munich = GeoCoordinate(latitude: 48.1374, longitude: 11.5755)

    static func asset(_ id: AssetID, _ offset: TimeInterval, located: Bool, name: String?, kind: MediaKind = .image) -> AssetSnapshot {
        AssetSnapshot(id: id, kind: kind, creationDate: day.addingTimeInterval(offset), location: located ? munich : nil,
                      originalFilename: name)
    }

    // MARK: The gate

    @Test func onlyADebugSimulatorUIRunWithTheArgumentIsOn() {
        let with = ["-AlbumistUITestUnlocked", AnalysedLibraryGate.argument]
        #expect(AnalysedLibraryGate.isOn(debugBuild: true, simulator: true, uiTestRun: true, arguments: with))
        #expect(!AnalysedLibraryGate.isOn(debugBuild: false, simulator: true, uiTestRun: true, arguments: with))
        #expect(!AnalysedLibraryGate.isOn(debugBuild: true, simulator: false, uiTestRun: true, arguments: with))
        #expect(!AnalysedLibraryGate.isOn(debugBuild: true, simulator: true, uiTestRun: false, arguments: with))
        #expect(!AnalysedLibraryGate.isOn(debugBuild: true, simulator: true, uiTestRun: true, arguments: ["-AlbumistUITestUnlocked"]))
        #expect(AnalysedLibraryGate.argument == "-AlbumistUITestAnalysedLibrary")
    }

    // MARK: Which photo is a demo photo

    @Test func aDemoPhotoIsFoundByItsNameAndDate() {
        #expect(Self.table.entry(for: Self.asset("a", 0, located: true, name: "IMG_1001.JPG"))?.index == 0)
        #expect(Self.table.entry(for: Self.asset("s", 120, located: false, name: "IMG_1003.PNG"))?.index == 2)
        // Photos keeps the date to the fraction of a second it was given; a little off still counts.
        #expect(Self.table.entry(for: Self.asset("b", 60.4, located: true, name: "IMG_1002.JPG"))?.index == 1)
        // A read without file details (photos the store knew already) has no name: the date decides.
        #expect(Self.table.entry(for: Self.asset("c", 180, located: false, name: nil))?.index == 3)
    }

    @Test func everyOtherPhotoGoesToVision() {
        // Another name at the same time: a photo of the simulator's own, or a user's.
        #expect(Self.table.entry(for: Self.asset("x", 0, located: true, name: "IMG_0001.JPG")) == nil)
        // A second away, or more.
        #expect(Self.table.entry(for: Self.asset("y", 1.5, located: true, name: "IMG_1001.JPG")) == nil)
        // A location where the demo photo has none, and none where it has one.
        #expect(Self.table.entry(for: Self.asset("z", 120, located: true, name: nil)) == nil)
        #expect(Self.table.entry(for: Self.asset("w", 0, located: false, name: nil)) == nil)
        // The video and a photo without a date.
        #expect(Self.table.entry(for: Self.asset("v", 0, located: true, name: "IMG_1001.JPG", kind: .video)) == nil)
        #expect(Self.table.entry(for: AssetSnapshot(id: "n", location: Self.munich, originalFilename: "IMG_1001.JPG")) == nil)
    }

    // MARK: What each kind gets

    @Test func aPhotoGetsNatureLabelsAScoreAndNoText() throws {
        let entries = (0..<8).map { DemoAnalysis.Entry(index: $0, name: "IMG_\(1001 + $0).JPG", date: Self.day, kind: .photo) }
        for entry in entries {
            let content = DemoAnalysis.content(for: entry, request: ContentAnalysisRequest())
            #expect(content.isUtility == false && !content.isDocumentLike && content.failedAttempts == nil)
            let score = try #require(content.aestheticsScore)
            #expect(score >= 0.1 && score < 0.6)
            // Every label is a Vision identifier the taxonomy knows, sure enough for its category.
            let categories = ImageTaxonomy.categories(from: content.labels.map { ($0.identifier, $0.confidence) })
            #expect(content.labels.allSatisfy { ImageTaxonomy.byVisionIdentifier[$0.identifier] != nil })
            #expect(categories.count >= 2)
            #expect(DemoAnalysis.text(for: entry).text.isEmpty)
            // The same photo always gets the same result.
            #expect(DemoAnalysis.content(for: entry, request: ContentAnalysisRequest()) == content)
        }
        // Four label sets in turn: flowers, mountains, sea, forest.
        let topics = Set(entries.map { DemoAnalysis.content(for: $0, request: ContentAnalysisRequest()).labels[0].identifier })
        #expect(topics == ["flower", "mountain", "beach", "forest"])
        // A look for the labels alone (`labelsOnly`) gets the same labels; one without labels, none.
        let first = entries[0]
        #expect(DemoAnalysis.content(for: first, request: .labelsOnly).labels
                == DemoAnalysis.content(for: first, request: ContentAnalysisRequest()).labels)
        #expect(DemoAnalysis.content(for: first, request: ContentAnalysisRequest(classify: false)).labels.isEmpty)
    }

    @Test func aScreenshotReadsWhatTheDemoLibraryDrew() throws {
        let entry = try #require(Self.table.entries.first { $0.index == 2 })
        let content = DemoAnalysis.content(for: entry, request: ContentAnalysisRequest())
        #expect(content.isUtility == true && content.labels.isEmpty)
        let text = DemoAnalysis.text(for: entry)
        // `screenshotPNG`: the status bar's time, the title, the details, the button.
        #expect(text.text == (["9:41"] + Self.order + ["Details anzeigen"]).joined(separator: "\n"))
        #expect(text.barcodePayloads.isEmpty && text.source == .original)
        // Classified as Vision's text would be: an order.
        let classified = ScreenshotClassifier().classify(text: text.text)
        #expect(classified.categories[.order] != nil)
    }

    @Test func aPaperIsADocumentWithItsLines() throws {
        let entry = try #require(Self.table.entries.first { $0.index == 3 })
        let content = DemoAnalysis.content(for: entry, request: ContentAnalysisRequest())
        #expect(content.isDocumentLike && content.isUtility == true)
        #expect(DemoAnalysis.text(for: entry).text == Self.bill.joined(separator: "\n"))
        #expect(DocumentAnalyzer().analyze(text: DemoAnalysis.text(for: entry).text)?.type == .invoice)
    }

    // MARK: The stamp of the reused state (format version, checksum, seal)

    static func stamp(version: Int, entries: Int, checksum: String) -> Data {
        let seal = DemoAnalysis.Stamp.seal(version: version, entries: entries, checksum: checksum)
        let json = #"{"version":\#(version),"entries":\#(entries),"checksum":"\#(checksum)","seal":"\#(seal)"}"#
        return Data(json.utf8)
    }

    @Test func aStampOfThisBuildIsAcceptedAndNoneYetIsFine() throws {
        let written = DemoAnalysis.Stamp(table: Self.table)
        #expect(written.version == DemoAnalysis.formatVersion && written.entries == 4)
        #expect(try DemoAnalysis.verify(stored: written.encoded(), against: Self.table).get() == written)
        #expect(try DemoAnalysis.verify(stored: nil, against: Self.table).get() == nil)
    }

    /// Deliberately broken stamps: each one is refused, with its own reason, never taken as "none".
    @Test func aBrokenStampIsRefused() throws {
        let good = DemoAnalysis.Stamp(table: Self.table)
        let encoded = good.encoded()
        func refusal(_ data: Data) -> DemoAnalysis.Refusal? {
            if case let .failure(why) = DemoAnalysis.verify(stored: data, against: Self.table) { return why }
            return nil
        }
        // Not a stamp: garbage, empty, cut off in the middle.
        #expect(refusal(Data("not a stamp".utf8)) == .unreadable)
        #expect(refusal(Data()) == .unreadable)
        #expect(refusal(encoded.prefix(encoded.count / 2)) == .unreadable)
        // A changed checksum without its seal: damaged.
        let text = try #require(String(data: encoded, encoding: .utf8))
        let tampered = text.replacingOccurrences(of: good.checksum, with: String(good.checksum.reversed()))
        #expect(refusal(Data(tampered.utf8)) == .sealBroken)
        // An older and a newer format, each sealed correctly.
        let older = Self.stamp(version: DemoAnalysis.formatVersion - 1, entries: 4, checksum: good.checksum)
        #expect(refusal(older) == .version(found: DemoAnalysis.formatVersion - 1, expected: DemoAnalysis.formatVersion))
        let newer = Self.stamp(version: DemoAnalysis.formatVersion + 1, entries: 4, checksum: good.checksum)
        #expect(refusal(newer) == .version(found: DemoAnalysis.formatVersion + 1, expected: DemoAnalysis.formatVersion))
        // The right format, other results (another checksum, sealed): refused, not reused.
        let other = Self.stamp(version: DemoAnalysis.formatVersion, entries: 4, checksum: String(repeating: "0", count: 32))
        #expect(refusal(other) == .checksum(found: String(repeating: "0", count: 32), expected: good.checksum))
        // The right checksum but another size.
        #expect(refusal(Self.stamp(version: DemoAnalysis.formatVersion, entries: 5, checksum: good.checksum)) != nil)
    }

    /// The checksum follows every photo and every result: a demo library of a changed build
    /// (another line, another date, one photo less) refuses the stamp of the old one.
    @Test func theChecksumChangesWithTheLibraryOrItsResults() {
        let base = DemoAnalysis.checksum(of: Self.table)
        #expect(DemoAnalysis.checksum(of: DemoAnalysis.Table(Self.table.entries)) == base)
        var changedLine = Self.table.entries
        changedLine[2].kind = .screenshot(Self.order.dropLast() + ["Gesamtbetrag: 99,90 €"])
        var changedDate = Self.table.entries
        changedDate[0].date = changedDate[0].date.addingTimeInterval(60)
        let fewer = Array(Self.table.entries.dropLast())
        for entries in [changedLine, changedDate, fewer] {
            let changed = DemoAnalysis.Table(entries)
            #expect(DemoAnalysis.checksum(of: changed) != base)
            let old = DemoAnalysis.Stamp(table: Self.table).encoded()
            if case .success = DemoAnalysis.verify(stored: old, against: changed) { Issue.record("an old stamp was reused") }
        }
    }

    // MARK: Through the facts, as the pipeline stores them

    /// The fixed results go where Vision's go: the photo gets its topics and keywords, the paper
    /// counts as a document whose text is read, the screenshot gets its kind and its text.
    @Test func theResultsReachTheFactsAsVisionsDo() throws {
        let photo = Self.asset("p", 0, located: true, name: "IMG_1001.JPG")
        let shot = AssetSnapshot(id: "s", subtypes: .screenshot, creationDate: Self.day.addingTimeInterval(120), originalFilename: "IMG_1003.PNG")
        let paper = Self.asset("d", 180, located: false, name: "IMG_1004.JPG")
        var contents: [AssetID: ContentAnalysis] = [:]
        var texts: [AssetID: TextResult] = [:]
        for asset in [photo, shot, paper] {
            let entry = try #require(Self.table.entry(for: asset))
            let content = DemoAnalysis.content(for: entry, request: ContentAnalysisRequest())
            contents[asset.id] = content
            guard content.needsTextRecognition(for: asset) else { continue }
            var read = DemoAnalysis.text(for: entry)
            let raw = read.text
            read.text = TextMinimizer.storable(raw)
            let categories = ScreenshotClassifier().classify(text: raw).categories.keys.map(\.rawValue)
            texts[asset.id] = TextResult(text: read, document: DocumentAnalyzer().analyze(text: raw), screenshotCategories: categories)
        }
        #expect(texts["p"] == nil, "a photo's text is never read")
        let facts = FactsAssembler.assemble(assets: [photo, shot, paper], places: [:], contents: contents, texts: texts,
                                            trips: [], frequentPlaces: [], groups: [], inventory: CollectionInventory([]))
        let byID = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0) })
        let photoFacts = try #require(byID["p"])
        #expect(photoFacts.contentKnown && !photoFacts.looksLikeDocument)
        #expect(photoFacts.categories["nature.flower"] != nil && photoFacts.keywords.contains("flower"))
        #expect(byID["d"]?.looksLikeDocument == true && byID["d"]?.document?.type == .invoice)
        #expect(byID["s"]?.recognizedText?.contains("Bestellnummer") == true)
        #expect(byID["s"]?.textCategories.contains(ScreenshotCategory.order.rawValue) == true)
    }
}
