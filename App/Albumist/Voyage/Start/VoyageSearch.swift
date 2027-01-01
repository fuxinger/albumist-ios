#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The search behind the magnifier (A299): „Zeig mir“, and one writes on the thread. Below it are today's starting points and hits.
struct VoyageSearch: View {
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var title: CGFloat = 62
    @ScaledMetric(relativeTo: .title) private var letters: CGFloat = 42
    @State private var input = SearchInput(hasOwnField: true)
    @State private var height = 0.0
    @FocusState private var writes: Bool

    /// Tight under the finger, and as long as something is written on it.
    private var isTight: Bool { writes || !input.text.isEmpty }
    private var isLow: Bool { height < 740 }
    /// Little room beside the keyboard: then only the line one writes on stands above the hits.
    private var isShort: Bool { isLow || typeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            head
            SearchView(input: input)
                .scrollDismissesKeyboard(.immediately)
                // The loose thread hangs down into the page.
                .padding(.top, isTight ? 10 : VoyageLine.depth + 24)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: isTight)
        // The page's own ground, not one behind its content: that ended above the keyboard and left a white strip.
        .containerBackground(for: .navigation) { ground }
        .environment(\.colorScheme, .dark)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onGeometryChange(for: Double.self) { Double($0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom) } action: { height = max(height, $0) }
        // A route took the person elsewhere (`SearchInput.leftInCode`), or another page lies on this one.
        .onChange(of: input.keyboardAway) { writes = false }
        .onDisappear { writes = false }
    }

    /// The photo the person came from, far away in the dark.
    private var ground: some View {
        Color.black
            .overlay {
                if let photo = backdrop?.photo {
                    Image(decorative: photo, scale: 1).resizable().interpolation(.high).scaledToFill().blur(radius: 22, opaque: true)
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
                    .padding(.top, isLow ? 4 : 18)
                    .transition(.opacity)
            }
            field.padding(.top, isShort && writes ? 0 : 12)
        }
        .foregroundStyle(VoyageLook.words)
        .padding(.horizontal, 36)
        .padding(.bottom, 4)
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
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            TextField(text: $input.text, prompt: Text(verbatim: "einen Ort, ein Jahr …").foregroundStyle(grey)) {
                Text(verbatim: "Suchen")
            }
            .font(VoyageType.font(size))
            .minimumScaleFactor(0.6)
            .focused($writes)
            .submitLabel(.search)
            .tint(VoyageLook.words)
            .accessibilityAddTraits(.isSearchField)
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
