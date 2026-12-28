import Foundation
#if canImport(CoreGraphics)
// CGRect is Equatable only through CoreGraphics' own module on Apple platforms, which Foundation
// alone does not make visible to SwiftPM's macOS build (CI 44862185266).
import CoreGraphics
#endif
import Testing
@testable import AlbumistUITestLogic

/// The accessibility test's side check (`SideShelfCheck`): text in a card that peeks in from the
/// side of a shelf passes, any other text that runs off the side fails as before. The frames are
/// those of UI run 44852630315 (accessibility, test4, "landscape albums", small iPhone 375 × 667):
/// the third album of "Von Albumist" peeks in at x 366, its "Neu", name and count ran off the side.
@Suite("Accessibility side check")
struct SideShelfCheckTests {
    let screen = CGRect(x: 0, y: 0, width: 375, height: 667)
    /// The app's window, the page's vertical scroll view and the shelf's sideways one.
    var window: SideShelfCheck.Ancestor { .init(frame: screen, isScrollView: false) }
    var page: SideShelfCheck.Ancestor { .init(frame: screen, isScrollView: true) }
    var shelf: SideShelfCheck.Ancestor { .init(frame: CGRect(x: 0, y: 208, width: 375, height: 220), isScrollView: true) }
    /// The shelf's content, as wide as its three cards and more.
    var content: SideShelfCheck.Ancestor { .init(frame: CGRect(x: 16, y: 208, width: 700, height: 220), isScrollView: false) }
    /// The third album, 163 pt wide, at x 366: nine points of it on screen.
    let third = CGRect(x: 366, y: 210, width: 163, height: 210)

    func inThird(_ text: CGRect) -> CGRect? {
        SideShelfCheck.peekingCard(of: text, ancestors: [window, page, shelf, content,
                                                         .init(frame: third, isScrollView: false)], screen: screen)
    }

    @Test func textOfTheCardPeekingInPasses() {
        // "Neu", "Geiranger, Juli 2021", "14 Fotos" of the run.
        #expect(inThird(CGRect(x: 374, y: 218, width: 42, height: 22)) == third)
        #expect(inThird(CGRect(x: 366, y: 380, width: 142, height: 18)) == third)
        #expect(inThird(CGRect(x: 366, y: 400, width: 52, height: 16)) == third)
    }

    /// The outermost element of the card is the card: the badge on its photo and the text under
    /// it name the same card, so the audit's finding on the badge is matched to it.
    @Test func theCardIsTheOutermostElementThatHoldsTheText() {
        let body = CGRect(x: 366, y: 210, width: 163, height: 160)
        let card = SideShelfCheck.peekingCard(of: CGRect(x: 374, y: 218, width: 42, height: 22),
                                              ancestors: [window, page, shelf, content, .init(frame: third, isScrollView: false),
                                                          .init(frame: body, isScrollView: false)], screen: screen)
        #expect(card == third)
    }

    @Test func aShelfScrolledOnPeeksOnTheLeftToo() {
        let first = CGRect(x: -120, y: 210, width: 163, height: 203)
        let card = SideShelfCheck.peekingCard(of: CGRect(x: -120, y: 380, width: 142, height: 18),
                                              ancestors: [window, page, shelf, .init(frame: first, isScrollView: false)], screen: screen)
        #expect(card == first)
    }

    /// Text on screen is not the side check's business at all.
    @Test func textOnScreenIsNotRunningOff() {
        #expect(!SideShelfCheck.runsOffSide(CGRect(x: 16, y: 380, width: 142, height: 18), screen: screen))
        #expect(!SideShelfCheck.runsOffSide(CGRect(x: 0, y: 0, width: 375.5, height: 18), screen: screen))
        #expect(SideShelfCheck.runsOffSide(CGRect(x: 366, y: 380, width: 142, height: 18), screen: screen))
        #expect(SideShelfCheck.runsOffSide(CGRect(x: -3, y: 380, width: 142, height: 18), screen: screen))
        #expect(inThird(CGRect(x: 200, y: 380, width: 100, height: 18)) == nil)
    }

