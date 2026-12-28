import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistMap
import AlbumistTestSupport

/// The faults planted into the result of a sound analysis, one for each kind (`SelfCheckTests`).
extension SelfCheckTests {
    /// The trips of the snapshot by their start: Rome (0), Florence (1), Sydney (2).
    static func trip(_ input: SelfCheckInput, _ number: Int) throws -> AlbumProposal {
        let trips = input.snapshot.proposals.filter { $0.kind == .trip }
            .sorted { ($0.dateRange?.start ?? .distantPast) < ($1.dateRange?.start ?? .distantPast) }
        return try #require(trips.count > number ? trips[number] : nil)
    }

    static func change(_ input: inout SelfCheckInput, _ number: Int, _ change: (inout AlbumProposal) throws -> Void) throws {
        let id = try trip(input, number).id
        let index = try #require(input.snapshot.proposals.firstIndex { $0.id == id })
        try change(&input.snapshot.proposals[index])
    }

    /// The dates and numbers of a trip suggestion as its photos say.
    static func refit(_ trip: inout AlbumProposal, _ input: SelfCheckInput) throws {
        let taken = input.facts.filter { trip.assetIDs.contains($0.id) }.compactMap(\.asset.creationDate)
        let first = try #require(taken.min()), last = try #require(taken.max())
        trip.dateRange = DateInterval(start: first, end: last)
        trip.reasons = trip.reasons.map { reason in
            guard case let .photosInPlaceDuringPeriod(_, place, _, _) = reason else { return reason }
            return .photosInPlaceDuringPeriod(count: trip.assetIDs.count, place: place, start: first, end: last)
        }
    }

    /// The trip to Rome is no suggestion any more, and no view counts it.
    static func dropTrip(_ input: inout SelfCheckInput) throws {
        let rome = try trip(input, 0).id
        input.snapshot.proposals.removeAll { $0.id == rome }
        input.snapshot.matches[rome] = nil
        input.snapshot.standIns.removeAll { $0.suggestion == rome }
        input.travelCount.trips.removeAll { $0.id == rome }
    }

    /// One photo of Rome is in the album of Florence, too.
    static func shareAPhoto(_ input: inout SelfCheckInput) throws {
        let photo = try #require(try trip(input, 0).assetIDs.min()), before = input
        try change(&input, 1) { florence in
            florence.assetIDs.insert(photo)
            try refit(&florence, before)
        }
    }

