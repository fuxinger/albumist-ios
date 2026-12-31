#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// The colours and sizes of the new start page (A299), as the draft has them.
enum VoyageLook {
    /// Warm white: the words on the photos.
    static let words = Color(.sRGB, red: 251 / 255, green: 243 / 255, blue: 230 / 255)
    static let quiet = words.opacity(0.88)
    /// The words' foot stands so far over the screen's lower bar.
    static let foot = 26.0
    static let button = 48.0
    /// Between the photo's thread and the place's name.
    static let air = 16.0
}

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

/// One trip over the whole screen: its photo, the place, when it was, and the film. The photo is the button that opens the trip.
struct VoyagePageView: View {
    var words: TripWords
    /// The whole name, for VoiceOver.
    var title: String
    var shown: VoyagePhotos.Shown?
    var hidesPreview: Bool
    var plays: Bool
    var isLocked: Bool
    var screen: VoyageScreen
    /// The name's largest size, and how high its place is.
    var name: VoyageName.Room
    var older: (() -> Void)?
    var newer: (() -> Void)?
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let height = Double(screen.size.height), isCalm = reduceMotion
        ZStack(alignment: .top) {
            // A tap, not a button: the photo stays as it is under a finger that is about to swipe.
            photo
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)
                .accessibilityElement(children: .ignore)
                .accessibilityAction { onOpen() }
                .accessibilityLabel(Text(verbatim: Counted.join([title, words.whenBesideTitle].filter { !$0.isEmpty }, separator: ", ")))
                .accessibilityInputLabels([Text(verbatim: words.name)])
                .accessibilityHint(Text(verbatim: "Öffnet die Reise"))
                .accessibilityAddTraits([.isHeader, .isButton])
                .accessibilityIdentifier("voyage.open")
                // Pulled up it goes slower than the page: the earth rises in front of it.
                .visualEffect { photo, proxy in
                    let way = -Double(proxy.frame(in: .scrollView(axis: .vertical)).minY)
                    return photo.offset(y: way - VoyageRise(height: height, way: way, isCalm: isCalm).photoUp)
                }
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VoyageName(text: words.name, room: name)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                when
                film.padding(.top, 10)
            }
            .padding(.bottom, screen.foot + screen.note + VoyageLook.foot)
            .frame(height: height)
            .visualEffect { words, proxy in
                let rise = VoyageRise(height: height, way: -Double(proxy.frame(in: .scrollView(axis: .vertical)).minY), isCalm: isCalm)
                return words.opacity(1 - VoyageGlobe.smooth(rise.share, 0, 0.42)).offset(y: rise.way - rise.photoUp)
            }
        }
        .frame(width: screen.size.width, height: screen.size.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voyage.page")
    }

    private var when: some View {
        HStack(spacing: 0) {
            step(older, "chevron.left", "Frühere Reise")
            Text(verbatim: words.when.isEmpty ? words.days : words.when)
                .font(.title3)
                .foregroundStyle(VoyageLook.quiet)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            step(newer, "chevron.right", "Spätere Reise")
        }
        .frame(maxWidth: 330)
        .padding(.horizontal, 24)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private func step(_ action: (() -> Void)?, _ symbol: String, _ label: String) -> some View {
        if let action {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(VoyageLook.quiet)
                    .frame(minWidth: 48, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityIdentifier(symbol == "chevron.left" ? "voyage.older" : "voyage.newer")
        } else {
            Color.clear.frame(width: 48, height: 44).accessibilityHidden(true)
        }
    }

    private var film: some View {
        Button(action: plays ? onPlay : onOpen) {
            HStack(spacing: 8) {
                if plays { Image(systemName: isLocked ? "lock.fill" : "play.fill").font(.footnote) }
                Text(verbatim: plays ? "Film ansehen" : "Reise ansehen").font(.body.weight(.medium))
            }
            .foregroundStyle(VoyageLook.words)
            .padding(.horizontal, 20)
            .frame(minHeight: VoyageLook.button)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.black.opacity(contrast == .increased ? 0.6 : 0.28)).interactive(), in: .capsule)
        .accessibilityLabel(Text(verbatim: "\(plays ? "Film" : "Reise") „\(words.name)“ ansehen\(plays && isLocked ? ", mit der Vollversion" : "")"))
        .accessibilityInputLabels([Text(verbatim: plays ? "Film ansehen" : "Reise ansehen")])
        .accessibilityIdentifier("voyage.film")
    }

    @ViewBuilder
    private var photo: some View {
        ZStack(alignment: .top) {
            Color.black
            if hidesPreview {
                HiddenCoverPreview()
            } else {
                switch shown {
                case .photo(let photo): VoyagePhotoView(photo: photo, screen: screen, words: wordsPlace, increased: contrast == .increased)
                case .colours(let colours): VoyageGround(colours: colours)
                case nil: Color.black
                }
            }
        }
        .frame(width: screen.size.width, height: screen.size.height)
        .animation(CoverPhoto.fade, value: shown)
    }

    /// From the name's upper edge to the foot of the line under it.
    private var wordsPlace: ClosedRange<Double> {
        let foot = Double(screen.size.height) - screen.foot - VoyageLook.foot - VoyageLook.button - 10
        return max(foot - 44 - name.height, 1)...max(foot, 2)
    }
}

