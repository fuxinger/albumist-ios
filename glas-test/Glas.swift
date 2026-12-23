import SwiftUI

// Throwaway test (A199): the trip tiles of "Deine Reisen" on Apple's Liquid Glass. Three pictures of one page:
// 0 as today, 1 every tile on its own glass, 2 two tiles on one glass. Never part of the app.
@main
struct GlasApp: App {
    var body: some Scene {
        WindowGroup { Root(mode: Int(ProcessInfo.processInfo.environment["MODE"] ?? "0") ?? 0) }
    }
}

func photo(_ name: String) -> UIImage {
    UIImage(contentsOfFile: Bundle.main.path(forResource: name, ofType: "jpg") ?? "") ?? UIImage()
}

struct Trip: Identifiable {
    var id: String
    var name: String
    var line: String
}

struct Root: View {
    var mode: Int

    var body: some View {
        TabView {
            Tab("Reisen", systemImage: "globe") { NavigationStack { Page(mode: mode) } }
            Tab("Unsortiert", systemImage: "photo.on.rectangle") { Color.clear }
            Tab("Alben", systemImage: "rectangle.stack.fill") { Color.clear }
            Tab(role: .search) { Color.clear }
        }
        .tint(Color(red: 0.04, green: 0.43, blue: 0.48))
        .preferredColorScheme(.light)
    }
}

struct Page: View {
    var mode: Int
    private let trips = [Trip(id: "toskana-09", name: "Toskana 2025", line: "September · 9 Tage"),
                         Trip(id: "japan-10", name: "Kyoto 2024", line: "Oktober · 12 Tage"),
                         Trip(id: "lissabon-07", name: "Lissabon 2023", line: "Mai · 4 Tage")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero.padding(.horizontal, 16)
                HStack {
                    Text("Deine Reisen").font(.title2.bold())
                    Spacer()
                    Text("Alle anzeigen")
                }
                .padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 12)
                shelf
            }
        }
        .background { backdrop }
        .navigationTitle("Reisen")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Einstellungen", systemImage: "gearshape") {} } }
    }

    // Today's page is plain; the two glass versions have the big trip's photo behind them, softly blurred.
    @ViewBuilder private var backdrop: some View {
        if mode == 0 {
            Color(.systemGroupedBackground).ignoresSafeArea()
        } else {
            GeometryReader { room in
                Image(uiImage: photo("hero")).resizable().scaledToFill()
                    .frame(width: room.size.width, height: room.size.height).clipped()
                    .blur(radius: 36, opaque: true).overlay(Color.white.opacity(0.28))
            }
            .ignoresSafeArea()
        }
    }

    private var hero: some View {
        Color.clear.frame(height: 272)
            .overlay { Image(uiImage: photo("hero")).resizable().scaledToFill() }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Island 2026").font(.title.bold())
                    Text("10 Tage · 6 Orte · 284 Fotos").font(.subheadline)
                }
                .foregroundStyle(.white).padding(16)
            }
            .clipShape(.rect(cornerRadius: 26))
    }

    @ViewBuilder private var shelf: some View {
        switch mode {
        case 1:
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 12) {
                        ForEach(trips) { trip in
                            tile(trip, width: 246).padding(8).glassEffect(.regular, in: .rect(cornerRadius: 28))
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden).scrollClipDisabled()
        case 2:
            HStack(spacing: 10) {
                ForEach(trips.prefix(2)) { trip in tile(trip, width: 172) }
            }
            .padding(8).glassEffect(.regular, in: .rect(cornerRadius: 28)).padding(.horizontal, 16)
        default:
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(trips) { trip in
                        tile(trip, width: 262, flat: true).background(Color(.secondarySystemGroupedBackground)).clipShape(.rect(cornerRadius: 22))
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func tile(_ trip: Trip, width: CGFloat, flat: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(width: width, height: width * 0.75)
                .overlay { Image(uiImage: photo(trip.id)).resizable().scaledToFill() }
                .clipShape(.rect(cornerRadius: flat ? 0 : 20))
            VStack(alignment: .leading, spacing: 1) {
                Text(trip.name).font(.headline)
                Text(trip.line).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.horizontal, flat ? 12 : 6).padding(.top, 9).padding(.bottom, flat ? 14 : 6)
        }
        .frame(width: width)
    }
}
