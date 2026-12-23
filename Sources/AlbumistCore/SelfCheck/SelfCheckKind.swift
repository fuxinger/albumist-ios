import Foundation

/// The self-check on the iPhone (A157, E30-78, E30-99, E30-106 point 9): after a complete analysis Albumist looks at its
/// own result with the rules of the random tests (`LibraryRuleTests`) and counts what breaks them, at night on power also
/// whether the trip detection gives the same trips when nothing that matters changed. It only reads; it never changes an
/// album, a suggestion or a photo.
///
/// Fuchs 22.12.2026: the diagnostic report holds only the kind of a finding, how often it occurs and a made-up example.
/// So everything the report can say about the library is one number for each of these kinds; the example is a constant of
/// the kind (`example`), the same for everybody, and never made from the library (research `kampagnen/linux/A157.md`: three
/// real places, only their rounded distances, name themselves in 68 of 100 cases).
///
/// Codes: `S` is a rule, a number above 0 is a fault of Albumist. `V` is only suspicious (somebody else's photos, a wrong
/// camera clock) and may be right. `N` is a rule checked at night. The letters are their own because F1 to F13 already
/// mean three other things (rules of A148, cases of A156, release numbers).
public enum SelfCheckKind: String, Hashable, Sendable, Codable, CaseIterable {
    // The trips and their suggestions.
    case tripWithoutAlbum = "S1a"
    case tripWithoutPlaceName = "S1b"
    case tripAlbumLacksPhotos = "S1c"
    case photosInTwoTrips = "S2a"
    case suggestionWithoutPhotos = "S2b"
    case suggestionWithUnknownPhotos = "S2c"
    case matchWithUnknownAlbum = "S3a"
    case standInLacksPhotos = "S3b"
    // Names, dates and numbers of a suggestion.
    case sameNameTwice = "S4a"
    case datesDoNotFit = "S4b"
    case coverIsNoneOfItsPhotos = "S4c"
    case numbersDoNotFit = "S4d"
    case folderDoesNotFit = "S4e"
    // The same number in every view.
    case sortedListDiffers = "S5a"
    case unsortedListDiffers = "S5b"
    case searchDiffers = "S5c"
    case ignoredListDiffers = "S5d"
    case photosDoNotAddUp = "S5e"
    case countedTripIsNoSuggestion = "S5f"
    // A second analysis of the same library.
    case secondRunDiffers = "S6"
    // Suspicious, not wrong for sure (target values of A156, F1 to F3).
    case jumpOnOneDay = "V1"
    case farDayTripBetweenPhotosAtHome = "V2"
    case photosAtHomeDuringTrip = "V3"
    case datedAfterTheAnalysis = "V4a"
    case placeWithoutCountry = "V4b"
    case implausiblePlace = "V4c"
    // At night: the trip detection on a changed copy of the library.
    case tripsChangeWithMidnight = "N1"
    case tripsChangeInAnotherWorld = "N2a"
    case tripsChangeWithTheOrder = "N2b"
    case tripsChangeWithEveryPhotoTwice = "N2c"
    // Also at night, and suspicious only: with a second home nobody but the user knows where home is.
    case tripsDependOnTheHome = "V5"

    /// What a number above 0 says.
    public enum Class: Hashable, Sendable, CaseIterable {
        /// A rule of Albumist is broken: a fault.
        case rule
        /// Worth a look by the user; may well be right.
        case suspicion
    }

    public var isSuspicion: Bool { self.class == .suspicion }

    public var `class`: Class {
        switch self {
        case .jumpOnOneDay, .farDayTripBetweenPhotosAtHome, .photosAtHomeDuringTrip, .datedAfterTheAnalysis, .placeWithoutCountry,
             .implausiblePlace, .tripsDependOnTheHome: .suspicion
        default: .rule
        }
    }

    /// Checked at night on power only (`SelfCheckDetection`): each needs the whole trip detection again.
    public var isAtNight: Bool { Self.night.contains(self) }

    public static let night: [SelfCheckKind] = [.tripsChangeWithMidnight, .tripsChangeInAnotherWorld, .tripsChangeWithTheOrder,
                                                .tripsChangeWithEveryPhotoTwice, .tripsDependOnTheHome]

