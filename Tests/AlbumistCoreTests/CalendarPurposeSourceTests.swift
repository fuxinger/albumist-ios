import Foundation
import Testing
import AlbumistTestSupport

/// iOS ends an app that asks for the calendar without its purpose text, and a text without the question would tell of a widget that is gone
/// (A254, E30-203; second check of 29.12.2026, K5). Nothing builds or fails without it, so both are compared here.
@Suite("The calendar: the text and the question go together")
struct CalendarPurposeSourceTests {
    private static let key = "NSCalendarsFullAccessUsageDescription"

    @Test("The text is there in German and English exactly when the app asks")
    func bothOrNeither() throws {
        let asking = try AppSource.swiftFiles(under: "App/Albumist").filter { AppSource.code(try AppSource.read($0)).contains("requestFullAccessToEvents") }
        let project = try AppSource.read("App/project.yml"), catalog = try AppSource.read("App/Albumist/Resources/InfoPlist.xcstrings")
        #expect(project.contains("        \(Self.key): \"") == !asking.isEmpty, "\(asking)")
        #expect(catalog.contains("\"\(Self.key)\"") == !asking.isEmpty, "\(asking)")
    }
}
