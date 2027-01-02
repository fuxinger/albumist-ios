#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The search behind the magnifier (A299): „Zeig mir“, and one writes the rest of the sentence on the thread. Until then the page is calm; below the
/// thread come the trips that were found, and all photos.
struct VoyageSearch: View {
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 56
    @State private var input = SearchInput(hasOwnField: true)
    @State private var screen = CGSize.zero
    /// Which of `asks` stands there.
    @State private var asked = 0
    @FocusState private var writes: Bool
    /// As the field itself tells it: SwiftUI heard nothing of it when something else than a finger put the cursor there.
    @State private var isEdited = false

    /// Between the thread and the first trip, and beside the words.
    private static let air = 26.0, margin = 36.0
    /// What one may ask for, one after the other, while nobody writes.
    private static let asks = ["einen Ort", "ein Jahr", "das Meer"]

    /// Tight under the finger, and as long as something is written on it.
    private var isTight: Bool { writes || isEdited || !input.text.isEmpty }
    private var isLow: Bool { screen.height < 740 }
    /// Little room beside the keyboard: then only the line one writes on stands above the hits.
    private var isShort: Bool { isLow || typeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            head
            SearchView(input: input)
                .scrollDismissesKeyboard(.immediately)
                .contentMargins(.top, Self.air, for: .scrollContent)
                // What is scrolled up is gone before it comes to the thread.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.air)
                        Color.black
                    }
                    .ignoresSafeArea()
                }
                .padding(.top, 4)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: isTight)
        // The page's own ground, not one behind its content: that ended above the keyboard and left a white strip.
        .containerBackground(for: .navigation) { ground }
        .environment(\.colorScheme, .dark)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            close
            // „Zeig mir“ is the page's title: none in the bar.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
        }
        .accessibilityAction(.escape) { dismiss() }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        // All of the screen's height: what the bar and the keyboard take is no other screen.
        .onGeometryChange(for: CGSize.self) {
            CGSize(width: $0.size.width, height: $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom)
        } action: {
            screen = CGSize(width: $0.width, height: max(screen.height, $0.height))
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in isEdited = true }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { _ in isEdited = false }
        .onChange(of: input.text.isEmpty) { _, isEmpty in if isEmpty { input.voyage = VoyageAnswer() } }
        .task(id: isTight) { await asksOn() }
        // A route took the person elsewhere (`SearchInput.leftInCode`), or another page lies on this one.
        .onChange(of: input.keyboardAway) { writes = false }
        .onDisappear { writes = false }
    }

    /// Where the magnifier was, it closes again. Pulled down or to the side the page goes as well (the system's zoom).
    private var close: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            VoyageRound { dismiss() } sign: { Image(systemName: "xmark").font(.system(size: 17)).imageScale(.medium) }
                .accessibilityLabel(Text(verbatim: "Suche schließen"))
                .accessibilityShowsLargeContentViewer { Label { Text(verbatim: "Suche schließen") } icon: { Image(systemName: "xmark") } }
                .accessibilityIdentifier("voyage.search.close")
        }
        .sharedBackgroundVisibility(.hidden)
    }

    /// The photo the person came from, far away in the dark; its colours glow a little, or the dark would look grey.
    private var ground: some View {
        Color.black
            .overlay {
                if let photo = backdrop?.photo {
                    Image(decorative: photo, scale: 1).resizable().interpolation(.high).scaledToFill().blur(radius: 22, opaque: true)
                        .saturation(1.6)
                        .accessibilityIgnoresInvertColors()
                        .overlay { Color.black.opacity(0.74) }
                }
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    /// „Zeig mir“ and what follows are one sentence, so its letters have one size (Fuchs, 2 January 2027: „Größe stimmt nicht“).
    private var most: Double { min(letters, 88) * (isLow ? 0.87 : 1) }

    /// The size at which the longer line fits, down to half of it; what is longer still runs on in the field.
    private var size: Double {
        let typed = input.text, whole = typed.isEmpty ? Self.asks[0] : typed + (input.voyage.ask?.rest(after: typed) ?? "")
        let room = screen.width - 2 * Self.margin - (typed.isEmpty ? 0 : 56)
        guard room > 0 else { return most }
        return most * min(max(room / max(VoyageType.width(of: whole, size: most), 1), 0.5), 1)
    }

    private var head: some View {
        let most = most, size = size, isAlone = isShort && writes, foot = 0.4 * most
        return VoyageTwoLines(height: (isAlone ? 0.9 : 0.9 + 1.04) * most + foot, leap: 1.04 * size, foot: foot) {
            if !isAlone {
                Text(verbatim: "Zeig mir")
                    .font(VoyageType.font(size))
                    .accessibilityAddTraits(.isHeader)
                    .transition(.opacity)
            }
            field(size)
        }
        .foregroundStyle(VoyageLook.words)
        .padding(.horizontal, Self.margin)
        .padding(.top, isLow ? 0 : 8)
        .background(alignment: .bottom) {
            VoyageLineView(isTight: isTight, finds: input.voyage.mark, isCalm: reduceMotion)
                .frame(height: VoyageLineView.height)
                .offset(y: VoyageLineView.height - VoyageLineView.line)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture { writes = true }
        .zIndex(1)
    }

    private func field(_ size: Double) -> some View {
        let grey = VoyageLook.words.opacity(contrast == .increased ? 0.85 : 0.55)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            // The prompt is only heard: `asks` stands there.
            TextField(text: $input.text, prompt: Text(verbatim: "einen Ort, ein Jahr …").foregroundStyle(Color.clear)) {
                Text(verbatim: "Suchen")
            }
            .font(VoyageType.font(size))
            .focused($writes)
            .submitLabel(.search)
            .onSubmit { if let ask = input.voyage.ask, ask.rest(after: input.text) != nil { input.text = ask.whole + " " } }
            .tint(VoyageLook.words)
            .background(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                rest(size, grey)
                // With the thread tight there is only the cursor on it.
                if !isTight { asks(size, grey) }
            }
            .accessibilityAddTraits(.isSearchField)
            .accessibilityHint(Text(verbatim: input.voyage.ask.map { "Gesucht wird nach \($0.word)" } ?? ""))
            .accessibilityIdentifier("voyage.search.field")
            if !input.text.isEmpty {
                Button { input.text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(VoyageLook.words.opacity(0.7))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "Text löschen"))
                .accessibilityIdentifier("voyage.search.clear")
            }
        }
        .frame(minHeight: 52)
    }

    private func asks(_ size: Double, _ grey: Color) -> some View {
        Text(verbatim: Self.asks[asked % Self.asks.count])
            .font(VoyageType.font(size))
            .foregroundStyle(grey)
            .fixedSize()
            .id(asked)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.9).delay(0.5)), removal: .opacity.animation(.easeIn(duration: 0.6))))
            .accessibilityHidden(true)
    }

    /// One goes and the next one comes, a few times, as long as nobody writes.
    private func asksOn() async {
        guard !isTight else { return }
        for _ in 0..<2 * Self.asks.count {
            try? await Task.sleep(for: .seconds(3.8))
            guard !Task.isCancelled, VoyageStrip.mayBreathe else { return }
            withAnimation { asked += 1 }
        }
    }

    /// „m“ behind „Ro“ (`VoyageAsk`): the same line once more under the field's own, with only its end to be seen. Too long for the field: not at all.
    @ViewBuilder
    private func rest(_ size: Double, _ grey: Color) -> some View {
        if let rest = input.voyage.ask?.rest(after: input.text) {
            ViewThatFits(in: .horizontal) {
                Text(Self.line(input.text, rest, grey)).font(VoyageType.font(size)).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            .accessibilityHidden(true)
        }
    }

    private static func line(_ typed: String, _ rest: String, _ grey: Color) -> AttributedString {
        var one = AttributedString(typed), other = AttributedString(rest)
        one.foregroundColor = Color.clear
        other.foregroundColor = grey
        return one + other
    }
}

