import SwiftUI
import AlbumistCore
import AlbumistMap

/// The earth with its sky, its shadow on the paper and the trips' photos over their places.
struct EarthStage: View {
    var earth: EarthModel
    /// The start page's tile it comes out of and goes back into (A197).
    var still: TileStill?
    var covers: [AlbumistID: AssetID]
    /// Apple's map may come over the earth (`EarthMap`).
    var allowsMap = false
    var onTrip: (AlbumistID) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let opening = earth.opening, let still {
                TileOpeningGround(still: still, picture: opening.step.picture, window: opening.step.window, opacity: opening.step.ground) {
                } ground: {
                    EarthSky()
                }
            } else {
                EarthSky()
            }
            EarthGround(earth: earth)
                .modifier(EarthArrives(earth: earth))
            EarthSurface(model: earth, allowsMap: allowsMap, covers: covers, onTrip: onTrip)
                .opacity(earth.isFaded ? 0 : 1)
                .allowsHitTesting(earth.opening == nil)
                // One element for the whole earth: which countries have their colour. The trips are the cards.
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: earth.landing == 1 ? EarthWords.map(earth.trip(earth.current)?.title)
                    : EarthWords.earth(earth.content, year: earth.year)))
                .accessibilityAddTraits(.isImage)
                .accessibilityZoomAction { earth.step(nearer: $0.direction == .zoomIn) }
                .accessibilityIdentifier("world.earth")
            // Down on the map they are its own (`EarthMapPin`), at the same places. Until only the map is left they cover fully: two layers
            // half seen would together let the ground through (critique 24.12.2026, M5).
            EarthPinsLayer(earth: earth, covers: covers)
                .opacity(earth.isFaded || earth.landing == 1 ? 0 : 1)
                .modifier(EarthArrives(earth: earth))
            EarthVeil(earth: earth)
                .modifier(EarthArrives(earth: earth))
            if earth.landing == 1, !earth.isUnfolded { EarthLegalLink(earth: earth) }
            if let opening = earth.opening, let still { EarthTileCover(still: still, opening: opening) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// What only stands on the opened page: it comes once the globe has its place there, and goes before it leaves.
struct EarthArrives: ViewModifier {
    var earth: EarthModel

    func body(content: Content) -> some View {
        let isThere = earth.opening == nil
        content
            .opacity(isThere ? 1 : 0)
            .animation(.easeOut(duration: isThere ? 0.3 : 0.12), value: isThere)
    }
}

/// The globe as it lies on the tile, with its light, the way and the photo on its needle, over the drawn earth.
private struct EarthTileCover: View {
    var still: TileStill
    var opening: EarthModel.Opening

    var body: some View {
        let tile = still.opening.tile
        TileStillView(still: still.cover)
            .mask(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(still.globe.indices, id: \.self) { number in
                        let circle = still.globe[number]
                        Circle().frame(width: circle.width, height: circle.height).offset(x: circle.minX, y: circle.minY)
                    }
                }
            }
            .modifier(TileGrown(tile: tile, picture: opening.step.picture))
            .opacity(opening.cover)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Paper by day, by night the dark with a few stars. Only the appearance changes it.
private struct EarthSky: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            EllipticalGradient(stops: scheme == .dark ? EarthStyle.night : EarthStyle.paper,
                               center: UnitPoint(x: 0.5, y: scheme == .dark ? 0.40 : 0.34), endRadiusFraction: 0.75)
            if scheme == .dark {
                Canvas { context, size in
                    // The same stars every time.
                    var seed = 7
                    func random() -> Double {
                        seed = seed * 16_807 % 2_147_483_647
                        return Double(seed) / 2_147_483_647
                    }
                    for _ in 0..<150 {
                        let bright = random(), x = random() * size.width, y = random() * size.height, side = 0.5 + bright * bright * 0.9
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: side, height: side)),
                                     with: .color(EarthStyle.star.opacity(0.12 + bright * bright * 0.6)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The soft shadow of the whole earth on the paper.
private struct EarthGround: View {
    var earth: EarthModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if scheme == .light, let shadow = earth.shadow {
            EllipticalGradient(stops: EarthStyle.softShadow, center: .center, endRadiusFraction: 0.5)
                .frame(width: shadow.width, height: shadow.width / 8)
                .opacity(earth.isFaded ? 0 : shadow.opacity)
                .position(x: shadow.x, y: shadow.y)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Near, land runs under the title: a veil of paper or night keeps it readable (`EarthFrame.veil`).
private struct EarthVeil: View {
    var earth: EarthModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color = scheme == .dark ? EarthStyle.veilByNight : EarthStyle.veilByDay
        let veil = EarthFrame.veil(under: earth.titleBottom, landing: earth.landing), height = veil.last?.y ?? 1
        LinearGradient(stops: veil.map { .init(color: color.opacity($0.strength), location: $0.y / height) }, startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .opacity(earth.isVeiled ? 1 : 0)
            .animation(.easeInOut(duration: 0.25), value: earth.isVeiled)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Apple's legal link on its map (`EarthMap.legalLink`) for VoiceOver, which knows the earth and the map as one picture: its tap is one in the
/// middle of this, and goes through to the link.
private struct EarthLegalLink: View {
    var earth: EarthModel

    var body: some View {
        let room = EarthMap.linkRoom(in: earth.motion.frame)
        Color.clear
            .frame(width: room.width, height: room.height)
            .accessibilityElement()
            .accessibilityLabel(Text("Rechtliche Informationen zu Apples Karte"))
            .accessibilityAddTraits(.isLink)
            .accessibilityIdentifier("world.legal")
            .allowsHitTesting(false)
            .position(x: room.midX, y: room.midY)
    }
}

/// The trips' photos over their places, the house and the dots of small countries. A finger goes through them to the earth, which knows
/// where they are (`EarthModel.tap`); VoiceOver reads the trips from the cards.
private struct EarthPinsLayer: View {
    var earth: EarthModel
    var covers: [AlbumistID: AssetID]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(earth.dots.enumerated()), id: \.offset) { _, dot in
                Circle().fill(EarthStyle.dot)
                    .stroke(EarthStyle.dotRim, lineWidth: 1.5)
                    .frame(width: 9, height: 9)
                    .position(x: dot.x, y: dot.y)
            }
            if let home = earth.pins.home {
                EarthHouse().position(x: home.x, y: home.y)
            }
            ForEach(earth.pins.pins) { pin in
                EarthPinView(pin: pin, cover: covers[pin.trip].map { pin.cover ?? $0 })
                    .opacity(pin.opacity)
                    .position(x: pin.x, y: pin.y)
                    .zIndex(pin.isCurrent ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Home: near enough for the country, never the home itself (`RoundedHome`).
struct EarthHouse: View {
    @ScaledMetric(relativeTo: .caption2) private var side: CGFloat = 24

    var body: some View {
        Image(systemName: "house.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .frame(width: min(side, 40), height: min(side, 40))
            .background(EarthStyle.house, in: Circle())
            .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A trip's round photo on a short pole, whose foot stands on the place: the middle of this view.
struct EarthPinView: View {
    var pin: EarthPins.Pin
    var cover: AssetID?

    var body: some View {
        ZStack {
            Capsule().fill(.white)
                .frame(width: 2, height: pin.lift - pin.side / 2 + 2)
                .offset(y: -(pin.lift - pin.side / 2) / 2)
                .shadow(color: .black.opacity(0.35), radius: 1.5)
            Circle().fill(.white)
                .frame(width: 7, height: 7)
                .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
            photo
                .frame(width: pin.side, height: pin.side)
                .clipShape(Circle())
                .overlay { Circle().stroke(.white, lineWidth: pin.isCurrent ? 3 : 2.5) }
                .shadow(color: .black.opacity(0.36), radius: pin.isCurrent ? 9 : 5, y: pin.isCurrent ? 6 : 3)
                .overlay(alignment: .topTrailing) { if pin.count > 1 { number } }
                .offset(y: -pin.lift)
        }
        .animation(.snappy(duration: 0.28), value: pin.isCurrent)
    }

    @ViewBuilder private var photo: some View {
        if let cover {
            AssetThumbnail(id: cover, side: pin.side).environment(\.thumbnailShowsVideoLength, false)
        } else {
            Image(systemName: OrganizationArea.trips.symbol)
                .font(.system(size: pin.side * 0.4, weight: .semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.accent)
        }
    }

    private var number: some View {
        Text(verbatim: pin.count.formatted())
            .font(.system(size: 12, weight: .bold)).monospacedDigit()
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(Theme.accent, in: Capsule())
            .overlay { Capsule().stroke(EarthStyle.house, lineWidth: 1.5) }
            .offset(x: 7, y: -5)
    }
}

/// The colours round the earth (draft 1).
enum EarthStyle {
    static let paper = stops([(0xFAF7F1, 0), (0xF1EBE1, 0.46), (0xE3DACB, 1)])
    static let night = stops([(0x0D1826, 0), (0x070D16, 0.52), (0x03060A, 1)])
    static let star = color(0xDCE8FF)
    static let softShadow = [(0.30, 0), (0.10, 0.55), (0, 1)].map { Gradient.Stop(color: color(0x544226).opacity($0.0), location: $0.1) }
    static let veilByDay = color(0xF5F1E9)
    static let veilByNight = color(0x060A11)
    static let dot = PassportStyle.adaptive(0x7C8A3A, 0xFFD28A)
    static let dotRim = PassportStyle.adaptive(0xFFFDF4, 0x3A2C10)
    static let house = PassportStyle.adaptive(0xFFFFFF, 0x1C2228)
    /// The needle's half that shows north.
    static let north = PassportStyle.adaptive(0xC8321F, 0xFF6B57)
    /// Small words on the paper or the night.
    static let note = PassportStyle.adaptive(0x55504A, 0xB9C2CC)

    private static func stops(_ values: [(UInt32, CGFloat)]) -> [Gradient.Stop] { values.map { Gradient.Stop(color: color($0.0), location: $0.1) } }

    private static func color(_ value: UInt32) -> Color {
        Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
