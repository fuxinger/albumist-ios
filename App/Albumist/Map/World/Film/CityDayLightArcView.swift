import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Full-bleed atmospheric backdrop behind an uncut `CityDayPhoto` (`Sprint C`): layers a directional solar glow over the
/// photo's precomputed 112-px colour wash (`soft`), following real astronomical azimuth, golden-hour warmth, and twilight.
struct CityDaySolarBackdrop: View {
    let solar: FilmSolar
    let soft: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let azRad = solar.azimuth * .pi / 180.0
            let sunX = 0.5 + 0.38 * sin(azRad)
            let sunY = 0.14 + 0.18 * (1 - cos(azRad)) * 0.5
            let warmAlpha = 0.22 * solar.warmth * max(solar.directionalStrength, 0.35)
            let twilightAlpha = 0.34 * solar.twilight

            ZStack {
                if let soft {
                    Image(uiImage: soft)
                        .resizable()
                        .interpolation(.high)
                        .accessibilityIgnoresInvertColors()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .overlay(Color.black.opacity(0.34 + 0.14 * solar.twilight))
                        .clipped()
                } else {
                    FilmStyle.cover
                }
                if twilightAlpha > 0.005 {
                    LinearGradient(colors: [Color(uiColor: FilmStyle.solarTwilight).opacity(twilightAlpha), .clear],
                                   startPoint: .top, endPoint: .bottom)
                }
                if warmAlpha > 0.005 {
                    RadialGradient(
                        colors: [FilmStyle.warm.opacity(warmAlpha), FilmStyle.hot.opacity(warmAlpha * 0.35), .clear],
                        center: UnitPoint(x: min(max(sunX, 0.08), 0.92), y: min(max(sunY, 0.06), 0.45)),
                        startRadius: 8,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.72
                    )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Subtle daylight / golden-hour / twilight wash over `CityDayMap`, clearing to `alpha = 0` `44 pt` above `safeBottom`
/// so Apple's Maps logo and legal link remain completely uncovered.
struct CityDayMapSolarWash: View {
    let solar: FilmSolar
    let safeBottom: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let clearStop = max(min(Double((height - safeBottom - 44) / height), 0.94), 0.55)
            let fadeStart = max(clearStop - 0.10, 0.40)
            let tint = solar.twilight > 0.25
                ? Color(uiColor: FilmStyle.solarTwilight).opacity(0.18 * solar.twilight)
                : FilmStyle.warm.opacity(0.14 * max(solar.warmth, 0.18))

            LinearGradient(
                stops: [
                    .init(color: tint, location: 0.0),
                    .init(color: tint.opacity(0.65), location: fadeStart),
                    .init(color: .clear, location: clearStop),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Minimalist top-leading hairline solar-arc dial (`Lichtbogen`) shown during photo scenes while keeping top-trailing
/// clear for `CityDayControls`.
struct CityDayLightArcDial: View {
    let summary: CityDayLightArc.Summary
    let moment: CityDayLightArc.Moment
    let topInset: CGFloat

    var body: some View {
        if moment.dialOpacity > 0.001 {
            Canvas { context, size in
                let padX: CGFloat = 10
                let baseY = size.height - 8
                let archHeight = size.height - 15
                let spanW = max(size.width - 2 * padX, 1)

                func arcPoint(_ u: Double) -> CGPoint {
                    let clamped = min(max(u, 0), 1)
                    let x = padX + CGFloat(clamped) * spanW
                    let lift = CGFloat(summary.astronomicalHeight(at: clamped)) * archHeight
                    return CGPoint(x: x, y: baseY - lift)
                }

                var track = Path()
                track.move(to: arcPoint(0))
                for step in 1...24 { track.addLine(to: arcPoint(Double(step) / 24.0)) }
                context.stroke(track, with: .color(FilmStyle.warmWhite.opacity(0.26)), lineWidth: 1)

                var lit = Path()
                let maxStep = max(Int((moment.arcProgress * 24.0).rounded(.up)), 1)
                lit.move(to: arcPoint(0))
                for step in 1...maxStep { lit.addLine(to: arcPoint(min(Double(step) / 24.0, moment.arcProgress))) }
                context.stroke(lit, with: .color(FilmStyle.warm.opacity(0.82)), lineWidth: 1.5)

                for stop in summary.stops {
                    let pt = arcPoint(stop.share)
                    let dotRect = CGRect(x: pt.x - 1.6, y: pt.y - 1.6, width: 3.2, height: 3.2)
                    context.fill(Path(ellipseIn: dotRect), with: .color(FilmStyle.warmWhite.opacity(0.55)))
                }

                let sun = arcPoint(moment.arcProgress)
                let glowRect = CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14)
                context.fill(Path(ellipseIn: glowRect),
                             with: .radialGradient(Gradient(colors: [FilmStyle.warm.opacity(0.65), .clear]),
                                                   center: sun, startRadius: 0, endRadius: 7))
                let coreRect = CGRect(x: sun.x - 2.6, y: sun.y - 2.6, width: 5.2, height: 5.2)
                context.fill(Path(ellipseIn: coreRect), with: .color(FilmStyle.warmWhite))
            }
            .frame(width: 128, height: 32)
            .opacity(moment.dialOpacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, 22)
            .padding(.top, max(topInset + 12, 54))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Editorial solar-arc divider drawn above the three-photo triptych on `CityDayPage`.
struct CityDayPageArcHeader: View {
    let summary: CityDayLightArc.Summary
    let settled: Double
    let calm: Bool

    var body: some View {
        let progress = calm ? 1.0 : min(max(settled * 1.15, 0), 1)
        Canvas { context, size in
            let padX: CGFloat = 6
            let baseY = size.height - 6
            let archH = size.height - 12
            let spanW = max(size.width - 2 * padX, 1)

            func point(share: Double, heightShare: Double? = nil) -> CGPoint {
                let u = min(max(share, 0), 1)
                let parabola = 4 * u * (1 - u)
                let lift = heightShare.map { 0.55 * parabola + 0.45 * $0 } ?? parabola
                return CGPoint(x: padX + CGFloat(u) * spanW, y: baseY - CGFloat(lift) * archH)
            }

            var horizon = Path()
            horizon.move(to: CGPoint(x: padX, y: baseY))
            horizon.addLine(to: CGPoint(x: size.width - padX, y: baseY))
            context.stroke(horizon, with: .color(FilmStyle.warmWhite.opacity(0.14)), lineWidth: 0.75)

            var arc = Path()
            arc.move(to: point(share: 0))
            for step in 1...36 { arc.addLine(to: point(share: min(Double(step) / 36.0, progress))) }
            context.stroke(arc, with: .color(FilmStyle.warm.opacity(0.75)), lineWidth: 1.4)

            for stop in summary.stops where stop.share <= progress + 0.02 {
                let pt = point(share: stop.share, heightShare: stop.arcHeight)
                context.fill(Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)),
                             with: .color(FilmStyle.warm.opacity(0.28)))
                context.fill(Path(ellipseIn: CGRect(x: pt.x - 2.2, y: pt.y - 2.2, width: 4.4, height: 4.4)),
                             with: .color(FilmStyle.warmWhite))
            }
        }
        .frame(height: 28)
        .accessibilityHidden(true)
    }
}

/// Editorial town title (`New York` `.serif`), date, daypart word, and verified capture clock (`SF Pro` `.monospacedDigit()`).
struct CityDayWords: View {
    let town: String
    let date: String
    let frame: CityDayFilm.Frame
    let below: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    var body: some View {
        let momentClock = frame.title < 0.05 ? frame.light.activeClock : nil
        let momentOpacity = max(frame.wordsOpacity, momentClock != nil ? (1 - frame.map) * (1 - frame.page) : 0)
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.58)], startPoint: .top, endPoint: .bottom)
                .frame(height: 280 + below)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .opacity(max(frame.title, momentOpacity))
            ZStack(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: town)
                        .font(FilmStyle.editorialFont(size: size, weight: .semibold))
                    Text(verbatim: date)
                        .font(.title3)
                        .monospacedDigit()
                }
                .opacity(frame.title)

                if frame.words != nil || momentClock != nil {
                    VStack(alignment: .leading, spacing: 3) {
                        if let word = frame.words {
                            Text(verbatim: CityDayTexts.word(word))
                                .font(FilmStyle.editorialTitle(.title2, weight: .medium))
                                .opacity(frame.wordsOpacity)
                        }
                        if let clock = momentClock {
                            Text(verbatim: CityDayTexts.clock(clock))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .tracking(0.6)
                                .opacity(0.84 * frame.light.clockOpacity)
                        }
                    }
                }
            }
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.55), radius: 6)
            .lineLimit(3)
            .minimumScaleFactor(0.55)
            .padding(.horizontal, 24)
            .padding(.bottom, below + 54)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .allowsHitTesting(false)
    }
}

