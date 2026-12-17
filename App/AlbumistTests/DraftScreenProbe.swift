import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// Drafts A „Plakat“ and B „Reisebuch“ behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84, 17.12.2026: „Ja nur Reisen und
/// Reise seiten von beiden“): the start page „Reisen“ and a trip's page of each, drawn as `ScreenImageTests` draws the main
/// screens, for the pull request and beside Fuchs' own iPhone. At the simulator's own size (the Mac proof's role `pro`: the
/// iPhone 18 Pro, sizes read from the simulator, CLAUDE.md „Zielgeräte und iOS“) and the iPhone SE's (375 × 667), light, dark,
/// at the largest text and with Increase Contrast; each page also as one tall page for `ScreenChecks` (labels, placeholders,
/// cut or off-screen text) and its VoiceOver order.
///
/// A probe, not a gate: it prints what it finds (`DRAFT_FAIL`) and fails nothing, so that the Mac proof's German pass, which
/// runs only after a green first pass, draws the pictures (`PREVIEW_JPEG draft-…`, German only: the proof keeps 400 lines of
/// its log). Only in the Mac proof (`FilmProofGate`); it goes with the drafts once Fuchs chose.
@Suite("Design drafts A and B", .serialized)
@MainActor
struct DraftScreenProbe {
    enum Page: String, CaseIterable { case start, trip }

    /// One look of the pages: its picture goes into the log (German pass only), its VoiceOver order too where `tree`.
    struct Look {
        var variant: ScreenVariant
        var pictured: Bool
        var tree = false
    }

    @Test(.enabled(if: FilmProofGate.isOn), arguments: [DesignDraft.a, .b])
    func draftPages(_ draft: DesignDraft) async throws {
        DesignDraftStore.shared.draft = draft
        defer { DesignDraftStore.shared.draft = .today }
        let english = ScreenVariant.runLanguage == "en"
        var findings = 0
        for look in Self.looks(english: english) {
            for page in Page.allCases {
                findings += try await probe(page, draft, look, english: english)
            }
        }
        print("DRAFT_SUMMARY \(draft.rawValue) \(english ? "en" : "de"): \(findings) findings")
    }

    /// One page in one look: its picture, then the checks on the whole page; the number of findings.
    private func probe(_ page: Page, _ draft: DesignDraft, _ look: Look, english: Bool) async throws -> Int {
        let name = "draft-\(draft.rawValue)-\(page.rawValue)-\(look.variant.name)"
        let expected = ScreenFixture.trips.map(\.title)
        if look.pictured && !english {
            let model = ScreenFixture.model()
            let shown = try await ScreenRendering.render(Self.view(page, model: model), look.variant, model: model, expecting: expected)
            ScreenRendering.emit(name, shown)
            shown.close()
        }
        let model = ScreenFixture.model()
        let tall = try await ScreenRendering.render(Self.view(page, model: model), look.variant, height: ScreenImageTests.pageHeight,
                                                    model: model, expecting: expected)
        defer { tall.close() }
        let elements = tall.elements()
        guard ScreenTree.shows(elements, expected) else {
            print("DRAFT_FAIL \(name) | did not draw: \(elements.prefix(20).map { "'\($0.label)' #\($0.identifier)" })")
            return 1
        }
        if look.tree && !english {
            print("DRAFT_TREE \(name): \(elements.prefix(80).map { "\($0.kind.rawValue) '\($0.label.prefix(40))' #\($0.identifier)" })")
        }
        let found = ScreenChecks.findings(in: elements, screen: tall.bounds, english: look.variant.english, shelves: tall.shelves(),
                                          bars: tall.bars(), fonts: ScreenRendering.lineFonts(look.variant),
                                          pinnedFonts: ScreenRendering.lineFonts(look.variant, upTo: .accessibilityMedium))
        for finding in found {
            print("DRAFT_FAIL \(name) | \(finding)")
        }
        let overflow = tall.overflow()
        if overflow > 1 {
            print("DRAFT_FAIL \(name) | the page runs \(Int(overflow)) pt past \(Int(ScreenImageTests.pageHeight)), checked only in part")
        }
        return found.count + (overflow > 1 ? 1 : 0)
    }

    /// The start page as the app's first tab, or the newest trip's page in it (the trip draft A's start page shows large).
    private static func view(_ page: Page, model: AppModel) throws -> AnyView {
        switch page {
        case .start:
            return AnyView(ScreenTabs(selected: 0) { OverviewView() })
        case .trip:
            let title = ScreenFixture.trips[2].title
            let trip = try #require(model.proposals.first { $0.title == title }, "the fixture has no trip \(title)")
            return AnyView(ScreenTabs(selected: 0) { ProposalDetailView(proposal: trip) })
        }
    }

    /// The looks, the most wanted first (the log keeps 400 lines): the simulator's own size and the iPhone SE's.
    static func looks(english: Bool) -> [Look] {
        let host = hostSize()
        let language = english ? "en" : "de"
        func variant(_ name: String, small: Bool, dark: Bool = false, largest: Bool = false, contrast: Bool = false) -> ScreenVariant {
            ScreenVariant(name: "\(language)-\(name)", width: small ? 375 : host.size.width, height: small ? 667 : host.size.height,
                          top: small ? 20 : host.insets.top, bottom: small ? 0 : host.insets.bottom, dark: dark, largest: largest,
                          english: english, increaseContrast: contrast)
        }
        return [
            Look(variant: variant("pro-light", small: false), pictured: true, tree: true),
            Look(variant: variant("pro-dark", small: false, dark: true), pictured: true),
            Look(variant: variant("se-light", small: true), pictured: true),
            Look(variant: variant("pro-xxxl", small: false, largest: true), pictured: true),
            Look(variant: variant("se-dark-xxxl", small: true, dark: true, largest: true), pictured: true),
            Look(variant: variant("pro-contrast-dark", small: false, dark: true, contrast: true), pictured: false),
            Look(variant: variant("se-contrast", small: true, contrast: true), pictured: false),
        ]
    }

    /// The simulator's screen and safe area, never from memory (CLAUDE.md „Zielgeräte und iOS“).
    static func hostSize() -> (size: CGSize, insets: UIEdgeInsets) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let size = scene?.screen.bounds.size ?? CGSize(width: 402, height: 874)
        let insets = scene?.windows.map(\.safeAreaInsets).first { $0.top > 0 } ?? UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
        let environment = ProcessInfo.processInfo.environment
        let device = "\(environment["SIMULATOR_DEVICE_NAME"] ?? "?") \(environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "?")"
        print("DRAFT_HOST \(device): \(Int(size.width)) × \(Int(size.height)) pt, safe area \(Int(insets.top)) / \(Int(insets.bottom))")
        return (size, insets)
    }
}
