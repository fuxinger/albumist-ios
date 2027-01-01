#if ALBUMIST_OWNER
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
@testable import Albumist

extension VoyageProbe {
    /// A made-up trip of `PassportFixture`, named as the app names one, and the project's free photo (`FilmProof/FOTOS.md`) that stands for its own.
    struct Trip: Sendable {
        var title: String
        /// nil: none of them is on this iPhone.
        var photo: String?
    }

    static let trips = [
        "rom": Trip(title: "Rom, September 2026", photo: "start-rom"),
        "island": Trip(title: "Island, Juni 2026", photo: "start-island"),
        "bangkok": Trip(title: "Bangkok, November 2024"),
        "lissabon": Trip(title: "Lissabon, März 2024", photo: "start-lissabon"),
        "kyoto": Trip(title: "Japan, November 2023", photo: "start-japan"),
        "florenz": Trip(title: "Florenz, Mai 2019", photo: "florenz"),
        "kopenhagen": Trip(title: "Kopenhagen, Juli 2018", photo: "start-kopenhagen"),
        "newyork": Trip(title: "New York, September 2017", photo: "start-newyork"),
        "paris": Trip(title: "Paris, April 2015", photo: "start-paris")
    ]
    /// The same for the first opening, which finds Paris again after eight years.
    static let told = trips.merging(["kyoto": Trip(title: "Paris, November 2023", photo: "paris")]) { _, new in new }

    private static func trip(of photo: AssetID, in trips: [String: Trip]) -> Trip? { trips.first { photo.rawValue.contains("-\($0.key)-") }?.value }

    struct FreePhotos: CoverSource {
        var trips = VoyageProbe.trips

        func cover(for id: AssetID, pixels: CGSize) async -> CoverFetch {
            guard let name = VoyageProbe.trip(of: id, in: trips)?.photo, let photo = FilmProofTests.photo(named: name) else { return .missing }
            VoyageProbe.given += 1
            // As large as Photos would give it: it fills what is asked for. Made once: Photos does not draw on the main thread either.
            let scale = max(pixels.width / photo.size.width, pixels.height / photo.size.height, 1)
            let size = CGSize(width: (photo.size.width * scale).rounded(.up), height: (photo.size.height * scale).rounded(.up))
            if let known = Self.drawn[name], known.size == size { return .image(known, screenshot: false) }
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.opaque) = (1, true)
            let large = UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
            Self.drawn[name] = large
            return .image(large, screenshot: false)
        }

        private static var drawn: [String: UIImage] = [:]

        func lookUp(_ ids: [AssetID]) async {}
    }

    /// The app with these trips. The one to Rome is the newest, thirteen years after the one of the fixture.
    static func model(in folder: URL, of trips: [String: Trip] = trips) throws -> AppModel {
        let model = try PassportFixture.modelOfTrips(in: folder), later = 4_725.0 * 86_400
        model.setFactsForTesting(model.facts.map { fact in
            var fact = fact
            if fact.id.rawValue.contains("-rom-") { fact.asset.creationDate = fact.asset.creationDate?.addingTimeInterval(later) }
            return fact
        })
        var snapshot = try #require(model.snapshot)
        snapshot.proposals = snapshot.proposals.compactMap { proposal in
            guard let known = proposal.assetIDs.first.flatMap({ trip(of: $0, in: trips) }) else { return nil }
            var proposal = proposal
            proposal.title = known.title
            return proposal
        }
        model.snapshot = snapshot
        return model
    }
}
#endif