/// Locale-aware city-day captions (`H6`, `Sprint C`), emitting zero untracked string-catalog keys.
@MainActor enum CityDayTexts {
    private static func isGerman(_ locale: Locale) -> Bool {
        let code = locale.language.languageCode?.identifier ?? Bundle.main.preferredLocalizations.first ?? "de"
        return code.hasPrefix("de")
    }

    static func word(_ part: CityDayFilm.Daypart, locale: Locale = .current) -> String {
        let de = isGerman(locale)
        return switch part {
        case .morning: de ? "morgens" : "morning"
        case .midday: de ? "mittags" : "midday"
        case .evening: de ? "abends" : "evening"
        }
    }

    static func date(_ film: CityDayFilm, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
        if let clock = film.firstClock {
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            return formatter.string(from: clock)
        }
        return formatter.string(from: film.day)
    }

    static func numbers(_ film: CityDayFilm, locale: Locale = .current) -> String {
        let photos = FilmTexts.photos(film.count)
        guard let first = film.firstClock, let last = film.lastClock else { return photos }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        if isGerman(locale) {
            formatter.dateFormat = "H:mm"
            return "\(photos) · \(formatter.string(from: first)) bis \(formatter.string(from: last)) Uhr"
        }
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return "\(photos) · \(formatter.string(from: first)) – \(formatter.string(from: last))"
    }

    static func clock(_ wallClock: Date, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        if isGerman(locale) {
            formatter.dateFormat = "H:mm"
            return "\(formatter.string(from: wallClock)) Uhr"
        }
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: wallClock)
    }
}
