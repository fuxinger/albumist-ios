import Foundation

/// The labels a picture is found by in the search and the rules (`AssetFacts.keywords`).
///
/// Every label Vision gives at least half its confidence (`floor`), except a few that are in
/// nearly every picture taken outside: those count only where Vision is very sure of them
/// (`subjectOnly`), so a search finds what a picture shows, not what is behind it. Fuchs'
/// iPhone 2.12.2026 (I-07): the search's tile "Himmel" held 2,640 of 14,552 photos, a strip of
/// sky above a street or a beach was enough.
public enum LabelKeywords {
    /// The confidence a label needs to be a keyword.
    public static let floor = 0.5

    /// Labels of what is behind most pictures taken outside, with the confidence each needs. A
    /// raw confidence means something different for every label (`LabelScore.isPrecise`), so
    /// where Vision's own calibration says the label is not sure, it does not count at any
    /// confidence; results stored before that was asked count by their confidence.
    public static let subjectOnly: [String: Double] = ["sky": 0.9, "blue_sky": 0.9, "cloudy": 0.9, "sky_other": 0.9]

    public static func keywords(of labels: [LabelScore]) -> Set<String> {
        Set(labels.lazy.filter(isKeyword).map(\.identifier))
    }

    static func isKeyword(_ label: LabelScore) -> Bool {
        guard let needed = subjectOnly[label.identifier] else { return label.confidence >= floor }
        return label.confidence >= needed && label.isPrecise != false
    }
}
