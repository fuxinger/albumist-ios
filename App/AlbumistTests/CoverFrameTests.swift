import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// Z308 (BEFUNDE, 17.12.2026): the UI test of the drafts' trip page failed twice at the largest text with „Not within
/// 30 s: draft a trip page“; the tap on the big trip's photo (a 4:1 strip there) changed nothing. Cause looked for in
/// the code: the cover (`CroppedCover`) draws the photo larger than its strip and shifts it, so a portrait reached far
/// above and below the strip, and the button around it with it: its middle, where a test taps, lay on the name under
/// it. Measured here on the simulator: what VoiceOver and a test find of a button around a cover is the strip.
@Suite("Cover frames", .serialized)
@MainActor
struct CoverFrameTests {
    /// A 4:1 strip with a portrait and with a landscape photo, as the big trip's photo at the largest text
    /// (`PosterHeroCard`, `TravelHeroCard`): the button's frame is the strip's, ±1 pt. Printed beside it (`COVER_FRAME`)
    /// the same button around the cover as it was drawn before Z308, for the PR.
    @Test(arguments: [CGSize(width: 600, height: 900), CGSize(width: 900, height: 600)])
    func theCoversButtonIsWhereItsPhotoIsSeen(_ photo: CGSize) async throws {
        let image = UIGraphicsImageRenderer(size: photo).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: photo))
        }
        let strip = CGSize(width: 320, height: 80)
        let focus = CoverLoader.focus(imageSize: photo, screenshot: false, target: strip)
        let page = VStack(spacing: 0) {
            Color.clear.frame(height: 160)
            Self.button("cover.now", strip) { size in CroppedCover(image: image, focus: focus, size: size) }
            Text(verbatim: "Name darunter").frame(height: 60)
            Self.button("cover.before", strip) { size in BeforeZ308Cover(image: image, focus: focus, size: size) }
            Spacer(minLength: 0)
        }
        let shown = try await ScreenRendering.render(page, ScreenVariant(name: "de-light-375"), model: AppModel(),
                                                     expecting: ["cover.now", "cover.before"])
        defer { shown.close() }
        let elements = shown.elements()
        let now = try #require(elements.first { $0.identifier == "cover.now" }, "the cover's button did not draw")
        let before = elements.first { $0.identifier == "cover.before" }?.frame ?? .zero
        print("COVER_FRAME z308 \(Int(photo.width))x\(Int(photo.height)): now \(now.frame), before \(before)")
        #expect(abs(now.frame.width - strip.width) <= 1 && abs(now.frame.height - strip.height) <= 1,
                "\(Int(photo.width))x\(Int(photo.height)): the button reaches \(now.frame), not the strip of \(strip)")
    }

    /// A button around a cover in a strip, as the cards have it.
    private static func button<Cover: View>(_ identifier: String, _ strip: CGSize, @ViewBuilder cover: @escaping (CGSize) -> Cover) -> some View {
        Button {} label: {
            GeometryReader { proxy in cover(proxy.size) }
        }
        .buttonStyle(.plain)
        .frame(width: strip.width, height: strip.height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityIdentifier(identifier)
    }
}

/// The cover as drawn before Z308: the photo larger than its strip and shifted, nothing cut.
private struct BeforeZ308Cover: View {
    let image: UIImage
    let focus: UnitPoint
    let size: CGSize

    var body: some View {
        let drawn = CoverLoader.placement(imageSize: image.size, focus: focus, filling: size)
        Image(uiImage: image)
            .resizable()
            .frame(width: drawn.width, height: drawn.height)
            .offset(x: drawn.minX, y: drawn.minY)
    }
}
