import Foundation
import Testing
@testable import AlbumistCore

/// The long press on a photo of a grid (design wave 2, DS-06a): what that place already offers
/// for one photo, through the same ways: "Ansehen" (the tap), "Zu Album hinzufügen …" (the sheet
/// and the preview), "Ignorieren" or "Nicht mehr ignorieren" (with "Widerrufen"); in a suggestion
/// "Aus Vorschlag entfernen" (asked first, as "Auswählen" does). No "Teilen" (the photo view's).
@Suite("Long press on a photo")
struct PhotoMenuTests {
    typealias Item = PhotoMenu.Item

    /// "Unsortiert": open it, put it in an album, then ignore it, in a group of its own (it
    /// takes the photo out of the list).
    @Test func unsortedOffersAnsehenZuAlbumAndIgnorieren() {
        let menu = PhotoMenu(place: .unsorted)
        #expect(menu.sections == [[.view, .addToAlbum], [.ignore]])
        #expect(menu.items == [.view, .addToAlbum, .ignore])
        #expect(!menu.isEmpty)
    }

    /// An ignored photo ("Ignoriert" in "Unsortiert", a search hit, a photo of an album) offers
    /// the way back instead, as its "Info" does.
    @Test(arguments: [PhotoMenu.Place.unsorted, .album, .search])
    func anIgnoredPhotoOffersTheWayBack(_ place: PhotoMenu.Place) {
        #expect(PhotoMenu(place: place, isIgnored: true).sections == [[.view, .addToAlbum], [.stopIgnoring]])
        #expect(PhotoMenu(place: place, isIgnored: false).sections == [[.view, .addToAlbum], [.ignore]])
    }

    /// A photo of a suggestion: open it, or take it out of this suggestion (it stays in the
    /// library and in other suggestions). Ignoring or adding it elsewhere would not change the
    /// open suggestion; they stay behind "Ansehen" › "Info".
    @Test func aPhotoInASuggestionCanBeTakenOutOfIt() {
        #expect(PhotoMenu(place: .suggestion).sections == [[.view], [.removeFromSuggestion]])
        #expect(PhotoMenu(place: .suggestion, isIgnored: true).sections == [[.view], [.removeFromSuggestion]])
    }

    /// While a grid selects, a press ticks: no menu anywhere.
    @Test(arguments: [PhotoMenu.Place.unsorted, .suggestion, .album, .search])
    func noMenuWhileSelecting(_ place: PhotoMenu.Place) {
        let menu = PhotoMenu(place: place, selecting: true)
        #expect(menu.isEmpty)
        #expect(menu.items.isEmpty)
        #expect(menu.accessibilityItems.isEmpty)
    }

    /// A photo that cannot be opened now (a search hit whose facts are not there, the photos of
    /// a suggestion whose album is being made): no menu either.
    @Test(arguments: [PhotoMenu.Place.unsorted, .suggestion, .album, .search])
    func noMenuWhileThePhotoCannotOpen(_ place: PhotoMenu.Place) {
        #expect(PhotoMenu(place: place, available: false).isEmpty)
        #expect(PhotoMenu(place: place, isIgnored: true, available: false).accessibilityItems.isEmpty)
    }

    /// VoiceOver: every item is an action of the photo too, but "Ansehen", which is the
    /// photo's own (a double tap opens it).
    @Test func voiceOverGetsEveryItemButAnsehen() {
        #expect(PhotoMenu(place: .unsorted).accessibilityItems == [.addToAlbum, .ignore])
        #expect(PhotoMenu(place: .search, isIgnored: true).accessibilityItems == [.addToAlbum, .stopIgnoring])
        #expect(PhotoMenu(place: .suggestion).accessibilityItems == [.removeFromSuggestion])
    }

    /// One way per item, never two items for the same: no share (the photo view's), each item
    /// once.
    @Test(arguments: [PhotoMenu.Place.unsorted, .suggestion, .album, .search])
    func eachItemOnceAndEveryGroupHoldsSomething(_ place: PhotoMenu.Place) {
        for ignored in [false, true] {
            let menu = PhotoMenu(place: place, isIgnored: ignored)
            #expect(Set(menu.items).count == menu.items.count)
            #expect(menu.sections.allSatisfy { !$0.isEmpty })
            #expect(menu.items.first == .view)
            #expect(!(menu.items.contains(.ignore) && menu.items.contains(.stopIgnoring)))
        }
    }

    // MARK: Switched off (review C of design wave 2, M4)