    /// A line wider than its card runs off the side by a layout fault: it fails as before.
    @Test func textWiderThanItsCardStillFails() {
        let card = CGRect(x: 200, y: 210, width: 163, height: 203)
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: 210, y: 380, width: 180, height: 18),
                                           ancestors: [window, page, shelf, .init(frame: card, isScrollView: false)],
                                           screen: screen) == nil)
    }

    /// A row as wide as the screen is not a card: its text running off the side is a fault.
    @Test func textOfARowAsWideAsTheScreenStillFails() {
        let row = CGRect(x: 0, y: 90, width: 375, height: 44)
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: 300, y: 100, width: 200, height: 20),
                                           ancestors: [window, page, .init(frame: row, isScrollView: false)], screen: screen) == nil)
    }

    /// A card that runs off the side of the page itself (no shelf of its own around it) is pushed
    /// off by its neighbours: a fault, not a peek.
    @Test func aCardCutByThePageItselfStillFails() {
        let card = CGRect(x: 300, y: 100, width: 163, height: 200)
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: 310, y: 250, width: 120, height: 18),
                                           ancestors: [window, page, .init(frame: card, isScrollView: false)], screen: screen) == nil)
    }

    /// A card that does not run off the same side as its text holds no peek.
    @Test func theCardMustRunOffTheSameSide() {
        let card = CGRect(x: -40, y: 210, width: 163, height: 203)
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: -30, y: 380, width: 142, height: 18),
                                           ancestors: [window, page, shelf, .init(frame: card, isScrollView: false)],
                                           screen: screen) == card)
        // The text runs off the right, the card holds it only on the left: not held, so no card.
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: 100, y: 380, width: 300, height: 18),
                                           ancestors: [window, page, shelf, .init(frame: card, isScrollView: false)],
                                           screen: screen) == nil)
    }

    /// A card as wide as the screen never fits once scrolled in: no peek.
    @Test func aCardWiderThanTheScreenStillFails() {
        let card = CGRect(x: 16, y: 210, width: 400, height: 203)
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: 300, y: 380, width: 100, height: 18),
                                           ancestors: [window, page, shelf, .init(frame: card, isScrollView: false)],
                                           screen: screen) == nil)
    }

    /// A shelf wider than the screen holds cards no swipe brings in whole: no peek (second review
    /// of the side check). So does a scroll view laid out off the side in another one.
    @Test func aShelfWiderThanTheScreenPassesNoCard() {
        let wide = SideShelfCheck.Ancestor(frame: CGRect(x: 0, y: 208, width: 500, height: 220), isScrollView: true)
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: 374, y: 218, width: 42, height: 22),
                                           ancestors: [window, page, wide, .init(frame: third, isScrollView: false)],
                                           screen: screen) == nil)
        #expect(SideShelfCheck.shelf([window, page, wide], screen: screen) == nil)
        #expect(SideShelfCheck.shelf([window, page, shelf], screen: screen) == shelf.frame)
        #expect(SideShelfCheck.shelf([window, page], screen: screen) == nil)
    }

    /// The tree may list a card's hidden texts beside the card instead of under it (its cover and
    /// texts are hidden from VoiceOver, the card's body speaks for them): then the card is found
    /// by its frame among the shelf's cards of the same snapshot.
    @Test func aTextBesideItsCardIsMatchedByFrame() {
        let text = CGRect(x: 366, y: 380, width: 142, height: 18)
        #expect(SideShelfCheck.peekingCard(of: text, ancestors: [window, page, shelf], cards: [third], screen: screen) == third)
        // Also when the text hangs under the page only.
        #expect(SideShelfCheck.peekingCard(of: text, ancestors: [window, page], cards: [third], screen: screen) == third)
        // Without a card that holds it: fails as before.
        #expect(SideShelfCheck.peekingCard(of: text, ancestors: [window, page, shelf], cards: [], screen: screen) == nil)
        // A card on screen holds no peek.
        let onScreen = CGRect(x: 200, y: 210, width: 163, height: 210)
        #expect(SideShelfCheck.peekingCard(of: CGRect(x: 210, y: 380, width: 180, height: 18), ancestors: [window, page, shelf],
                                           cards: [onScreen], screen: screen) == nil)
    }

    /// Only an element of a shelf narrower than the screen is a card for the match by frame.
    @Test func aShelfCardIsNarrowerThanTheScreenAndInAShelf() {
        #expect(SideShelfCheck.isShelfCard(third, ancestors: [window, page, shelf], screen: screen))
        #expect(!SideShelfCheck.isShelfCard(third, ancestors: [window, page], screen: screen))
        #expect(!SideShelfCheck.isShelfCard(CGRect(x: 16, y: 208, width: 700, height: 220), ancestors: [window, page, shelf], screen: screen))
    }

    /// The next card of the globe's row begins to peek in at x 357, its words at 375, where the screen ends (Mac run 51212782050): beside
    /// the screen. A text with any part of it on screen is not, nor one that a layout pushed out of a page.
    @Test func aTextOfARowWhollyBesideTheScreenIsNotSeen() {
        let row = CGRect(x: 0, y: 523, width: 375, height: 128)
        func beside(_ x: CGFloat, _ y: CGFloat = 597, width: CGFloat = 154, rows: [CGRect]? = nil) -> Bool {
            SideShelfCheck.isBeside(CGRect(x: x, y: y, width: width, height: 26), rows: rows ?? [row], screen: screen)
        }
        #expect(beside(375) && beside(-160))
        #expect(!beside(374) && !beside(-153) && !beside(46, width: 213))
        // Under or above the row, and with no row on the screen at all.
        #expect(!beside(380, 300) && !beside(380, 640) && !beside(380, 510) && !beside(375, rows: []))
        // An element that is gone has no frame: nothing says where it was.
        let top = CGRect(x: 0, y: 0, width: 375, height: 200)
        #expect(!SideShelfCheck.isBeside(.zero, rows: [top], screen: screen))
    }

    /// Only a low scroll view from side to side is a row: a page, a list or a scroll view beside the screen is not.
    @Test func aRowIsLowAndOnScreenFromSideToSide() {
        #expect(SideShelfCheck.isRow(CGRect(x: 0, y: 523, width: 375, height: 128), screen: screen))
        #expect(SideShelfCheck.isRow(CGRect(x: 0, y: 475, width: 375, height: 172), screen: screen))
        #expect(!SideShelfCheck.isRow(screen, screen: screen))
        #expect(!SideShelfCheck.isRow(CGRect(x: 0, y: 200, width: 375, height: 467), screen: screen))
        #expect(!SideShelfCheck.isRow(CGRect(x: 60, y: 523, width: 375, height: 128), screen: screen))
        #expect(!SideShelfCheck.isRow(CGRect(x: 0, y: 700, width: 375, height: 128), screen: screen))
        #expect(!SideShelfCheck.isRow(.zero, screen: screen) && !SideShelfCheck.isRow(CGRect(x: 0, y: 0, width: 375, height: 100), screen: .zero))
    }

    /// The globe fills the screen as one labelled picture; its cards lie on it, their words are not drawn in it. The preview of a shared
    /// picture is narrower than the screen or low.
    @Test func aPictureThatFillsTheScreenExcusesNothing() {
        #expect(!SideShelfCheck.speaksForItsWords(screen, screen: screen))
        #expect(!SideShelfCheck.speaksForItsWords(CGRect(x: 0, y: 64, width: 375, height: 603), screen: screen))
        #expect(!SideShelfCheck.speaksForItsWords(CGRect(x: -40, y: -20, width: 455, height: 700), screen: screen))
        #expect(SideShelfCheck.speaksForItsWords(CGRect(x: 60, y: 120, width: 255, height: 453), screen: screen))
        #expect(SideShelfCheck.speaksForItsWords(CGRect(x: 0, y: 120, width: 375, height: 250), screen: screen))
        #expect(!SideShelfCheck.speaksForItsWords(CGRect(x: 60, y: 120, width: 79, height: 200), screen: screen))
    }

    /// The audit names an element by its frame only: it matches a card noted in the tree when
    /// it runs off the side and lies in that card.
    @Test func theAuditsFindingMatchesTheCardItLiesIn() {
        let cards = [third]
        #expect(SideShelfCheck.inPeekingCard(CGRect(x: 374, y: 218, width: 42, height: 22), cards: cards, screen: screen))
        // On screen: the audit's finding counts as before.
        #expect(!SideShelfCheck.inPeekingCard(CGRect(x: 24, y: 218, width: 42, height: 22), cards: cards, screen: screen))
        // Off the side but in no card noted: counts as before.
        #expect(!SideShelfCheck.inPeekingCard(CGRect(x: 374, y: 600, width: 42, height: 22), cards: cards, screen: screen))
        #expect(!SideShelfCheck.inPeekingCard(CGRect(x: 374, y: 218, width: 42, height: 22), cards: [], screen: screen))
    }

    /// The globe's year button (nightly run 51261275913): the menu „Jahr“ and in it UIKit's button of the same size, without a name.
    @Test func theButtonInsideAMenuIsNotAButtonWithoutAName() {
        let year = CGRect(x: 28, y: 471, width: 107, height: 44)
        let menu = SideShelfCheck.Ancestor(frame: year, isScrollView: false, isNamedButton: true)
        #expect(SideShelfCheck.isMenusOwnButton(year, ancestors: [window, menu]))
        #expect(SideShelfCheck.isMenusOwnButton(year.offsetBy(dx: 0.3, dy: 0), ancestors: [window, menu]))
        // Any other button without a name is a failure: alone, in a button without a name, smaller than the button around it.
        #expect(!SideShelfCheck.isMenusOwnButton(year, ancestors: []))
        #expect(!SideShelfCheck.isMenusOwnButton(year, ancestors: [menu, window]))
        #expect(!SideShelfCheck.isMenusOwnButton(year, ancestors: [window, .init(frame: year, isScrollView: false)]))
        #expect(!SideShelfCheck.isMenusOwnButton(year.insetBy(dx: 10, dy: 0), ancestors: [window, menu]))
    }
}
