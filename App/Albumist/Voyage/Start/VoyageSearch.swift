#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The search behind the magnifier (A299): „Zeig mir“, and one writes on the thread. Until then the page is calm; below the thread come the trips that
/// were found, and all photos.
struct VoyageSearch: View {
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var title: CGFloat = 62
    @ScaledMetric(relativeTo: .title) private var letters: CGFloat = 42
    @State private var input = SearchInput(hasOwnField: true)
    @State private var height = 0.0
    @FocusState private var writes: Bool
    /// As the field itself tells it: SwiftUI heard nothing of it when something else than a finger put the cursor there.
    @State private var isEdited = false

    /// Between the thread and the first trip.
    private static let air = 26.0

    /// Tight under the finger, and as long as something is written on it.
    private var isTight: Bool { writes || isEdited || !input.text.isEmpty }
    private var isLow: Bool { height < 740 }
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
        .onGeometryChange(for: Double.self) { Double($0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom) } action: { height = max(height, $0) }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in isEdited = true }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { _ in isEdited = false }
        .onChange(of: input.text.isEmpty) { _, isEmpty in if isEmpty { input.ask = nil } }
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

    private var head: some View {
        let size = min(title * (isLow ? 0.87 : 1), 88)
        return VStack(alignment: .leading, spacing: 0) {
            if !(isShort && writes) {
                Text(verbatim: "Zeig mir")
                    .font(VoyageType.font(size))
                    .tracking(VoyageType.close * size)
                    .lineHeight(.exact(points: size))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, isLow ? 2 : 10)
                    .transition(.opacity)
            }
            field.padding(.top, isShort && writes ? 0 : isLow ? 16 : 25)
        }
        .foregroundStyle(VoyageLook.words)
        .padding(.horizontal, 36)
        .background(alignment: .bottom) {
            VoyageLineView(isTight: isTight, isCalm: reduceMotion)
                .frame(height: VoyageLineView.height)
                .offset(y: VoyageLineView.height - VoyageLineView.line)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .zIndex(1)
    }

    private var field: some View {
        let size = min(letters, 64), grey = VoyageLook.words.opacity(contrast == .increased ? 0.85 : 0.55)
        // With the thread tight there is only the cursor on it.
        let asked = isTight ? Color.clear : grey
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            TextField(text: $input.text, prompt: Text(verbatim: "einen Ort, ein Jahr …").foregroundStyle(asked)) {
                Text(verbatim: "Suchen")
            }
            .font(VoyageType.font(size))
            .minimumScaleFactor(0.6)
            .focused($writes)
            .submitLabel(.search)
            .onSubmit { if let ask = input.ask, ask.rest(after: input.text) != nil { input.text = ask.whole + " " } }
            .tint(VoyageLook.words)
            .background(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) { rest(size, grey) }
            .accessibilityAddTraits(.isSearchField)
            .accessibilityHint(Text(verbatim: input.ask.map { "Gesucht wird nach \($0.word)" } ?? ""))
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
        .contentShape(Rectangle())
        .onTapGesture { writes = true }
    }

    /// „m“ behind „Ro“ (`VoyageAsk`): the same line once more under the field's own, with only its end to be seen. Too long for the field: not at all.
    @ViewBuilder
    private func rest(_ size: Double, _ grey: Color) -> some View {
        if let rest = input.ask?.rest(after: input.text) {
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

/// The thread one writes on (`VoyageLine`). It is drawn anew only while it tightens or sinks.
struct VoyageLineView: UIViewRepresentable {
    var isTight: Bool
    var isCalm: Bool

    /// The view's height, and where the tight line lies in it.
    static let height = 120.0
    static let line = 14.0

    @MainActor
    final class Coordinator {
        fileprivate weak var view: SilkView?
        fileprivate var isTight = false
        fileprivate var size = CGSize.zero
        /// How far it hangs now, and how long it has been tight.
        private var share = 1.0
        private var seconds: Double?

        private var scene: SilkScene {
            guard size.width > 0 else { return SilkScene() }
            let line = VoyageLine(width: size.width, line: VoyageLineView.line)
            return SilkScene(picture: VoyagePicture(threads: [.init(way: line.way(hanging: share).shimmering(), light: line.light(seconds),
                                                                    shadow: SilkShadow(beside: SIMD2(1, 4), spread: 1.6, dark: 0.5))]))
        }

        fileprivate func stands() {
            (share, seconds) = isTight ? (0, VoyageLine.tightAfter) : (1, nil)
            view?.show(scene)
        }

        /// The finger came or went.
        fileprivate func goes(tight: Bool, calm: Bool) {
            guard tight != isTight else { return }
            isTight = tight
            guard let view, !calm else { return stands() }
            view.move { [weak self] now in
                guard let self else { return false }
                (share, seconds) = tight ? (VoyageLine.tightening(now), now) : (VoyageLine.loosening(now), nil)
                return now < (tight ? VoyageLine.tightAfter : VoyageLine.looseAfter)
            } scene: { [weak self] in self?.scene ?? SilkScene() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SilkRoom {
        let room = SilkRoom(), thread = context.coordinator
        thread.isTight = isTight
        room.fills { [weak room] view, _ in
            thread.view = view
            room?.laysOut = { size in
                thread.size = size
                thread.stands()
            }
        }
        return room
    }

    func updateUIView(_ room: SilkRoom, context: Context) { context.coordinator.goes(tight: isTight, calm: isCalm) }
}
#endif
