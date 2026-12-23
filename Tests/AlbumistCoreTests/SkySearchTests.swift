import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The search's tile "Himmel" (Fuchs' iPhone 2.12.2026, I-07): "komische Bilder", 2,640 photos
/// and a cover that was nearly black. Every photo Vision gave the label "sky" at half its
/// confidence was in it (a strip of sky above a street was enough), so the topic outgrew every
/// other one and took the tile; its cover was the newest of them, a photo taken in the dark.
/// Test gap: the search's labels were only tested with labels a picture is about (a dog, a
/// beach), never with what is behind most pictures taken outside; covers were only tested for
/// papers and screenshots, never for a photo that is no good as a picture.
@Suite("Himmel: the sky as the subject, never a dark cover")
struct SkySearchTests {
    // MARK: Which labels a picture is found by

    @Test func aStripOfSkyAboveABeachIsFoundAsTheBeach() {
        let labels = [LabelScore("beach", 0.84), LabelScore("sky", 0.72, isPrecise: true), LabelScore("blue_sky", 0.61), LabelScore("ocean", 0.66)]
        #expect(LabelKeywords.keywords(of: labels) == ["beach", "ocean"])
    }

    @Test func skyThatIsThePictureCounts() {
        let labels = [LabelScore("sky", 0.95, isPrecise: true), LabelScore("cloudy", 0.92), LabelScore("sky_other", 0.9, isPrecise: true)]
        #expect(LabelKeywords.keywords(of: labels) == ["sky", "cloudy", "sky_other"])
    }

    /// Vision's own calibration says it is not sure: no confidence makes up for it.
    @Test func skyVisionIsNotSureOfNeverCounts() {
        #expect(LabelKeywords.keywords(of: [LabelScore("sky", 0.97, isPrecise: false)]).isEmpty)
        #expect(LabelKeywords.keywords(of: [LabelScore("blue_sky", 0.89, isPrecise: true)]).isEmpty)
    }

    /// Everything else as before: half the confidence.
    @Test func otherLabelsNeedHalfTheirConfidence() {
        let labels = [LabelScore("dog", 0.5), LabelScore("cat", 0.49), LabelScore("mountain", 0.8, isPrecise: false)]
        #expect(LabelKeywords.keywords(of: labels) == ["dog", "mountain"])
    }

    /// Every label the topic "Himmel" searches for needs the sky to be the subject: a label of the
    /// sky added to the topic later cannot bring the strips of sky back.
    @Test func everyLabelOfTheTopicSkyIsASubjectOnlyLabel() throws {
        let entry = try #require(SearchLexicon.shared.entries.first { $0.german == "Himmel" })
        func labels(_ criterion: SearchCriterion) -> [String] {
            switch criterion {
            case .label(let label): [label]
            case .any(let list): list.flatMap(labels)
            default: []
            }
        }
        let topic = labels(entry.criterion)
        #expect(!topic.isEmpty)
        #expect(Set(topic).isSubset(of: LabelKeywords.subjectOnly.keys), "\(topic)")
    }

    // MARK: The search and its tile

    /// A summer in town: twenty street photos with a strip of sky (newest and most beautiful: the tile of the year takes its
    /// pictures from them), six photos of the sky itself, and one more of the sky taken in the dark, newer than the six.
    struct Summer {
        var library = SearchStartingPointsTests.Library()
        var streets: [AssetID] = []
        var skies: [AssetID] = []
        var dark: AssetID!

        init(goodSkies: Int = 6, dark aesthetics: Double = -0.8) {
            for day in 0..<goodSkies {
                skies.append(add("2026-03-\(String(format: "%02d", day + 1)) 18:00", [LabelScore("sky", 0.95, isPrecise: true), LabelScore("cloudy", 0.92)],
                                 aesthetics: 0.4))
            }
            dark = add("2026-04-01 22:30", [LabelScore("sky", 0.96, isPrecise: true)], aesthetics: aesthetics)
            for day in 1...20 {
                streets.append(add("2026-05-\(String(format: "%02d", day)) 12:00",
                                   [LabelScore("street", 0.82), LabelScore("sky", 0.7, isPrecise: true), LabelScore("blue_sky", 0.55)], aesthetics: 0.6))
            }
        }