    /// The line of the diagnostic report, before its number. English like the rest of the report.
    public var reportText: String {
        switch self {
        case .tripWithoutAlbum: "trips without a suggestion or an album that stands for them"
        case .tripWithoutPlaceName: "the same for trips whose places have no name"
        case .tripAlbumLacksPhotos: "trips whose album lacks photos of them"
        case .photosInTwoTrips: "trips that share photos with another trip"
        case .suggestionWithoutPhotos: "suggestions without photos"
        case .suggestionWithUnknownPhotos: "suggestions with photos that are not in the library"
        case .matchWithUnknownAlbum: "suggestions matched with an album that does not exist"
        case .standInLacksPhotos: "albums that stand for photos they do not hold"
        case .sameNameTwice: "suggestions of the same name in one folder"
        case .datesDoNotFit: "trips whose dates do not fit their photos"
        case .coverIsNoneOfItsPhotos: "suggestions whose cover is none of their photos"
        case .numbersDoNotFit: "trips whose reasons name another number of photos"
        case .folderDoesNotFit: "trips outside the folder of their country"
        case .sortedListDiffers: "photos the list Sortiert and the ring count differently"
        case .unsortedListDiffers: "photos the list Nicht sortiert and the ring count differently"
        case .searchDiffers: "photos the search and the list Nicht sortiert count differently"
        case .ignoredListDiffers: "photos the list Ignoriert and the ring count differently"
        case .photosDoNotAddUp: "photos missing or counted twice in the sum of the ring"
        case .countedTripIsNoSuggestion: "trips the atlas counts that are no suggestion"
        case .secondRunDiffers: "suggestions a second analysis of the same photos made differently"
        case .jumpOnOneDay: "day trips no one can have reached from their photos at home"
        case .farDayTripBetweenPhotosAtHome: "far day trips with photos at home before and after"
        case .photosAtHomeDuringTrip: "trips with photos at home on several of their days"
        case .datedAfterTheAnalysis: "photos dated after their analysis"
        case .placeWithoutCountry: "photos whose place is in no country"
        case .implausiblePlace: "photos with a place that cannot be"
        case .tripsChangeWithMidnight: "trips that change when midnight moves"
        case .tripsChangeInAnotherWorld: "trips that change in a mirrored or turned world"
        case .tripsChangeWithTheOrder: "trips that change with the order of the photos"
        case .tripsChangeWithEveryPhotoTwice: "trips that change when every photo is there twice"
        case .tripsDependOnTheHome: "trips that change when midnight moves because another place is home then"
        }
    }

    /// The made-up example of the diagnostic report (E30-106 point 9): a constant, so it tells nothing about the library but
    /// the kind. `SelfCheckExampleTests` builds each of them and gets exactly its kind, so a finding can be rebuilt from it.
    public var example: String {
        switch self {
        case .tripWithoutAlbum: "a trip of 10 photos on 2 days that is in no list of suggestions"
        case .tripWithoutPlaceName: "a trip of 10 photos on 2 days at sea that is in no list of suggestions"
        case .tripAlbumLacksPhotos: "a trip of 10 photos on 2 days whose album holds 9 of them"
        case .photosInTwoTrips: "two trips of 10 photos with 1 photo in both albums"
        case .suggestionWithoutPhotos: "a theme with 0 photos"
        case .suggestionWithUnknownPhotos: "a theme of 10 photos, 1 of them deleted before the analysis"
        case .matchWithUnknownAlbum: "a trip of 10 photos matched with an album deleted before the analysis"
        case .standInLacksPhotos: "a town's album that stands for a visit of 10 photos and holds 9 of them"
        case .sameNameTwice: "two trips to one town in one month, both named by the month only"
        case .datesDoNotFit: "a trip of 2 days whose album ends 1 day later"
        case .coverIsNoneOfItsPhotos: "a trip of 10 photos with the cover of another trip"
        case .numbersDoNotFit: "a trip of 10 photos that says it holds 11"
        case .folderDoesNotFit: "a trip whose country is known, directly in the folder of all trips"
        case .sortedListDiffers: "the ring says 10 sorted, the list Sortiert holds 9"
        case .unsortedListDiffers: "the ring says 10 not sorted, the list Nicht sortiert holds 9"
        case .searchDiffers: "the list Nicht sortiert holds 10 photos, the search finds 9 of them"
        case .ignoredListDiffers: "the ring says 2 ignored, the list Ignoriert holds 1"
        case .photosDoNotAddUp: "100 photos, 60 counted by the ring and 39 left out"
        case .countedTripIsNoSuggestion: "the atlas counts 3 trips, 2 of them are suggestions"
        case .secondRunDiffers: "a trip of 10 photos has 9 after a second analysis"
        case .jumpOnOneDay: "at home at 12:00, 1,000 km away at 12:05, at home at 12:20"
        case .farDayTripBetweenPhotosAtHome: "at home at 8:00, 1,000 km away from 10:00 to 11:45, at home at 18:00"
        case .photosAtHomeDuringTrip: "a trip of 9 days with a photo at home on each evening"
        case .datedAfterTheAnalysis: "a photo dated 2 years after the analysis"
        case .placeWithoutCountry: "a photo at sea"
        case .implausiblePlace: "a photo at latitude 0, longitude 0"
        case .tripsChangeWithMidnight: "2 trips, 1 when every photo is taken an hour later"
        case .tripsChangeInAnotherWorld: "2 trips, 1 when the world is mirrored at the equator"
        case .tripsChangeWithTheOrder: "2 trips, 1 when the photos come in another order"
        case .tripsChangeWithEveryPhotoTwice: "2 trips, 1 when every photo is there twice"
        case .tripsDependOnTheHome: "every other weekend in a second home: no trip, 26 when every photo is taken 7 hours later"
        }
    }

    /// Why a kind was not checked this time. A kind that was not checked never reads as 0.
    public enum Skip: String, Hashable, Sendable, Codable, CaseIterable {
        /// Trips are switched off.
        case tripsOff = "trips are off"
        /// Only a year or an album is analysed (`OrganizationScope`).
        case partOfTheLibrary = "only part of the library is analysed"
        /// The analysis before was of other photos, settings or decisions, or there was none.
        case nothingToCompare = "no analysis of the same library before"
        /// The change of a night that says nothing about this library (`SelfCheckDetection.NothingToCompare`).
        case notWithThisLibrary = "cannot be told with this library"
        /// The stored trips are not those of the photos now.
        case changedMeanwhile = "photos or decisions changed meanwhile"
        /// Stopped: a new analysis, no power, the end of the night's time.
        case stopped = "stopped"
        /// Reading or storing failed.
        case failed = "failed"
    }
}