    /// Whether a photo has a menu at all is known from the grid alone: the app switches the long
    /// press off with it while the grid selects or the photo cannot be opened.
    @Test(arguments: [PhotoMenu.Place.unsorted, .suggestion, .album, .search])
    func aMenuIsOfferedOnlyWhileThePhotoCanBeOpened(_ place: PhotoMenu.Place) {
        for selecting in [false, true] {
            for available in [false, true] {
                let offered = PhotoMenu.isOffered(selecting: selecting, available: available)
                #expect(offered == (!selecting && available))
                #expect(PhotoMenu(place: place, selecting: selecting, available: available).isEmpty == !offered)
            }
        }
    }

    // MARK: Ignored (review C of design wave 2, L6)

    /// A photo the user ignored is ignored also without a state of its own (an album's photo the
    /// analysis has not read yet: ignoring it gives it none, `IgnoreChange`), so its menu offers
    /// the way back. With a state, the state decides, as the photo's "Info" says it
    /// (`OrganizationStatusResolver.overall`): an excluded photo is shown as excluded, also when
    /// the user ignored it too.
    @Test func anIgnoredPhotoIsKnownWithOrWithoutAState() {
        let id: AssetID = "a"
        #expect(PhotoMenu.isIgnored(id, ignored: [id], state: nil))
        #expect(!PhotoMenu.isIgnored(id, ignored: [], state: nil))
        #expect(!PhotoMenu.isIgnored(id, ignored: ["b"], state: nil))
        let ignored = PhotoMenu.isIgnored(id, ignored: [id], state: nil)
        #expect(PhotoMenu(place: .album, isIgnored: ignored).items.contains(.stopIgnoring))

        let resolver = OrganizationStatusResolver(primaryAreas: [.places, .trips])
        let states = [
            AssetOrganizationState(assetID: id, isIgnored: true),
            AssetOrganizationState(assetID: id, areas: [.trips: .ignored]),
            AssetOrganizationState(assetID: id, areas: [.trips: .organized]),
            AssetOrganizationState(assetID: id, areas: [.trips: .unorganized, .places: .ignored]),
            AssetOrganizationState(assetID: id, areas: [.trips: .excluded], isExcluded: true),
            AssetOrganizationState(assetID: id, areas: [.trips: .excluded, .places: .ignored]),
            AssetOrganizationState(assetID: id),
        ]
        for state in states {
            let info = resolver.overall(state) == .ignored
            for set in [Set<AssetID>(), [id]] {
                #expect(PhotoMenu.isIgnored(id, ignored: set, state: state) == info, "\(state), ignored \(set)")
            }
        }
        #expect(PhotoMenu.isIgnored(id, ignored: [], state: states[0]))
        #expect(!PhotoMenu.isIgnored(id, ignored: [id], state: states[4]), "excluded comes first, as in the Info")
    }

    // MARK: The lifted photo (I-04, Fuchs' iPhone 2.12.2026: "sollte etwas größer sein")

