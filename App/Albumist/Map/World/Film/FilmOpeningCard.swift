import SwiftUI
import AlbumistMap

/// Fable's beginning A „Unterschrift“ (idea 7; FABLE-IDEEN.md, Phase 2, Schritt 5; Fuchs 3.12.2026, 16:31: „Erst den
/// Anfang für alle. Dann das Ende für alle“), instead of the title card: warm, slightly muted paper with the trip's time
/// at the top; a point of light draws the route across it, a dot staying at each stop while the places count up at the
/// bottom; the trip's name sets in large with its photos under it, then a personal line; then the paper goes and the
/// line lies on the map under it (`TripFlight.paperRoute`: where the map shows the route as the paper goes). Drawn here
/// from the trip's own data as the film's frame says (`FilmOpeningFrame`), no film made beforehand; before the film is
/// worked out, the paper with the time alone. Not with Reduce Motion, which keeps the title card (`FilmTitleCard`).
struct FilmOpeningCard: View {
    let request: FilmRequest
    let player: FilmPlayer?
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let frame = player?.opening
        let paper = player == nil ? 1 : frame?.paper ?? 0
        if paper > 0 {
            let increased = contrast == .increased
            let ink = increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk
            let parts = FilmTitleText.parts(title: request.title, when: request.when)
            // The combined film (film review 4.12.2026): the name alone, its longest day goes to that place's caption.
            let personal = request.combined ? nil : FilmTexts.personal(request.facts)
            ZStack {
                FilmPaper()
                    .opacity(paper)
                if let frame, let route = player?.paperRoute {
                    // Where the trip's name flashes into light (Fuchs 4.12.2026, `TripFlight.ride`): where the map's light
                    // sets off under the paper, in the window's points as the film's own view of the paper's route.
                    let lens = player?.flight.lens
                    FilmPaperLine(route: route, frame: frame, increased: increased,
                                  flashAt: lens.map { CGPoint(x: $0.width / 2, y: $0.height * TripFlight.rideOriginShare) })
                        .ignoresSafeArea()
                }
                // The words, each as the frame says (`FilmOpeningFrame`: already fading with the paper).
                GeometryReader { proxy in
                    // The screen's height (the route lies in its points, `TripFlight.paperRoute`) and where the route's part
                    // of the paper ends, inside the safe area: the name sets in under it.
                    let screen = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
                    let routeBottom = typeSize.isAccessibilitySize ? min(TripFlight.paperRouteBottom, 0.40) : TripFlight.paperRouteBottom
                    let below = max(screen * CGFloat(routeBottom) - proxy.safeAreaInsets.top, FilmStyle.controlsClearance + 24)
                    ZStack(alignment: .top) {
                        Text(verbatim: FilmTexts.openingTop(when: parts.when, days: request.facts.days))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .textCase(.uppercase)
                            .tracking(1.4)
                            .foregroundStyle(ink.opacity(increased ? 1 : 0.8))
                            .lineLimit(2)
                            .minimumScaleFactor(0.55)
                            .padding(.top, FilmStyle.controlsClearance)
                            .opacity(frame?.top ?? 1)
                        VStack(spacing: Theme.Spacing.l) {
                            FilmOpeningName(name: parts.name, photos: request.combined ? nil : request.facts.photos, ink: ink,
                                            increased: increased, glow: frame?.flash?.light ?? 0)
                                .opacity(frame?.name ?? 0)
                                .offset(y: CGFloat(10 * (1 - (frame?.name ?? 0))))
                            if let personal {
                                Text(verbatim: personal)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(ink.opacity(increased ? 1 : 0.8))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.55)
                                    .opacity(frame?.personal ?? 0)
                            }
                        }
                        .padding(.top, below + Theme.Spacing.l)
                        FilmPlacesCount(count: frame?.places ?? 0, ink: ink, increased: increased)
                            .opacity(frame?.count ?? 0)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, Theme.Spacing.xl)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .frame(width: proxy.size.width)
                }
            }
            .allowsHitTesting(false)
            // VoiceOver hears the trip's name, time and numbers and the personal line, as with the title card.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts), personal]
                .compactMap { $0 }.joined(separator: ", ")))
            .accessibilityValue(player?.waitsForMap == true ? Text("Karte wird geladen") : Text(verbatim: ""))
            // Its own name: only the new film begins with the paper (E30-42), the UI test knows it by this.
            .accessibilityIdentifier("worldmap.film.paper")
        }
    }
}

