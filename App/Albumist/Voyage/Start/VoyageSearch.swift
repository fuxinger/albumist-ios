#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The search behind the magnifier (A299): „Zeig mir“, and one writes on the thread. Below it are today's starting points and hits.
struct VoyageSearch: View {
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var title: CGFloat = 56
    @ScaledMetric(relativeTo: .title) private var letters: CGFloat = 36
    @State private var input = SearchInput(hasOwnField: true)
    @State private var height = 0.0
    @FocusState private var writes: Bool

    /// Tight under the finger, and as long as something is written on it.
    private var isTight: Bool { writes || !input.text.isEmpty }
    /// Little room beside the keyboard: then only the line one writes on stands above the hits.
    private var isShort: Bool { height < 740 || typeSize.isAccessibilitySize }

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

    private var ground: some View {
        Color.black
            .overlay {
                if let photo = backdrop?.photo {
                    Image(decorative: photo, scale: 1).resizable().interpolation(.high).scaledToFill().blur(radius: 22, opaque: true)
                        .accessibilityIgnoresInvertColors()
                        .overlay { Color.black.opacity(0.66) }
                }
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !(isShort && writes) {
                Text(verbatim: "Zeig mir")
                    .font(.system(size: min(title, 80), weight: .regular, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                    .transition(.opacity)
            }
            field
        }
        .foregroundStyle(VoyageLook.words)
        .padding(.horizontal, 28)
        .padding(.top, 4)
        .padding(.bottom, 6)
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            TextField(text: $input.text, prompt: Text(verbatim: "einen Ort, ein Jahr …").foregroundStyle(VoyageLook.words.opacity(0.62))) {
                Text(verbatim: "Suchen")
            }
            .font(.system(size: min(letters, 60), weight: .regular, design: .serif))
            .minimumScaleFactor(0.6)
            .focused($writes)
            .submitLabel(.search)
            .tint(Color(.sRGB, red: 0.93, green: 0.30, blue: 0.36))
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
        fileprivate var bundle: SilkBundle?
        fileprivate var isTight = false
        fileprivate var size = CGSize.zero
        /// How far it hangs now, and where its light is.
        private var share = 1.0
        private var lamp = 0.3

        private var strands: [SilkStrand] {
            guard let bundle else { return [] }
            let line = VoyageLine(width: size.width, line: VoyageLineView.line)
            return [SilkStrand(way: line.way(hanging: share), bundle: bundle,
                               light: SilkLight(around: 0.62, lamp: 0.95, place: SIMD2(line.lamp(lamp), VoyageLineView.line), reach: 110))]
        }

        fileprivate func stands() {
            (share, lamp) = (isTight ? 0 : 1, 0.3)
            view?.show(strands)
        }

        /// The finger came or went.
        fileprivate func goes(tight: Bool, calm: Bool) {
            guard tight != isTight else { return }
            isTight = tight
            guard let view, bundle != nil, !calm else { return stands() }
            view.move { [weak self] seconds in
                guard let self else { return false }
                (share, lamp) = (tight ? VoyageLine.tightening(seconds) : VoyageLine.loosening(seconds), tight ? seconds : 0.3)
                return seconds < (tight ? VoyageLine.tightAfter : VoyageLine.looseAfter)
            } picture: { [weak self] in self?.strands ?? [] }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SilkRoom {
        let room = SilkRoom(), thread = context.coordinator
        thread.isTight = isTight
        room.fills { view, machine in
            thread.view = view
            room.laysOut = { size in
                thread.size = size
                let way = VoyageLine(width: size.width, line: Self.line).way(hanging: 0)
                thread.bundle = SilkBundle(SilkYarn(along: way, spin: .init(width: way.widest)), on: machine)
                thread.stands()
            }
        }
        return room
    }

    func updateUIView(_ room: SilkRoom, context: Context) { context.coordinator.goes(tight: isTight, calm: isCalm) }
}
#endif
