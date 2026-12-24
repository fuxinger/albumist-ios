import SwiftUI

/// How tall a sheet opens (design wave 3, DS-12b), one rule for every sheet of the app, said
/// where the sheet opens (`sheetSize(_:)` on its content):
/// - `.short`: a short explanation or a small form ("Sortiert", "Analyse", "Mehr erfahren",
///   "Anpassen", "Albumist freischalten", a photo's details) opens at half height and can be
///   pulled to the full height. Its content scrolls, so nothing is cut at half height.
/// - `.fitted`: the purchase sheet opens as high as its content is (`fitsSheet()` on its scroll view), so its last line, which says that
///   nothing is lost, is never cut (design review 22.12.2026, point 6; A144, D-50); until it is measured as `.short`.
/// - `.page`: a whole page with its own navigation (the settings, "Zu Album hinzufügen", the
///   trip workshop) opens at full height.
/// At the accessibility text sizes every sheet opens at full height only: half a screen shows
/// two lines there. The drag indicator is the system's, which shows it where a sheet has two
/// heights. Every sheet stands on the app's own calm ground (A159 point 8, Fuchs 17.12.2026, E30-90): at half height
/// iOS 26 drew it as glass, and over photos its grey lines read 2.7 to 3.9:1 ("Analyse", "Anpassen"; 4.5:1 is needed),
/// as the photo view's sheets over the black viewer had shown first (`PhotoViewer`).
enum SheetSize {
    case short
    case fitted
    case page

    /// The heights a sheet of this size may take at the text size `typeSize`; `content`: how high a fitted sheet's content
    /// is, 0 before it is measured.
    func detents(at typeSize: DynamicTypeSize, content: CGFloat = 0) -> Set<PresentationDetent> {
        if self == .page || typeSize.isAccessibilitySize {
            return [.large]
        }
        if self == .fitted, content > 0 {
            return [.height(content), .large]
        }
        return [.medium, .large]
    }
}

extension EnvironmentValues {
    /// Where the content of a fitted sheet says how high it is with the bar over it (`fitsSheet()`).
    @Entry var fitSheet: @MainActor (CGFloat) -> Void = { _ in }
}

extension View {
    /// The heights of the sheet this view is the content of, by the app's rule (`SheetSize`).
    func sheetSize(_ size: SheetSize) -> some View {
        modifier(SheetSizeModifier(size: size))
    }

    /// On the scroll view of a `.fitted` sheet: the sheet opens as high as its content and the bar over it.
    func fitsSheet() -> some View {
        modifier(FitsSheetModifier())
    }
}

private struct FitsSheetModifier: ViewModifier {
    @Environment(\.fitSheet) private var fitSheet

    func body(content: Content) -> some View {
        // The inset at the top is the bar; the one at the bottom the system adds to the height itself.
        content.onScrollGeometryChange(for: CGFloat.self) { geometry in
            GeometryCycleWatch.noteTransform("SheetSize.fitted", (geometry.contentSize.height + geometry.contentInsets.top).rounded(.up))
        } action: { _, height in
            GeometryCycleWatch.note("SheetSize.fitted", height)
            fitSheet(height)
        }
    }
}

/// Reads the text size where the sheet shows, so the sheet follows it also while it is open.
private struct SheetSizeModifier: ViewModifier {
    let size: SheetSize
    @Environment(\.dynamicTypeSize) private var typeSize
    /// How high a fitted sheet's content is.
    @State private var fitted: CGFloat = 0

    func body(content: Content) -> some View {
        content.environment(\.fitSheet, { fitted = $0 })
            .presentationDetents(size.detents(at: typeSize, content: fitted))
            .presentationBackground(Theme.background)
            // A tap on a notification closes every sheet but the purchase (Z483).
            .closesForArrival(size == .fitted ? .stays : .closes)
    }
}
