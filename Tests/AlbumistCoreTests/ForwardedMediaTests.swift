import Foundation
import Testing
@testable import AlbumistCore

/// What surely came through a messenger (E30-117): by the file's name (Z1) or by the messenger's own album (Z2), unless a sign of the
/// user's own camera speaks against the album (G). In doubt it is the user's. The names are made up; the rules were written down
/// before the code (A180), their 35 cases run in `ForwardedCasesTests`.
@Suite("Forwarded photos: what surely came through a messenger")
struct ForwardedMediaTests {
    private func photo(_ name: String?, subtypes: MediaSubtypes = [], type: String? = nil) -> AssetSnapshot {
        AssetSnapshot(id: "photo", subtypes: subtypes, creationDate: Date(timeIntervalSince1970: 1_783_850_000),
                      originalFilename: name, uniformTypeIdentifier: type)
    }

    private func isForwarded(_ photo: AssetSnapshot, albumTitles: [String]) -> Bool {
        ForwardedMedia.isForwarded(photo, inMessengerAlbum: albumTitles.contains(where: ForwardedMedia.isMessengerAlbum))
    }

    @Test(arguments: [
        "IMG-20260712-WA0007.jpg", "IMG-20260713-WA0011(1).JPG", "IMG-20260713-WA0011 2.jpg", "VID-20260714-WA0003.mp4", "IMG-20240229-WA0001.jpg",
        "IMG-20260712-WA00012.jpg", " img-20260712-wa0007.JPG ", "WhatsApp Image 2026-07-13 at 18.02.11.jpeg",
        "WhatsApp Image 2026-07-13 at 6.02.11 PM (2).jpeg", "WhatsApp Bild 2026-07-13 um 18.05.40.jpeg", "WhatsApp Video 2026-07-13 at 18.02.11.mp4",
        "photo_2026-07-12_10-12-33.jpg", "photo_2026-07-12_10-12-33 (2).jpg", "video_2026-07-12_10-12-33.mp4",
        "signal-2026-07-12-10-12-33-481.jpg", "signal-2026-07-12-101233.jpg", "signal-2026-07-12-10-12-33-481_002.jpg"
    ])
    func aMessengersNameIsEnough(name: String) {
        #expect(isForwarded(photo(name), albumTitles: []))
        // Whatever else is known of it: an iPhone's Live Photo sent on is still sent on.
        #expect(isForwarded(photo(name, subtypes: [.livePhoto], type: "public.heic"), albumTitles: ["Sommer"]))
    }

    /// Names that only look like it: a camera's, one's own, a day there is not, an unfinished pattern, another service's.
    @Test(arguments: [
        "IMG_20260714_101233.jpg", "IMG-20260714-WASSERFALL.jpg", "IMG-20260714-WA.jpg", "IMG-20260714-WA12.jpg", "IMG-20260714-WA0012x.jpg",
        "IMG-20261314-WA0001.jpg", "IMG-20260231-WA0001.jpg", "IMG-20250229-WA0001.jpg", "IMG-20260700-WA0001.jpg", "IMG-202607121-WA0001.jpg",
        "IMG-10260712-WA0001.jpg", "MY-IMG-20260712-WA0007.jpg", "WhatsApp.jpg", "WhatsApp Party 2026-07-13.jpg", "WhatsApp Image.jpg",
        "WhatsApp Image 2026-13-13 at 18.02.11.jpeg", "signal-iduna-park.jpg", "signal-2026-07-12.jpg", "photo_booth_03.jpg",
        "photo_2026-07-12.jpg", "photo_2026-07-12_10-12.jpg", "photo_2026-07-12_abend.jpg", "received_6041234567890123.jpeg", "IMG_2045.JPG",
        "DSC_0417.JPG", "AJXQ8273.JPG", "Scan 12.jpg", ""
    ])
    func aNameThatOnlyLooksLikeItSaysNothing(name: String) {
        #expect(!isForwarded(photo(name), albumTitles: []))
        #expect(!isForwarded(photo(name), albumTitles: ["Familie", "WhatsApp Party", "Urlaub"]))
    }

