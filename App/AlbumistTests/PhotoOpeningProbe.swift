import Foundation
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// Where a photo is, frame by frame, while it opens out of the search ("wackelt das Bild wenn ich es anklicke nachdem ich es
/// gesucht habe", Fuchs' iPhone 17.12.2026): once with the keyboard still up, once without, both on the simulator's own
/// screen. The photo is one plain colour, so its place and size are read from the picture of the screen itself, whatever
/// layer the system moves (`SCREEN_MOTION`, a line whenever something moved), and a strip of the frames shows it
/// (`PREVIEW_JPEG opening-…`).
///
/// A probe: it prints and fails nothing. Only in the Mac proof (`FilmProofGate`).
@Suite("How a photo opens out of the search", .serialized)
@MainActor
struct PhotoOpeningProbe {
    @Test(.enabled(if: FilmProofGate.isOn), arguments: [true, false])
    func aHitOpens(withKeyboard: Bool) async throws {
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        let name = withKeyboard ? "keyboard" : "still"
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let model = ScreenFixture.model()
        let photos = ScreenFixture.photoIDs(trip: 0)
        let opened = photos[7]
        Self.keepPictures(of: photos, marked: opened)
        defer { ThumbnailCache.shared.forgetLargeImages() }

        let input = SearchInput()
        input.text = "Roma 2024 "
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ScreenTabs(selected: 3, search: input) { SearchView(input: input) }
            .environment(model).environment(Purchases.shared))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let label = AssetThumbnail.spokenDate(model.factsByID[opened]?.asset.creationDate, facts: model.factsByID[opened])
        let found = await Self.until { Self.hit(label, in: window) != nil }
        try #require(found, "\(name): no hit '\(label)' in the search")

        let keyboard = KeyboardWatch()
        if withKeyboard {
            let field = try #require(ScreenTree.views(in: window, of: UISearchTextField.self).first, "no search field")
            _ = field.becomeFirstResponder()
            _ = await Self.until { keyboard.height > 100 }
        }
        try? await Task.sleep(for: .milliseconds(800))
        print("SCREEN_FACT opening \(name): keyboard \(Int(keyboard.height)) pt, screen \(window.bounds.size), "
              + "safe area \(window.safeAreaInsets.top) / \(window.safeAreaInsets.bottom)")

