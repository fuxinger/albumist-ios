#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistMap

/// The silk answers a tilt of the iPhone as a real thread in the hand does: its sheen wanders, and it moves a little before the photo behind it
/// (`VoyagePicture.leaning`). When and how much are the rules of the large photos (`PhotoTilt`): it stands still while the iPhone does, and not
/// in the low power mode, on a hot iPhone, with Reduce Motion, at the largest text sizes, or under a sheet, a film or another page.
///
/// A view of its own: so only this one is asked again at every picture, never the whole page.
struct VoyageTilt: View {
    let strip: VoyageStrip
    /// The page is in front and rests, and the person has nothing against motion.
    var mayMove: Bool
    @State private var reader = PhotoTiltReader()
    @Environment(\.scenePhase) private var scenePhase

    /// So long the page has stood before the sensors are asked: its own first pictures come first (finding Z797).
    private static let waits = Duration.milliseconds(1_500)

    var body: some View {
        let now = PhotoLightNow.shared
        let isOn = mayMove && scenePhase == .active && CoverStack.shared.open.isEmpty && !now.lowPower && !now.hot
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: isOn) { await follows(isOn) }
            .onChange(of: reader.pose) { _, pose in strip.eye = SIMD2(pose.x, pose.y) / Self.most }
            .onDisappear { reader.stop() }
    }

    /// As far as the eye of a large photo goes to a side.
    private static let most = 0.034

    private func follows(_ isOn: Bool) async {
        guard isOn else { return reader.finish() }
        try? await Task.sleep(for: Self.waits)
        guard !Task.isCancelled, PhotoTiltReader.isAllowed else { return }
        reader.start()
    }
}
#endif
