import SwiftUI

/// Whose work tells how near the things in a photo are (the trip film's photo swing, `FilmSwingMaker`), and its license: Apache 2.0
/// asks that everyone who gets the model gets a copy of it (App/Models/LICENSE-DepthAnythingV2.txt).
struct DepthModelLicenseRow: View {
    var body: some View {
        NavigationLink { DepthModelLicenseView() } label: {
            Text("Tiefe in Fotos: Depth Anything V2 Small, von Apple für das iPhone aufbereitet (Apache-Lizenz 2.0).")
                .font(.footnote).foregroundStyle(.noteText)
        }
        .accessibilityIdentifier("settings.about.depthLicense")
    }
}

private struct DepthModelLicenseView: View {
    var body: some View {
        ScrollView {
            // As its authors wrote it, so in English.
            Text(verbatim: Self.license)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.locale, Locale(identifier: "en"))
                .padding(Theme.Spacing.l)
        }
        .navigationTitle("Lizenz")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Its lines without the margin they are printed with, so they fit the iPhone.
    private static let license: String = {
        guard let file = Bundle.main.url(forResource: "LICENSE-DepthAnythingV2", withExtension: "txt"),
              let text = try? String(contentsOf: file, encoding: .utf8) else { return "https://www.apache.org/licenses/LICENSE-2.0" }
        return paragraphs(of: text)
    }()

    /// A paragraph on one line each: the iPhone breaks it where its screen ends.
    static func paragraphs(of text: String) -> String {
        text.components(separatedBy: "\n\n").map { part in
            part.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
