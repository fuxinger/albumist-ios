#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import WidgetKit

/// The airplane window of the draft (E30-178) in its layers, back to front: photo, dazzle, panes, shade, wall in open light, wall in the first
/// dazzle, wall with the shade down, words. Every movement is one animation between two states, two seconds at most (Apple's limit).
struct WindowTestView: View {
    let entry: TapEntry
    @Environment(\.colorScheme) private var scheme

    /// In points, the numbers the pictures were made with; the whole is stretched to the widget's size on this iPhone.
    private static let box = CGSize(width: 344, height: 366)
    private static let opening = CGRect(x: 56.4, y: 27.6, width: 237.2, height: 272)
    private static let shade = CGRect(x: -3.2, y: -4.4, width: 244, height: 249.2)
    private static let way = 220.8

    var body: some View {
        let look = scheme == .dark ? "dark" : "light"
        ZStack(alignment: .topLeading) {
            outside(look)
            WindowPicture(name: "\(look)-wall-open")
            WindowPicture(name: "\(look)-wall-dazzled")
                .opacity(isOpen ? 0 : 1)
                .animation(isOpen ? .easeInOut(duration: 1.33).delay(0.42) : .linear(duration: 0.05).delay(0.85), value: isOpen)
            WindowPicture(name: "\(look)-wall-closed")
                .opacity(isOpen ? 0 : 1)
                .animation(isOpen ? .easeInOut(duration: 0.6).delay(0.02) : .easeInOut(duration: 0.68).delay(0.12), value: isOpen)
            WindowWords(isOpen: isOpen, isDark: scheme == .dark)
        }
        .frame(width: Self.box.width, height: Self.box.height, alignment: .topLeading)
        .clipped()
        .scaleEffect(x: entry.size.width / Self.box.width, y: entry.size.height / Self.box.height)
        .frame(width: entry.size.width, height: entry.size.height)
    }

    private var isOpen: Bool { entry.isOpen }

    private func outside(_ look: String) -> some View {
        ZStack(alignment: .topLeading) {
            WindowPicture(name: "photo")
                .scaleEffect(isOpen ? 1 : 1.06)
                .animation(.easeOut(duration: isOpen ? 1.95 : 0.9), value: isOpen)
            WindowPicture(name: "photo-dazzled")
                .opacity(isOpen ? 0 : 1)
                .animation(isOpen ? .easeInOut(duration: 1.65).delay(0.3) : .easeInOut(duration: 0.4).delay(0.2), value: isOpen)
            WindowPicture(name: "panes")
            WindowPicture(name: "\(look)-shade")
                .frame(width: Self.shade.width, height: Self.shade.height)
                .offset(x: Self.shade.minX, y: Self.shade.minY - (isOpen ? Self.way : 0))
                .animation(Self.pull(isOpen), value: isOpen)
        }
        .frame(width: Self.opening.width, height: Self.opening.height, alignment: .topLeading)
        .clipped()
        .offset(x: Self.opening.minX, y: Self.opening.minY)
    }

    /// A hand pushes the shade up and it stops softly (damping 6.2, frequency 4.6); down it simply slides.
    private static func pull(_ up: Bool) -> Animation {
        up ? .interpolatingSpring(mass: 1, stiffness: 6.2 * 6.2 + 4.6 * 4.6, damping: 12.4, initialVelocity: 0) : .easeInOut(duration: 0.62)
    }
}

/// One layer, as large as the space it gets, and in its own colours on a tinted or clear Home Screen too.
private struct WindowPicture: View {
    let name: String

    var body: some View {
        if let image = read() { Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).accessibilityIgnoresInvertColors() }
    }

    /// Read for every drawing; the last one after a tap is the time the widget shows.
    private func read() -> UIImage? {
        guard let path = Bundle.main.path(forResource: name, ofType: "webp", inDirectory: "Pictures"), let image = UIImage(contentsOfFile: path)
        else { return nil }
        WidgetTapStore.change { $0.drew(.window, at: .now) }
        return image
    }
}

/// Under the window: closed only when it was; open the place's name comes in and the date moves aside.
private struct WindowWords: View {
    let isOpen: Bool
    let isDark: Bool

    var body: some View {
        let ink = isDark ? Color(red: 0.945, green: 0.922, blue: 0.886) : Color(red: 0.227, green: 0.208, blue: 0.188)
        let quiet = isDark ? Color(red: 0.788, green: 0.769, blue: 0.741) : Color(red: 0.271, green: 0.247, blue: 0.224)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if isOpen {
                Text(verbatim: "Toskana")
                    .font(.system(size: 21, weight: .bold, design: .serif))
                    .foregroundStyle(ink)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.55).delay(1)),
                                            removal: .opacity.animation(.easeInOut(duration: 0.22))))
            }
            Text(verbatim: "September 2026")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isOpen ? quiet : ink)
        }
        .lineLimit(1)
        .animation(.easeInOut(duration: 0.55).delay(isOpen ? 0.5 : 0.22), value: isOpen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 11)
    }
}
#endif
