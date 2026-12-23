import SwiftUI

/// Where north is on the turned earth (E30-133): there only while it is turned; a tap turns north up again.
struct EarthCompass: View {
    var earth: EarthModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isTurned = earth.heading != 0 && earth.telling == nil && earth.problem == nil
        ZStack {
            if isTurned {
                Button { earth.north() } label: {
                    needle
                        .rotationEffect(.degrees(-earth.heading))
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Norden nach oben drehen"))
                .accessibilityShowsLargeContentViewer { Label("Norden nach oben drehen", systemImage: "location.north.fill") }
                .accessibilityIdentifier("world.compass")
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.7)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: isTurned)
    }

    /// The needle of a compass, its red half to the north.
    private var needle: some View {
        VStack(spacing: 1) {
            Image(systemName: "arrowtriangle.up.fill").foregroundStyle(EarthStyle.north)
            Image(systemName: "arrowtriangle.down.fill").foregroundStyle(EarthStyle.note)
        }
        .font(.system(size: 13))
    }
}
