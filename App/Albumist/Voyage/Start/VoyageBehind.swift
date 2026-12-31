#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The pages the new start page opens itself (A299).
struct VoyageEntry: Hashable {
    enum Place: Hashable { case behind, albums, unsorted, search }

    var place: Place
    /// The magnifier it comes out of and goes back into; not part of which page it is.
    var zoom: Namespace.ID?

    static let source = "voyage.behind"

    static func == (a: Self, b: Self) -> Bool { a.place == b.place }
    func hash(into hasher: inout Hasher) { hasher.combine(place) }

    @MainActor @ViewBuilder
    var destination: some View {
        switch place {
        case .behind:
            if let zoom { VoyageBehind().navigationTransition(.zoom(sourceID: Self.source, in: zoom)) } else { VoyageBehind() }
        case .albums: VoyageAlbums()
        case .unsorted: LibraryView()
        case .search: VoyageSearch()
        }
    }
}

/// The photo the person came from, small and soft: the ground of the page behind the magnifier.
@MainActor @Observable
final class VoyageBackdrop {
    var photo: CGImage?
}

/// Behind the magnifier: the search on top, what waits for the person, and the five ways to all the rest. Albums, undo and the settings are two
/// taps from the start page.
struct VoyageBehind: View {
    @Environment(AppModel.self) private var model
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var title: CGFloat = 52
    @ScaledMetric(relativeTo: .title) private var example: CGFloat = 36
    @State private var searched: String?
    @State private var showsNeeds = false
    @State private var showsSettings = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                    Spacer(minLength: typeSize.isAccessibilitySize ? 32 : 96)
                    needs
                    rows
                }
                .padding(.horizontal, 20)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(VoyageLook.words)
        .background { ground.ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        .navigationTitle(Text(verbatim: "Suche und mehr"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sheet(isPresented: $showsNeeds) { VoyageNeedsSheet() }
        .sheet(isPresented: $showsSettings) { NavigationRoot { SettingsView() }.sheetSize(.page) }
        // An example the search understands, from the person's own library.
        .task(id: model.factsVersion) { searched = await model.featuredSearches().first?.completion }
    }

    private var ground: some View {
        ZStack {
            Color.black
            if let photo = backdrop?.photo {
                Image(decorative: photo, scale: 1).resizable().interpolation(.high).scaledToFill().blur(radius: 22, opaque: true)
                    .accessibilityIgnoresInvertColors()
                Color.black.opacity(0.66)
            }
            if !typeSize.isAccessibilitySize {
                VoyageStillThread(knots: Self.thread)
            }
        }
        .accessibilityHidden(true)
    }

    /// Across the page between the search and the rows, thick and a little out of focus: it is close by.
    private static let thread: @Sendable (CGSize) -> [SilkPoint] = { size in
        [(-0.06, 0.341), (0.1, 0.33), (0.26, 0.338), (0.44, 0.366), (0.6, 0.391), (0.72, 0.397), (0.86, 0.383), (1.06, 0.343)].map {
            SilkPoint(x: $0.0 * size.width, y: $0.1 * size.height, width: 9, blur: 0.9)
        }
    }

    // MARK: Search

    private var head: some View {
        Button { open(.search) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Zeig mir")
                    .font(.system(size: min(title, 88), weight: .regular, design: .serif))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: searched ?? " ")
                        .font(.system(size: min(example, 64), weight: .regular, design: .serif))
                        .foregroundStyle(VoyageLook.words.opacity(0.66))
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 8)
                    Image(systemName: "magnifyingglass").font(.title3)
                }
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(VoyageLook.words.opacity(0.5)).frame(height: 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Suchen"))
        .accessibilityValue(Text(verbatim: searched.map { "zum Beispiel „\($0)“" } ?? ""))
        .accessibilityAddTraits([.isButton, .isSearchField])
        .accessibilityIdentifier("voyage.search")
    }

    // MARK: What waits

    @ViewBuilder
    private var needs: some View {
        let waiting = model.voyageNeeds(asksForAccess: true).sorted()
        if !waiting.isEmpty {
            VStack(spacing: 10) {
                // The first two; the page keeps its rows in sight. The rest waits on the same sheet.
                ForEach(waiting.prefix(2), id: \.self) { need in card(need) }
            }
            .padding(.bottom, 16)
        }
    }

    private func card(_ need: VoyageNeed) -> some View {
        // One way only, and it changes nothing in Photos: it goes on here. Else the card with all its ways.
        let goesOn = need == .paused
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: need.words).font(.headline)
                Text(verbatim: need.line).font(.subheadline).foregroundStyle(VoyageLook.words.opacity(0.76))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { if goesOn { model.startAnalysis(cause: .tap) } else { showsNeeds = true } } label: {
                Text(verbatim: goesOn ? "Fortsetzen" : "Ansehen")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(goesOn ? Color.black : VoyageLook.words)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(goesOn ? AnyShapeStyle(VoyageLook.words) : AnyShapeStyle(Color.white.opacity(0.16)), in: .capsule)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: goesOn ? "Analyse fortsetzen" : "\(need.words), ansehen"))
            .accessibilityIdentifier("voyage.need.\(need)")
        }
        .padding(14)
        .background(.black.opacity(0.42), in: .rect(cornerRadius: 24, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1) }
    }

    // MARK: The five ways

    private var rows: some View {
        VStack(spacing: 0) {
            row("Alle Reisen", nil, "voyage.trips") { Navigator.push(.areaProposals(.trips), on: navigator) }
            row("Album-Vorschläge", model.voyageOpenAlbums, "voyage.suggestions") { Navigator.push(.moreAlbums(withTrips: false), on: navigator) }
            row("Alben", nil, "voyage.albums") { open(.albums) }
            row("Verlauf und Rückgängig", nil, "voyage.history") { Navigator.push(.history, on: navigator) }
            row("Einstellungen", nil, "voyage.settings") { showsSettings = true }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private func row(_ name: String, _ count: Int?, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(verbatim: name).font(.title3).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let count, count > 0 { Text(count, format: .number).foregroundStyle(VoyageLook.words.opacity(0.7)) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(VoyageLook.words.opacity(0.6)).accessibilityHidden(true)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func open(_ place: VoyageEntry.Place) { Navigator.push(.voyage(VoyageEntry(place: place)), on: navigator) }
}

/// Today's page „Alben“, with the way to „Unsortiert“, which has no place of its own here.
private struct VoyageAlbums: View {
    @Environment(Navigator.self) private var navigator: Navigator?

    var body: some View {
        AlbumsView()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Navigator.push(.voyage(VoyageEntry(place: .unsorted)), on: navigator) } label: { Text(verbatim: "Unsortiert") }
                        .accessibilityIdentifier("voyage.unsorted")
                }
            }
    }
}

