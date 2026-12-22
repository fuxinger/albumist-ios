import SwiftUI
import UIKit

/// Which page of how many: iOS's own dots, above ten pages the number says more. The arrows turn one page.
struct PassportPager: View {
    var turner: PassportTurner
    var title: String
    var onTurn: () -> Void
    private static let mostDots = 10

    var body: some View {
        let position = turner.position, last = turner.last
        HStack(spacing: 4) {
            arrow("chevron.left", label: Text("Vorherige Seite"), isOn: position > 1) { turner.turn(by: -1) }
            if last <= Self.mostDots {
                PassportDots(count: last, current: max(0, position - 1), value: spoken) { page in
                    onTurn()
                    turner.turn(to: page + 1)
                }
                .fixedSize()
                .opacity(position == 0 ? 0 : 1)
            } else {
                (position == 0 ? Text(verbatim: " ") : Text("\(position.formatted()) von \(last.formatted())"))
                    .font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(PassportStyle.deskNote)
                    .frame(minWidth: 92, minHeight: 44)
                    .accessibilityElement()
                    .accessibilityLabel(Text("Seite"))
                    .accessibilityValue(Text(verbatim: spoken))
                    .accessibilityAdjustableAction { direction in
                        onTurn()
                        turner.turn(by: direction == .increment ? 1 : -1)
                    }
            }
            arrow("chevron.right", label: Text("Nächste Seite"), isOn: position < last) { turner.turn(by: 1) }
        }
        .frame(minHeight: 44)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var spoken: String { String(localized: "Seite \(turner.position) von \(turner.last): \(title)") }

    private func arrow(_ symbol: String, label: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            onTurn()
            action()
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(PassportStyle.deskNote)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}

/// `UIPageControl`: taps, a finger drawn along the dots and VoiceOver's swipe up and down come with it.
private struct PassportDots: UIViewRepresentable {
    var count: Int
    var current: Int
    var value: String
    var onPick: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIView(context: Context) -> UIPageControl {
        let dots = UIPageControl()
        dots.backgroundStyle = .minimal
        dots.addTarget(context.coordinator, action: #selector(Coordinator.picked(_:)), for: .valueChanged)
        return dots
    }

    func updateUIView(_ dots: UIPageControl, context: Context) {
        context.coordinator.onPick = onPick
        dots.numberOfPages = count
        if dots.currentPage != current { dots.currentPage = current }
        dots.pageIndicatorTintColor = UIColor(PassportStyle.deskNote).withAlphaComponent(0.35)
        dots.currentPageIndicatorTintColor = UIColor(PassportStyle.deskNote)
        dots.accessibilityValue = value
    }

    @MainActor
    final class Coordinator: NSObject {
        var onPick: (Int) -> Void

        init(onPick: @escaping (Int) -> Void) { self.onPick = onPick }

        @objc func picked(_ dots: UIPageControl) { onPick(dots.currentPage) }
    }
}
