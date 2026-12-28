import SwiftUI
import AlbumistCore

/// Everything written in the show: the number while the library is read, the title, the year and its places.
struct JourneyWords: View {
    /// Beyond it the words of one page have no room beside each other: „Im Hintergrund“ was cut off, the sentence lay over the time left
    /// (Mac run 51534554865, small iPhone).
    static let largest = DynamicTypeSize.accessibility3

    let show: TimeJourneyShow
    let layout: JourneyLayout

    var body: some View {
        ZStack(alignment: .topLeading) {
            JourneyNumber(show: show, layout: layout)
            JourneyTitle(show: show, layout: layout)
            JourneyYear(show: show, layout: layout)
        }
        .frame(width: layout.width, height: layout.height)
    }
}

/// „24.816 Fotos. Albumist liest, wann und wo sie entstanden sind.“, in the middle of the lights.
private struct JourneyNumber: View {
    let show: TimeJourneyShow
    let layout: JourneyLayout

    var body: some View {
        let moment = show.moment, there = moment.clock.map { JourneyFlight.numberOpacity(at: $0.time) } ?? 1
        if show.occasion == .firstAnalysis, there > 0 {
            let count = Int(moment.counted)
            VStack(spacing: 0) {
                Text(count, format: .number)
                    .font(.system(size: 64, weight: .heavy))
                    .monospacedDigit()
                    .tracking(-2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Fotos (unter der großen Zahl)")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.78))
                Text("Albumist liest, wann und wo sie entstanden sind.")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 10)
                    .padding(.horizontal, layout.isLargest ? 20 : 40)
            }
            .foregroundStyle(.white)
            .dynamicTypeSize(...JourneyWords.largest)
            .frame(maxWidth: layout.isLargest ? layout.width : 2 * layout.ringFree + 36, maxHeight: layout.isLargest ? layout.readingHeight : nil)
            .position(x: layout.width / 2, y: layout.ringY)
            .opacity(there)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(show.total ?? count) \((show.total ?? count).formatted()) Fotos. Albumist liest, wann und wo sie entstanden sind."))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityHidden(there < 1)
            .accessibilityIdentifier("journey.reading")
        }
    }
}

/// „Deine Zeitreise“: alone and large in the middle, then small at the upper edge.
private struct JourneyTitle: View {
    let show: TimeJourneyShow
    let layout: JourneyLayout

    var body: some View {
        let moment = show.moment, time = moment.clock?.time ?? 0, isThere = moment.clock != nil
        let alone = isThere ? JourneyFlight.titleOpacity(at: time) : 0
        ZStack(alignment: .top) {
            Color.clear
            if alone > 0 {
                Text("Deine Zeitreise")
                    .font(.system(size: layout.isSmall ? 42 : 46, weight: .heavy))
                    .tracking(-1.4)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, JourneyLayout.inset)
                    .scaleEffect(show.isStill ? 1 : JourneyFlight.titleScale(at: time))
                    .opacity(alone)
                    .frame(width: layout.width)
                    .position(x: layout.width / 2, y: layout.height * 0.42)
            }
            Text("Deine Zeitreise")
                .font(.system(.body, weight: .semibold))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
                .padding(.top, layout.top + 10)
                .opacity(moment.opening * moment.landing.words)
        }
        .foregroundStyle(.white)
        .frame(width: layout.width, height: layout.height)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Deine Zeitreise"))
        .accessibilityAddTraits(.isHeader)
        .accessibilityHidden(!isThere)
        .accessibilityIdentifier("journey.title")
    }
}

/// The large year that rolls, and the places of its trips. With VoiceOver the one thing to set in the show.
private struct JourneyYear: View {
    let show: TimeJourneyShow
    let layout: JourneyLayout
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let moment = show.moment
        if let journey = show.journey, let clock = moment.clock, !journey.stops.isEmpty {
            let near = clock.flight.nearest(to: moment.position), stop = journey.stops[near.index]
            VStack(alignment: .leading, spacing: 2) {
                JourneyRoll(digits: JourneyDigits(year: clock.flight.year(at: moment.position), still: show.isStill).digits,
                            size: layout.digitSize, height: layout.digitHeight)
                    .padding(.leading, -4)
                Text(verbatim: stop.title(TimeJourneyShow.language))
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(contrast == .increased ? .white : JourneyColor.gold)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                    .dynamicTypeSize(...JourneyWords.largest)
                    .opacity(clock.flight.placeOpacity(at: moment.position))
            }
            .foregroundStyle(.white)
            .frame(width: layout.width - 2 * JourneyLayout.inset, alignment: .leading)
            .frame(width: layout.width, height: layout.wordsBottom, alignment: .bottom)
            .opacity(moment.opening * moment.landing.words)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Jahr"))
            .accessibilityValue(Text(verbatim: show.spokenYear))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: show.adjust(1)
                case .decrement: show.adjust(-1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("journey.year")
        }
    }
}

/// Four digits, each rolling up to the next one.
private struct JourneyRoll: View {
    let digits: [JourneyDigits.Digit]
    let size: Double
    let height: Double

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(digits.enumerated()), id: \.offset) { _, digit in
                ZStack {
                    Text(verbatim: String(digit.shown)).offset(y: -digit.rolled * height)
                    if digit.rolled > 0 { Text(verbatim: String(digit.next)).offset(y: (1 - digit.rolled) * height) }
                }
                .frame(width: size * 0.61, height: height)
            }
        }
        .font(.system(size: size, weight: .heavy))
        .monospacedDigit()
        .frame(height: height)
        .clipped()
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.88),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The last line: how far the analysis is, and the way out, there from the first second on.
struct JourneyFoot: View {
    let show: TimeJourneyShow
    let isLargest: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let layout = isLargest ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            said
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.82))
                .lineLimit(isLargest ? 2 : 1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("journey.progress")
            button
        }
        .dynamicTypeSize(...JourneyWords.largest)
        .opacity(JourneyFlight.step(0.3, 0.9, show.moment.seconds) * show.moment.landing.words)
    }

    /// The time left while the library is read, then the count of the analysis. From the settings there is nothing to say.
    @ViewBuilder private var said: some View {
        if show.occasion == .again {
            Color.clear.frame(height: 1).accessibilityHidden(true)
        } else if show.moment.clock == nil {
            switch show.reading.said {
            case .minutes(let minutes): Text("Noch etwa \(minutes) Minuten")
            case .soon: Text("Gleich geht es los")
            case nil: Text(verbatim: " ").accessibilityHidden(true)
            }
        } else if let total = show.total {
            Text("\(min(show.looked, total).formatted()) von \(total.formatted()) Fotos")
        }
    }

    @ViewBuilder private var button: some View {
        let words = show.occasion == .again ? Text("Schließen") : Text("Im Hintergrund")
        let label = words
            .font(.system(.callout, weight: .semibold))
            .lineLimit(isLargest ? 2 : 1)
            .frame(maxWidth: isLargest ? .infinity : nil, minHeight: 30)
            .padding(.horizontal, 6)
        Group {
            if contrast == .increased {
                Button { show.leave() } label: { label.foregroundStyle(.black) }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .buttonBorderShape(.capsule)
            } else {
                Button { show.leave() } label: { label }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            }
        }
        .fixedSize(horizontal: !isLargest, vertical: false)
        // The way out is the first thing VoiceOver comes to.
        .accessibilitySortPriority(1)
        .accessibilityIdentifier("journey.leave")
    }
}
