import SwiftUI
import AlbumistCore

/// What the start page itself does for its stage (A204, E30-142): it begins under the clock, its bar is clear over the photo and has its title
/// again once the sheet reached it, and on the way into the film the tab bar and the gear go. Without a stage (the first analysis, an empty
/// library) the page is as every other, with its large title. In parts of their own, so the scrolling and the way into the film draw only what
/// changes, never the page with all its cards.
struct TravelStagePage: ViewModifier {
    let stage: TravelStageState
    let flight: TravelStageFlight
    var openSettings: () -> Void

    func body(content: Content) -> some View {
        content
            .modifier(TravelStageScroll(stage: stage, flight: flight))
            .modifier(TravelStageBars(stage: stage, flight: flight, openSettings: openSettings))
            .overlay(alignment: .bottom) { TravelStageLoadingNote(flight: flight) }
    }
}

/// The page from the screen's upper edge on, and how far it is scrolled.
private struct TravelStageScroll: ViewModifier {
    let stage: TravelStageState
    let flight: TravelStageFlight
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var position = ScrollPosition(edge: .top)

    /// The screen without its bars, and what the bars take of it.
    private struct Room: Equatable {
        var screen: CGSize
        var bar: Double
        var foot: Double
    }

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, way in
                if stage.isShown { stage.scrolled(way, largest: typeSize.isAccessibilitySize) }
            }
            .onScrollPhaseChange { _, phase in if phase != .idle { stage.settle() } }
            .ignoresSafeArea(.container, edges: stage.isShown ? .top : [])
            .onGeometryChange(for: Room.self) { proxy in
                let bars = proxy.safeAreaInsets
                return GeometryCycleWatch.noteTransform("TravelStageScroll.room", Room(
                    screen: CGSize(width: TravelStage.measured(proxy.size.width + bars.leading + bars.trailing),
                                   height: TravelStage.measured(proxy.size.height + bars.top + bars.bottom)),
                    bar: TravelStage.measured(bars.top), foot: TravelStage.measured(bars.bottom)))
            } action: { room in
                GeometryCycleWatch.note("TravelStageScroll.room", room)
                if stage.screen != room.screen { stage.screen = room.screen }
                if stage.bar != room.bar, room.bar > 0 { stage.bar = room.bar }
                // Without the tab bar the film is on its way: the page keeps its length.
                if stage.foot != room.foot, !flight.hidesBars { stage.foot = room.foot }
            }
            .onAppear {
                flight.toTop = { [stage] in
                    guard !stage.isAtTop else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { position.scrollTo(edge: .top) }
                    // Until it stands there, a second at most: the album is laid over the photo at its own place.
                    for _ in 0..<50 where !stage.isAtTop { try? await Task.sleep(for: .milliseconds(20)) }
                }
            }
    }
}

private struct TravelStageBars: ViewModifier {
    let stage: TravelStageState
    let flight: TravelStageFlight
    var openSettings: () -> Void

    func body(content: Content) -> some View {
        let isOnPhoto = stage.isShown && !stage.showsBar, isDark = stage.signs.isDark && !stage.isMoving
        content
            // From the tap on "Film abspielen" until the page lies there again nothing else on it answers.
            .allowsHitTesting(!flight.isBusy)
            .navigationBarTitleDisplayMode(stage.isShown ? .inline : .large)
            .toolbar {
                if stage.isShown {
                    ToolbarItem(placement: .principal) {
                        Text("Reisen")
                            .font(.headline)
                            .opacity(stage.showsBar ? 1 : 0)
                            .animation(.easeOut(duration: 0.25), value: stage.showsBar)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityHidden(!stage.showsBar)
                    }
                }
                if !flight.hidesBars {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { if !flight.isBusy { openSettings() } } label: { Image(systemName: "gearshape") }
                            .accessibilityLabel("Einstellungen")
                            .accessibilityIdentifier("overview.settings")
                    }
                }
            }
            .toolbarBackgroundVisibility(isOnPhoto ? .hidden : .automatic, for: .navigationBar)
            // The clock, the signs beside it and the gear: black on a light sky, else white.
            .toolbarColorScheme(isOnPhoto ? (isDark ? .light : .dark) : nil, for: .navigationBar)
            .scrollEdgeEffectHidden(isOnPhoto, for: .top)
            .toolbarVisibility(flight.hidesBars ? .hidden : .automatic, for: .tabBar)
    }
}

/// The rest of the page as a sheet over the stage's foot, with round corners, on the page's own ground. Without a stage, and where the words
/// stand under the photo (the accessibility sizes), it is the page as it always was.
struct TravelStageSheet: ViewModifier {
    let stage: TravelStageState
    let flight: TravelStageFlight
    var isOn: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let round = isOn ? TravelStage.overlap : 0, shape = UnevenRoundedRectangle(topLeadingRadius: round, topTrailingRadius: round, style: .continuous)
        let top = stage.height(largest: false) - TravelStage.overlap, isDark = scheme == .dark
        content
            // Down to the tab bar, so a page with little on it does not scroll; its ground goes on under the bar.
            .frame(maxWidth: .infinity, minHeight: isOn ? max(stage.screen.height - top - stage.foot, 0) : nil, alignment: .topLeading)
            .background {
                if isOn {
                    shape.fill(Theme.background)
                        // In dark mode the stage's photo shines onto the head of the sheet (E30-148): only its title photo, so the
                        // light rests while the photos move. It begins a little above the edge: the brightest is under the photo.
                        .overlay(alignment: .top) { PageLightView(image: stage.title?.shine, edge: .bottom).offset(y: -14) }
                        .clipShape(shape)
                        .animation(PhotoTintGround.arrival, value: stage.title?.id)
                        .padding(.bottom, -stage.foot)
                        .shadow(color: .black.opacity(isDark ? 0.53 : 0.2), radius: 15, y: -8)
                        .overlay {
                            // On a dark photo the dark sheet needs an edge: light falls on it.
                            if isDark {
                                shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7)
                                    .mask(alignment: .top) { Rectangle().frame(height: TravelStage.overlap) }
                            }
                        }
                }
            }
            .padding(.top, isOn ? -TravelStage.overlap : 0)
            .modifier(TravelStageSheetWay(flight: flight, distance: isOn ? max(stage.screen.height - top, 0) + TravelStage.overlap : 0))
    }
}

/// On the way into the film the sheet goes down until it is under the screen, and comes up again on the way back.
private struct TravelStageSheetWay: ViewModifier {
    let flight: TravelStageFlight
    var distance: Double

    func body(content: Content) -> some View { content.offset(y: flight.sheet * distance) }
}

/// Over the tab bar while the film needs longer than a moment: the tap was heard.
private struct TravelStageLoadingNote: View {
    let flight: TravelStageFlight

    var body: some View {
        ZStack {
            if flight.isLoading {
                Text("Der Film lädt noch …")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, Theme.Spacing.l)
                    .frame(minHeight: 44)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity)
                    .accessibilityIdentifier("startPage.hero.loading")
            }
        }
        .padding(.bottom, Theme.Spacing.l)
        .animation(.easeOut(duration: 0.2), value: flight.isLoading)
        .allowsHitTesting(false)
    }
}
