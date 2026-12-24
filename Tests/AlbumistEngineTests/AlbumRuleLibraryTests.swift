import Foundation
import Testing
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Which motif albums the learned rule (E30-149) makes of a whole library, against `AlbumRuleLibrary`.
@Suite("The motif albums of a library by the learned rule")
struct AlbumRuleLibraryTests {
    let library: AlbumRuleLibrary
    let engine = ProposalEngine(settings: AlbumRuleLibrary.german, calendar: Fixture.calendar)

    init() throws { library = try AlbumRuleLibrary.stored() }

    private func enough(_ facts: [AssetFacts]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: engine.themes(in: facts, profile: LibraryProfile(facts: facts, trips: [])).map { ($0.category.id, $0.assets.count) })
    }

    private func suggested(_ facts: [AssetFacts], kept: Set<String> = []) -> Set<String> {
        var more: [AlbumProposal] = []
        let suggestions = engine.themeProposals(facts, profile: LibraryProfile(facts: facts, trips: []), users: Set(kept.map(AlbumRuleLibrary.id)),
                                                overrides: OverrideSet(), more: &more)
        return Set(suggestions.compactMap { if case .imageCategory(let id) = $0.kind { id } else { nil } })
    }

    @Test("The same motifs with the same number of photos as the reference, before and now")
    func motifsAreTheReference() {
        #expect(enough(library.facts(before: true)) == library.file.today.enough)
        #expect(suggested(library.facts(before: true)) == Set(library.file.today.suggested))
        #expect(enough(library.facts()) == library.file.new.enough)
        #expect(suggested(library.facts()) == Set(library.file.new.suggested))
        #expect(library.file.new.suggested.count == ProposalEngine.maximumThemes)
    }

    @Test("A motif that has its album stays among the eight, the smallest other one goes")
    func motifWithAnAlbumStays() throws {
        for (motif, expected) in try #require(library.file.new.suggestedWithAnAlbumOf) {
            #expect(!suggested(library.facts()).contains(motif))
            #expect(suggested(library.facts(), kept: [motif]) == Set(expected))
        }
    }

    @Test("More than eight motifs with an album all stay, without one the others wait")
    func moreThanEightWithAnAlbum() {
        let all = Set(library.file.new.enough.keys), nine = Set(library.file.new.enough.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(9).map(\.key))
        #expect(suggested(library.facts(), kept: nine) == nine)
        #expect(suggested(library.facts(), kept: all) == all)
    }

    @Test("An album does not make a motif of too few photos: the limits stay")
    func limitsStay() {
        let few = Set(ImageTaxonomy.all.map(\.id)).subtracting(library.file.new.enough.keys)
        #expect(suggested(library.facts(), kept: few) == Set(library.file.new.suggested))
        // 20 dogs on four days: an album or not, no theme comes back that seldom.
        let dogs = (0..<20).map { index -> AssetFacts in
            AssetFacts(asset: AssetSnapshot(id: AssetID("dog\(index)"), kind: .image, creationDate: Fixture.date("2026-05-0\(1 + index % 4) 1\(index % 10):00"),
                                            pixelWidth: 4032, pixelHeight: 3024), categories: ImageTaxonomy.categories(from: [("dog", 0.95)]))
        }
        #expect(suggested(dogs, kept: ["animal.dog"]).isEmpty)
    }

    @Test("A motif the user turned down or whose album they deleted takes no place it would not have")
    func turnedDownIsNotKept() {
        for decision in [UserOverride.Decision.rejectProposal, .doNotRecreateAlbum] {
            var analysis = AnalysisSnapshot(facts: library.facts())
            analysis.applied = [AlbumRuleLibrary.id("animal.dog")]
            analysis.chosen = [AlbumRuleLibrary.id("vehicle.bicycle")]
            #expect(motifs(engine.suggestions(for: analysis)).isSuperset(of: ["animal.dog", "vehicle.bicycle"]))
            let said = OverrideSet(["animal.dog", "vehicle.bicycle"].map { UserOverride(scope: .source(AlbumRuleLibrary.id($0)), decision: decision) })
            #expect(motifs(engine.suggestions(for: analysis, overrides: said)) == Set(library.file.new.suggested))
        }
    }

    private func motifs(_ suggestions: Suggestions) -> Set<String> {
        Set((suggestions.open + suggestions.dismissed).compactMap { if case .imageCategory(let id) = $0.kind { id } else { nil } })
    }

    @Test("Architektur and Sehenswürdigkeiten stay two albums, also with photos in both")
    func architectureAndLandmarks() throws {
        let suggestions = engine.suggestions(for: AnalysisSnapshot(facts: library.facts())).open
        let architecture = try #require(suggestions.first { $0.kind == .imageCategory("misc.architecture") })
        let landmarks = try #require(suggestions.first { $0.kind == .imageCategory("misc.landmark") })
        #expect(architecture.assetIDs.count == 267 && landmarks.assetIDs.count == 79)
        #expect(!architecture.assetIDs.isDisjoint(with: landmarks.assetIDs))
        #expect(architecture.title == "Architektur" && landmarks.title == "Sehenswürdigkeiten")
    }

    /// The numbers of the typical limits: 2.5 per thousand photos is 25 at 10,000 and 125 at 50,000.
    @Test("The biggest motifs are the same in a library of 3,600, 10,800 and 54,000 of these photos", arguments: [4, 12, 60])
    func manyPhotos(times: Int) {
        let facts = library.facts(), many = (0..<times).flatMap { round in
            facts.map { fact -> AssetFacts in
                let asset = fact.asset
                return AssetFacts(asset: AssetSnapshot(id: AssetID("\(asset.id.rawValue)-\(round)"), kind: .image, creationDate: asset.creationDate,
                                                       pixelWidth: 4032, pixelHeight: 3024), categories: fact.categories)
            }
        }
        #expect(suggested(many) == Set(library.file.new.suggested))
        for (motif, count) in library.file.new.enough where count * times >= LibraryProfile.scaled(15, perMille: 2.5, of: many.count) {
            #expect(enough(many)[motif] == count * times)
        }
    }

    @Test("Screenshots lie in no motif album, videos and photos without a date as before, photos without labels nowhere")
    func otherKindsOfPhotos() {
        let sea = [(identifier: "beach", confidence: 0.84), (identifier: "ocean", confidence: 0.66), (identifier: "water_body", confidence: 0.9)]
        let categories = ImageTaxonomy.categories(from: sea)
        #expect(categories["nature.sea"] == .likely)
        func many(_ kind: MediaKind, _ subtypes: MediaSubtypes, _ categories: [String: Reliability]) -> [AssetFacts] {
            (0..<20).map { index in
                let date = Fixture.date("2026-05-1\(index % 10) 10:00")
                return AssetFacts(asset: AssetSnapshot(id: AssetID("x\(index)"), kind: kind, subtypes: subtypes, creationDate: date,
                                                       pixelWidth: 1179, pixelHeight: 2556), categories: categories)
            }
        }
        #expect(suggested(many(.image, [], categories)) == ["nature.sea"])
        #expect(suggested(many(.video, [], categories)) == ["nature.sea"])
        #expect(suggested(many(.image, .screenshot, categories)).isEmpty)
        #expect(suggested(many(.image, [], ImageTaxonomy.categories(from: []))).isEmpty)
        #expect(suggested([]).isEmpty)
    }

    @Test("„Themen“ off: no motif album, with or without one in Photos")
    func themesOff() {
        var settings = AlbumRuleLibrary.german
        settings.enabledAreas.remove(.imageCategories)
        var analysis = AnalysisSnapshot(facts: library.facts())
        analysis.applied = [AlbumRuleLibrary.id("nature.sea")]
        #expect(motifs(ProposalEngine(settings: settings, calendar: Fixture.calendar).suggestions(for: analysis)).isEmpty)
        settings = AlbumRuleLibrary.german
        settings.imageCategories.disabledCategories = ["nature.sea"]
        #expect(!motifs(ProposalEngine(settings: settings, calendar: Fixture.calendar).suggestions(for: analysis)).contains("nature.sea"))
    }

    @Test("The search finds every photo of an album, and all it found until E30-149", arguments: [
        ("nature.forest", "Wald"), ("misc.architecture", "Architektur"), ("nature.sea", "Meer"), ("vehicle.train", "Züge"),
    ])
    func searchAndAlbumAgree(motif: String, word: String) {
        let found = Set(SearchIndex(facts: library.facts(), calendar: Fixture.calendar).search(word).ids)
        let before = Set(SearchIndex(facts: library.facts(before: true), calendar: Fixture.calendar).search(word).ids)
        #expect(library.photos(of: motif).isSubset(of: found))
        #expect(before.isSubset(of: found))
        #expect(!library.photos(of: motif).isSubset(of: before))
    }

    @Test("The diagnostic report says how both rules see this library")
    func report() throws {
        let facts = library.facts(), report = AlbumRuleReport(facts: facts, contents: library.contents, suggested: 8, engine: engine)
        #expect(report.photos == 900 && report.enough == 17 && report.suggested == 8)
        #expect(report.counts.count == 16)
        for count in report.counts {
            let expected = try #require(library.file.existingAlbums[count.category])
            #expect(count.now == expected.suggested && count.before == expected.had && count.both == expected.suggested - expected.added, "\(count.category)")
        }
        #expect(report.lines.count == 3)
        #expect(report.lines[0].hasPrefix("album rule 6614affc, photos 900, motifs over the minimum 17, suggested 8, took "))
        #expect(report.lines[1].contains("nature.sea 43/21/17"))
        #expect(report.papers == facts.count(where: \.looksLikeDocument) && report.waiting == 0)
        let empty = AlbumRuleReport(facts: [], contents: [:], suggested: 0, engine: engine)
        #expect(empty.photos == 0 && empty.enough == 0 && empty.counts.allSatisfy { $0.now == 0 && $0.before == 0 })
    }
}
