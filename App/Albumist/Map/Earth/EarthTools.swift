import SwiftUI
import AlbumistCore
import AlbumistMap

/// The year, „2011 bis heute“ or which card this is, and the way back to the whole earth: one line over the cards at every text size
/// (first Mac pictures: wrapped words made them high enough to cover the earth). They grow up to the first accessibility size, as the
/// app's pinned bars do; held, the buttons show their words large.
struct EarthTools: View {
    var earth: EarthModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(small: false, storyInWords: true)
            row(small: true, storyInWords: true)
            row(small: false, storyInWords: false)
        }
        .padding(.horizontal, EarthCards.margin)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var isOverMap: Bool { earth.landing > 0 }

    private func row(small: Bool, storyInWords: Bool) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            year(small: small)
            Spacer(minLength: 0)
            buttons(storyInWords: storyInWords).buttonStyle(EarthToolStyle(small: small, isOverMap: isOverMap))
        }
    }

    @ViewBuilder
    private func buttons(storyInWords: Bool) -> some View {
        if earth.showsPhotos {
            if storyInWords, let place = position {
                place.lineLimit(1).padding(.horizontal, Theme.Spacing.m).frame(minHeight: 32)
                    .modifier(EarthGlass(isInteractive: false, shape: .capsule, isOverMap: isOverMap))
            }
        } else if earth.canTell, let since = earth.content.sinceYear {
            Button { earth.tellStory() } label: {
                if storyInWords {
                    Label("\(String(since)) bis heute", systemImage: "play.fill").labelStyle(.titleAndIcon)
                } else {
                    Image(systemName: "play.fill")
                }
            }
            .accessibilityLabel(Text("\(String(since)) bis heute ansehen"))
            .accessibilityShowsLargeContentViewer { Label("\(String(since)) bis heute", systemImage: "play.fill") }
            .accessibilityIdentifier("world.story")
        }
        if !earth.showsAll {
            // On the map the earth is somewhere else.
            let symbol = earth.landing == 1 ? "globe.europe.africa.fill" : "arrow.down.right.and.arrow.up.left"
            Button { earth.showWhole() } label: { Image(systemName: symbol) }
                .accessibilityLabel(Text("Ganze Erde zeigen"))
                .accessibilityShowsLargeContentViewer { Label("Ganze Erde zeigen", systemImage: symbol) }
                .accessibilityIdentifier("world.whole")
        }
    }

    /// Its look lies on its label: with `menuStyle(.button)` and a button style the menu held a second button without a name (accessibility
    /// audit, Mac run 51212782050).
    private func year(small: Bool) -> some View {
        Menu {
            Picker("Jahr", selection: Binding(get: { earth.year }, set: { earth.choose(year: $0) })) {
                Text("Alle Jahre").tag(Int?.none)
                ForEach(earth.content.years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                earth.year.map { Text(verbatim: String($0)) } ?? Text("Alle Jahre")
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .modifier(EarthToolLook(small: small, isOverMap: isOverMap))
        }
        .accessibilityLabel(Text("Jahr"))
        .accessibilityValue(earth.year.map { Text(verbatim: String($0)) } ?? Text("Alle Jahre"))
        .accessibilityIdentifier("world.year")
    }

    /// „3 von 12“: where the row of cards stands.
    private var position: Text? {
        let trips = earth.trips
        guard trips.count > 1, let index = trips.firstIndex(where: { $0.id == earth.current }) else { return nil }
        return Text("\((index + 1).formatted()) von \(trips.count.formatted())")
            .font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(EarthStyle.note)
            .accessibilityLabel(Text("Reise \((index + 1).formatted()) von \(trips.count.formatted())"))
    }
}

/// The glass of what stands over the earth. By night it is tinted over Apple's map: clear, it takes the grey of the houses, and on a street
/// its light words had 2.2 : 1 (critique 24.12.2026, S2).
struct EarthGlass: ViewModifier {
    enum Shape { case capsule, circle }

    var isInteractive: Bool
    var shape: Shape
    var isOverMap: Bool
    @Environment(\.colorScheme) private var scheme

    private var glass: Glass {
        let glass = isOverMap && scheme == .dark ? Glass.regular.tint(EarthStyle.veilByNight.opacity(0.6)) : .regular
        return isInteractive ? glass.interactive() : glass
    }

    func body(content: Content) -> some View {
        switch shape {
        case .capsule: content.glassEffect(glass, in: .capsule)
        case .circle: content.glassEffect(glass, in: .circle)
        }
    }
}

/// Words or a symbol on a capsule of glass, as low and narrow as a finger allows: the system's large glass buttons would not leave room
/// for the year, „2011 bis heute“ and the whole earth on one line of an iPhone (draft 1).
private struct EarthToolLook: ViewModifier {
    var small: Bool
    var isOverMap: Bool

    func body(content: Content) -> some View {
        content
            .font((small ? Font.footnote : .subheadline).weight(.semibold))
            .foregroundStyle(Theme.accent)
            .lineLimit(1)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.capsule)
            .modifier(EarthGlass(isInteractive: true, shape: .capsule, isOverMap: isOverMap))
    }
}

private struct EarthToolStyle: ButtonStyle {
    var small: Bool
    var isOverMap: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(EarthToolLook(small: small, isOverMap: isOverMap)).opacity(configuration.isPressed ? 0.7 : 1)
    }
}