    /// The album the messenger makes by itself, by its whole name; not an album whose name only holds the word, not "Signal", and none
    /// of those Albumist makes from its own suggestions.
    @Test(arguments: ["AJXQ8273.JPG", "4f0c2b7e-91d3-4a58-b6c2-0d7e5a1f9c34.jpg", "TRLB0921.MP4", "Scan 12.jpg"])
    func theMessengersAlbumIsEnoughForANeutralName(name: String) {
        for title in ["WhatsApp", "whatsapp ", "WHATSAPP", "WhatsApp Images", "WhatsApp Video", "Telegram"] {
            #expect(isForwarded(photo(name), albumTitles: ["Familie", title]), "\(title)")
        }
        for title in ["WhatsApp Party", "Signal", "Signal Iduna Park", "Omas Telegramme", "Telegramme", "Mein WhatsApp", "WhatsApp – vorhandene Albuminhalte"] {
            #expect(!isForwarded(photo(name), albumTitles: [title]), "\(title)")
        }
    }

    /// Put into that album by hand: the user's own photo stays the user's.
    @Test(arguments: [
        "IMG_2045.JPG", "IMG_E2045.JPG", "IMG_2044.HEIC", "IMG_0417 2.JPG", "IMG_20260714_101233.jpg", "VID_20260714_101233.mp4", "PXL_20260714_101233.jpg",
        "DSC00417.JPG", "DSC_0417.JPG", "_DSC0417.JPG", "DSCF1187.JPG", "DSCN0417.JPG", "_MG_0417.JPG", "MVI_0417.MOV", "GOPR0417.JPG", "DJI_0417.JPG",
        "4f0c2b7e-91d3-4a58-b6c2-0d7e5a1f9c34.heic", "Balkon.dng"
    ])
    func aCamerasNameSpeaksAgainstTheAlbum(name: String) {
        #expect(!isForwarded(photo(name), albumTitles: ["WhatsApp"]))
    }

    @Test func whatOnlyACameraMakesSpeaksAgainstTheAlbum() {
        let own: [MediaSubtypes] = [.livePhoto, .burst, .depthEffect, .panorama, .slowMotion, .timelapse, .screenshot, .screenRecording, .cinematic, .raw]
        for subtypes in own { #expect(!isForwarded(photo("AJXQ8273.JPG", subtypes: subtypes), albumTitles: ["WhatsApp"])) }
        for type in ["public.heic", "public.heif", "com.adobe.raw-image", "public.camera-raw-image"] {
            #expect(!isForwarded(photo("AJXQ8273", type: type), albumTitles: ["WhatsApp"]), "\(type)")
        }
        // What a messenger's own files are too says nothing.
        for (subtypes, type) in [([], "public.jpeg"), ([.hdr], "public.jpeg"), ([], "public.png"), ([], nil)] as [(MediaSubtypes, String?)] {
            #expect(isForwarded(photo("AJXQ8273.JPG", subtypes: subtypes, type: type), albumTitles: ["WhatsApp"]))
        }
    }

    /// Before its name was read nothing is sure, not even in that album.
    @Test(arguments: [nil, "", "  "]) func withoutANameItStaysTheUsers(name: String?) {
        #expect(!isForwarded(photo(name), albumTitles: ["WhatsApp"]))
    }

    /// The report's line: counts only, each photo once although two suggestions know it, and no name in it.
    @Test func theReportCountsWhatIsOffered() {
        func fact(_ id: String, _ name: String?, albums: Set<CollectionID> = [], sent: Bool = false) -> AssetFacts {
            var fact = AssetFacts(asset: AssetSnapshot(id: AssetID(id), originalFilename: name), albumIDs: albums)
            fact.isForwarded = sent
            return fact
        }
        let facts = [fact("a", "IMG-20260712-WA0007.jpg", sent: true), fact("b", "AJXQ8273.JPG", albums: ["wa"], sent: true),
                     fact("c", "IMG_2045.JPG", albums: ["wa"]), fact("d", nil, albums: ["wa"]),
                     fact("e", "DSC_0417.JPG", albums: ["own"]), fact("f", "IMG-20260712-WA0008.jpg", sent: true),
                     // Ignored by the user: not offered, so not among the doubtful ones that are.
                     fact("g", "IMG_2046.JPG", albums: ["wa"]), fact("h", nil)]
        func trip(_ title: String, _ offered: Set<AssetID>, not unoffered: Set<AssetID>) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(title), kind: .trip, title: title, assetIDs: [], optionalAssetIDs: offered, unofferedAssetIDs: unoffered)
        }
        let trips = [trip("Kreta", ["c", "d", "e"], not: ["a", "b", "g", "h"]), trip("Rom", ["e"], not: ["a"])]
        let line = ForwardedMedia.diagnosticLine(facts: facts, proposals: trips) { ["wa": "WhatsApp", "own": "Garten"][$0] }
        #expect(line == "maybe photos offered 3, forwarded and not offered by name 1, by album 1; "
                + "offered in a messenger's album as the camera's 1, name unknown 1")
    }
}
