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
                        .modifier(EarthGlass(isInteractive: true, shape: .circle, isOverMap: earth.landing > 0))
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

    /// The needle of a compass, its red half to the north, where the letter stands on every compass.
    private var needle: some View {
        VStack(spacing: 1) {
            Text(verbatim: "N").font(.system(size: 10, weight: .bold)).foregroundStyle(EarthStyle.north)
            VStack(spacing: 0) {
                EarthNeedle().fill(EarthStyle.north)
                EarthNeedle().rotation(.degrees(180)).fill(EarthStyle.note)
            }
            .frame(width: 8, height: 24)
        }
    }
}

/// Half a compass needle: slim, its point up.
private struct EarthNeedle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
