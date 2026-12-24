import CoreImage
import ImageIO
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// A photo's own light over its ordinary picture (E30-140, A194), as the app loads and draws it, on a screen the test calls
/// an HDR one (a simulator's is not always). Which place gets how much: `PhotoLightTests` on Linux. Whether it is really
/// brighter than white only an iPhone shows.
@Suite("Photos in their own light", .serialized)
@MainActor
struct BrightCopyTests {
    private static let tile = CGSize(width: 120, height: 120)

    /// One colour, `light` times as bright as white in its red; 1 and less: an ordinary picture.
    private static func picture(_ size: CGSize = tile, light: CGFloat) throws -> UIImage {
        let linear = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
        let space = try #require(CGColorSpace(name: light > 1 ? CGColorSpace.itur_2100_PQ : CGColorSpace.sRGB))
        let color = try #require(light > 1 ? CIColor(red: light, green: 0, blue: 0, colorSpace: linear) : CIColor(red: 0, green: 0, blue: 1))
        let image = CIImage(color: color).cropped(to: CGRect(origin: .zero, size: size))
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAh, .workingColorSpace: linear])
        let drawn = try #require(context.createCGImage(image, from: image.extent, format: light > 1 ? .RGB10 : .RGBA8, colorSpace: space))
        return UIImage(cgImage: drawn, scale: 1, orientation: .up)
    }

    private static func wish(_ id: AssetID, _ pixels: CGSize = tile) -> BrightCopies.Wish { BrightCopies.Wish(id: id, pixels: pixels) }

    private static func line(_ kind: String) -> String? {
        BrightCopies.shared.reportLines().first { $0.hasPrefix("photo light \(kind):") }
    }

    private func tidy() {
        BrightCopies.shared.forgetGiven()
        PhotoLightNow.shared.useOwn()
    }

    /// The bright picture comes, and from memory the second time. An ordinary photo has none and is asked for only once.
    @Test func brightPhotosComeAndOrdinaryOnesAreAskedForOnce() async throws {
        defer { tidy() }
        let sky = AssetID("bright-sky"), page = AssetID("bright-page")
        let bright = try Self.picture(light: 4)
        try #require(bright.isHighDynamicRange, "the test's own picture is not HDR")
        BrightCopies.shared.give([sky: bright, page: try Self.picture(light: 1)])
        let shown = PixelSize(width: 120, height: 120)
        func ask(_ id: AssetID) async -> UIImage? {
            await BrightCopies.shared.picture(Self.wish(id), over: shown, kind: .cover, rest: .zero)
        }
        let before = Self.line("covers")
        #expect(await ask(sky) != nil)
        #expect(await ask(page) == nil)
        let counted = Self.line("covers")
        #expect(counted != nil && counted != before)
        #expect(await ask(sky) != nil)
        #expect(await ask(page) == nil)
        #expect(Self.line("covers") == counted, "Photos was asked again")
        #expect(await ask(AssetID("bright-gone")) == nil)
    }

    /// A picture of another shape (the photo was cut in Photos in between) never lies over the ordinary one, and a photo that
    /// is scrolled away before the rest is over is not asked for.
    @Test func neverAnotherPictureAndNothingWhileScrolling() async throws {
        defer { tidy() }
        let id = AssetID("bright-cut")
        BrightCopies.shared.give([id: try Self.picture(CGSize(width: 240, height: 120), light: 4)])
        #expect(await BrightCopies.shared.picture(Self.wish(id), over: PixelSize(width: 120, height: 120), kind: .cover, rest: .zero) == nil)
        let before = Self.line("thumbnails")
        let passing = Task {
            await BrightCopies.shared.picture(Self.wish(id, CGSize(width: 90, height: 45)), over: PixelSize(width: 240, height: 120),
                                              kind: .thumbnail, rest: .seconds(20))
        }
        await Task.yield()
        passing.cancel()
        #expect(await passing.value == nil)
        #expect(Self.line("thumbnails") == before)
    }

    /// A photo as the iPhone's camera writes it: an ordinary picture, and its light beside it in a map. Read from the file it is
    /// HDR, as large as it is drawn; an ordinary file says so, and one that is no picture says nothing.
    @Test func theFileKeepsTheLight() throws {
        let size = CGSize(width: 1200, height: 900), context = CIContext()
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let area = CGRect(origin: .zero, size: size), white = CIImage(color: .white).cropped(to: area)
        // The camera's notes say how bright the map means: "33" and "48", here eight whites (Apple, "Applying Apple HDR effect").
        var facts = white.properties
        facts[kCGImagePropertyMakerAppleDictionary as String] = ["33": 1.0, "48": 0.0]
        let camera = try #require(context.heifRepresentation(of: white.settingProperties(facts), format: .RGBA8, colorSpace: space,
                                                             options: [.hdrGainMapImage: white]))
        let ordinary = try #require(context.heifRepresentation(of: white, format: .RGBA8, colorSpace: space, options: [:]))
        let card = PixelSize(width: 400, height: 300)
        guard case .picture(let picture) = PhotoFileLight.look(in: camera, at: card, fills: true) else {
            Issue.record("the map was not found")
            return
        }
        #expect(picture.isHighDynamicRange, "the light stayed in the file")
        #expect(PixelSize(of: picture) == card)
        guard case .ordinary = PhotoFileLight.look(in: ordinary, at: card, fills: true) else {
            Issue.record("an ordinary photo is said to have a light")
            return
        }
        guard case .unread = PhotoFileLight.look(in: Data("no picture".utf8), at: card, fills: true) else {
            Issue.record("a file that is no picture says something")
            return
        }
    }

    /// On screen: the bright picture (red here) comes in over the ordinary one (blue), and goes again when the low power
    /// mode comes on; on a screen without HDR it never comes.
    @Test func itComesAndGoesOnScreen() async throws {
        defer { tidy() }
        let id = AssetID("bright-on-screen")
        let ordinary = try Self.picture(light: 1)
        BrightCopies.shared.give([id: try Self.picture(light: 4)])
        PhotoLightNow.shared.give(headroom: 1)
        let view = Image(uiImage: ordinary).resizable().frame(width: 120, height: 120).overlay {
            BrightCopy(id: id, ordinary: ordinary, size: Self.tile, place: .photoView) { Image(uiImage: $0).resizable() }
        }
        let window = try Self.window(view, CGSize(width: 240, height: 240))
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(800))
        #expect(Self.middle(of: window) == .ordinary, "a screen without HDR")
        PhotoLightNow.shared.give(headroom: 8)
        #expect(await Self.settles(window, on: .bright), "the bright picture did not come")
        PhotoLightNow.shared.give(headroom: 8, lowPower: true)
        #expect(await Self.settles(window, on: .ordinary), "still bright in the low power mode")
        PhotoLightNow.shared.give(headroom: 8)
        #expect(await Self.settles(window, on: .bright), "did not come back")
        PhotoLightNow.shared.give(headroom: 8, hot: true)
        #expect(await Self.settles(window, on: .ordinary), "still bright on a hot iPhone")
    }

    /// „Deine Zeitreise“ (A195): the photo of the year that stands there shines, is ordinary when the next year comes and after iOS's
    /// memory warning.
    @Test func theJourneyShinesWhereItStands() async throws {
        defer { tidy() }
        let journey = TimeJourneyTests.journey(years: [2016, 2018, 2019, 2022]), size = CGSize(width: 900, height: 1_200)
        let ordinary = try Self.picture(size, light: 1), bright = try Self.picture(size, light: 4)
        BrightCopies.shared.give(Dictionary(uniqueKeysWithValues: journey.stops.map { ($0.photos[0].id, bright) }))
        PhotoLightNow.shared.give(headroom: 8)
        let show = TimeJourneyShow(.again, pictures: JourneyPictures(source: { _, _ in .image(ordinary, screenshot: false) }), runsByItself: false)
        let window = try Self.window(TimeJourneyView(show: show), CGSize(width: 402, height: 874))
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(300))
        show.request.onNews(TimeJourneyTests.news(journey))
        await TimeJourneyTests.play(show, seconds: 12) { $0.shining == 0 }
        await TimeJourneyTests.play(show, seconds: 0.5)
        let layout = try #require(show.layout), photo = CGPoint(x: window.bounds.midX, y: layout.middleY)
        #expect(await Self.settles(window, on: .bright, at: photo), "the first year's photo stays ordinary")
        // The next year is on its way: a picture held in the middle of the flight.
        await TimeJourneyTests.play(show, seconds: 5) { $0.shining == nil }
        #expect(await Self.settles(window, on: .ordinary, at: photo), "still bright on its way out")
        await TimeJourneyTests.play(show, seconds: 5) { $0.shining == 1 }
        await TimeJourneyTests.play(show, seconds: 0.5)
        #expect(await Self.settles(window, on: .bright, at: photo), "the second year's photo stays ordinary")
        #expect(show.pace.bright == 2)
        show.memoryRunsLow()
        #expect(await Self.settles(window, on: .ordinary, at: photo), "still bright after the memory warning")
    }

    /// The head of the journey's line, red here over blue: there on an HDR screen, nothing of it elsewhere and in the low power mode.
    @Test func thePointIsThereOnlyWhereItMayShine() async throws {
        defer { tidy() }
        PhotoLightNow.shared.give(headroom: 1)
        let view = ZStack {
            Color(red: 0, green: 0, blue: 1)
            // Large enough for the middle of the window: the view keeps below the clock (Mac run 51585349115 measured beside a smaller one).
            BrightPoint(color: Color(red: 1, green: 0, blue: 0), size: 120)
        }
        let window = try Self.window(view, CGSize(width: 240, height: 240))
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(300))
        #expect(Self.middle(of: window) == .ordinary, "a screen without HDR")
        PhotoLightNow.shared.give(headroom: 8)
        #expect(await Self.settles(window, on: .bright), "the point did not come")
        PhotoLightNow.shared.give(headroom: 8, lowPower: true)
        #expect(await Self.settles(window, on: .ordinary), "still there in the low power mode")
    }

    private static func window(_ view: some View, _ size: CGSize) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        return window
    }

    private enum Seen { case bright, ordinary, neither }

    private static func settles(_ window: UIWindow, on wanted: Seen, at point: CGPoint? = nil) async -> Bool {
        for _ in 0..<50 {
            if middle(of: window, at: point) == wanted { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// The colour in the middle of the window, or at `point`.
    private static func middle(of window: UIWindow, at point: CGPoint? = nil) -> Seen {
        let at = point ?? CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let drawn = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            window.drawHierarchy(in: CGRect(x: -at.x, y: -at.y, width: window.bounds.width, height: window.bounds.height), afterScreenUpdates: true)
        }
        guard let image = drawn.cgImage else { return .neither }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        if pixel[0] > 180, pixel[2] < 80 { return .bright }
        if pixel[2] > 180, pixel[0] < 80 { return .ordinary }
        return .neither
    }
}
