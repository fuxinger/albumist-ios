#if ALBUMIST_OWNER
import SwiftUI

/// Dark clear glass on a photo, as the draft has it (A299): the photo shows through, and a white sign is read on a bright sky too.
struct VoyageGlass<Form: Shape>: ViewModifier {
    var form: Form
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.glassEffect(contrast == .increased ? .regular.tint(.black.opacity(0.6)).interactive() : .clear.tint(VoyageLook.glass).interactive(), in: form)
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
                .frame(width: 44, height: 44)
                .contentShape(.circle)
                .modifier(VoyageGlass(form: .circle))
        }
        .buttonStyle(.plain)
    }
}
#endif
