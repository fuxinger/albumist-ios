import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fuchs 4.12.2026 (decision 1): „Der bisherige Film der regulären App bleibt bis dahin erhalten.“ E30-42: the new film
/// only behind a hidden switch for Fuchs (`FilmEdition.journey`), today's film the standard. The film the app makes by
/// default (`TripFlight(stops:home:lens:calm:)`, `FilmEdition.today`) against main's: its fingerprint (`FilmFingerprint`)
/// for each sample trip as main 6fc69be makes it, measured on Linux 12.12.2026. Today's film takes none of the new
/// film's options (`FilmAsk.asToday`): asked for all of them, it is still main's.
@Suite("Trip film: the app's film without probe options, against main's")
struct FilmDefaultPathTests {
    /// `FilmFingerprint.print` of each of `FilmFingerprint.trips` in main 6fc69be, in order.
    static let main: [[Double]] = [
        [-2.6, 48.6491, 39.1491, 40.5491, 3, 8.8991, 9.6491, 14.1491, 19.1491, 19.8991, 24.3991, 29.3991, 30.1491, 34.6491, 60668.1099, 48.137,
         11.575, 33, 176.1994, 0, 78779.0321, 48.1316, 11.5755, 30.8577, 176.2052, 0.0035, 44010.4152, 46.6048, 11.7231, 33, 167.4278, 0.9974, 3800,
         46.6008, 11.7235, 33, 80, 1, 3814.6258, 46.6008, 11.7235, 33, 80.0002, 1.0013, 3933.2002, 46.6039, 11.749, 33, 62.9876, 1.9881, 3800,
         46.6039, 11.7493, 33, 20, 2, 5945.4252, 46.6142, 11.7547, 33, 15.1712, 2.6058, 3800, 46.6208, 11.7582, 33, 0, 3, 4960.6143, 46.6204, 11.758,
         33, 0, 3.0068, 20213.7079, 46.5932, 11.7437, 30, 0.0376, 4, 21225.9614, 46.5932, 11.7437, 30, 2.6909, 4, 21477.2425, 46.5932, 11.7437, 30,
         5, 4],
        [-2.6, 53.9666, 44.4666, 45.8666, 3, 8.8991, 9.6491, 14.1491, 21.8018, 22.5518, 27.0518, 34.7046, 35.4546, 39.9546, 60668.1099, 48.137,
         11.575, 33, 176.1994, 0, 121504.5786, 48.1131, 11.5774, 21.4655, 176.21, 0.0155, 11001.5399, 46.601, 11.7235, 33, 162.9252, 0.9999, 3800,
         46.6008, 11.7235, 33, 80, 1, 19155.4775, 46.6016, 11.7297, 25.3159, 80.0521, 1.016, 4290.1497, 46.647, 12.1105, 33, 61.6551, 1.9998, 3800,
         46.647, 12.1105, 33, 20, 2, 71659.1643, 46.7369, 12.1583, 11.8092, 18.4178, 2.3548, 3696.6204, 46.9004, 12.2456, 33, 356.5608, 3, 3800,
         46.9004, 12.2456, 33, 0, 3, 227565.7107, 46.5822, 12.0464, 28.3656, 0, 4, 244705.1245, 46.5495, 12.0261, 28.3656, 2.3219, 4, 248213.933,
         46.5495, 12.0261, 28.3656, 5, 4],
        [-2.6, 97.0911, 87.5911, 88.9911, 5, 3.9, 4.65, 9.15, 21.5985, 22.3485, 26.8485, 39.297, 40.047, 44.547, 56.9955, 57.7455, 62.2455, 74.694,
         75.444, 79.944, 8360, 46.6008, 11.7235, 32.2165, 80, 0, 3800, 46.6008, 11.7235, 33, 80, 0, 443739.5557, 46.6459, 12.101, 10, 80.0952,
         0.0975, 3800, 47.0035, 15.6212, 33, 20, 1, 97517.1913, 47.0143, 15.627, 10.3156, 20.2358, 1.0043, 3913.0227, 49.5302, 17.0425, 33, 44.0524,
         2, 16793.0866, 49.5303, 17.043, 26.7211, 80.3799, 2.0001, 4769.2994, 49.9257, 21.1717, 33, 62.8466, 3, 5183.0154, 49.9257, 21.1717, 33,
         20.0544, 3, 9757.1933, 52.4514, 22.6854, 31.3789, 4.4288, 4, 3854.759, 52.4515, 22.6854, 33, 0, 4, 4583409.7953, 46.3602, 17.4932, 2.2004,
         0, 4, 4846472.6912, 46.3602, 17.4932, 1.7885, 0, 4],
        [-2.6, 101.7074, 92.2074, 93.6074, 5, 3.9, 4.65, 9.15, 22.15, 22.9, 27.4, 40.4, 41.15, 45.65, 58.65, 59.4, 63.9, 76.9, 77.65, 82.15, 8360,
         46.6008, 11.7235, 32.2165, 80, 0, 3800, 46.6008, 11.7235, 33, 0, 0, 11735439.8602, 47.217, 18.5668, 0, 0, 0.1747, 3800, 44.5584, 50.5549,
         33, 0, 1, 1763308.6952, 44.9649, 50.764, 10, 0, 1.016, 3685.3151, 68.2855, 75.3508, 33, 0, 2, 444205.5567, 68.2867, 75.3685, 10, 0, 2.0002,
         3929.515, 58.99, 135.4878, 33, 0, 3, 48782.9893, 58.9902, 135.488, 14.9815, 0, 3, 4585.1812, 79.5556, -165.6484, 33, 0, 4, 8624.2046,
         79.5556, -165.6484, 31.9887, 0, 4, 33211066.8527, 30.0662, 63.6374, 0, 0, 4, 31613574.2613, 30.0662, 63.6374, 0, 0, 4],
        [-2.6, 84.8657, 75.3657, 76.7657, 6, 3.9, 4.65, 9.15, 15.2435, 15.9935, 20.4935, 25.8515, 26.6015, 31.1015, 38.8649, 39.6149, 44.1149,
         51.6686, 52.4186, 56.9186, 65.0354, 65.7854, 70.2854, 8360, 43.0925, 11.7808, 32.2165, 257.219, 0, 3800, 43.0925, 11.7808, 33, 257.219, 0,
         35335.794, 43.0798, 11.7041, 18.3656, 255.1074, 0.4513, 3800, 43.0642, 11.6108, 33, 266.0562, 1, 3800, 43.058, 11.489, 33, 336.2351, 2,
         47524.4879, 43.0841, 11.4733, 15.2366, 335.9408, 2.1003, 3800, 43.3183, 11.3314, 33, 305.6026, 3, 60194.9124, 43.4333, 11.1098, 13.0976,
         311.0457, 3.7693, 3800, 43.4677, 11.0432, 33, 26.7143, 4, 11090.7301, 43.7678, 11.2524, 30.4949, 13.7815, 4.9969, 3800, 43.7687, 11.2531,
         33, 0, 5, 320645.332, 43.1251, 11.4188, 25.1952, 0.4735, 5, 312275.1981, 43.1251, 11.4188, 25.1952, 5, 5],
        [-2.6, 193.3453, 183.8453, 185.2453, 14, 8.8991, 9.6491, 13.2491, 21.5006, 22.2506, 25.8506, 34.1021, 34.8521, 38.4521, 46.7036, 47.4536,
         51.0536, 59.3051, 60.0551, 63.6551, 71.9066, 72.6566, 76.2566, 84.5082, 85.2582, 88.8582, 97.1097, 97.8597, 101.4597, 109.7112, 110.4612,
         114.0612, 122.3127, 123.0627, 126.6627, 134.9142, 135.6642, 139.2642, 147.5158, 148.2658, 151.8658, 160.1173, 160.8673, 164.4673, 172.7188,
         173.4688, 177.0688, 60668.1099, 48.137, 11.575, 33, 176.1994, 0, 3844.6291, 46.6008, 11.7235, 33, 80.0037, 1, 98444.2453, 46.8586, 12.3443,
         10.2881, 23.7318, 2.5815, 3902.3009, 47.0613, 12.9401, 33, 58.988, 4, 3800, 47.3992, 13.1219, 33, 80, 5, 48165.4486, 47.4813, 13.6571,
         15.1053, 20.1733, 6.0618, 7566.4952, 47.8595, 14.3565, 32.6076, 65.5015, 7.9989, 3800, 48.1975, 14.5416, 33, 80, 9, 5969.9206, 48.2589,
         15.0739, 33, 20.0102, 10.0005, 55803.5982, 48.6527, 15.7504, 13.7392, 72.7096, 11.9148, 3800, 48.9957, 15.9836, 33, 80, 13, 3800, 49.0569,
         16.5242, 33, 0, 14, 2022260.6552, 46.4498, 13.9157, 7.9803, 0, 15],
        [-2.6, 46, 42.1, 43.5, 6, 3, 3.6, 7.6, 9.6, 10.2, 14.2, 16.2, 16.8, 20.8, 22.8, 23.4, 27.4, 29.4, 30, 34, 36, 36.6, 40.6, 327877.4346,
         43.1251, 11.4188, 25.1952, 0, 0, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 0, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 0, 327877.4346,
         43.1251, 11.4188, 25.1952, 0, 1, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 1, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 2, 327877.4346,
         43.1251, 11.4188, 25.1952, 0, 3, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 3, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 4, 327877.4346,
         43.1251, 11.4188, 25.1952, 0, 4, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 5, 327877.4346, 43.1251, 11.4188, 25.1952, 0, 5, 327877.4346,
         43.1251, 11.4188, 25.1952, 0, 5],
    ]

