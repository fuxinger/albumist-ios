#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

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
            .foregroundStyle(VoyageLook.words)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(.capsule)
            .modifier(VoyageGlass(form: .capsule))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .buttonStyle(VoyagePress())
        .accessibilityLabel(Text(verbatim: more > 0 ? "\(need.words), und \(more) weitere Hinweise" : need.words))
        .accessibilityHint(Text(verbatim: "Zeigt, was zu tun ist"))
        .accessibilityIdentifier("voyage.need")
    }
}

/// Today's cards for what needs the person, with all their buttons.
struct VoyageNeedsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsAnalysis = false

    var body: some View {
        NavigationRoot {
            ScrollView {
                StartTopCards(empty: EmptyLibraryCard.state(for: model), place: model.analysisPlace, showAnalysis: $showsAnalysis)
                    .padding(.vertical, Theme.Spacing.m)
            }
            .background(Theme.background)
            .navigationTitle(Text(verbatim: "Hinweise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Schließen", systemImage: "xmark") }.accessibilityIdentifier("voyage.needs.close")
                }
            }
            .sheet(isPresented: $showsAnalysis) { AnalysisSummarySheet().sheetSize(.short) }
        }
        // Everything is answered: the photo again.
        .onChange(of: model.voyageNeeds(asksForAccess: true).isEmpty) { _, nothing in
            if nothing, EmptyLibraryCard.state(for: model) == nil { dismiss() }
        }
    }
}

/// „Fotos freigeben“ is said on the first three visits only, then it stands under the earth.
enum VoyageAccessAsk {
    static let key = "voyage.accessSeen"
    static var isDue: Bool { UserDefaults.standard.integer(forKey: key) < 3 }

    static func wasSeen(limited: Bool) {
        guard limited, isDue else { return }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: key) + 1, forKey: key)
    }
}
#endif
