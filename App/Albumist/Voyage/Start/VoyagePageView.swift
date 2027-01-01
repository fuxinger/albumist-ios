#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// The colours of the new start page (A299), as the draft has them.
enum VoyageLook {
    /// Warm white: the words on the photos.
    static let words = Color(.sRGB, red: 251 / 255, green: 243 / 255, blue: 230 / 255)
    static let quiet = words.opacity(0.88)
}

/// One trip over the whole screen: what stands on its photo, the place, when it was, and the film. The photo itself and the thread in it are drawn
/// under and over all pages (`VoyageCanvas`); here it is the button that opens the trip.
struct VoyagePageView: View {
    var words: TripWords
    /// The whole name, for VoiceOver.
    var title: String
    var shown: VoyagePhotos.Shown?
    var hidesPreview: Bool
    var plays: Bool
    var isLocked: Bool
    var screen: VoyageScreen
    var plan: VoyagePlan
    var older: (() -> Void)?
    var newer: (() -> Void)?
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title3) private var date: CGFloat = 19

    var body: some View {
        let height = plan.height, step = plan.room.step, isCalm = reduceMotion
        ZStack(alignment: .top) {
            // A tap, not a button: the photo stays as it is under a finger that is about to swipe.
            ground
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
                VoyageName(text: words.name, plan: plan)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                when
                film.padding(.top, VoyagePlan.air)
            }
            .padding(.bottom, height - plan.end + screen.note)
            .frame(width: screen.size.width, height: height)
            // They are gone before the photo sinks into the dark, and come when the next one stands.
            .visualEffect { words, proxy in
                let rise = VoyageRise(height: height, way: -Double(proxy.frame(in: .scrollView(axis: .vertical)).minY), isCalm: isCalm)
                let aside = Double(proxy.frame(in: .scrollView(axis: .horizontal)).minX)
                return words
                    .opacity((1 - VoyageGlobe.smooth(abs(aside) / step, 0.06, 0.52)) * (1 - VoyageGlobe.smooth(rise.share, 0, 0.42)))
                    .offset(x: isCalm ? -aside : 0, y: rise.way - rise.photoUp)
            }
        }
        .frame(width: screen.size.width, height: screen.size.height)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voyage.page")
    }

    // MARK: The words

    private var when: some View {
        HStack(spacing: 0) {
            step(older, "chevron.left", "Frühere Reise")
            Text(verbatim: words.when.isEmpty ? words.days : words.when)
                .font(.system(size: min(date, 34)))
                .foregroundStyle(contrast == .increased ? VoyageLook.words : VoyageLook.quiet)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            step(newer, "chevron.right", "Spätere Reise")
        }
        .padding(.horizontal, 56)
        .frame(minHeight: plan.line)
    }

    @ViewBuilder
    private func step(_ action: (() -> Void)?, _ symbol: String, _ label: String) -> some View {
        if let action {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(VoyageLook.words.opacity(contrast == .increased ? 1 : 0.8))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityIdentifier(symbol == "chevron.left" ? "voyage.older" : "voyage.newer")
        } else {
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
    }

    private var film: some View {
        Button(action: plays ? onPlay : onOpen) {
            HStack(spacing: 9) {
                if plays { Image(systemName: isLocked ? "lock.fill" : "play.fill").font(.footnote) }
                Text(verbatim: plays ? "Film ansehen" : "Reise ansehen").font(.body.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(VoyageLook.words)
            .padding(.horizontal, 18)
            .frame(minHeight: plan.button)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // Clear: one sees the photo through it. Under it the page is as dark as its words need it (`VoyageShade`).
        .glassEffect(contrast == .increased ? .regular.tint(.black.opacity(0.6)).interactive() : .clear.interactive(), in: .capsule)
        .accessibilityLabel(Text(verbatim: "\(plays ? "Film" : "Reise") „\(words.name)“ ansehen\(plays && isLocked ? ", mit der Vollversion" : "")"))
        .accessibilityInputLabels([Text(verbatim: plays ? "Film ansehen" : "Reise ansehen")])
        .accessibilityIdentifier("voyage.film")
    }

    // MARK: Where there is no photo

    /// Nothing, where the photo is drawn under the page.
    private var ground: some View {
        ZStack {
            Color.clear
            if hidesPreview {
                HiddenCoverPreview().background(.black).modifier(VoyageMelts(height: plan.height))
            } else if case .colours(let colours)? = shown {
                VoyageGround(colours: colours).modifier(VoyageMelts(height: plan.height))
            } else if case .photo(let photo)? = shown, let picture = photo.cut.picture {
                VoyagePlainPhoto(picture: picture, part: photo.cut.found.part(photo.cut.window), size: screen.size)
                    .modifier(VoyageMelts(height: plan.height))
            }
        }
        .frame(width: screen.size.width, height: screen.size.height)
        .animation(CoverPhoto.fade, value: shown)
    }
}

/// The place's name in large delicate letters on the photo: as large as it fits on one line, a long one on two.
struct VoyageName: View {
    var text: String
    var plan: VoyagePlan
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let size = VoyageType.fitting(text, most: plan.letters, in: plan.room.width - 48), two = plan.letters * 0.46
        Text(verbatim: text)
            .font(VoyageType.font(size ?? two))
            .tracking(VoyageType.tracking * (size ?? two))
            .lineHeight(.exact(points: (size ?? two) * 1.02))
            .lineLimit(size != nil ? 1 : typeSize.isAccessibilitySize ? 3 : 2)
            .minimumScaleFactor(0.5)
            .multilineTextAlignment(.center)
            .foregroundStyle(VoyageLook.words)
            // Its letters stand on a line over the date, whatever reaches below it.
            .alignmentGuide(.bottom) { $0[.lastTextBaseline] + VoyagePlan.under }
            .padding(.horizontal, 24)
            .frame(width: plan.room.width, height: plan.name + VoyagePlan.under, alignment: .bottom)
    }
}

/// Pulled up, the page's ground is lost in the dark at its foot, as the photos are.
private struct VoyageMelts: ViewModifier {
    var height: Double

    func body(content: Content) -> some View {
        let height = height
        content.overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 360)
                .visualEffect { dark, proxy in
                    let below = Double(proxy.frame(in: .scrollView(axis: .vertical)).maxY)
                    return dark.opacity(VoyageGlobe.smooth(1 - below / max(height, 1), 0, 0.14))
                }
        }
    }
}

/// No sharp photo is on this iPhone: a calm dark ground in its colours.
private struct VoyageGround: View {
    var colours: [Color]

    var body: some View {
        ZStack {
            Color.black
            if colours.count >= 4 {
                MeshGradient(width: 2, height: 2, points: [[0, 0], [1, 0], [0, 1], [1, 1]], colors: Array(colours.prefix(4)))
            }
            Color.black.opacity(0.55)
        }
    }
}

/// The graphics chip does not draw it: the photo as it is, darker under the words.
private struct VoyagePlainPhoto: View {
    var picture: CGImage
    /// What the page shows of it, in shares.
    var part: SIMD4<Double>
    var size: CGSize

    var body: some View {
        let width = size.width / part.z, height = size.height / part.w
        ZStack(alignment: .topLeading) {
            Image(decorative: picture, scale: 1)
                .resizable()
                .accessibilityIgnoresInvertColors()
                .frame(width: width, height: height)
                .offset(x: -part.x * width, y: -part.y * height)
            LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0), .init(color: .clear, location: 0.16), .init(color: .clear, location: 0.55),
                                   .init(color: .black.opacity(0.7), location: 0.74), .init(color: .black.opacity(0.8), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }
}
#endif