    static func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.01 }

    /// An iPhone's screen in points (upright) and its safe area at the top and the bottom.
    struct Screen {
        var name: String
        var width: Double
        var height: Double
        var top: Double
        var bottom: Double
    }

    /// The smallest iPhone (SE), an iPhone 17 Pro and the largest (Pro Max); the 375-pt iPhone
    /// with a home bar (mini) between them.
    static let screens = [
        Screen(name: "SE", width: 375, height: 667, top: 20, bottom: 0),
        Screen(name: "mini", width: 375, height: 812, top: 50, bottom: 34),
        Screen(name: "17 Pro", width: 402, height: 874, top: 62, bottom: 34),
        Screen(name: "Pro Max", width: 440, height: 956, top: 62, bottom: 34),
    ]

    static func lift(_ imageWidth: Double, _ imageHeight: Double, on screen: Screen, cellSide: Double = 110) -> PhotoMenu.PreviewSize {
        PhotoMenu.liftSize(imageWidth: imageWidth, imageHeight: imageHeight, screenWidth: screen.width, screenHeight: screen.height,
                           cellSide: cellSide)
    }

    /// The photo is lifted whole, in its own proportions, as large as the screen leaves room for
    /// beside the menu, as Photos lifts a photo: on the smallest iPhone a photo taken upright about
    /// 320 × 427 pt (before: about 177 × 236, as large as the grid's thumbnail was sharp), one taken
    /// across the width less the margins.
    @Test func theLiftedPhotoIsAsLargeAsTheScreenLeavesRoomFor() {
        let small = Self.screens[0]
        let upright = Self.lift(330, 440, on: small)
        #expect(Self.close(upright.height, 667 * 0.64) && Self.close(upright.aspectRatio, 0.75), "\(upright)")
        #expect(upright.width > 320 && upright.height > 426, "\(upright)")
        let across = Self.lift(440, 330, on: small)
        #expect(Self.close(across.width, 343) && Self.close(across.height, 257.25), "\(across)")
        let square = Self.lift(400, 400, on: small)
        #expect(Self.close(square.width, 343) && Self.close(square.height, 343), "\(square)")
        // A screenshot: tall and narrow, nothing cut, as high as the box.
        let screenshot = Self.lift(1179, 2556, on: small)
        #expect(Self.close(screenshot.aspectRatio, 1179.0 / 2556) && Self.close(screenshot.height, 667 * 0.64))
        // Larger than before on every iPhone: the old lift of a photo taken upright from the grid's
        // thumbnail on the smallest iPhone (2x) was about 177 × 236 pt.
        for screen in Self.screens {
            let lifted = Self.lift(330, 440, on: screen)
            #expect(lifted.width > 1.6 * 177 && lifted.height > 1.6 * 236, "\(screen.name): \(lifted)")
        }
    }

    /// A larger iPhone lifts larger: a photo taken upright as wide as the screen less its margins
    /// on the iPhone 17 Pro (370 × 493 pt) and the Pro Max (408 × 544 pt).
    @Test func aLargerIPhoneLiftsLarger() {
        let pro = Self.lift(330, 440, on: Self.screens[2])
        #expect(Self.close(pro.width, 370) && Self.close(pro.height, 370 / 0.75), "\(pro)")
        let largest = Self.lift(330, 440, on: Self.screens[3])
        #expect(Self.close(largest.width, 408) && Self.close(largest.height, 544), "\(largest)")
        let across = Self.lift(440, 330, on: Self.screens[3])
        #expect(Self.close(across.width, 408) && Self.close(across.height, 306), "\(across)")
    }

    /// The box leaves the menu room on every iPhone: the status bar, the photo, a gap, the menu's
    /// three items and a divider (about 160 pt at the standard text size, an estimate), a margin
    /// and the home bar fit on the screen. The margins at the sides are a page's (16 pt).
    @Test func theBoxLeavesTheMenuRoomOnEveryIPhone() {
        let menu = 160.0, gap = 16.0
        for screen in Self.screens {
            let box = PhotoMenu.previewBox(screenWidth: screen.width, screenHeight: screen.height)
            #expect(Self.close(box.width, screen.width - 32), "\(screen.name): \(box)")
            let needed = screen.top + box.height + gap + menu + gap + screen.bottom
            #expect(needed <= screen.height, "\(screen.name): \(Int(needed)) of \(Int(screen.height)) pt")
        }
        #expect(Self.close(PhotoMenu.previewBox(screenWidth: 375, screenHeight: 667).height, 426.88))
    }

    /// The size follows the photo's proportions and the screen, not how sharp the image in memory
    /// is: a small preview (the original in iCloud, or the cell's 52-pt thumbnail at seven in a
    /// row) is lifted as large as a large image, and a sharp one follows from the iPhone in the app
    /// (`PhotoPreview`). The same on a 2x and a 3x screen.
    @Test func theSizeFollowsTheProportionsNotTheImagesPixels() {
        for screen in Self.screens {
            #expect(Self.lift(120, 90, on: screen) == Self.lift(1200, 900, on: screen), "\(screen.name)")
            #expect(Self.lift(156, 156, on: screen) == Self.lift(4032, 4032, on: screen), "\(screen.name)")
        }
    }

    /// Without the cell's image (a memory warning took it, it is asked for again) or without a
    /// screen: a square of the cell's size, the photo as its cell shows it. Far beyond any camera
    /// (a strip of a few pixels), held at 6:1 or 1:4 so the preview is never a line: a panorama
    /// as wide as the box and low, a tower as high as the box and narrow.
    @Test func anUnknownOrExtremeImageStaysAPhoto() {
        let small = Self.screens[0]
        for (w, h) in [(0.0, 0.0), (0, 330), (440, 0), (-1, 10)] {
            let size = Self.lift(w, h, on: small)
            #expect(Self.close(size.width, 110) && Self.close(size.height, 110), "\(w)×\(h)")
        }
        let noScreen = PhotoMenu.liftSize(imageWidth: 440, imageHeight: 330, screenWidth: 0, screenHeight: 0, cellSide: 124)
        #expect(Self.close(noScreen.width, 124) && Self.close(noScreen.height, 124))
        let strip = Self.lift(3000, 10, on: small)
        #expect(Self.close(strip.aspectRatio, 6) && Self.close(strip.width, 343), "\(strip)")
        let tower = Self.lift(10, 3000, on: small)
        #expect(Self.close(tower.aspectRatio, 0.25) && Self.close(tower.height, 426.88), "\(tower)")
    }
}
