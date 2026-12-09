import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// `RegionKeys.fix` asks the map for a place's region once per country and region name (Z122:
/// once per stored place took 1.4 s on Linux for 50,000 places, in each run after the first,
/// while the card said nothing): the same keys and the same changed places as asking for every
/// place, also for places that differ only in their town, with a key fixed before, a region the
/// map does not know, no region at all, and keys already in the table.
@Suite("Region keys: asked once per region (Z122)")
struct RegionKeysOncePerRegionTests {
    /// `RegionKeys.fix` as it was before Z122: the region's identity asked for every place.
    static func fixAskingEveryPlace(_ keys: inout OfflineWorldMap.RegionKeys, _ places: [AssetID: ResolvedPlace],
                                    with renamer: OfflineWorldMap.Renamer) -> [AssetID: ResolvedPlace] {
        var identities: [AssetID: String] = [:]
        var votes: [String: [String: Int]] = [:]
        for (id, place) in places {
            guard let area = place.components.administrativeArea, let identity = renamer.regionIdentity(of: place.components) else { continue }
            identities[id] = identity
            guard keys.keys[identity] == nil else { continue }
            let vote = place.components.administrativeAreaKey ?? PlaceKey.normalize(area)
            votes[identity, default: [:]][vote, default: 0] += place.components.administrativeAreaKey == nil ? 1 : places.count + 1
        }
        for (identity, counts) in votes {
            keys.keys[identity] = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        }
        var changed: [AssetID: ResolvedPlace] = [:]
        for (id, identity) in identities {
            guard var place = places[id], let key = keys.keys[identity], place.components.administrativeAreaKey != key else { continue }
            place.components.administrativeAreaKey = key
            changed[id] = place
        }
        return changed
    }

    @Test func theSameKeysAndChangesAsAskingForEveryPlace() throws {
        let map = PipelineTests.map
        let at = Fixture.date("2026-11-18 06:00")
        var fixedBefore = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Toskana", locality: "Siena")
        fixedBefore.administrativeAreaKey = "toscana"
        let kinds: [PlaceComponents] = [
            .init(isoCountryCode: "IT", country: "Italien", administrativeArea: "Latium", locality: "Rom"),
            .init(isoCountryCode: "IT", country: "Italy", administrativeArea: "Lazio", locality: "Tivoli"),
            .init(isoCountryCode: "IT", country: "Italien", administrativeArea: "Latium", locality: "Ostia"),
            .init(isoCountryCode: "it", country: "Italien", administrativeArea: "latium", locality: "Fiumicino"),
            .init(isoCountryCode: "IT", country: "Italien", administrativeArea: "Toskana", locality: "Florenz"),
            fixedBefore,
            .init(isoCountryCode: "IT", country: "Italien", administrativeArea: "Nirgendwo", locality: "Irgendwo"),
            .init(isoCountryCode: "FR", country: "Frankreich", administrativeArea: "Île-de-France", locality: "Paris"),
            .init(isoCountryCode: "FR", country: "Frankreich"),
            .init(isoCountryCode: nil, country: nil, administrativeArea: "Latium"),
        ]
        var places: [AssetID: ResolvedPlace] = [:]
        for index in 0..<600 {
            let components = kinds[(index * 7) % kinds.count]
            places[AssetID("p\(index)")] = ResolvedPlace(components: components, source: .gpsReverseGeocoded, resolvedAt: at)
        }
        let lazio = try #require(map.renamer(to: .german).regionIdentity(of: kinds[0]))
        #expect(map.renamer(to: .english).regionIdentity(of: kinds[1]) == lazio, "one identity in either language")
        for language in [TitleLanguage.german, .english] {
            let renamer = map.renamer(to: language)
            for start in [OfflineWorldMap.RegionKeys(), OfflineWorldMap.RegionKeys(keys: [lazio: "lazio-before"])] {
                var once = start
                var every = start
                let changedOnce = once.fix(places, with: renamer)
                let changedEvery = Self.fixAskingEveryPlace(&every, places, with: renamer)
                #expect(once == every, "\(language): keys \(once.keys) vs \(every.keys)")
                #expect(changedOnce == changedEvery, "\(language): \(changedOnce.count) vs \(changedEvery.count) changed")
                #expect(!changedOnce.isEmpty)
            }
        }
    }

