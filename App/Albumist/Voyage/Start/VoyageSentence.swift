#if ALBUMIST_OWNER
import SwiftUI

/// A sentence in the new start page's large letters (A299). Its full stop is not drawn: it tells where that would be, and the thread ends there.
struct VoyageSentence: View {
    /// Without its full stop.
    var text: String
    var size: Double
    /// In whose space the place is told.
    var space: String
    var ends: (SIMD2<Double>) -> Void

    var body: some View {
        Text(verbatim: text)
            .font(VoyageType.font(size))
            .tracking(VoyageType.close * size)
            .lineHeight(.exact(points: size * 1.04))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { proxy in
                    let end = layouts.last.flatMap { found -> SIMD2<Double>? in
                        guard let line = found.layout.last?.typographicBounds else { return nil }
                        let corner = proxy.frame(in: .named(space)).origin, from = proxy[found.origin]
                        return SIMD2(corner.x + from.x + line.rect.maxX + 5, corner.y + from.y + line.origin.y - 2.6)
                    }
                    Color.clear.onChange(of: end, initial: true) { _, now in if let now { ends(now) } }
                }
            }
            .accessibilityLabel(Text(verbatim: text + "."))
            .accessibilityAddTraits(.isHeader)
    }
}
#endif
