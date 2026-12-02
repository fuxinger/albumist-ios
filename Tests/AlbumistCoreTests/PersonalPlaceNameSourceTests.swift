import Foundation
import Testing
import AlbumistTestSupport

/// AlbumistFlowUITests.test7_PersonalPlaceAsksForName here instead of on the simulator (rebuild
/// stage S6, plan of 26.11.2026 section 4): the page of a place only the user can name, as the
/// App's view wires it (`ProposalDetailView` in ProposalViews.swift, read with `AppSource`).
/// What the card says with and without a name is `ProposalCardTextTests` (aPlaceWithoutANameAsksForOne,
/// aNamedPlaceIsPersonal) and, through the model, AlbumistTests `AppModelPersonalPlaceTests`.
/// The field's look (label above it, examples) is for the screenshot tests.
@Suite("A place only the user can name: the name field as the page wires it")
struct PersonalPlaceNameSourceTests {
    static let file = "App/Albumist/Views/ProposalViews.swift"

    static func source() throws -> String { try AppSource.read(file) }

    /// Code without its whitespace (strings kept as they are).
    static func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// "The suggestion of a personal place shows no name field" / "The name field does not say
    /// what it is for": the field with its label for VoiceOver, its identifier and the examples.
    @Test func theFieldSaysWhatItIsFor() throws {
        let code = AppSource.code(try Self.source(), keepStrings: true)
        #expect(code.contains("TextField(\"Name für das Album\", text: $name, prompt: nameExamples)"))
        #expect(code.contains(".accessibilityLabel(Text(\"Name für das Album\"))"))
        #expect(code.contains(".accessibilityIdentifier(\"proposal.nameField\")"))
        let examples = try #require(AppSource.body(of: "private var nameExamples", in: try Self.source()))
        #expect(examples.contains("Bei Oma"))
    }

    /// "\"Namen eingeben\" did not put the keyboard in the name field": the main button of a
    /// suggestion that needs a name says "Namen eingeben" and only focuses the field.
    @Test func namenEingebenPutsTheKeyboardInTheField() throws {
        let source = try Self.source()
        let title = try #require(AppSource.body(of: "private func primaryTitle(", in: source))
        #expect(AppSource.code(title, keepStrings: true).contains("case .needsName: \"Namen eingeben\""))
        let action = AppSource.code(try #require(AppSource.body(of: "private func primaryAction(", in: source)))
        let needsName = try #require(action.range(of: "case .needsName:"))
        let branch = action[needsName.upperBound...]
        let next = branch.range(of: "case .")?.lowerBound ?? branch.endIndex
        let body = branch[..<next]
        #expect(body.contains("nameFocused = true"))
        #expect(!body.contains("create(") && !body.contains("applyNow(") && !body.contains("setUserTitle("))
        // The focus that button sets is the name field's own: `.focused($nameFocused)` in the
        // field's modifiers (the keyboard itself is SwiftUI's; no UI test opens this page since S6,
        // TEST_PLAN "Bekannte Lücken nach S6").
        let code = AppSource.code(source, keepStrings: true)
        let field = try #require(code.range(of: "TextField(\"Name für das Album\""), "no name field")
        let chain = code[field.upperBound...].prefix(600)
        #expect(chain.contains(".focused($nameFocused)"))
        #expect(code.components(separatedBy: ".focused($nameFocused)").count == 2, "the focus belongs to more than the name field")
    }

    /// "Return in the name field left the suggestion": Return only closes the keyboard.
    @Test func returnOnlyClosesTheKeyboard() throws {
        let code = AppSource.code(try Self.source(), keepStrings: true)
        let field = try #require(code.range(of: "TextField(\"Name für das Album\""), "no name field")
        let chain = code[field.upperBound...].prefix(600)
        #expect(chain.contains(".onSubmit { nameFocused = false }"))
    }

    /// "\"Anpassen\" does not show the name typed in the suggestion" and "The name changed in
    /// \"Anpassen\" is not in the suggestion's field": "Anpassen" starts with the page's name and
    /// "Fertig" writes it back, the same text both ways; "Abbrechen" leaves the page's name as it
    /// was (second check of A101, K3: it kept what was typed in the sheet).
    @Test func anpassenEditsTheSameName() throws {
        let code = AppSource.code(try Self.source(), keepStrings: true)
        #expect(code.contains("AdjustProposalView(proposal: proposal, name: proposal.requiresUserName ? $name : nil)"))
        let start = Self.squeezed(try #require(AppSource.body(of: ["struct AdjustProposalView", "private func start("], in: code)))
        #expect(start.contains("letgiven=name?.wrappedValue??model.userTitles[proposal.id]title=given??"))
        #expect(code.contains("TextField(\"Name des neuen Albums\", text: $title)"))
        let finish = Self.squeezed(try #require(AppSource.body(of: ["struct AdjustProposalView", "private func finish("], in: code)))
        #expect(finish.contains("iflettitle=change.title{name?.wrappedValue=titlemodel.setUserTitle(title,for:proposal)}"))
    }

    /// "Going back from the named place stored the name": the name typed is stored only when
    /// the album is made or its preview opens, never on the way back.
    @Test func theNameIsStoredOnlyWhenTheAlbumIsMade() throws {
        let source = try Self.source()
        let calls = AppSource.callSites(of: "storeTypedName(", in: source)
        let create = try #require(AppSource.bodyRange(of: "private func create(", in: source))
        let applyNow = try #require(AppSource.bodyRange(of: "private func applyNow(", in: source))
        #expect(calls.count == 2, "storeTypedName is called \(calls.count) times")
        #expect(calls.allSatisfy { create.contains($0.offset) || applyNow.contains($0.offset) },
                "storeTypedName is called outside create and applyNow")
        // Nothing else stores a name: only that, the creative title of a trip (its own button)
        // and "Fertig" in "Anpassen".
        let page = "struct ProposalDetailView"
        let allowed = [
            AppSource.bodyRange(of: [page, "private func storeTypedName("], in: source),
            AppSource.bodyRange(of: [page, "private func suggestTitle("], in: source),
            AppSource.bodyRange(of: ["struct AdjustProposalView"], in: source),
        ].compactMap { $0 }
        #expect(allowed.count == 3)
        let stores = AppSource.callSites(of: "setUserTitle(", in: source)
        #expect(!stores.isEmpty)
        #expect(stores.allSatisfy { store in allowed.contains { $0.contains(store.offset) } }, "A name is stored outside the ways that make it")
    }
}
