#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// Under the photo (A299, chosen by Fuchs 31.12.2026: „Die Erde geht auf“): the earth rises with the thread on it, and below it stand the ways to
/// all the rest. A finger takes the earth into the hand, and the words make room (`VoyageGrasp`); a tap on it opens it large.
struct VoyageBelow: View {
    var earth: VoyageEarth
    var screen: VoyageScreen
    var sky: VoyageGlobe.Sky
    /// The page is up: only now the earth takes the finger, at rest its rim stands at the photo's foot.
    var isUp: Bool
    /// The capsule no longer says that Albumist sees only a few photos: then this page does.
    var showsAccess: Bool
    /// So many photos lie side by side above it.
    var trips: Int
    var onWorld: @MainActor () -> Void
    var onNeeds: @MainActor () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 42
    @ScaledMetric(relativeTo: .title3) private var text: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var number: CGFloat = 17

    private var isLow: Bool { screen.size.height < 740 }

    var body: some View {
        VStack(spacing: 0) {
            globe
            words
        }
        .foregroundStyle(VoyageLook.words)
        .frame(width: screen.size.width)
        .frame(minHeight: screen.size.height, alignment: .top)
        .background(alignment: .top) { sight }
        .overlay(alignment: .top) { veil }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voyage.below")
    }

    // MARK: The earth