        /// A photo as `FactsAssembler` leaves it: its keywords from its labels.
        mutating func add(_ date: String, _ labels: [LabelScore], aesthetics: Double, favorite: Bool = false) -> AssetID {
            let id = library.add(date, favorite: favorite)
            library.facts[library.facts.count - 1].keywords = LabelKeywords.keywords(of: labels)
            library.facts[library.facts.count - 1].aestheticsScore = aesthetics
            return id
        }

        func tile(_ label: String) -> SearchStartingPoint? {
            library.starts().first { $0.suggestion.label == label }
        }
    }

    @Test func theSearchFindsThePhotosOfTheSkyNotTheStreets() {
        let summer = Summer()
        let found = summer.library.index.search("Himmel", now: SearchStartingPointsTests.now)
        #expect(Set(found.ids) == Set(summer.skies + [summer.dark]))
        #expect(Set(summer.library.index.search("Wolken", now: SearchStartingPointsTests.now).ids) == Set(found.ids))
        #expect(Set(summer.library.index.search("Straßen", now: SearchStartingPointsTests.now).ids) == Set(summer.streets))
    }

    /// The streets are the larger topic and lead; the sky follows with its own photos, the
    /// most beautiful first (all alike here: as they were taken) and the newest last, never the dark one while there are better.
    @Test func theTileOfTheSkyShowsTheSkyNeverTheDarkPhoto() throws {
        let summer = Summer()
        let topics = summer.library.starts().filter { $0.suggestion.kind == .category }.map(\.suggestion.label)
        #expect(topics == ["Straßen", "Himmel"])
        let sky = try #require(summer.tile("Himmel"))
        #expect(sky.suggestion.count == 7)
        #expect(sky.coverIDs == [summer.skies[0], summer.skies[1], summer.skies[2], summer.skies[5]])
        #expect(!sky.coverIDs.contains(summer.dark))
    }

    /// Fewer well rated photos than a cover tries: the dark one comes last, so the tile still
    /// has a photo when the others are not on the device; with nothing better it is the cover. One not fit to be shown
    /// (blurred, black; E30-117) is the cover only with nothing better.
    @Test func theDarkPhotoIsTheLastResort() throws {
        let few = Summer(goodSkies: 2, dark: -0.4), unfit = Summer(goodSkies: 2)
        #expect(try #require(few.tile("Himmel")).coverIDs == [few.skies[0], few.skies[1], few.dark])
        #expect(try #require(unfit.tile("Himmel")).coverIDs == [unfit.skies[0], unfit.skies[1]])
        let none = Summer(goodSkies: 0)
        #expect(try #require(none.tile("Himmel")).coverIDs == [none.dark])
    }

    /// The user made a dark photo of the sky a favourite (a year before, so the tile of the
    /// newest year does not take it first): their choice outweighs Vision's rating.
    @Test func aFavouriteIsNeverRatedPoorly() throws {
        var summer = Summer()
        let loved = summer.add("2025-08-12 23:00", [LabelScore("sky", 0.97, isPrecise: true)], aesthetics: -0.9, favorite: true)
        #expect(try #require(summer.tile("Himmel")).coverIDs.first == loved)
    }

    // MARK: Covers

    @Test func aPoorlyRatedPhotoIsACoverOnlyWhenNothingBetterIsThere() {
        let ids: [AssetID] = ["dark", "good", "older", "card", "new"]
        let dates: [AssetID: Date] = ["dark": Fixture.date("2026-05-05 12:00"), "good": Fixture.date("2026-05-04 12:00"),
                                      "older": Fixture.date("2026-05-01 12:00"), "card": Fixture.date("2026-05-06 12:00"),
                                      "new": Fixture.date("2026-05-07 12:00")]
        let ranks: [AssetID: PreviewRank] = ["card": .sensitive, "new": .unknown]
        let poor: Set<AssetID> = ["dark"]
        func candidates(cover: AssetID? = nil, favorites: Set<AssetID> = []) -> [AssetID] {
            PreviewPicker.coverCandidates(ids, cover: cover, dates: dates, ranks: ranks, favorites: favorites, count: 4,
                                          poorlyRated: { poor.contains($0) })
        }
        // After the analysed photos, before the ones not analysed yet (one may be a card).
        #expect(candidates() == ["good", "older", "dark", "new"])
        // The suggestion's own cover too.
        #expect(candidates(cover: "dark") == ["good", "older", "dark", "new"])
        // A favourite leads, however Vision rates it.
        #expect(candidates(favorites: ["dark"]) == ["dark", "good", "older", "new"])
        // Without a rating, as before.
        #expect(PreviewPicker.coverCandidates(ids, cover: nil, dates: dates, ranks: ranks, count: 4) == ["dark", "good", "older", "new"])
    }

