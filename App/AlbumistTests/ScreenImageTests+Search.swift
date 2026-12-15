import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// The search of the screen `searchResults` once before the screen is drawn (BEFUNDE Z34), in a
/// file of its own for the length of `ScreenImageTests.swift`.
extension ScreenImageTests {
    /// `typedSearch` has three words and one the search cannot place, so the search also asks
    /// Apple's on-device language model (`AppModel.search`, `SmartAssistant.searchKeywords`), which
    /// the simulators of the build line offer: the field shows the prompt for it ("e.g. barbecue at
    /// Grandma's last summer"). Its first answer in a test process took longer than the 6 s a screen
    /// waits for its content: three times the first variant read the page while it still said
    /// "Searching" (1.12., 9.12. and 15.12.2026, `en-light-375`, the last in run 49473904526); every
    /// later variant, each with a model of its own, had its results. So the search runs once here,
    /// on the screen's own model, with its time in the log: a first search that is really slow
    /// shows there and becomes a finding of its own.
    static func searchOnce(before screen: Screen, _ model: AppModel) async {
        guard screen == .searchResults else { return }
        let start = ContinuousClock.now
        _ = await model.searchSuggestions(for: typedSearch)
        _ = await model.search(typedSearch)
        print("SCREEN_SEARCH_FIRST \(Int(start.duration(to: .now) / .milliseconds(1))) ms for '\(typedSearch)'")
    }
}