    /// The values of the fingerprint that differ from main's beyond its rounding, named.
    static func differences(_ index: Int) -> [String] {
        let now = FilmFingerprint.print(FilmFingerprint.film(index)), before = main[index]
        guard now.count == before.count else { return ["\(before.count) values in main, \(now.count) now"] }
        return zip(now, before).compactMap { entry, old in
            abs(entry.value - old) <= 1e-3 * max(1, abs(old)) ? nil : "\(entry.name) \(old) → \(entry.value)"
        }
    }

    @Test("Main's film with Reduce Motion: the calm version is unchanged")
    func calmIsMain() {
        let calm = FilmFingerprint.trips.count - 1
        #expect(FilmFingerprint.trips[calm].calm)
        let differences = Self.differences(calm)
        #expect(differences.isEmpty, "\(differences.prefix(8).joined(separator: "; "))")
    }

    @Test("Today's film, the standard, for each sample trip: main's film")
    func defaultIsMain() {
        for (index, trip) in FilmFingerprint.trips.enumerated() where !trip.calm {
            let differences = Self.differences(index)
            #expect(FilmFingerprint.film(index).edition == .today)
            #expect(differences.isEmpty, "\(trip.name): \(differences.prefix(8).joined(separator: "; "))")
        }
    }

    @Test("Today's film asked for every option of the new film: still main's, the new film is not")
    func todayTakesNoOption() {
        for (index, trip) in FilmFingerprint.trips.enumerated() {
            let plain = FilmFingerprint.print(FilmFingerprint.film(index)).map(\.value)
            let asked = FilmFingerprint.print(FilmFingerprint.everything(index, edition: .today)).map(\.value)
            #expect(plain == asked, "\(trip.name)")
            guard !trip.calm else { continue }
            let journey = FilmFingerprint.print(FilmFingerprint.everything(index, edition: .journey)).map(\.value)
            #expect(journey != plain, "\(trip.name): the new film should differ from today's")
        }
    }

    @Test("Today's film: no piece of the new film in any frame")
    func todayShowsNothingNew() {
        for index in FilmFingerprint.trips.indices {
            let film = FilmFingerprint.everything(index, edition: .today)
            #expect(film.jumps.isEmpty && film.highlight == nil && film.pairs.isEmpty && !film.legLines && !film.combined)
            for step in 0...200 {
                let frame = film.frame(at: film.start + (film.duration - film.start) * Double(step) / 200)
                #expect(frame.veil == 0 && frame.jumpLine == nil && frame.second == nil && frame.opening == nil && frame.run == nil)
                #expect(frame.midst == nil && frame.legLine == nil && frame.lineup.isEmpty && frame.ride == nil)
                #expect(frame.postcard == nil && frame.coldOpen == nil && frame.approach == nil && frame.endRows == [1, 1, 1])
                #expect(frame.markers.allSatisfy { $0.lift == 0 })
                #expect(frame.photo.map { $0.lift == 0 && $0.pair == 0 && $0.whole == 0 } ?? true)
            }
        }
    }
}
