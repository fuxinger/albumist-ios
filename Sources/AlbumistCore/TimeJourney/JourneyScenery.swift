import Foundation

/// Which photos the journey may show (A195): „Nur `PreviewRank` .photo mit sicher erkannter Landschaft, Stadt oder Bauwerk, keine
/// Menschen. Im Zweifel nicht.“ It plays by itself, large and without a look beforehand, perhaps with others watching, and the
/// app recognises only sensitive papers, no intimate pictures: so the choice is narrow.
///
/// Measured 24.12.2026 with Vision's labels on 998 free travel photos looked at by people (A139, the part for developing): 154 pass.
/// None of them is of people, four have some in the background; 91 of 100 are clearly of a landscape, a sight or a building, the
/// others partly.
public enum JourneyScenery {
    /// From this confidence on a landscape or a building is sure.
    static let sure = 0.6
    /// From this confidence on another subject takes the photo out.
    static let other = 0.3
    /// Vision keeps no label below this (`VisionAnalyzer`): any trace of a person takes the photo out. At this value the labels
    /// find 99.6 of 100 photos of people, and 86 of 100 with people in the background.
    static let trace = 0.1

    /// Landscapes, towns and buildings by the names Vision has for them (`ImageTaxonomy`, `taxonomyUsesKnownIdentifiers`).
    public static let scenery: Set<String> = [
        "beach", "shore", "ocean", "island", "coral_reef", "cliff", "mountain", "hill", "canyon", "glacier", "volcano", "waterfall", "desert",
        "sand_dune", "lake", "river", "waterways", "forest", "jungle", "sunset_sunrise", "skyscraper", "cityscape", "building", "tower", "castle",
        "bridge", "arch", "dome", "monument", "ruins", "lighthouse", "windmill", "pyramid", "harbour", "pier", "ferris_wheel", "rice_field",
        "vineyard", "clock_tower", "belltower", "water_body", "creek", "aurora", "geyser", "cave", "stadium",
    ]
    public static let people: Set<String> = ["people", "adult", "child", "baby", "teen", "crowd"]
    /// Private or sad: any trace takes the photo out, as with people. Costs none of the 154. So does a trace of a paper: a boarding pass
    /// held up before the tower shows a name and a code, and nothing is read before the journey (Z785). Costs none of the 607 that pass
    /// among 4,995 free travel photos (30.12.2026).
    public static let privateSubjects: Set<String> = [
        "grave", "hospital", "medicine", "swimsuit", "sunbathing", "swimming", "bath", "bathroom", "bathroom_room", "bathrobe", "toilet_seat", "bed",
        "bedroom", "wedding", "wedding_dress", "military_uniform",
        "document", "receipt", "printed_page", "envelope", "ticket", "credit_card", "passport", "checkbook",
    ]
    public static let otherSubjects: Set<String> = [
        "animal", "food", "tableware", "vehicle", "machine", "sign", "utensil", "furniture", "interior_room", "train", "track_rail",
        "screenshot", "container", "toy",
    ]

    /// Whether the journey may show the photo.
    public static func shows(_ analysis: ContentAnalysis, of asset: AssetSnapshot) -> Bool {
        guard analysis.failedAttempts == nil, analysis.faces.isEmpty, analysis.animals.isEmpty, analysis.isUtility != true else { return false }
        var facts = AssetFacts(asset: asset, looksLikeDocument: analysis.isPaper(textRead: false), contentKnown: analysis.utilityCheckFailed != true)
        facts.aestheticsScore = analysis.aestheticsScore
        guard PreviewRank(facts) == .photo, let score = analysis.aestheticsScore, score >= PreviewPicker.poorScore else { return false }
        var isSure = false
        for label in analysis.labels {
            let isTrace = label.confidence >= trace || label.isPrecise == true
            if isTrace, people.contains(label.identifier) || privateSubjects.contains(label.identifier) { return false }
            if otherSubjects.contains(label.identifier), label.confidence >= other { return false }
            if scenery.contains(label.identifier), label.confidence >= sure { isSure = true }
        }
        return isSure
    }

    /// Which of a year's photos stands in front: the better picture by Vision, upright ones before wide ones („Hochkant bevorzugen“).
    public static func rank(_ analysis: ContentAnalysis, of asset: AssetSnapshot) -> Double {
        (analysis.aestheticsScore ?? 0) + (asset.orientation == .landscape ? 0 : 0.5) + (asset.isFavorite ? 0.25 : 0)
    }
}