/// Two lines as one sentence: from the letters of one to those of the next it is `leap`, and the lower ones stand `foot` above the end, whatever room
/// a field takes for itself.
private struct VoyageTwoLines: Layout {
    var height: Double
    var leap: Double
    var foot: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? subviews.map { $0.sizeThatFits(proposal).width }.max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let room = ProposedViewSize(width: bounds.width, height: nil)
        for (number, view) in subviews.reversed().enumerated() {
            let letters = view.dimensions(in: room)[VerticalAlignment.firstTextBaseline]
            view.place(at: CGPoint(x: bounds.minX, y: bounds.maxY - foot - leap * Double(number) - letters), proposal: room)
        }
    }
}

/// The thread one writes on (`VoyageLine`). It is drawn anew only while it tightens or sinks, or while a light runs along it.
struct VoyageLineView: UIViewRepresentable {
    var isTight: Bool
    /// Which photos were found (`SearchInput.finds`); nil: none.
    var finds: Int?
    var isCalm: Bool

    /// The view's height, and where the tight line lies in it.
    static let height = 120.0
    static let line = 14.0

    @MainActor
    final class Coordinator {
        fileprivate weak var view: SilkView?
        fileprivate var size = CGSize.zero
        fileprivate var isTight = false
        fileprivate var isCalm = false
        private var finds: Int?
        /// How far it hangs now, and how long it has been tight.
        private var share = 1.0
        private var seconds: Double?
        /// How long a light has been running along it: because something was found, or because it hangs there and nobody writes.
        private var found: Double?
        private var rests: Double?
        private var pause: Task<Void, Never>?
        private var breaths = 0

