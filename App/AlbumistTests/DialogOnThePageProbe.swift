import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
@testable import Albumist

/// Why "„Album“ passt nicht" did nothing on Fuchs' iPhone (16.12.2026, BEFUNDE Z235). The page of that day had the button's
/// question inside three more questions of the same kind, on the page around it; since 17.12. there is none around it. Each
/// shape is shown on the simulator's own screen, its button is activated, and what the window presents is read
/// (`SCREEN_DIALOG`). Then the real page, with an album of the user's.
///
/// A probe: it prints and fails nothing. Only in the Mac proof (`FilmProofGate`).
@Suite("A question inside other questions", .serialized)
@MainActor
struct DialogOnThePageProbe {
    @Test(.enabled(if: FilmProofGate.isOn), arguments: [0, 1, 2, 3])
    func aQuestionInside(others: Int) async throws {
        let shown = try await Self.presented(by: "probe.ask", in: AskingPage(others: others))
        print("SCREEN_DIALOG \(others) question(s) around the button: \(shown)")
    }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theSuggestionsPage() async throws {
        let model = ScreenFixture.model()
        let trip = try #require(model.proposals.first)
        // Six of the trip's photos in an album of the user's: the trip would go on with it.
        let album = CollectionSnapshot(id: CollectionID("probe-album"), title: "Herbstlaub",
                                       assetIDs: Set(ScreenFixture.photoIDs(trip: 0).prefix(6)))
        let inventory = CollectionInventory([album])
        model.inventory = inventory
        model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: model.proposals,
                                          matches: AlbumMatcher().match(model.proposals, against: inventory))
        print("SCREEN_DIALOG the trip's match: \(String(describing: model.match(for: trip)?.status))")
        let page = ScreenTabs(selected: 0) { ProposalDetailView(proposal: trip) }.environment(model).environment(Purchases.shared)
        let shown = try await Self.presented(by: "proposal.albumDoesNotFit", in: page)
        print("SCREEN_DIALOG the suggestion's page: \(shown)")
    }

    /// What the window presents after the button `identifier` of `view` was activated.
    private static func presented(by identifier: String, in view: some View) async throws -> String {
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        var button: NSObject?
        for _ in 0..<60 where button == nil {
            try? await Task.sleep(for: .milliseconds(100))
            button = ScreenTree.objects(in: window).first { ScreenTree.identifier(of: $0) == identifier }
        }
        guard let button else { return "no button" }
        let tapped = button.accessibilityActivate()
        for _ in 0..<30 {
            if let found = window.rootViewController.flatMap(presented(under:)) {
                try? await Task.sleep(for: .milliseconds(600))
                let words = ScreenTree.objects(in: window).compactMap(\.accessibilityLabel).filter { $0.contains("passt nicht?") }
                return "ASKS with \(type(of: found)), activated \(tapped), says \(words)"
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return "NOTHING within 3 s, activated \(tapped)"
    }

    private static func presented(under controller: UIViewController) -> UIViewController? {
        controller.presentedViewController ?? controller.children.lazy.compactMap(presented(under:)).first
    }
}

/// The page of 16.12.2026 in small: the button with its question in a card of the scroll view, `others` questions around it.
private struct AskingPage: View {
    var others: Int
    @State private var asking = false
    @State private var first = false
    @State private var second = false
    @State private var third = false

    var body: some View {
        NavigationStack {
            around(ScrollView {
                VStack(alignment: .leading) {
                    Button("„Herbstlaub“ passt nicht") { asking = true }
                        .accessibilityIdentifier("probe.ask")
                        .confirmationDialog("Dieses Album passt nicht?", isPresented: $asking, titleVisibility: .visible) {
                            Button("Nicht mehr anbieten") {}
                        }
                }
            })
        }
    }

    @ViewBuilder
    private func around(_ page: some View) -> some View {
        switch others {
        case 0: page
        case 1: page.confirmationDialog("Eins?", isPresented: $first, titleVisibility: .visible) { Button("Ja") {} }
        case 2:
            page.confirmationDialog("Eins?", isPresented: $first, titleVisibility: .visible) { Button("Ja") {} }
                .confirmationDialog("Zwei?", isPresented: $second, titleVisibility: .visible) { Button("Ja") {} }
        default:
            page.confirmationDialog("Eins?", isPresented: $first, titleVisibility: .visible) { Button("Ja") {} }
                .confirmationDialog("Zwei?", isPresented: $second, titleVisibility: .visible) { Button("Ja") {} }
                .confirmationDialog("Drei?", isPresented: $third, titleVisibility: .visible) { Button("Ja") {} }
        }
    }
}
