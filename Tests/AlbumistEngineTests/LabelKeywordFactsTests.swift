import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistTestSupport

/// What the pipeline stores reaches the search through `LabelKeywords` (I-07): a strip of sky
/// above a street is no keyword, the sky that is the picture is; results stored before Vision's
/// calibration was asked count by their confidence.
@Suite("Keywords from stored results")
struct LabelKeywordFactsTests {
    @Test func theSearchFindsWhatAPictureShowsNotWhatIsBehindIt() {
        let street = AssetSnapshot(id: "street", creationDate: Date(timeIntervalSince1970: 1_750_000_000))
        let clouds = AssetSnapshot(id: "clouds", creationDate: Date(timeIntervalSince1970: 1_750_000_100))
        let older = AssetSnapshot(id: "older", creationDate: Date(timeIntervalSince1970: 1_750_000_200))
        let contents: [AssetID: ContentAnalysis] = [
            "street": ContentAnalysis(labels: [LabelScore("street", 0.82), LabelScore("sky", 0.74, isPrecise: true)]),
            "clouds": ContentAnalysis(labels: [LabelScore("sky", 0.95, isPrecise: true), LabelScore("cloudy", 0.91, isPrecise: true)]),
            "older": ContentAnalysis(labels: [LabelScore("sky", 0.93), LabelScore("dog", 0.6)]),
        ]
        let facts = FactsAssembler.assemble(assets: [street, clouds, older], places: [:], contents: contents, texts: [:],
                                            trips: [], frequentPlaces: [], groups: [], inventory: CollectionInventory([]))
        let keywords = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0.keywords) })
        #expect(keywords["street"] == ["street"])
        #expect(keywords["clouds"] == ["sky", "cloudy"])
        #expect(keywords["older"] == ["sky", "dog"])
    }
}
