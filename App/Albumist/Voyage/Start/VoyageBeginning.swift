#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// The first opening (A299, parts I to V of the draft): „In deinen Fotos liegt ein Faden.“ The words, and what a finger can do; the photos and the
/// silk are drawn on the two layers of the start page (`VoyageStory`). It goes away with a tap on „Überspringen“.
struct VoyageBeginning: View {
    var story: VoyageStory
    var screen: VoyageScreen
    /// Of the trips, the oldest first.
    var words: (Int) -> VoyageCaption.Words
    var onSkip: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    /// The person's text size, 1 is the usual one.
    @ScaledMetric(relativeTo: .largeTitle) private var large: CGFloat = 1

    private static let space = "voyage.beginning"

    private var caption: VoyageCaption { VoyageCaption(stage: story.stage, large: large) }
    /// Increase Contrast: no grey words.
    private var quiet: Double { contrast == .increased ? 0.9 : 0.58 }

    var body: some View {
        ZStack(alignment: .top) {
            if story.phase == .words || story.time < 1 { sentences }
            if let score = story.score { captions(score) }
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .top)
        .foregroundStyle(VoyageLook.words)
        .opacity(story.words)
        .coordinateSpace(.named(Self.space))
        .contentShape(Rectangle())
        .environment(\.colorScheme, .dark)
        // The thread has a photo: one feels it, softly, as on the start page.
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: caught) { $1 > $0 }
        .onAppear { story.begins() }
        .onDisappear { story.breaks() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voyage.beginning")
        .accessibilityAction(.escape, onSkip)
    }

    private var caught: Int { story.isCalm ? 0 : story.score?.caught(by: story.time) ?? 0 }

    // MARK: Part I: in the dark

