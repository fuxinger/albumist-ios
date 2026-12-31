#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// Under the photo (A299, chosen by Fuchs 31.12.2026: „Die Erde geht auf“): the earth rises with the thread on it, and below it stand the ways to
/// all the rest. A finger turns the earth sideways; a tap on it, or two fingers apart, opens it large.
struct VoyageBelow: View {
    var earth: VoyageEarth
    var screen: VoyageScreen
    var sky: VoyageGlobe.Sky
    /// The page is up: only now the earth takes the finger, at rest its rim stands at the photo's foot.
    var isUp: Bool
    /// The capsule no longer says that Albumist sees only a few photos: then this page does.
    var showsAccess: Bool
    var onWorld: @MainActor () -> Void
    var onNeeds: @MainActor () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 42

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

    private var sight: some View {
        let height = Double(screen.size.height), isCalm = reduceMotion
        return ZStack(alignment: .top) {
            ground(height)
            ZStack(alignment: .top) { ball }
                .frame(width: screen.size.width, height: height, alignment: .top)
                // The veil belongs to the words: it does not go with the earth.
                .visualEffect { ball, proxy in
                    let left = Double(proxy.frame(in: .scrollView(axis: .vertical)).minY), rise = VoyageRise(height: height, way: height - left, isCalm: isCalm)
                    return ball.offset(y: rise.onEarth(0) - left)
                }
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.82), location: 0.3),
                                   .init(color: .black.opacity(0.9), location: 0.6), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: height - sky.foot + 60)
                .padding(.top, sky.foot - 60)
                .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }

    /// The photo's foot melts into the dark the earth stands in.
    private func ground(_ height: Double) -> some View {
        let fade = 330.0
        return VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: fade)
            Color.black
        }
        .padding(.top, -fade)
        .visualEffect { ground, proxy in
            let share = VoyageRise(height: height, way: height - Double(proxy.frame(in: .scrollView(axis: .vertical)).minY)).share
            return ground.opacity(VoyageGlobe.smooth(share, 0, 0.16)).offset(y: 170 * share)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var ball: some View {
        let shape = VoyageGlobe(showing: nil, width: screen.size.width, sky: sky), top = sky.rim - VoyageEarth.Order.glow
        // Behind it there is no photo, also before its picture is there.
        Circle()
            .fill(Color(.sRGB, red: 0.02, green: 0.03, blue: 0.05))
            .overlay { Circle().strokeBorder(Color(.sRGB, red: 0.36, green: 0.62, blue: 0.86).opacity(earth.still == nil ? 0.4 : 0), lineWidth: 1) }
            .frame(width: shape.radius * 2, height: shape.radius * 2)
            .offset(y: sky.rim)
            .allowsHitTesting(false)
        ZStack {
            if let still = earth.still {
                Image(uiImage: still).resizable().accessibilityIgnoresInvertColors().opacity(earth.isTurned ? 0 : 1).transition(.opacity)
            }
            VoyageEarthLiveView(earth: earth).allowsHitTesting(isUp)
        }
        .frame(width: screen.size.width, height: screen.size.height - top)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: earth.still == nil)
        .offset(y: top)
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
        let height = Double(screen.size.height), top = sky.foot, isCalm = reduceMotion
        return VStack(spacing: 0) {
            Text(verbatim: "Die ganze Welt\nin deiner Hand")
                .font(.system(size: min(letters * (isLow ? 0.8 : 1), 76), weight: .regular, design: .serif))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.top, isLow ? 4 : 16)
                .accessibilityLabel(Text(verbatim: "Die ganze Welt in deiner Hand"))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("voyage.world.title")
            Spacer(minLength: isLow ? 8 : 20)
            rows
        }
        // The largest letters get the room: „Rückgängig“ is one word.
        .padding(.horizontal, typeSize.isAccessibilitySize ? 20 : 36)
        .padding(.bottom, max(screen.foot, 12) + screen.note + (typeSize.isAccessibilitySize ? 16 : 0))
        .frame(minHeight: height - sky.foot, alignment: .top)
        // They come when the earth stands almost still.
        .visualEffect { words, proxy in
            let left = Double(proxy.frame(in: .scrollView(axis: .vertical)).minY) - top, rise = VoyageRise(height: height, way: height - left)
            return words.opacity(VoyageGlobe.smooth(rise.share, 0.45, 0.95)).offset(y: isCalm ? 0 : -0.45 * max(left, 0))
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            if showsAccess { row("Fotos freigeben", nil, "voyage.access", action: onNeeds) }
            row("Alle Reisen", nil, "voyage.trips") { Navigator.push(.areaProposals(.trips), on: navigator) }
            row("Album-Vorschläge", model.voyageOpenAlbums, "voyage.suggestions") { Navigator.push(.moreAlbums(withTrips: false), on: navigator) }
            row("Alben", nil, "voyage.albums") { Navigator.push(.voyage(VoyageEntry(place: .albums)), on: navigator) }
            row("Verlauf und Rückgängig", nil, "voyage.history") { Navigator.push(.history, on: navigator) }
            row("Einstellungen", nil, "voyage.settings") { Navigator.push(.voyage(VoyageEntry(place: .settings)), on: navigator) }
        }
    }

    private func row(_ name: String, _ count: Int?, _ id: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(verbatim: name).font(.title3).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let count, count > 0 { Text(count, format: .number).foregroundStyle(VoyageLook.words.opacity(0.7)) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(VoyageLook.words.opacity(0.6)).accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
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
