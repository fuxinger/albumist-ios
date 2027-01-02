#if ALBUMIST_OWNER
import AlbumistCore
import SwiftUI

/// Measures the screen where nothing on it can change the answer: an empty view of its own beside the pages. They are as large as what it finds; when
/// they were measured themselves they grew by the bars, and on the first day that went on for ever and held the app (Mac proof 53015406545).
struct VoyageMeasure: View {
    @Binding var screen: VoyageScreen
    /// What it finds does not count now.
    var holds: Bool

    var body: some View {
        Color.clear
            .onGeometryChange(for: VoyageScreen.self) { proxy in
                let bars = proxy.safeAreaInsets
                let size = CGSize(width: TravelStage.measured(proxy.size.width + bars.leading + bars.trailing),
                                  height: TravelStage.measured(proxy.size.height + bars.top + bars.bottom))
                return GeometryCycleWatch.noteTransform("VoyageMeasure.screen", VoyageScreen(size: size, top: TravelStage.measured(bars.top),
                                                                                             foot: TravelStage.measured(bars.bottom)))
            } action: { now in
                GeometryCycleWatch.note("VoyageMeasure.screen", now)
                let next = screen.measured(now)
                if !holds, next != screen { screen = next }
            }
            .accessibilityHidden(true)
    }
}

/// How much of the screen is taken below, with a note („Rückgängig“) and without the keyboard. It stands behind the whole stack: in it the pages are
/// told of the iPhone's own edge only, and „Film ansehen“ lay under the note (Mac proof 53039673634).
struct VoyageFootMeasure: View {
    var backdrop: VoyageBackdrop

    var body: some View {
        Color.clear
            .onGeometryChange(for: Double.self) { proxy in
                GeometryCycleWatch.noteTransform("VoyageFootMeasure.foot", TravelStage.measured(proxy.safeAreaInsets.bottom))
            } action: { foot in
                GeometryCycleWatch.note("VoyageFootMeasure.foot", foot)
                if backdrop.foot != foot { backdrop.foot = foot }
            }
            .ignoresSafeArea(.keyboard)
            .accessibilityHidden(true)
    }
}
#endif
