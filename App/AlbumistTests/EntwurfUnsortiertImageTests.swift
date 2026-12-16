import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// Draft for E30-70 (3) of the design initiative A144 (16.12.2026, probe branch `claude/mac-proof-entwurf-unsortiert` only,
/// never on main): the tab "Unsortiert" goes; "Alben" gets the row "Noch nicht sortiert" with the ring's number, which pushes
/// the former tab's page (tabs: Reisen, Alben, Suchen), with D-53 (an empty list says one thing, the filters in everyday
/// words). Drawn at the size of the simulator the run is on (the iPhone 18 Pro with `role=pro`, the iPhone SE with
/// `role=small`), read from the simulator, never from memory (CLAUDE.md, „Zielgeräte und iOS“). The photos are drawn here
/// (`picture`), never real ones. Each picture as `PREVIEW_JPEG entwurf-…`, each measure as `SCREEN_FACT`; nothing here fails
/// the run (a red English pass would skip the German one), the measures say "ok" or "NOT OK".
@Suite("Draft E30-70 Unsortiert", .serialized)
@MainActor
struct EntwurfUnsortiertImageTests {
    // MARK: The device and the variants

    /// The simulator's screen and safe area.
    static func device() -> (size: CGSize, top: CGFloat, bottom: CGFloat, name: String) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let size = scene?.screen.bounds.size ?? CGSize(width: 375, height: 667)
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        let insets = window?.safeAreaInsets ?? .zero
        return (size, insets.top, insets.bottom, UIDevice.current.name)
    }

    static var english: Bool { ScreenVariant.runLanguage == "en" }
    static var language: String { english ? "en" : "de" }

    /// Light, dark and the largest text size in German; in English light only, for the words (the job log keeps 400 lines).
    static func variants() -> [ScreenVariant] {
        let device = device()
        let width = Int(device.size.width)
        func make(_ look: String, dark: Bool = false, largest: Bool = false) -> ScreenVariant {
            ScreenVariant(name: "\(Self.language)-\(look)-\(width)", width: device.size.width, height: device.size.height, top: device.top,
                          bottom: device.bottom, dark: dark, largest: largest, english: Self.english)
        }
        if Self.english { return [make("light")] }
        return [make("light"), make("dark", dark: true), make("light-xxxl", largest: true)]
    }

    // MARK: The model

    /// The fixture analysed, its first two trips made albums (as after the first run), and the ring's numbers as the photos'
    /// states give them: every photo counted, none fully sorted (each still wants its place's album), so the row and the
    /// list "Offen" say the same number. `allSorted`: every photo in its albums, the list empty.
    static func model(allSorted: Bool = false) async throws -> AppModel {
        let model = ScreenFixture.model()
        let plans = try await ScreenFixture.plans(model)
        model.inventory = plans.inventory
        let count = model.facts.count
        if allSorted {
            model.states = Dictionary(uniqueKeysWithValues: model.facts.map {
                ($0.id, AssetOrganizationState(assetID: $0.id, areas: [.places: .organized, .trips: .organized]))
            })
        }
        var progress = OrganizationStatusResolver.Progress()
        progress.total = count
        if allSorted {
            progress.fully = count
        } else {
            progress.unorganized = count
        }
        model.progress = progress
        return model
    }

    // MARK: The pictures

    /// "Alben" with the row "Noch nicht sortiert" first on the card of rows, and the tab bar with three tabs. At the device's
    /// size (the first look) and, in light, as one tall page (the order).
    @Test func albumsTab() async throws {
        ThumbnailCache.designPictures = { id, pixels in Self.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await Self.warmUp()
        let device = Self.device()
        Self.say("SCREEN_FACT entwurf device '\(device.name)' \(Int(device.size.width))x\(Int(device.size.height)) top \(Int(device.top)) "
                 + "bottom \(Int(device.bottom))")
        for variant in Self.variants() {
            let model = try await Self.model()
            let view = ScreenTabs(selected: 2) { AlbumsView() }
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["albums.unsorted"])
            Self.emit("entwurf-alben-\(variant.name)", shown)
            Self.measureRow(shown, "entwurf-alben \(variant.name)")
            shown.close()
            guard !variant.largest, !variant.dark else { continue }
            let tall = try await ScreenRendering.render(view, variant, height: 2_400, model: model, expecting: ["albums.unsorted"])
            let bottom = (tall.elements().map(\.frame.maxY).filter { $0 < 2_300 }.max() ?? 1_400) + Theme.Spacing.xl
            Self.emit("entwurf-alben-seite-\(variant.name)", tall, to: bottom)
            tall.close()
        }
    }

    /// The page "Noch nicht sortiert" as the row pushes it, over "Alben" (its back button), with the filters "Offen",
    /// "Unklar", "Ignoriert" and the photos by day.
    @Test func notSortedPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in Self.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await Self.warmUp()
        for variant in Self.variants() {
            let model = try await Self.model()
            let navigator = Navigator()
            navigator.path = [.unsorted]
            let view = ScreenTabs(selected: 2, navigator: navigator) { AlbumsView() }
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["library.photo"])
            Self.emit("entwurf-liste-\(variant.name)", shown)
            Self.measurePage(shown, "entwurf-liste \(variant.name)")
            shown.close()
        }
    }

    /// The same page with every photo sorted: one statement, no "0 Fotos und Videos" over it (D-53).
    @Test func notSortedPageEmpty() async throws {
        await Self.warmUp()
        guard let variant = Self.variants().first else { return }
        let model = try await Self.model(allSorted: true)
        let navigator = Navigator()
        navigator.path = [.unsorted]
        let view = ScreenTabs(selected: 2, navigator: navigator) { AlbumsView() }
        let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["library.filter"])
        // The empty list's words come after the areas are made off the main thread.
        try? await Task.sleep(for: .seconds(2))
        Self.emit("entwurf-liste-leer-\(variant.name)", shown)
        Self.measurePage(shown, "entwurf-liste-leer \(variant.name)")
        shown.close()
    }

    // MARK: The measures

    /// Where the row stands against the tab bar when "Alben" opens, and what the tab bar holds.
    static func measureRow(_ shown: RenderedScreen, _ name: String) {
        let elements = shown.elements()
        let row = elements.first { $0.identifier == "albums.unsorted" }
        let barTop = shown.tabBar()?.minY ?? shown.bounds.height
        let maxY = row?.frame.maxY ?? .infinity
        let seen = maxY <= barTop
        say("SCREEN_FACT \(name) row '\(row?.label ?? "missing")' maxY \(row.map { Int($0.frame.maxY) } ?? -1) bar \(Int(barTop)) "
            + (seen ? "ok, on the first screen" : "NOT OK, only after scrolling"))
        let tabs = elements.filter { $0.frame.midY > barTop && !$0.label.isEmpty }.map(\.label)
        say("SCREEN_FACT \(name) tab bar \(tabs)")
    }

    /// The page's title, filters and first lines, in the order VoiceOver reads them.
    static func measurePage(_ shown: RenderedScreen, _ name: String) {
        let elements = shown.elements()
        let filters = elements.filter { $0.identifier.hasPrefix("library.filter") }.map(\.label)
        let top = elements.filter { $0.frame.minY < 330 && !$0.label.isEmpty }.prefix(12).map(\.label)
        say("SCREEN_FACT \(name) filters \(filters)")
        say("SCREEN_FACT \(name) top \(top)")
        let photos = elements.filter { $0.identifier == "library.photo" }.count
        say("SCREEN_FACT \(name) photos on screen \(photos)")
    }

    // MARK: Helpers

    /// One screen drawn and a second's wait before the first picture, so the simulator's own lines come out first (draft
    /// E1/E2, version 2).
    static var warmedUp = false

    static func warmUp() async {
        guard !warmedUp else { return }
        warmedUp = true
        let device = device()
        let variant = ScreenVariant(name: "warm-up", width: device.size.width, height: device.size.height, top: device.top, bottom: device.bottom)
        if let shown = try? await ScreenRendering.render(Text(verbatim: "Albumist"), variant, model: AppModel()) {
            shown.close()
        }
        try? await Task.sleep(for: .seconds(1))
        say("SCREEN_FACT entwurf warm-up done")
    }

    /// One whole line on the standard output with one write, after whatever `print` still holds.
    static func say(_ line: String) {
        fflush(nil)
        try? FileHandle.standardOutput.write(contentsOf: Data((line + "\n").utf8))
    }

    /// A picture as numbered `PREVIEW_JPEG` lines of 4,000 characters (as `AtlasRenderingTests.emit`), each written whole.
    static func emit(_ name: String, _ data: Data?) {
        guard let data else {
            say("PREVIEW_SKIPPED \(name): JPEG encoding failed")
            return
        }
        let text = data.base64EncodedString()
        let size = 4_000
        let total = (text.count + size - 1) / size
        var index = 0
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            say("PREVIEW_JPEG \(name) \(index + 1)/\(total) \(text[start..<end])")
            start = end
            index += 1
        }
    }

    static func emit(_ name: String, _ shown: RenderedScreen, quality: CGFloat = 0.5) {
        emit(name, shown.image().jpegData(compressionQuality: quality))
    }

    /// The part of a tall page down to `bottom`.
    static func emit(_ name: String, _ shown: RenderedScreen, to bottom: CGFloat) {
        let lower = min(shown.bounds.height, max(bottom, 1))
        let part = shown.image().cgImage?.cropping(to: CGRect(x: 0, y: 0, width: shown.bounds.width, height: lower))
        emit(name, part.map { UIImage(cgImage: $0) }?.jpegData(compressionQuality: 0.5))
    }

    /// Made-up photos: a sky, a sun and hills over water, in colours of their own per photo; drawn, never a real photo.
    static func picture(_ id: AssetID, _ pixels: CGSize) -> UIImage? {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in id.rawValue.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        let size = CGSize(width: min(max(pixels.width, 8), 2_400), height: min(max(pixels.height, 8), 2_400))
        let palettes: [(UIColor, UIColor, UIColor, UIColor)] = [
            (UIColor(red: 0.29, green: 0.52, blue: 0.82, alpha: 1), UIColor(red: 0.98, green: 0.78, blue: 0.56, alpha: 1),
             UIColor(red: 0.36, green: 0.45, blue: 0.33, alpha: 1), UIColor(red: 0.16, green: 0.33, blue: 0.47, alpha: 1)),
            (UIColor(red: 0.47, green: 0.71, blue: 0.90, alpha: 1), UIColor(red: 0.90, green: 0.93, blue: 0.96, alpha: 1),
             UIColor(red: 0.55, green: 0.48, blue: 0.40, alpha: 1), UIColor(red: 0.12, green: 0.45, blue: 0.55, alpha: 1)),
            (UIColor(red: 0.95, green: 0.55, blue: 0.38, alpha: 1), UIColor(red: 0.99, green: 0.86, blue: 0.62, alpha: 1),
             UIColor(red: 0.42, green: 0.27, blue: 0.30, alpha: 1), UIColor(red: 0.25, green: 0.22, blue: 0.38, alpha: 1)),
            (UIColor(red: 0.62, green: 0.80, blue: 0.93, alpha: 1), UIColor(red: 0.97, green: 0.97, blue: 0.94, alpha: 1),
             UIColor(red: 0.30, green: 0.50, blue: 0.36, alpha: 1), UIColor(red: 0.20, green: 0.38, blue: 0.30, alpha: 1)),
        ]
        let palette = palettes[Int(hash % UInt64(palettes.count))]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            if let sky = CGGradient(colorsSpace: space, colors: [palette.0.cgColor, palette.1.cgColor] as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: size.height * 0.7), options: [.drawsAfterEndLocation])
            }
            let sunX = CGFloat((hash >> 8) % 80 + 10) / 100 * size.width
            let radius = min(size.width, size.height) * 0.07
            cg.setFillColor(UIColor(white: 1, alpha: 0.8).cgColor)
            cg.fillEllipse(in: CGRect(x: sunX - radius, y: size.height * 0.3 - radius, width: radius * 2, height: radius * 2))
            let base = size.height * (0.55 + CGFloat((hash >> 16) % 15) / 100)
            let hill = CGMutablePath()
            hill.move(to: CGPoint(x: 0, y: size.height))
            hill.addLine(to: CGPoint(x: 0, y: base))
            hill.addCurve(to: CGPoint(x: size.width, y: base - size.height * 0.06),
                          control1: CGPoint(x: size.width * 0.3, y: base - size.height * 0.22),
                          control2: CGPoint(x: size.width * 0.62, y: base + size.height * 0.08))
            hill.addLine(to: CGPoint(x: size.width, y: size.height))
            hill.closeSubpath()
            cg.setFillColor(palette.2.cgColor)
            cg.addPath(hill)
            cg.fillPath()
            cg.setFillColor(palette.3.cgColor)
            cg.fill(CGRect(x: 0, y: size.height * 0.8, width: size.width, height: size.height * 0.2))
        }
    }
}
