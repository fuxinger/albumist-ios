#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// What the check of the strangers' libraries found (A243). It leaves the iPhone only encrypted (`OwnerEnvelope`), as the self-test's own report.
/// In it: what Vision answered, the suggestions with their photos, covers and film photos, and the self-test's report on each library. Never in
/// it: a picture, a word that stands on one, or anything of Fuchs' own library.
struct OwnerStrangersResult: Codable, Equatable {
    static let schema = "albumist-strangers-result/1"

    var schema = Self.schema
    var id: String
    var made: Date
    var app: OwnerReport.App
    var libraries: [Library]
    var stretches: [OwnerStrangersStretch]

    struct Library: Codable, Equatable {
        var id: String
        /// Every photo of the list, in its order.
        var photos: [String]
        var looks: [Look]
        var suggestions: [Suggestion]
        /// Its photos are numbers in the order of time, as in every report.
        var report: OwnerReport
        /// How long the app's analysis took with all answers there.
        var analysisSeconds: Double
    }

    /// One picture, named as the answers from the Macs are (`a227-looks/1`), but for the text: only how much there was and of what kind.
    struct Look: Codable, Equatable {
        var n: String
        var w: Int
        var h: Int
        var l: [Label]
        var s: Double?
        var u: Bool?
        var t: Text?
        var q: Bool?
        var o: String?
        var e: String?
        var ms: Int
    }

    struct Suggestion: Codable, Equatable {
        var kind: String
        var title: String
        var photos: [String]
        /// The photos its cover would try, the best first, at most five.
        var covers: [String]
        /// nil: no trip, or none with a place on the map.
        var film: Film?
    }

    struct Film: Codable, Equatable {
        var plays: Bool
        var places: Int
        var stops: Int
        var shown: [String]
        /// Photos of the trip it passes over as unfit.
        var left: Int
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // What is no number never costs the whole report (`AlbumistStore`).
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "+inf", negativeInfinity: "-inf", nan: "nan")
        return try encoder.encode(self)
    }
}

extension OwnerStrangersResult.Look {
    struct Label: Codable, Equatable {
        var i: String
        var c: Double
        var p: Bool
    }

    struct Text: Codable, Equatable {
        var lines: Int
        var letters: Int
        var codes: Int
        /// `DocumentType`.
        var document: String?
        /// Something on it is not to be shown (`TextMinimizer`).
        var sensitive: Bool
    }

    init(_ answer: OwnerStrangersAnswer) {
        n = answer.photo.id
        (w, h) = (answer.width, answer.height)
        l = answer.labels.map { Label(i: $0.name, c: $0.confidence, p: $0.isPrecise) }
        (s, u) = (answer.beauty, answer.isUtility)
        t = answer.text.map { text in
            Text(lines: text.words.split(separator: "\n").count, letters: text.words.count, codes: text.codes.count,
                 document: DocumentAnalyzer().analyze(text: text.words)?.type.rawValue, sensitive: TextMinimizer.looksSensitive(text.words))
        }
        q = answer.text?.nothingOnPreview
        o = answer.text?.openCode?.rawValue
        e = answer.problem?.rawValue
        ms = answer.milliseconds
    }
}
#endif
