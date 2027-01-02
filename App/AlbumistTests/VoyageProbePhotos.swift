#if ALBUMIST_OWNER
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistMap
@testable import Albumist

/// A hand that holds the iPhone: it turns it to the right so fast, in degrees a second, or lays it on a table.
@MainActor
final class VoyageHand {
    var turns = 0.0
    var isFlat = false

    func reading() -> PhotoTilt.Reading { PhotoTilt.Reading(time: CACurrentMediaTime(), turnsRight: turns, flat: isFlat ? -1 : -0.6) }
}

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
    /// Names that need two lines: after a space and after a hyphen.
    static let longest = [
        "rom": "Garmisch-Partenkirchen, September 2026", "island": "Vereinigte Arabische Emirate, Juni 2026", "lissabon": "Bosnien und Herzegowina, März 2024",
        "paris": "Berchtesgadener Land, April 2015"
    ]
    /// The same for the first opening, which finds Paris again after eight years.
    static let told = trips.merging(["kyoto": Trip(title: "Paris, November 2023", photo: "paris")]) { _, new in new }

    private static func trip(of photo: AssetID, in trips: [String: Trip]) -> Trip? { trips.first { photo.rawValue.contains("-\($0.key)-") }?.value }

    /// Every trip near the one in the middle that has a photo shows it, with what stands in front and the thread's own way. A test build needs many
    /// seconds for one.
    static func photosAreThere(_ model: AppModel, in window: UIWindow, of trips: [String: Trip] = trips, within seconds: Double = 60) async -> Bool {
        let strip = ScreenTree.views(in: window, of: UIScrollView.self).max { $0.contentSize.width < $1.contentSize.width }
        let middle = Int((Double(strip?.contentOffset.x ?? 0) / (window.bounds.width + VoyageRoom.gap)).rounded())
        let wanted = model.voyageTrips.enumerated().filter { number, proposal in
            abs(number - middle) <= 2 && proposal.assetIDs.first.flatMap { trip(of: $0, in: trips) }?.photo != nil
        }.count
        func there() -> Int { ScreenTree.views(in: window, of: SilkView.self).first { $0.floor != nil }?.now.prints.count ?? 0 }
        let began = CACurrentMediaTime(), isThere = await until(seconds) { there() >= wanted }
        print("VOYAGE_FACT \(there()) of \(wanted) photos near trip \(middle) after \(String(format: "%.1f", CACurrentMediaTime() - began)) s")
        return isThere
    }

    struct FreePhotos: CoverSource {
        var trips = VoyageProbe.trips

        func cover(for id: AssetID, pixels: CGSize) async -> CoverFetch {
            guard let name = VoyageProbe.trip(of: id, in: trips)?.photo, let photo = FilmProofTests.photo(named: name) else { return .missing }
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
            // „Zeig mir Meer“ finds these three.
            if ["-island-", "-lissabon-", "-kopenhagen-"].contains(where: fact.id.rawValue.contains) { fact.categories["nature.sea"] = .certain }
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

    /// Each of them plays as a film, as nearly every real trip does; most of the made-up ones stay at one place. To be said before a page is open.
    static func givesFilms(_ model: AppModel) {
        let all = model.voyageTrips.map { ($0.id, StartPage.TripFacts(favorites: 0, playsAsFilm: true)) }
        model.travel.setFactsForTesting(Dictionary(all) { first, _ in first }, for: model.startTravelKey)
    }
}
#endif