    /// Random places over the map's own countries and regions (seeded: the same in every run),
    /// each also with another country's code, another country's name (Cyprus and Northern
    /// Cyprus share "CY", only the name tells them apart) and no country name: keys and changes
    /// as before, from an empty table and from one with fixed keys, in both languages. Second
    /// check of Z122: a memo without the country's code or name stayed green in the test above.
    @Test func randomPlacesGiveTheSameKeysAndChanges() throws {
        let map = PipelineTests.map
        let world = try World(map)
        let mine = PlaceComponents(isoCountryCode: "CY", country: world.cyprus.nameDE, administrativeArea: world.cyprusRegion.nameDE)
        let theirs = PlaceComponents(isoCountryCode: "CY", country: world.sibling.nameDE, administrativeArea: world.cyprusRegion.nameDE)
        #expect(map.renamer(to: .german).regionIdentity(of: mine) != map.renamer(to: .german).regionIdentity(of: theirs),
                "\(world.cyprus.nameEN) and \(world.sibling.nameEN): the name no longer tells them apart")
        var random = RandomLibraryTests.Seeded(state: 20_261_209)
        let kinds = [mine, theirs] + world.randomPlaces(250, using: &random)
        let at = Fixture.date("2026-11-18 06:00")
        var places: [AssetID: ResolvedPlace] = [:]
        for index in 0..<8_000 {
            let components = kinds[Int.random(in: 0..<kinds.count, using: &random)]
            places[AssetID("r\(index)")] = ResolvedPlace(components: components, source: .gpsReverseGeocoded, resolvedAt: at)
        }
        for language in [TitleLanguage.german, .english] {
            let renamer = map.renamer(to: language)
            let identities = Set(kinds.compactMap { renamer.regionIdentity(of: $0) }).sorted()
            #expect(identities.count > 50, "\(language): only \(identities.count) regions known")
            let fixed = OfflineWorldMap.RegionKeys(keys: Dictionary(uniqueKeysWithValues: identities.prefix(20).map { ($0, "fixed-\($0)") }))
            for start in [OfflineWorldMap.RegionKeys(), fixed] {
                var once = start
                var every = start
                let changedOnce = once.fix(places, with: renamer)
                let changedEvery = Self.fixAskingEveryPlace(&every, places, with: renamer)
                #expect(once == every, "\(language): \(once.keys.count) keys vs \(every.keys.count)")
                #expect(changedOnce == changedEvery, "\(language): \(changedOnce.count) vs \(changedEvery.count) changed")
            }
        }
    }

    /// The map's countries and regions, for random places.
    struct World {
        let countries: [OfflineWorldMap.Region]
        /// First-level regions by the index of their country.
        let regions: [Int: [OfflineWorldMap.Region]]
        /// Countries by the first two letters of their code.
        let byCode: [String: [OfflineWorldMap.Region]]
        /// Cyprus and Northern Cyprus, both "CY" in the map. Chosen by code, not as the first
        /// group that shares one: the map has more such groups ("-99" for places without a
        /// code), and a dictionary's order changes from run to run.
        let sharing: [OfflineWorldMap.Region]
        let cyprus: OfflineWorldMap.Region
        let sibling: OfflineWorldMap.Region
        let cyprusRegion: OfflineWorldMap.Region

        init(_ map: OfflineWorldMap) throws {
            countries = map.regions.filter { $0.level == .country }
            let regions = Dictionary(grouping: map.regions.filter { $0.level == .region }) { $0.parent ?? -1 }
            self.regions = regions
            byCode = Dictionary(grouping: countries) { $0.isoCode.prefix(2).uppercased() }
            let sharing = try #require(byCode["CY"].flatMap { $0.count > 1 ? $0 : nil }, "Cyprus and Northern Cyprus no longer share CY")
            self.sharing = sharing
            let cyprus = try #require(sharing.first { !(regions[$0.index] ?? []).isEmpty }, "\(sharing.map(\.nameEN))")
            self.cyprus = cyprus
            sibling = try #require(sharing.first { $0.index != cyprus.index })
            cyprusRegion = try #require(regions[cyprus.index]?.first)
        }

        /// `count` random places, each followed by the same with one part of the country
        /// changed, what tells two cache entries apart: another country's code, another
        /// country's name (one that shares the code where there is one), no name, no code.
        func randomPlaces(_ count: Int, using random: inout RandomLibraryTests.Seeded) -> [PlaceComponents] {
            func pick<T>(_ items: [T]) -> T { items[Int.random(in: 0..<items.count, using: &random)] }
            func spelled(_ name: String) -> String {
                switch Int.random(in: 0..<4, using: &random) {
                case 0: name.lowercased()
                case 1: name.decomposedStringWithCanonicalMapping
                default: name
                }
            }
            var kinds: [PlaceComponents] = []
            for _ in 0..<count {
                let country = Int.random(in: 0..<4, using: &random) == 0 ? pick(sharing) : pick(countries)
                let other = pick(countries)
                let own = regions[country.index] ?? []
                let area: String? = switch Int.random(in: 0..<5, using: &random) {
                case 0, 1: own.isEmpty ? nil : spelled(pick(own).nameDE)
                case 2: own.isEmpty ? nil : spelled(pick(own).nameEN)
                case 3: (regions[other.index] ?? []).first?.nameEN ?? "Nirgendwo"
                default: Bool.random(using: &random) ? "Nirgendwo" : nil
                }
                let name = spelled(Bool.random(using: &random) ? country.nameDE : country.nameEN)
                let code = String(country.isoCode.prefix(2))
                var place = PlaceComponents(isoCountryCode: Bool.random(using: &random) ? code : code.lowercased(), country: name,
                                            administrativeArea: area, locality: "Ort \(kinds.count)")
                if Int.random(in: 0..<6, using: &random) == 0, let area { place.administrativeAreaKey = PlaceKey.normalize(area) }
                var otherCode = place
                otherCode.isoCountryCode = String(other.isoCode.prefix(2))
                var otherName = place
                otherName.country = (byCode[code.uppercased()]?.first { $0.index != country.index } ?? other).nameDE
                var noName = place
                noName.country = nil
                var noCode = place
                noCode.isoCountryCode = nil
                kinds += [place, otherCode, otherName, noName, noCode]
            }
            return kinds
        }
    }
}
