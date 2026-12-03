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

    var body: some View {
        let frame = player?.opening
        let paper = player == nil ? 1 : frame?.paper ?? 0
        if paper > 0 {
            let increased = contrast == .increased
            let ink = increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk
            let parts = FilmTitleText.parts(title: request.title, when: request.when)
            let personal = FilmTexts.personal(request.facts)
            ZStack {
                FilmPaper()
                    .opacity(paper)
                if let frame, let route = player?.paperRoute {
                    FilmPaperLine(route: route, frame: frame, increased: increased)
                        .ignoresSafeArea()
                }
                // The words, each as the frame says (`FilmOpeningFrame`: already fading with the paper).
                GeometryReader { proxy in
                    // The screen's height (the route lies in its points, `TripFlight.paperRoute`) and where the route's part
                    // of the paper ends, inside the safe area: the name sets in under it.
                    let screen = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
                    let below = max(screen * CGFloat(TripFlight.paperRouteBottom) - proxy.safeAreaInsets.top, 0)
                    ZStack(alignment: .top) {
                        Text(verbatim: FilmTexts.openingTop(when: parts.when, days: request.facts.days))
                            .font(.subheadline.weight(.semibold))
                            .textCase(.uppercase)
                            .tracking(1.4)
                            .foregroundStyle(ink.opacity(increased ? 1 : 0.8))
                            .lineLimit(2)
                            .padding(.top, FilmStyle.controlsClearance)
                            .opacity(frame?.top ?? 1)
                        VStack(spacing: Theme.Spacing.l) {
                            FilmOpeningName(name: parts.name, photos: request.facts.photos, ink: ink, increased: increased)
                                // „setzt groß ein“: it comes in rising a little.
                                .opacity(frame?.name ?? 0)
                                .offset(y: CGFloat(10 * (1 - (frame?.name ?? 0))))
                            if let personal {
                                Text(verbatim: personal)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(ink.opacity(increased ? 1 : 0.8))
                                    .lineLimit(2)
                                    .opacity(frame?.personal ?? 0)
                            }
                        }
                        .padding(.top, below + Theme.Spacing.l)
                        FilmPlacesCount(count: frame?.reached ?? 0, ink: ink, increased: increased)
                            .opacity(frame?.count ?? 0)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, Theme.Spacing.xl)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .frame(width: proxy.size.width)
                }
                .dynamicTypeSize(...FilmStyle.largestType)
            }
            .allowsHitTesting(false)
            // VoiceOver hears the trip's name, time and numbers and the personal line, as with the title card.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts), personal]
                .compactMap { $0 }.joined(separator: ", ")))
            .accessibilityValue(player?.waitsForMap == true ? Text("Karte wird geladen") : Text(verbatim: ""))
            .accessibilityIdentifier("worldmap.film.title")
        }
    }
}

/// The trip's name, large, and its photos under it (Fable: „Der Name der Reise setzt groß ein. Darunter „312 Fotos““).
private struct FilmOpeningName: View {
    let name: String
    let photos: Int
    let ink: Color
    let increased: Bool
    /// Larger than the title card's; it grows with the text up to `FilmStyle.largestType` (set around it).
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            Text(verbatim: name)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(ink)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(verbatim: FilmTexts.photos(photos))
                .font(.title3.weight(.semibold))
                .foregroundStyle(ink.opacity(increased ? 1 : 0.8))
        }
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

/// The route on the paper as far as the light has drawn it (`FilmPaperRoute.drawn`), a dot at each stop it has reached,
/// and the point of light at its end. Darker than the light line on the map, so it reads on the paper; the map's line
/// lies under it as the paper goes.
private struct FilmPaperLine: View {
    let route: FilmPaperRoute
    let frame: FilmOpeningFrame
    let increased: Bool

    var body: some View {
        let line = increased ? FilmStyle.paperLineIncreased : FilmStyle.paperLine
        // The route is in the window's points (where the map draws it, `FilmMap.paperRoute`).
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            Canvas { context, _ in
                guard frame.drawn > 0 || frame.light > 0 else { return }
                func shown(_ point: FilmPaperRoute.Point) -> CGPoint { CGPoint(x: point.x - origin.x, y: point.y - origin.y) }
                let points = route.drawn(frame.drawn).map(shown)
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                // „An jeder Station bleibt ein Punkt“: as on the map, a dot with a light ring.
                for index in route.stops.prefix(frame.reached) {
                    let point = shown(route.points[index])
                    let dot = CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12)
                    context.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(FilmStyle.paper))
                    context.fill(Path(ellipseIn: dot), with: .color(line))
                }
                // The point of light: a warm white core in a warm glow.
                if frame.light > 0, let tip = points.last {
                    var glow = context
                    glow.opacity = frame.light
                    let radius: CGFloat = 16
                    let gradient = Gradient(stops: [.init(color: FilmStyle.warmWhite, location: 0), .init(color: FilmStyle.warmWhite, location: 0.2),
                                                    .init(color: FilmStyle.warm.opacity(0.9), location: 0.38),
                                                    .init(color: line.opacity(0.28), location: 0.62), .init(color: line.opacity(0), location: 1)])
                    let disc = CGRect(x: tip.x - radius, y: tip.y - radius, width: radius * 2, height: radius * 2)
                    glow.fill(Path(ellipseIn: disc), with: .radialGradient(gradient, center: tip, startRadius: 0, endRadius: radius))
                }
            }
        }
        .opacity(frame.paper)
        .accessibilityHidden(true)
    }
}

/// „unten zählt „Orte“ von 1 bis 6“: the stops the light has reached, the number rolling on at each.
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