/// Today's search on this stack, with its field on the page wherever the tabs have it.
private struct VoyageSearch: View {
    @State private var input = SearchInput()

    var body: some View {
        SearchView(input: input)
            .searchField(input, on: .tabView)
            // The person tapped a field: the keyboard comes with the page, once.
            .task { if input.text.isEmpty { input.isPresented = true } }
    }
}

/// The capsule between the two round buttons: the first thing that waits for the person, and how many more there are.
struct VoyageCapsule: View {
    var need: VoyageNeed
    var more: Int
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: need.symbol).font(.footnote.weight(.semibold))
                Text(verbatim: need.words).font(.subheadline.weight(.medium)).lineLimit(1)
                if more > 0 { Text(verbatim: "+\(more)").font(.subheadline).opacity(0.75) }
            }
            .padding(.horizontal, 4)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .buttonStyle(.glass)
        .accessibilityLabel(Text(verbatim: more > 0 ? "\(need.words), und \(more) weitere Hinweise" : need.words))
        .accessibilityHint(Text(verbatim: "Zeigt, was zu tun ist"))
        .accessibilityIdentifier("voyage.need")
    }
}

/// Today's cards for what needs the person, with all their buttons.
struct VoyageNeedsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationRoot { VoyageNeedsList(close: { dismiss() }) }
            .sheetSize(.short)
            // Everything is answered: the photo again.
            .onChange(of: model.voyageNeeds(asksForAccess: true).isEmpty) { _, nothing in
                if nothing, EmptyLibraryCard.state(for: model) == nil { dismiss() }
            }
    }
}

private struct VoyageNeedsList: View {
    var close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var showsAnalysis = false

    var body: some View {
        ScrollView {
            StartTopCards(empty: EmptyLibraryCard.state(for: model), place: model.analysisPlace, showAnalysis: $showsAnalysis)
                .padding(.vertical, Theme.Spacing.m)
        }
        .background(Theme.background)
        .navigationTitle(Text(verbatim: "Hinweise"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: close) { Label("Schließen", systemImage: "xmark") }.accessibilityIdentifier("voyage.needs.close")
            }
        }
        .sheet(isPresented: $showsAnalysis) { AnalysisSummarySheet().sheetSize(.short) }
    }
}
#endif
