#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// The first opening (A299, parts I to V of the draft): „In deinen Fotos liegt ein Faden.“ Out of the dark come the person's own photos, a place is
/// found again years later, and the newest trip's photo grows until it is the start page. It lies over the start page and goes away with a tap.
struct VoyageBeginning: View {
    /// What a photo's words are made of.
    struct Words: Equatable {
        var place: String
        var when: String
    }

    var story: VoyageStory
    var screen: VoyageScreen
    /// Of the trips, the oldest first.
    var words: (Int) -> Words
    var onSkip: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .largeTitle) private var large: CGFloat = 44
    @ScaledMetric(relativeTo: .title2) private var small: CGFloat = 22

    private static let space = "voyage.beginning"

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            if story.phase == .words { sentences } else if let score = story.score { photos(score) }
            VoyageStoryThread(story: story).allowsHitTesting(false).accessibilityHidden(true)
            if story.phase == .words { fullStop }
            if story.phase != .words, let score = story.score { captions(score) }
            skip
        }
        .frame(width: screen.size.width, height: screen.size.height)
        .coordinateSpace(.named(Self.space))
        .contentShape(Rectangle())
        .environment(\.colorScheme, .dark)
        .onAppear { story.begins() }
        .onDisappear { story.ends() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voyage.beginning")
        .accessibilityAction(.escape, onSkip)
    }

    // MARK: Part I: in the dark

    private var sentences: some View {
        let first = VoyageGlobe.smooth(story.time, 1.4, 2.6), second = VoyageGlobe.smooth(story.time, 4.4, 5.6)
        return VStack(alignment: .leading, spacing: 26) {
            Text(verbatim: "In deinen Fotos liegt ein Faden")
                .font(.system(size: min(large, 68), weight: .regular, design: .serif))
                .minimumScaleFactor(0.6)
                .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                    GeometryReader { proxy in
                        // Its full stop is the thread's tip.
                        let end = layouts.last.flatMap { found -> SIMD2<Double>? in
                            guard let line = found.layout.last?.typographicBounds else { return nil }
                            let corner = proxy.frame(in: .named(Self.space)).origin, from = proxy[found.origin]
                            return SIMD2(corner.x + from.x + line.rect.maxX + 5, corner.y + from.y + line.origin.y - 2.6)
                        }
                        Color.clear.onChange(of: end, initial: true) { _, now in story.stop = now }
                    }
                }
                .accessibilityLabel(Text(verbatim: "In deinen Fotos liegt ein Faden."))
                .accessibilityAddTraits(.isHeader)
                .opacity(first)
            Text(verbatim: "Albumist entdeckt die Reisen in deinen Fotos und verbindet sie miteinander.")
                .font(.system(size: min(small, 40), weight: .regular, design: .serif))
                .foregroundStyle(VoyageLook.words.opacity(contrast == .increased ? 1 : 0.8))
                .opacity(second)
        }
        .foregroundStyle(VoyageLook.words)
        // Room for the thread at the right.
        .padding(.leading, 32)
        .padding(.trailing, screen.size.width * 0.12)
        .padding(.top, screen.size.height * (typeSize.isAccessibilitySize ? 0.16 : 0.28))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var fullStop: some View {
        if let stop = story.stop {
            Circle()
                .fill(Color(.sRGB, red: 214 / 255, green: 40 / 255, blue: 66 / 255))
                .frame(width: 6, height: 6)
                .position(x: stop.x, y: stop.y)
                .opacity(VoyageGlobe.smooth(story.time, 3.7, 4.0))
                .accessibilityHidden(true)
        }
    }

    // MARK: Parts II to V: the photos

    private func photos(_ score: VoyageTaleScore) -> some View {
        let time = story.time, number = score.scene(at: time), grown = story.isCalm ? 0 : score.grown(at: time)
        return ZStack(alignment: .topLeading) {
            if number > 0, score.isThere(number, at: time) < 1 { scene(number - 1, score, grown: 0) }
            scene(number, score, grown: grown).opacity(score.isThere(number, at: time))
            edges(grown: grown)
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func scene(_ number: Int, _ score: VoyageTaleScore, grown: Double) -> some View {
        let scene = score.scenes[number], stage = story.stage
        // It comes a little nearer all the time, so nothing stands like a slide.
        let near = story.isCalm || scene.kind == .arrival ? 1 : 1.05 - 0.05 * min(max((story.time - scene.from) / 6, 0), 1)
        ZStack(alignment: .topLeading) {
            if let photo = story.pictures[scene.photo.id] {
                if scene.kind == .arrival, let page = story.page {
                    // The stage's cut in points of the page, and with it wherever the page is now.
                    let on = page.growth, now = on.grown(grown), left = -on.left / on.scale, top = (stage.top - on.top) / on.scale
                    picture(photo.picture, CGRect(x: now.left + left * now.scale, y: now.top + top * now.scale,
                                                  width: stage.width / on.scale * now.scale, height: stage.photo / on.scale * now.scale))
                    picture(page.photo.picture, CGRect(x: now.left, y: now.top, width: stage.width * now.scale,
                                                       height: stage.height * page.photo.height * now.scale))
                        .opacity(VoyageGlobe.smooth(grown, 0.02, 0.4))
                } else {
                    picture(photo.picture, CGRect(x: 0, y: stage.top, width: stage.width, height: stage.photo)).scaleEffect(near)
                }
            }
            if case .again(let old, _) = scene.kind, let photo = story.pictures[old.id], story.blend > 0 {
                picture(photo.picture, CGRect(x: 0, y: stage.top, width: stage.width, height: stage.photo)).scaleEffect(near).opacity(story.blend)
            }
        }
    }

    private func picture(_ picture: CGImage, _ place: CGRect) -> some View {
        Image(decorative: picture, scale: 1)
            .resizable()
            .accessibilityIgnoresInvertColors()
            .frame(width: place.width, height: place.height)
            .position(x: place.midX, y: place.midY)
    }

    /// The photos melt into the dark above and below; the newest one's dark goes away as it grows.
    private func edges(grown: Double) -> some View {
        let stage = story.stage, height = Double(screen.size.height), comes = stage.photo * VoyageStage.comesOut
        let foot = stage.top + stage.photo, page = height * (story.page?.photo.height ?? 1)
        let top = stage.top * (1 - grown) - comes * grown, end = foot + (page * 1.02 - foot) * grown
        let begins = end - stage.photo * (1 - VoyageStage.melts) * (1 - grown * 0.4)
        func dark(_ y: Double) -> Double { max(1 - VoyageGlobe.smooth(y, top, top + comes), VoyageGlobe.smooth(y, begins, end)) }
        let steps = (0...8).map { Double($0) / 8 }, places = steps.map { top + comes * $0 } + steps.map { begins + (end - begins) * $0 }
        return LinearGradient(stops: ([0, height] + places.filter { $0 > 0 && $0 < height }).sorted().map {
            .init(color: .black.opacity(dark($0)), location: $0 / max(height, 1))
        }, startPoint: .top, endPoint: .bottom)
    }

    // MARK: The words under the photos

    private func captions(_ score: VoyageTaleScore) -> some View {
        let number = score.scene(at: story.time), top = story.stage.top + story.stage.photo + 18
        return ZStack(alignment: .top) {
            ForEach([number - 1, number].filter(score.scenes.indices.contains), id: \.self) { index in
                // The newest one's name goes before the photo grows over its place: the start page has its own.
                let gone = index == score.scenes.count - 1 ? VoyageGlobe.smooth(score.grown(at: story.time), 0, 0.3) : 0
                let seen = score.words(of: index, at: story.time) * (1 - gone)
                if seen > 0 { caption(score.scenes[index]).opacity(seen) }
            }
        }
        .frame(width: screen.size.width)
        .padding(.top, top)
        .foregroundStyle(VoyageLook.words)
    }

    @ViewBuilder
    private func caption(_ scene: VoyageTaleScore.Scene) -> some View {
        let words = words(scene.photo.trip)
        switch scene.kind {
        case .quick: Text(verbatim: year(scene.photo)).font(serif(1.25)).monospacedDigit().padding(.top, 14)
        case .calm: name(words.place, year(scene.photo))
        case .arrival: name(words.place, words.when)
        case .again(let old, let isSame): again(old, scene.photo, isSame: isSame)
        }
    }

    private func name(_ place: String, _ when: String) -> some View {
        VStack(spacing: 4) {
            Text(verbatim: place).font(serif(1)).lineLimit(2).minimumScaleFactor(0.5).multilineTextAlignment(.center)
            Text(verbatim: when).font(serif(0.8)).opacity(contrast == .increased ? 1 : 0.62)
        }
        // Clear of the thread beside it.
        .padding(.horizontal, screen.size.width * 0.13)
        .accessibilityElement(children: .combine)
    }

    /// The place, and under it the two years on the thread: a tap or a finger goes from one to the other.
    private func again(_ old: VoyageTale.Photo, _ new: VoyageTale.Photo, isSame: Bool) -> some View {
        let shown = story.blend > 0.5 ? old : new
        return VStack(spacing: 16) {
            Text(verbatim: words(shown.trip).place).font(serif(1)).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 24)
            ZStack {
                time(old, isSame: isSame, isOlder: true).position(x: screen.size.width * 0.28, y: 32)
                time(new, isSame: isSame, isOlder: false).position(x: screen.size.width * 0.72, y: 32)
            }
            .frame(width: screen.size.width, height: 64)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6).onChanged { story.touches($0.location.x) }.onEnded { _ in story.letsGo() })
            .onGeometryChange(for: Double.self) { $0.frame(in: .named(Self.space)).midY } action: { line in
                let half = isSame ? screen.size.width * 0.1 : screen.size.width * 0.17
                story.years = (line, [0.28, 0.72].map { screen.size.width * $0 - half...screen.size.width * $0 + half })
            }
        }
    }

    private func time(_ photo: VoyageTale.Photo, isSame: Bool, isOlder: Bool) -> some View {
        let share = isOlder ? story.blend : 1 - story.blend, text = isSame ? year(photo) : "\(Self.month(photo.month)) \(year(photo))"
        return Button { story.chooses(older: isOlder) } label: {
            Text(verbatim: text)
                .font(serif(isSame ? 0.8 : 0.5))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .opacity((contrast == .increased ? 0.7 : 0.45) + (contrast == .increased ? 0.3 : 0.55) * share)
                .frame(width: screen.size.width * (isSame ? 0.2 : 0.33), height: 60)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "Foto von \(isSame ? year(photo) : text)"))
        .accessibilityAddTraits(share > 0.5 ? .isSelected : [])
        .accessibilityIdentifier(isOlder ? "voyage.beginning.older" : "voyage.beginning.newer")
    }

    private func serif(_ share: Double) -> Font {
        let low = screen.size.height < 740 ? 0.86 : 1.0
        return .system(size: min(large, 60) * share * low * 0.86, weight: .regular, design: .serif)
    }

    private func year(_ photo: VoyageTale.Photo) -> String { String(photo.year) }

    private static func month(_ number: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "de_DE")
        return calendar.shortStandaloneMonthSymbols.indices.contains(number - 1) ? calendar.standaloneMonthSymbols[number - 1] : ""
    }

    // MARK: Away

    private var skip: some View {
        Button(action: onSkip) {
            Text(verbatim: "Überspringen")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(VoyageLook.words)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .glassEffect(.regular.tint(.black.opacity(contrast == .increased ? 0.6 : 0.28)).interactive(), in: .capsule)
        .padding(.trailing, 16)
        .padding(.top, story.stage.top + 2)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityIdentifier("voyage.beginning.skip")
    }
}

/// The thread's layer of the first opening.
private struct VoyageStoryThread: UIViewRepresentable {
    let story: VoyageStory

    func makeUIView(context: Context) -> SilkRoom {
        let room = SilkRoom()
        room.fills { [story] view, machine in story.stands(on: view, machine) }
        return room
    }

    func updateUIView(_ room: SilkRoom, context: Context) {}
}
#endif
