import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

extension SelfCheckDetectionTests {
    /// What is told of a trip that moves: numbers of it and of the photos beside it, so that the case can be made again.
    @Test func theShapeOfATrip() throws {
        var library = LibraryBuilder()
        library.daily(from: "2025-02-01", to: "2025-05-01", at: Fixture.Places.munichHome, perDay: 1, hour: 12)
        let trip = [("2025-05-02 12:00", Fixture.Places.florence), ("2025-05-02 18:00", Fixture.Places.florence), ("2025-05-06 12:00", Fixture.Places.rome)]
            .map { library.photo(at: Fixture.date($0.0), $0.1, jitterMeters: 0) }
        library.daily(from: "2025-05-08", to: "2025-05-20", at: Fixture.Places.munichHome, perDay: 1, hour: 12)
        let detection = SelfCheckDetection(assets: library.assets, calendar: Fixture.calendar), shape = try #require(detection.shape(of: Set(trip)))
        #expect(shape.photos == 3 && shape.days == 2 && shape.hours == 96)
        #expect(shape.longestGap == .init(hours: 90, photoFreeDays: 3, kilometers: 231))
        #expect(shape.before?.hours == 24 && shape.before?.photoFreeDays == 0 && shape.after?.hours == 48 && shape.after?.photoFreeDays == 1)
        let home = try #require(shape.kilometersFromHome)
        #expect((480...500).contains(home.lowerBound) && (690...710).contains(home.upperBound), "\(home)")
        #expect(shape.description.hasPrefix("3 photos on 2 days, 96 h, \(home.lowerBound) to \(home.upperBound) km from home; longest gap 90 h, 3 days"))
        // Without a home, without a neighbour, and none of its photos there.
        let alone = SelfCheckDetection(assets: library.assets.filter { trip.contains($0.id) }, calendar: Fixture.calendar)
        #expect(alone.shape(of: [trip[2]])?.after == nil && alone.shape(of: ["not there"]) == nil)
    }
}