        let hit = try #require(Self.hit(label, in: window), "\(name): the hit went with the keyboard")
        let recorder = MotionRecorder(window: window, keyboard: keyboard)
        recorder.start()
        let tapped = hit.accessibilityActivate()
        try? await Task.sleep(for: .milliseconds(2_500))
        recorder.stop()
        print("SCREEN_FACT opening \(name): tapped \(tapped), \(recorder.frames.count) frames")
        for line in recorder.moves() { print("SCREEN_MOTION \(name) \(line)") }
        AtlasRenderingTests.emit("opening-\(name)", recorder.strip()?.jpegData(compressionQuality: 0.6))
    }

    /// The hit that says `label`, once in the grid.
    private static func hit(_ label: String, in window: UIWindow) -> NSObject? {
        ScreenTree.objects(in: window).last { ScreenTree.identifier(of: $0) == "search.result" && $0.accessibilityLabel == label }
    }

    private static func until(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<60 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    /// Plain pictures for the photos, the opened one in the colour the recorder looks for; its large picture comes at once.
    private static func keepPictures(of photos: [AssetID], marked: AssetID) {
        for (index, id) in photos.enumerated() {
            let color = id == marked ? MotionRecorder.color : UIColor(white: 0.3 + Double(index) * 0.03, alpha: 1)
            ThumbnailCache.shared.keepThumbnail(picture(color, CGSize(width: 330, height: 220)), for: id, side: 110)
            ThumbnailCache.shared.keepLargeImage(picture(color, CGSize(width: 2_400, height: 1_600)), for: id)
        }
    }

    private static func picture(_ color: UIColor, _ size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}

/// How high the keyboard stands, as it says itself.
@MainActor
final class KeyboardWatch {
    private(set) var height: CGFloat = 0
    private var observer: (any NSObjectProtocol)?

    init() {
        observer = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil,
                                                          queue: .main) { [weak self] note in
            let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            MainActor.assumeIsolated {
                guard let self else { return }
                self.height = max(0, UIScreen.main.bounds.height - end.minY)
            }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}

/// A picture of the window at every frame the screen draws, and where the marked photo is in it.
@MainActor
final class MotionRecorder: NSObject {
    static let color = UIColor(red: 1, green: 0, blue: 1, alpha: 1)

    struct Frame {
        var time: Double
        var photo: CGRect
        var top: CGFloat
        var keyboard: CGFloat
        var image: CGImage
    }

    private(set) var frames: [Frame] = []
    private let window: UIWindow
    private let keyboard: KeyboardWatch
    private var link: CADisplayLink?
    private var began: CFTimeInterval = 0
    private static let scale: CGFloat = 0.5

    init(window: UIWindow, keyboard: KeyboardWatch) {
        self.window = window
        self.keyboard = keyboard
    }

    func start() {
        began = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        let time = CACurrentMediaTime() - began
        let width = Int(window.bounds.width * Self.scale), height = Int(window.bounds.height * Self.scale)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let image = pixels.withUnsafeMutableBytes { bytes -> CGImage? in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: Self.scale, y: -Self.scale)
            UIGraphicsPushContext(context)
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            UIGraphicsPopContext()
            return context.makeImage()
        }
        guard let image else { return }
        frames.append(Frame(time: time, photo: Self.marked(pixels, width: width, height: height), top: topInset(),
                            keyboard: keyboard.height, image: image))
    }

    /// The smallest box round the marked colour, in points.
    private static func marked(_ pixels: [UInt8], width: Int, height: Int) -> CGRect {
        var left = width, right = -1, top = height, bottom = -1
        pixels.withUnsafeBufferPointer { pixels in
            for y in 0..<height {
                for x in 0..<width {
                    let at = (y * width + x) * 4
                    guard pixels[at] > 190, pixels[at + 1] < 80, pixels[at + 2] > 190 else { continue }
                    left = min(left, x)
                    right = max(right, x)
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
        }
        guard right >= left else { return .zero }
        return CGRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale, width: CGFloat(right - left + 1) / scale,
                      height: CGFloat(bottom - top + 1) / scale)
    }

    /// The safe area of the page on top, whose change moves what is centred in it.
    private func topInset() -> CGFloat {
        var top = window.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top?.view.safeAreaInsets.top ?? 0
    }

    /// A line for each frame in which the photo, the safe area or the keyboard moved.
    func moves() -> [String] {
        var lines: [String] = []
        var last: Frame?
        for frame in frames {
            defer { last = frame }
            if let last, last.photo == frame.photo, last.top == frame.top, last.keyboard == frame.keyboard { continue }
            let box = frame.photo
            lines.append("t=\(Int(frame.time * 1_000)) mid=\(box.midX),\(box.midY) size=\(box.width)x\(box.height) "
                         + "top=\(frame.top) kb=\(Int(frame.keyboard))")
        }
        return lines
    }

    /// Up to 24 frames of the opening side by side, from the tap to the photo at rest.
    func strip() -> UIImage? {
        let moving = frames.prefix { $0.time < 1.6 }
        guard !moving.isEmpty else { return nil }
        let step = max(1, moving.count / 24)
        let shown = moving.enumerated().filter { $0.offset % step == 0 }.map(\.element).prefix(24)
        let size = CGSize(width: 100, height: 100 * window.bounds.height / window.bounds.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: size.width * 12, height: size.height * 2), format: format).image { _ in
            for (index, frame) in shown.enumerated() {
                let origin = CGPoint(x: CGFloat(index % 12) * size.width, y: CGFloat(index / 12) * size.height)
                UIImage(cgImage: frame.image).draw(in: CGRect(origin: origin, size: size).insetBy(dx: 1, dy: 1))
            }
        }
    }
}