/// The place's name in large quiet letters, as large as it fits: one line, a long one on two.
struct VoyageName: View {
    struct Room: Equatable {
        /// The largest size of a letter, in points.
        var size: Double
        var height: Double
        var lines: Int
    }

    var text: String
    var room: Room

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(1)
            line(0.82)
            line(0.67)
            line(0.54)
            Text(verbatim: text)
                .font(.system(size: room.size * 0.48, weight: .regular, design: .serif))
                .lineLimit(room.lines)
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(VoyageLook.words)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, minHeight: room.height, maxHeight: room.height, alignment: .bottom)
    }

    private func line(_ share: Double) -> some View {
        Text(verbatim: text)
            .font(.system(size: room.size * share, weight: .regular, design: .serif))
            .tracking(-0.018 * room.size * share)
            .lineLimit(1)
            .fixedSize()
    }
}

/// The photo with the dark it needs: under the clock, and under the words as much as this photo asks for (`TravelStageShade`).
private struct VoyagePhotoView: View {
    var photo: VoyagePhoto
    var screen: VoyageScreen
    var words: ClosedRange<Double>
    var increased: Bool

    var body: some View {
        let size = screen.size, high = size.height * photo.height, melts = VoyagePhotoPlan.melts(from: photo.height)
        ZStack(alignment: .top) {
            Image(decorative: photo.picture, scale: 1)
                .resizable()
                .accessibilityIgnoresInvertColors()
                .frame(width: size.width, height: high)
                .mask {
                    if let melts {
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: melts),
                                               .init(color: .black.opacity(0.45), location: melts + (1 - melts) * 0.55), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    } else {
                        Color.black
                    }
                }
            LinearGradient(stops: [.init(color: .black.opacity(0.42), location: 0), .init(color: .black.opacity(0.2), location: 0.55),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: 190)
            LinearGradient(stops: shade(size, isWhole: melts == nil), startPoint: .top, endPoint: .bottom)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    private func shade(_ size: CGSize, isWhole: Bool) -> [Gradient.Stop] {
        // Where the photo has melted there is black under the words already.
        guard isWhole else {
            return [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.55), location: 0.72), .init(color: .black.opacity(0.6), location: 1)]
        }
        // Name and line as one field: both read as well as the small line has to, right across, for they stand in the middle.
        let place = TravelStageShade.Words(width: size.width, height: size.height, top: words.lowerBound, lineFoot: words.upperBound - 1,
                                           lineEnd: size.width * 0.94, nameFoot: words.upperBound, nameEnd: size.width * 0.94)
        let made = TravelStageShade(photo.look, words: place, increased: increased)
        let tint = Color(.sRGB, red: made.tint.x, green: made.tint.y, blue: made.tint.z)
        return made.stops.map { .init(color: tint.opacity($0.opacity), location: $0.location) }
    }
}

/// No sharp photo is on this iPhone: a calm dark ground in its colours.
private struct VoyageGround: View {
    var colours: [Color]

    var body: some View {
        ZStack {
            if colours.count >= 4 {
                MeshGradient(width: 2, height: 2, points: [[0, 0], [1, 0], [0, 1], [1, 1]], colors: Array(colours.prefix(4)))
            }
            Color.black.opacity(0.55)
        }
    }
}
#endif