    private var sentences: some View {
        let share = screen.size.width / 402, high = screen.size.height / 874, time = story.score == nil ? story.time : VoyageFilm.words
        let size = 58 * share * min(max(large, 0.9), 1.2), gone = story.score == nil ? 0 : VoyageGlobe.smooth(story.time, 0, 0.7)
        return VStack(spacing: 0) {
            VoyageSentence(text: "In deinen Fotos liegt ein Faden", size: size, space: Self.space) { story.stop = $0 }
                .padding(.horizontal, 18 * share)
                .opacity(VoyageGlobe.smooth(time, 5.6, 6.9))
            Spacer(minLength: 20).frame(maxHeight: typeSize.isAccessibilitySize ? 40 : 116 * high)
            second(size: 27 * share * min(max(large, 0.9), 1.4))
                // The silk swings around it.
                .onGeometryChange(for: ClosedRange<Double>.self) { proxy in
                    let place = proxy.frame(in: .named(Self.space))
                    return place.minY...max(place.maxY, place.minY)
                } action: { story.second = $0 }
                .padding(.horizontal, 40 * share)
                .opacity(VoyageGlobe.smooth(time, 7.2, 8.2))
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .padding(.top, (typeSize.isAccessibilitySize ? 130 : 184) * high)
        .padding(.bottom, screen.foot + 12)
        .opacity(1 - gone)
    }

    private func second(size: Double) -> some View {
        Text(verbatim: "Albumist entdeckt die Reisen in deinen Fotos und verbindet sie miteinander.")
            .font(VoyageType.font(size))
            .lineHeight(.exact(points: size * 1.26))
            .foregroundStyle(VoyageLook.words.opacity(contrast == .increased ? 1 : 0.8))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Parts II to V: the words under the photos

    private func captions(_ score: VoyageTaleScore) -> some View {
        let number = score.scene(at: story.time)
        return ZStack(alignment: .top) {
            ForEach([number - 1, number].filter(score.scenes.indices.contains), id: \.self) { index in
                let seen = score.words(of: index, at: story.time)
                if seen > 0 { caption(score.scenes[index]).opacity(seen) }
            }
        }
    }

    @ViewBuilder
    private func caption(_ scene: VoyageTaleScore.Scene) -> some View {
        let words = words(scene.photo.trip), caption = caption
        switch scene.kind {
        case .quick: line(String(scene.photo.year), caption.quick.size, at: caption.quick.line)
        case .calm: two(words.place, String(scene.photo.year))
        case .arrival: two(words.place, words.when)
        case .again(let old, _): again(old, scene.photo, stands: scene.stands)
        }
    }

    private func two(_ place: String, _ when: String) -> some View {
        let caption = caption
        return ZStack(alignment: .top) {
            line(place, caption.size(of: place), at: caption.name)
            line(when, caption.size(of: when), at: caption.under).opacity(quiet)
        }
        .accessibilityElement(children: .combine)
    }

    /// Its letters stand on a line so far down.
    private func line(_ text: String, _ size: Double, at foot: Double) -> some View {
        Text(verbatim: text)
            .font(VoyageType.font(size))
            .tracking(VoyageType.close * size)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .alignmentGuide(.bottom) { $0[.lastTextBaseline] }
            .frame(width: screen.size.width, height: foot, alignment: .bottom)
    }

    /// The place, and under it the two years on the thread: a tap or a finger goes from one to the other.
    private func again(_ old: VoyageTale.Photo, _ new: VoyageTale.Photo, stands: Double) -> some View {
        let caption = caption, marks = caption.marks(old, new), since = story.time - stands, places = caption.places, middle = screen.size.width / 2
        let place = words(new.trip).place, other = words(old.trip).place, share = place == other ? 0 : story.blend
        // The newer one stood under the name like every year; it goes to its place as the thread becomes the line.
        let parts = story.isCalm ? 1 : VoyageTaleScore.softer(since, 1.4, 2.6), older = story.isCalm ? 1 : VoyageGlobe.smooth(since, 1.9, 2.7)
        let small = caption.small / max(marks.size, 1), dim = contrast == .increased ? 0.7 : 0.42, under = caption.under - 0.3185 * caption.small
        return ZStack(alignment: .top) {
            line(place, caption.size(of: place), at: caption.name).opacity(1 - share)
            if share > 0 { line(other, caption.size(of: other), at: caption.name).opacity(share) }
            mark(marks.old, marks.size, isOlder: true)
                .opacity((dim + (1 - dim) * story.blend) * older)
                .position(x: places.x, y: caption.line)
            mark(marks.new, marks.size, isOlder: false)
                .opacity(quiet + (dim + (1 - dim) * (1 - story.blend) - quiet) * parts)
                .scaleEffect(small + (1 - small) * parts)
                .position(x: middle + (places.y - middle) * parts, y: under + (caption.line - under) * parts)
        }
        .frame(width: screen.size.width, height: caption.line + 40)
        .contentShape(Rectangle().size(width: screen.size.width, height: 88).offset(y: caption.line - 44))
        .gesture(DragGesture(minimumDistance: 6).onChanged { story.touches($0.location.x) }.onEnded { _ in story.letsGo() })
    }

    private func mark(_ text: String, _ size: Double, isOlder: Bool) -> some View {
        Button { story.chooses(older: isOlder) } label: {
            Text(verbatim: text)
                .font(VoyageType.font(size))
                .tracking(VoyageType.close * size)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 88, minHeight: 64)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "Foto von \(text)"))
        .accessibilityAddTraits((story.blend > 0.5) == isOlder ? .isSelected : [])
        .accessibilityIdentifier(isOlder ? "voyage.beginning.older" : "voyage.beginning.newer")
    }
}

/// „Überspringen“: quiet words without a button's glass, once the thread is there. The film belongs to the thread.
struct VoyageAway: View {
    var isThere: Bool
    var action: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            Text(verbatim: "Überspringen")
                .font(.subheadline)
                .foregroundStyle(VoyageLook.words.opacity(contrast == .increased ? 0.95 : 0.62))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isThere ? 1 : 0)
        .animation(.easeIn(duration: 1), value: isThere)
        .accessibilityIdentifier("voyage.beginning.skip")
    }
}
#endif
