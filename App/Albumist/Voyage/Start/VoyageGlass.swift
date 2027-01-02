#if ALBUMIST_OWNER
import SwiftUI

/// What the buttons on a photo are made of, as the draft has it (A299): dark as smoked glass, or a breath of light, with a rim as fine as a hair. The
/// photo stays as it is behind them. Not the system's clear glass: that bends what lies behind it, and of windows and leaves only smears were left there.
struct VoyageGlass<Form: InsettableShape>: ViewModifier {
    var form: Form
    /// A breath of light: for the one button on the page's own dark.
    var isLight = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var isSolid
    @Environment(\.pixelLength) private var pixel

    func body(content: Content) -> some View {
        let isStrong = contrast == .increased
        content
            .background(ground, in: form)
            .overlay {
                form.strokeBorder(VoyageLook.breath.opacity(isStrong ? 0.85 : 0.2), lineWidth: isStrong ? 1 : max((0.67 / pixel).rounded(.down), 1) * pixel)
            }
    }

    private var ground: AnyShapeStyle {
        if contrast == .increased || isSolid { return AnyShapeStyle(VoyageLook.night.opacity(0.86)) }
        guard isLight else { return AnyShapeStyle(VoyageLook.night.opacity(0.42)) }
        let light = [VoyageVeil.light.top, VoyageVeil.light.foot].map { VoyageLook.breath.opacity($0) }
        return AnyShapeStyle(LinearGradient(colors: light, startPoint: .top, endPoint: .bottom))
    }
}

/// Under a finger it gives way a little and grows lighter.
struct VoyagePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.14 : 0)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.35), value: configuration.isPressed)
    }
}

/// A round button in one of the page's upper corners.
struct VoyageRound<Sign: View>: View {
    var action: @MainActor () -> Void
    @ViewBuilder var sign: Sign

    var body: some View {
        Button(action: action) {
            sign
                .foregroundStyle(VoyageLook.words)
                .frame(width: 46, height: 46)
                .contentShape(.circle)
                .modifier(VoyageGlass(form: .circle))
        }
        .buttonStyle(VoyagePress())
    }
}

/// The round button's earth: by day, and the person's own thread on it. Until it is drawn it is the one that comes with the app.
struct VoyageSmallEarth: View {
    var picture: UIImage?
    private static let bundled = UIImage(named: "VoyageEarthSmall") ?? UIImage()

    var body: some View {
        Image(uiImage: picture ?? Self.bundled)
            .renderingMode(.original)
            .resizable()
            .frame(width: 30, height: 30)
            .accessibilityIgnoresInvertColors()
    }
}
#endif
