import Foundation
import Testing
@testable import AlbumistCore

/// The learned album rule (A183, E30-149) against values worked out without the app's code (`AlbumRuleReference`).
@Suite("The learned album rule on real photos")
struct AlbumRuleTests {
    /// Before the rule was built in: the app's rule until then is the one the reference values compare with.
    @Test("The rule until A183 gives what the reference says of it, in every category")
    func todayIsTheReference() throws {
        let reference = try AlbumRuleReference.stored()
        #expect(reference.photos.count == 302)
        for photo in reference.photos {
            #expect(AlbumRuleReference.words(ImageTaxonomy.categories(from: photo.observations)) == photo.today, "photo \(photo.nr)")
        }
    }
}