    /// Every cover weighs Vision's rating, so one photo is the cover wherever it shows (second
    /// check of A101: the row under "Vorschläge für dieses Foto", the history, the receipt, the
    /// preview before a run, the result's stack and the sorting show still put the dark photo
    /// first while the card and the tab "Alben" did not). Test gap: the rating was tested at the
    /// card and the tab only, and a call that leaves it out quietly takes no rating. Every call in
    /// the app's and the core's code passes it (the tests may leave it out: none of their photos
    /// is rated poorly).
    @Test func everyCoverOfTheAppWeighsTheRating() throws {
        let pickers = ["coverCandidates(": "poorlyRated:", "PlanCovers.cover(": "poorlyRated:", "PlanCovers.albums(": "poorlyRated:",
                       "PlanCovers.mosaic(": "poorlyRated:", "AlbumCover(": "poorlyRated:", "BeautifulCovers.candidates(": "look:",
                       "ResultCoverStack(": "look:", "SortingShowAlbum.cast(": "look:"]
        let files = (AppSource.swiftFiles(under: "Sources") + AppSource.swiftFiles(under: "App/Albumist"))
            .filter { !$0.hasPrefix("Sources/AlbumistTestSupport/") }
        var callers = Set<String>()
        for file in files {
            let source = try AppSource.read(file)
            for (picker, rating) in pickers {
                for call in AppSource.calls(of: picker, in: source) {
                    callers.insert(file)
                    #expect(call.contains(rating), "\(file): \(picker)\(call)) takes no rating")
                }
            }
        }
        #expect(callers.isSuperset(of: ["Sources/AlbumistCore/Planning/PlanCovers.swift", "Sources/AlbumistCore/Planning/ResultCoverStack.swift",
                                        "Sources/AlbumistCore/Design/SortingShowStage.swift",
                                        "Sources/AlbumistCore/Search/SearchStartingPoints.swift",
                                        "Sources/AlbumistCore/Proposals/SuggestionCovers.swift", "App/Albumist/Model/AppModel+History.swift",
                                        "App/Albumist/Model/AppModel+Moments.swift", "App/Albumist/Model/AppModel+SortingShow.swift",
                                        "App/Albumist/Views/Albums/AlbumTabCache.swift", "App/Albumist/Views/Albums/AlbumTiles.swift"]))
        // The receipt's albums go through `PlanCovers.cover(of:)` itself.
        let plans = try AppSource.read("Sources/AlbumistCore/Planning/PlanCovers.swift")
        #expect(AppSource.calls(of: "cover(", in: plans).count == 1)
        #expect(AppSource.calls(of: "cover(", in: plans).allSatisfy { $0.contains("poorlyRated:") })
        // The row under "Vorschläge für dieses Foto" (a photo's info) shows its card's cover, no
        // longer the suggestion's own.
        let rows = try AppSource.read("App/Albumist/Views/ProposalViews.swift")
        let row = try #require(AppSource.body(of: ["struct ProposalRow", "var body"], in: rows))
        #expect(AppSource.code(row).contains("CoverThumbnail(id: model.proposalRowCover(for: proposal)"))
        let model = try AppSource.read("App/Albumist/Model/AppModel+ProposalCard.swift")
        let cover = try #require(AppSource.body(of: ["func proposalRowCover"], in: model))
        #expect(AppSource.code(cover).contains("proposalCoverIDs(for: proposal).first.map(CoverLoader.choices.shown(for:)) ?? coverID(for: proposal)"))
    }

    @Test func poorlyRatedMeansBelowTheMiddle() {
        func facts(_ score: Double?) -> AssetFacts {
            var f = AssetFacts(asset: AssetSnapshot(id: "x"))
            f.aestheticsScore = score
            return f
        }
        #expect(PreviewPicker.isPoorlyRated(facts(-0.01)))
        #expect(!PreviewPicker.isPoorlyRated(facts(0)))
        #expect(!PreviewPicker.isPoorlyRated(facts(0.6)))
        // Not known: not rated poorly (analysed before the score, or not analysed yet).
        #expect(!PreviewPicker.isPoorlyRated(facts(nil)))
        #expect(!PreviewPicker.isPoorlyRated(nil))
    }
}