        private var scene: SilkScene {
            guard size.width > 0 else { return SilkScene() }
            let line = VoyageLine(width: size.width, line: VoyageLineView.line), runs = view?.isMoving == true
            return SilkScene(picture: VoyagePicture(threads: [.init(way: line.way(hanging: share).shimmering(), light: line.light(seconds),
                                                                    shadow: SilkShadow(beside: SIMD2(1, 4), spread: 1.6, dark: 0.5),
                                                                    glow: VoyageLine.glow(tight: seconds, found: runs ? found : nil,
                                                                                          rests: runs ? rests : nil))]))
        }

        fileprivate func stands() {
            (share, seconds) = isTight ? (0, VoyageLine.tightAfter) : (1, nil)
            view?.show(scene)
            waits()
        }

        /// The finger came or went, or something else was found.
        fileprivate func goes(tight: Bool, finds now: Int?, calm: Bool) {
            let isNew = now != nil && now != finds
            (finds, isCalm) = (now, calm)
            if tight != isTight {
                (isTight, breaths) = (tight, 0)
                moves(for: tight ? VoyageLine.tightAfter : VoyageLine.looseAfter) {
                    ($0.share, $0.seconds) = tight ? (VoyageLine.tightening($1), $1) : (VoyageLine.loosening($1), nil)
                }
            } else if isNew, tight, view?.isMoving == false {
                moves(for: VoyageLine.finds) { $0.found = $1 }
            }
        }

        /// Something on it moves for so long; then it rests.
        private func moves(for long: Double, _ step: @escaping @MainActor (Coordinator, Double) -> Void) {
            pause?.cancel()
            (found, rests) = (nil, nil)
            guard let view, !isCalm else { return stands() }
            view.move { [weak self] now in
                guard let self else { return false }
                step(self, now)
                if now >= long { waits() }
                return now < long
            } scene: { [weak self] in self?.scene ?? SilkScene() }
        }

        /// Loose, and nobody writes: now and then a light runs along it, a few times, as on the start page.
        private func waits() {
            pause?.cancel()
            guard !isTight, !isCalm, breaths < VoyageBreath.most else { return }
            pause = Task { [weak self, wait = breaths == 0 ? VoyageBreath.waits : VoyageBreath.pause] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, VoyageStrip.mayBreathe, let self, view?.window != nil else { return }
                breaths += 1
                moves(for: VoyageBreath.runs) { $0.rests = $1 }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SilkRoom {
        let room = SilkRoom(), thread = context.coordinator
        (thread.isTight, thread.isCalm) = (isTight, isCalm)
        room.fills { [weak room] view, _ in
            thread.view = view
            room?.laysOut = { size in
                thread.size = size
                thread.stands()
            }
        }
        return room
    }

    func updateUIView(_ room: SilkRoom, context: Context) { context.coordinator.goes(tight: isTight, finds: finds, calm: isCalm) }
}
#endif