    static func theme(_ id: String, _ title: String, _ photos: Set<AssetID>) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: .imageCategory("food"), title: title, folderPath: ["Themen"], assetIDs: photos)
    }

    /// A photo at home, as the analysis knows it.
    static func atHome(_ input: inout SelfCheckInput, _ date: String) throws {
        var home = try #require(input.facts.first { $0.atHome })
        let like = home.id
        home.asset.id = AssetID("home-\(date)")
        home.asset.creationDate = Fixture.date(date)
        input.facts.append(home)
        input.states[home.id] = try #require(input.states[try #require(input.facts.first { $0.atHome }).id])
        input.photos += 1
        input.progress.outsideMainAreas += 1
    }

    static let plants: [Plant] = [
        Plant(kind: .tripWithoutAlbum) { try dropTrip(&$0) },
        Plant(kind: .tripWithoutPlaceName) { input in
            let photos = try trip(input, 0).assetIDs
            try dropTrip(&input)
            for i in input.facts.indices where photos.contains(input.facts[i].id) { input.facts[i].place = nil }
        },
        Plant(kind: .tripAlbumLacksPhotos) { input in
            let before = input
            try change(&input, 0) { rome in
                let middle = before.facts.filter { rome.assetIDs.contains($0.id) && $0.id != rome.coverAssetID }
                    .sorted { ($0.asset.creationDate ?? .distantPast) < ($1.asset.creationDate ?? .distantPast) }[4].id
                rome.assetIDs.remove(middle)
                try refit(&rome, before)
            }
            for i in input.snapshot.standIns.indices { input.snapshot.standIns[i].assetIDs.formIntersection(Set(input.snapshot.proposals.flatMap(\.assetIDs))) }
        },
        // Two suggestions share the photo.
        Plant(kind: .photosInTwoTrips, count: 2) { try shareAPhoto(&$0) },
        Plant(kind: .suggestionWithoutPhotos) { $0.snapshot.proposals.append(theme("empty", "Leer", [])) },
        Plant(kind: .suggestionWithUnknownPhotos) { input in
            input.snapshot.proposals.append(theme("gone", "Weg", Set(input.facts.prefix(9).map(\.id)).union([AssetID("deleted before the analysis")])))
        },
        Plant(kind: .matchWithUnknownAlbum) { input in
            let rome = try trip(input, 0).id
            input.snapshot.matches[rome]?.sameNameAlbums = [CollectionID("deleted before the analysis")]
        },
        Plant(kind: .standInLacksPhotos) { input in
            let rome = try trip(input, 0), other = try #require(input.facts.first { $0.atHome }).id
            input.snapshot.standIns.append(StandIn(area: .places, suggestion: rome.id, dropped: nil,
                                                   assetIDs: Set(rome.assetIDs.sorted().prefix(9)).union([other]), reason: .placeOfTrip))
        },
        Plant(kind: .sameNameTwice) { input in
            let some = Set(input.facts.prefix(5).map(\.id))
            input.snapshot.proposals += [theme("one", "Essen", some), theme("two", "Essen", some)]
        },
        Plant(kind: .datesDoNotFit) { input in
            try change(&input, 0) { rome in
                let range = try #require(rome.dateRange)
                rome.dateRange = DateInterval(start: range.start, end: range.end + 86_400)
            }
        },
        Plant(kind: .coverIsNoneOfItsPhotos) { input in
            let cover = try #require(try trip(input, 2).assetIDs.min())
            try change(&input, 0) { $0.coverAssetID = cover }
        },
        Plant(kind: .numbersDoNotFit) { input in
            try change(&input, 0) { rome in
                let index = try #require(rome.reasons.firstIndex { if case .photosInPlaceDuringPeriod = $0 { true } else { false } })
                guard case let .photosInPlaceDuringPeriod(count, place, start, end) = rome.reasons[index] else { return }
                rome.reasons[index] = .photosInPlaceDuringPeriod(count: count + 1, place: place, start: start, end: end)
            }
        },
        Plant(kind: .folderDoesNotFit) { input in try change(&input, 0) { $0.folderPath = ["Reisen"] } },
        Plant(kind: .sortedListDiffers) { input in
            input.progress.fully += 1
            input.progress.total += 1
            input.photos += 1
        },
        Plant(kind: .unsortedListDiffers) { input in
            input.progress.total += 1
            input.photos += 1
        },
        Plant(kind: .ignoredListDiffers) { input in
            input.progress.ignored += 1
            input.photos += 1
        },
        Plant(kind: .photosDoNotAddUp) { $0.photos += 1 },
        Plant(kind: .countedTripIsNoSuggestion) { input in
            var more = try #require(input.travelCount.trips.first)
            more.id = AlbumistID("no suggestion")
            input.travelCount.trips.append(more)
        },
        // Florence is a day trip far away: at home five minutes before it.
        Plant(kind: .jumpOnOneDay) { try atHome(&$0, "2025-06-11 11:55") },
        Plant(kind: .farDayTripBetweenPhotosAtHome) { input in
            try atHome(&input, "2025-06-11 08:00")
            try atHome(&input, "2025-06-11 18:00")
        },
        Plant(kind: .photosAtHomeDuringTrip) { input in
            // Rome is two days: longer, with a photo at home on two evenings.
            try atHome(&input, "2025-05-03 18:00")
            try atHome(&input, "2025-05-04 01:00")
        },
        Plant(kind: .datedAfterTheAnalysis) { $0.snapshot.datedAfterwards = [AssetID("asset-000001")] },
        Plant(kind: .placeWithoutCountry) { $0.facts[0].countryOutOfReach = true },
        Plant(kind: .implausiblePlace) { input in
            let screenshot = try #require(input.facts.firstIndex { $0.asset.location == nil })
            input.facts[screenshot].asset.location = GeoCoordinate(latitude: 0, longitude: 0)
        },
    ]
}
