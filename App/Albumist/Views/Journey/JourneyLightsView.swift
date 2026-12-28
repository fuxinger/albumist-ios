import SwiftUI
import UIKit
import AlbumistCore

/// The lights (`JourneyLights`): one soft dot each, and once they are the line of the years, the line itself with its glowing head.
struct JourneyLightsView: View {
    let show: TimeJourneyShow
    let layout: JourneyLayout
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let moment = show.moment, lights = show.lights, room = layout.room, still = show.isStill, strong = contrast == .increased
        let head = moment.clock.flatMap { clock in lights.years.map { clock.flight.year(at: clock.position) - Double($0.lowerBound) } }
        let count = lights.years?.count ?? 1, headX = head.map { room.x(of: $0, count: count) } ?? room.inset
        Canvas { context, _ in
            let now = JourneyLights.Moment(seconds: moment.seconds, show: moment.show, head: head, opening: moment.opening, still: still)
            let dots = lights.dots(at: now, in: room)
            let gold = context.resolve(Self.gold), cool = context.resolve(Self.cool)
            context.blendMode = .plusLighter
            // The line comes with the lights.
            let line = moment.clock == nil ? 0 : JourneyFlight.step(0.5, 1.5, moment.show)
            let end = room.width - room.inset
            if line > 0 {
                stroke(&context, (moment.opening > 0 ? headX : room.inset, end), in: room, width: strong ? 3 : 1.5,
                       color: Color(red: 214 / 255, green: 226 / 255, blue: 250 / 255).opacity((strong ? 0.8 : 0.3) * line))
                if moment.opening > 0 {
                    stroke(&context, (room.inset, headX), in: room, width: strong ? 3 : 1.5,
                           color: Color(red: 1, green: 208 / 255, blue: 130 / 255).opacity(0.9 * moment.opening * line))
                }
            }
            for dot in dots where dot.opacity > 0.01 {
                context.opacity = dot.opacity
                context.draw(dot.isGolden ? gold : cool, in: CGRect(x: dot.x - dot.size / 2, y: dot.y - dot.size / 2, width: dot.size, height: dot.size))
            }
            guard moment.opening > 0, head != nil else { return }
            let y = room.y(at: headX)
            context.opacity = moment.opening * 0.85
            context.draw(gold, in: CGRect(x: headX - 34, y: y - 34, width: 68, height: 68))
            context.blendMode = .normal
            context.opacity = moment.opening
            context.fill(Path(ellipseIn: CGRect(x: headX - 5, y: y - 5, width: 10, height: 10)), with: .color(.white))
        }
        .frame(width: layout.width, height: layout.height)
        .overlay {
            if head != nil, moment.opening > 0 {
                BrightPoint(color: Self.spark, size: 10)
                    .position(x: headX, y: room.y(at: headX))
                    .opacity(moment.opening)
            }
        }
        .opacity(moment.landing.words)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func stroke(_ context: inout GraphicsContext, _ way: (from: Double, to: Double), in room: JourneyLights.Room, width: Double, color: Color) {
        let (from, to) = way
        guard to > from else { return }
        var path = Path()
        path.move(to: CGPoint(x: from, y: room.y(at: from)))
        for x in Swift.stride(from: from + 6, to: to, by: 6) { path.addLine(to: CGPoint(x: x, y: room.y(at: x))) }
        path.addLine(to: CGPoint(x: to, y: room.y(at: to)))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private static let spark = Color(red: 1, green: 240 / 255, blue: 208 / 255)
    private static let gold = glow(UIColor(red: 1, green: 196 / 255, blue: 104 / 255, alpha: 1),
                                   core: UIColor(red: 1, green: 240 / 255, blue: 208 / 255, alpha: 1))
    private static let cool = glow(UIColor(red: 150 / 255, green: 176 / 255, blue: 220 / 255, alpha: 1),
                                   core: UIColor(red: 226 / 255, green: 234 / 255, blue: 250 / 255, alpha: 1))

    /// A bright core in a soft glow, drawn once. No photo: with Smart Invert it turns with the line it stands on.
    private static func glow(_ color: UIColor, core: UIColor) -> Image {
        let side = 64.0, format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, false)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let colors = [core, core.withAlphaComponent(0.95), color.withAlphaComponent(0.5), color.withAlphaComponent(0.12), color.withAlphaComponent(0)]
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map(\.cgColor) as CFArray,
                                            locations: [0, 0.13, 0.2, 0.5, 1]) else { return }
            let middle = CGPoint(x: side / 2, y: side / 2)
            context.cgContext.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: side / 2, options: [])
        }
        return picture.cgImage.map { Image(decorative: $0, scale: 1) } ?? Image(systemName: "circle.fill")
    }
}

/// The years written under the line, and the finger on it.
struct JourneyLine: View {
    let show: TimeJourneyShow
    let layout: JourneyLayout
    @ScaledMetric(relativeTo: .caption) private var size = 12.0
    /// Falls back by itself, also when iOS takes the touch away.
    @GestureState private var isTouched = false

    var body: some View {
        let moment = show.moment, room = layout.room
        if let years = show.lights.years, let clock = moment.clock {
            let now = Int(clock.flight.year(at: clock.position).rounded())
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(JourneyLights.labels(years, width: room.width - 2 * room.inset, room: labelRoom), id: \.self) { year in
                    Text(verbatim: String(year))
                        .font(.system(size: labelSize, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(year == now ? JourneyColor.gold : .white.opacity(0.72))
                        .fixedSize()
                        .position(x: room.x(of: Double(year - years.lowerBound), count: years.count), y: 44)
                }
            }
            // From above the line to below its years: tall enough for a finger.
            .frame(width: layout.width, height: 60)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, touched, _ in touched = true }
                .onChanged { show.scrub(to: Double(years.lowerBound) + room.year(at: $0.location.x, count: years.count)) })
            .onChange(of: isTouched) { _, touched in if !touched { show.endScrub() } }
            .offset(y: layout.lineY - 24)
            .opacity(JourneyFlight.step(0, 0.9, moment.show) * moment.landing.words)
            // The year itself is set by VoiceOver on the words (`JourneyWords`).
            .accessibilityHidden(true)
        }
    }

    private var labelSize: Double { min(size, 17) }
    private var labelRoom: Double { labelSize * 3.4 }
}