    /// Where the finger turns it, for VoiceOver a button.
    private var globe: some View {
        Color.clear
            .frame(height: sky.foot)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: "Weltkugel"))
            .accessibilityValue(Text(verbatim: "Mit deinen Reisen"))
            .accessibilityHint(Text(verbatim: "Öffnet sie groß"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onWorld() }
            .accessibilityIdentifier("voyage.earth")
            .allowsHitTesting(false)
    }

    /// The earth, and the dusk over its lower half in which the words stand. It rises more slowly than the page.
    private var sight: some View {
        let height = Double(screen.size.height), isCalm = reduceMotion, rim = sky.rim, dark = contrast == .increased ? 0.95 : 0.82
        return ZStack(alignment: .top) {
            ball
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black.opacity(dark)], startPoint: .top, endPoint: .bottom).frame(height: 190)
                Color.black.opacity(dark)
            }
            .padding(.top, sky.foot + 25)
            .modifier(VoyageMakesRoom(earth: earth))
            .allowsHitTesting(false)
        }
        .frame(width: screen.size.width, height: height, alignment: .top)
        .visualEffect { sight, proxy in
            let left = Double(proxy.frame(in: .scrollView(axis: .vertical)).minY)
            return sight.offset(y: VoyageRise(height: height, way: height - left, isCalm: isCalm, rim: rim).onEarth(0) - left)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var ball: some View {
        if earth.still == nil, earth.isPulled { shape }
        ZStack {
            if let still = earth.still {
                Image(uiImage: still)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .opacity(earth.isLive ? 0 : 1)
                    .id(ObjectIdentifier(still))
                    .transition(.opacity)
            }
            VoyageEarthLiveView(earth: earth, isSeen: earth.isLive).allowsHitTesting(isUp)
        }
        .frame(width: screen.size.width, height: screen.size.height)
        // It turned at the photo's foot: one picture goes over into the other.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: earth.still.map { ObjectIdentifier($0) })
    }

    /// It is not drawn yet, or this iPhone cannot: its shape in the dark. At rest there is nothing of it at the photo's foot.
    private var shape: some View {
        let height = Double(screen.size.height), radius = VoyageGlobe(showing: nil, width: screen.size.width, sky: sky).radius
        return Circle()
            .fill(Color(.sRGB, red: 0.02, green: 0.03, blue: 0.05))
            .overlay { Circle().strokeBorder(Color(.sRGB, red: 0.36, green: 0.62, blue: 0.86).opacity(0.4), lineWidth: 1) }
            .frame(width: radius * 2, height: radius * 2)
            .offset(y: sky.rim)
            .visualEffect { shape, proxy in
                shape.opacity(VoyageGlobe.smooth(Double(proxy.frame(in: .scrollView(axis: .vertical)).minY), height * 0.95, height * 0.6))
            }
            .allowsHitTesting(false)
    }

    /// Where the rows need more room than the screen has, the words go away in the dark before they come under the bar.
    private var veil: some View {
        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.9), location: 0.7), .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: screen.top + 40)
            .visualEffect { veil, proxy in
                let past = -Double(proxy.frame(in: .scrollView(axis: .vertical)).minY)
                return veil.opacity(VoyageGlobe.smooth(past, 4, 60)).offset(y: max(past, 0))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: The words

    private var words: some View {
        let height = Double(screen.size.height), top = sky.foot, isCalm = reduceMotion, side = typeSize.isAccessibilitySize ? 20.0 : 36
        // Two lines also in the largest text, or they cover the earth.
        let lines = ["Die ganze Welt", "in deiner Hand"], most = min(Double(letters) * (isLow ? 0.81 : 1), 76), room = Double(screen.size.width) - 2 * side - 8
        let size = lines.map { VoyageType.fitting($0, most: most, in: room) ?? most * 0.5 }.min() ?? most
        return VStack(spacing: 0) {
            Spacer(minLength: isLow ? 2 : 12)
            Text(verbatim: lines.joined(separator: "\n"))
                .font(VoyageType.font(size))
                .tracking(VoyageType.close * size)
                .lineHeight(.exact(points: size * 1.04))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text(verbatim: "Die ganze Welt in deiner Hand"))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("voyage.world.title")
            rows.padding(.top, isLow ? 8 : 28)
        }
        .padding(.horizontal, side)
        .padding(.bottom, below)
        .frame(minHeight: height - sky.foot, alignment: .bottom)
        // They come when the earth stands almost still.
        .visualEffect { words, proxy in
            let left = Double(proxy.frame(in: .scrollView(axis: .vertical)).minY) - top, rise = VoyageRise(height: height, way: height - left)
            return words.opacity(VoyageGlobe.smooth(rise.share, 0.45, 0.95)).offset(y: isCalm ? 0 : -0.45 * max(left, 0))
        }
        .modifier(VoyageMakesRoom(earth: earth, way: isCalm ? 0 : 0.8 * (height - sky.foot)))
    }

    /// The last row stands a little nearer to the iPhone's own edge than that asks for, and never nearer to a note („Rückgängig“).
    private var below: Double {
        let least = screen.note > 0 ? screen.foot + screen.note + 8 : max(screen.foot - (isLow ? 8 : 14), 8)
        return least + (typeSize.isAccessibilitySize ? 16 : 0)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            if showsAccess { row("Fotos freigeben", nil, identifier: "voyage.access", action: onNeeds) }
            row("Alle Reisen", trips, identifier: "voyage.trips") { Navigator.push(.areaProposals(.trips), on: navigator) }
            row("Alben", model.voyageOwnAlbums, identifier: "voyage.albums") { Navigator.push(.voyage(VoyageEntry(place: .albums)), on: navigator) }
            row("Einstellungen", nil, identifier: "voyage.settings") { Navigator.push(.voyage(VoyageEntry(place: .settings)), on: navigator) }
        }
    }

    private func row(_ name: String, _ count: Int?, identifier: String, action: @escaping @MainActor () -> Void) -> some View {
        let isClear = contrast == .increased
        return Button(action: action) {
            HStack(spacing: 10) {
                VoyageWholeWords(text: name, size: text)
                    .foregroundStyle(VoyageLook.words.opacity(isClear ? 1 : 0.95))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let count, count > 0 {
                    Text(count, format: .number).font(.system(size: number)).monospacedDigit().foregroundStyle(VoyageLook.words.opacity(isClear ? 0.9 : 0.66))
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: number * 0.76, weight: .semibold))
                    .foregroundStyle(VoyageLook.words.opacity(isClear ? 0.8 : 0.5))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// What stands under the earth makes room while somebody has that in the hand: it slides down and away, and comes again (Fuchs, 2 January 2027).
private struct VoyageMakesRoom: ViewModifier {
    var earth: VoyageEarth
    /// So far down it goes, in points.
    var way = 0.0

    func body(content: Content) -> some View {
        let alone = earth.alone
        content
            .offset(y: way * alone)
            .opacity(1 - VoyageGlobe.smooth(alone, 0.25, 0.95))
            // The earth has every finger then.
            .allowsHitTesting(alone < 0.1)
    }
}

/// The page stops at the photo or at the earth, never between.
struct VoyagePull: ScrollTargetBehavior {
    var height: Double

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = VoyageRise.rest(at: target.rect.minY, from: context.originalTarget.rect.minY, height: height)
    }
}
#endif