/// The trip's name, large, and its photos under it (Fable: „Der Name der Reise setzt groß ein. Darunter „312 Fotos““).
private struct FilmOpeningName: View {
    let name: String
    /// None in the combined film (film review 4.12.2026: „„Toskana“ setzt groß ein, „6 Orte““).
    let photos: Int?
    let ink: Color
    let increased: Bool
    /// How far the name has flashed into light (Fuchs 4.12.2026, `FilmOpeningFrame.flash`): it glows warm and draws in a
    /// little towards the light in its middle.
    var glow = 0.0
    /// Larger than the title card's; scales across all Dynamic Type sizes (`A7`).
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            Text(verbatim: name)
                .font(FilmStyle.editorialFont(size: size, weight: .bold))
                .foregroundStyle(ink)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .shadow(color: FilmStyle.hot.opacity(0.9 * glow), radius: CGFloat(18 * glow))
            if let photos {
                Text(verbatim: FilmTexts.photos(photos))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(ink.opacity(increased ? 1 : 0.8))
            }
        }
        .scaleEffect(CGFloat(1 - 0.12 * glow))
    }
}

/// Warm, slightly muted paper (Fable: „warmes, leicht gedämpftes Papier“; „sonst blendet er abends auf dem Sofa“), one
/// colour: a darker edge (not Fable's) showed its start as a ring in the middle (blind check of beginning A).
private struct FilmPaper: View {
    var body: some View {
        FilmStyle.paper
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// The route on the paper as far as the light has drawn it (`FilmPaperRoute.drawn`), a dot at each stop it has reached
/// (on the big trip a small one at each place it ran through, `FilmPaperRoute.viasReached`), and the point of light at
/// its end. Darker than the light line on the map, so it reads on the paper; the map's line lies under it as the paper
/// goes. With the ride (Fuchs 4.12.2026: „langsamer und spektakulärer“, `FilmOpeningFrame.flares`)
/// the light is bigger and draws a glowing tail, each stop flares up as it comes, and the trip's name flashes into light.
private struct FilmPaperLine: View {
    let route: FilmPaperRoute
    let frame: FilmOpeningFrame
    let increased: Bool
    /// Where the name flashes into light (`FilmOpeningFrame.flash`), in the window's points.
    var flashAt: CGPoint?

    /// A stop's flare: its ring opens in `flareSeconds`, its glow goes in `flareGlow`, its dot springs up in `flarePop`.
    static let flareSeconds = 0.9
    static let flareGlow = 0.45
    static let flarePop = 0.35
    /// The glowing tail behind the light, in points.
    static let tail: CGFloat = 90

    var body: some View {
        let line = increased ? FilmStyle.paperLineIncreased : FilmStyle.paperLine
        let riding = !frame.flares.isEmpty
        // The route is in the window's points (where the map draws it, `FilmMap.paperRoute`).
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            Canvas { context, _ in
                func shown(_ point: FilmPaperRoute.Point) -> CGPoint { CGPoint(x: point.x - origin.x, y: point.y - origin.y) }
                if frame.drawn > 0 || frame.light > 0 {
                    let points = route.drawn(frame.drawn).map(shown)
                    var path = Path()
                    path.addLines(points)
                    context.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    if riding, frame.light > 0 { Self.drawTail(points, light: frame.light, in: &context) }
                    // The big trip (film review 4.12.2026, probe 5): a small dot at each place the line ran through.
                    Self.drawVias(route.viasReached(frame.drawn).map { shown(route.points[$0]) }, line: line, in: &context)
                    // „An jeder Station bleibt ein Punkt“: as on the map, a dot with a light ring; with the ride it springs up
                    // and flares as the light comes.
                    for (stop, index) in route.stops.prefix(frame.reached).enumerated() {
                        let point = shown(route.points[index])
                        let age = frame.flares.indices.contains(stop) ? frame.flares[stop] : .infinity
                        if age >= 0, age < Self.flareSeconds { Self.drawFlare(at: point, age: age, line: line, in: context) }
                        let pop = age >= 0 && age < Self.flarePop ? 1 + 0.6 * sin(Double.pi * age / Self.flarePop) : 1
                        let radius = 6 * CGFloat(pop)
                        let dot = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(FilmStyle.paper))
                        context.fill(Path(ellipseIn: dot), with: .color(line))
                    }
                    // The point of light: a warm white core in a warm glow; with the ride larger and hot, as it flies on.
                    if frame.light > 0, let tip = points.last {
                        Self.drawLight(at: tip, radius: riding ? 26 : 16, opacity: frame.light, line: line, hot: riding, in: context)
                    }
                }
                // The name flashing into light where it stands, its ring opening; the map's light under the paper comes
                // through as the paper goes.
                if let flash = frame.flash, let flashAt {
                    let at = CGPoint(x: flashAt.x - origin.x, y: flashAt.y - origin.y)
                    if let opened = flash.burst {
                        var ring = context
                        ring.opacity = 0.9 * (1 - opened)
                        let radius = CGFloat(12 + 90 * (1 - pow(1 - opened, 3)))
                        let circle = CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)
                        ring.stroke(Path(ellipseIn: circle), with: .color(FilmStyle.hot), lineWidth: 3.5)
                    }
                    Self.drawLight(at: at, radius: CGFloat(17 * flash.size), opacity: flash.light, line: line, hot: true, in: context)
                }
            }
        }
        .opacity(frame.paper)
        .accessibilityHidden(true)
    }

    /// A point of light: a warm white core in a warm glow, ringed faintly in the line's colour so it reads on the paper;
    /// `hot`: a white core in a hot orange glow, as the light the camera rides (`FilmStyle.hot`).
    private static func drawLight(at point: CGPoint, radius: CGFloat, opacity: Double, line: Color, hot: Bool = false,
                                  in context: GraphicsContext) {
        var glow = context
        glow.opacity = opacity
        let gradient = hot
            ? Gradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.18),
                               .init(color: FilmStyle.hot.opacity(0.9), location: 0.34), .init(color: FilmStyle.hot.opacity(0.4), location: 0.6),
                               .init(color: line.opacity(0), location: 1)])
            : Gradient(stops: [.init(color: FilmStyle.warmWhite, location: 0), .init(color: FilmStyle.warmWhite, location: 0.2),
                               .init(color: FilmStyle.warm.opacity(0.9), location: 0.38),
                               .init(color: line.opacity(0.28), location: 0.62), .init(color: line.opacity(0), location: 1)])
        let disc = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        glow.fill(Path(ellipseIn: disc), with: .radialGradient(gradient, center: point, startRadius: 0, endRadius: radius))
    }

    /// The glowing tail behind the light: the last `tail` points of the line, brighter and wider towards the light.
    private static func drawTail(_ points: [CGPoint], light: Double, in context: inout GraphicsContext) {
        guard points.count > 1 else { return }
        var behind: CGFloat = 0
        var index = points.count - 1
        while index > 0, behind < tail {
            let from = points[index - 1], to = points[index]
            let share = Double(1 - behind / tail)
            behind += hypot(to.x - from.x, to.y - from.y)
            var segment = Path()
            segment.move(to: from)
            segment.addLine(to: to)
            context.stroke(segment, with: .color(FilmStyle.hot.opacity(0.5 * share * light)),
                           style: StrokeStyle(lineWidth: 10, lineCap: .round))
            context.stroke(segment, with: .color(Color.white.opacity(0.95 * share * light)),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round))
            index -= 1
        }
    }

    /// The places the line ran through without a stop of the film (the big trip, `FilmPaperRoute.vias`): a dot each,
    /// as a stop's but half as large and without a flare, so the stops stand out and the whole trip shows.
    static let viaRadius: CGFloat = 3

    private static func drawVias(_ points: [CGPoint], line: Color, in context: inout GraphicsContext) {
        for point in points {
            let dot = CGRect(x: point.x - viaRadius, y: point.y - viaRadius, width: viaRadius * 2, height: viaRadius * 2)
            context.fill(Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)), with: .color(FilmStyle.paper))
            context.fill(Path(ellipseIn: dot), with: .color(line))
        }
    }

    /// A stop's flare `age` seconds after the light reached it: a ring opening in the line's colour and a warm glow.
    private static func drawFlare(at point: CGPoint, age: Double, line: Color, in context: GraphicsContext) {
        let share = age / flareSeconds
        var ring = context
        ring.opacity = 0.85 * (1 - share)
        let radius = CGFloat(7 + 30 * (1 - pow(1 - share, 3)))
        let circle = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        ring.stroke(Path(ellipseIn: circle), with: .color(line), lineWidth: CGFloat(2.5 * (1 - 0.5 * share)))
        if age < flareGlow {
            drawLight(at: point, radius: 28, opacity: 1 - age / flareGlow, line: line, hot: true, in: context)
        }
    }
}

/// „unten zählt „Orte“ von 1 bis 6“: the places the light has reached (`FilmOpeningFrame.places`: its stops, and on the
/// big trip the places the line ran through, up to all 30), the number rolling on at each.
private struct FilmPlacesCount: View {
    let count: Int
    let ink: Color
    let increased: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: count.formatted())
                .font(.title.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(count)))
            // The word rolls with the number, never ahead of it (blind check of beginning A: „1 ORTE“ for two frames).
            Text(verbatim: FilmTexts.factWord(.places, count))
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .opacity(increased ? 1 : 0.75)
                .contentTransition(.numericText(value: Double(count)))
        }
        .animation(.snappy(duration: 0.25), value: count)
        .foregroundStyle(ink)
    }
}
