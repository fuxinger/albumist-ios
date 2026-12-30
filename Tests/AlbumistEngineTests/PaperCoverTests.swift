import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore

/// Covers, previews and the film leave out papers: receipts, documents, signs. Until E30-149 Vision's utility flag alone said what one
/// is, and 60 of 1,000 good travel photos never showed. Now the learned rule says it (`ContentAnalysis.isPaper`), and a photo without
/// any text is told from an ID whose text is not stored (`TextResult.nothingOnIt`). Every row of the plan's table, on the real photos of
/// the reference and through what the pipeline stores.
@Suite("Papers on covers and in the film (E30-149)")
struct PaperCoverTests {
    typealias Photo = AlbumRuleReference.Photo

    /// What the text step stored: nothing yet; what it read, with a code beside it or not; the same as a build before E30-149 stored it.
    enum Text {
        case unread
        case read(String, codes: [String] = [])
        case old(String)

        var result: TextResult? {
            switch self {
            case .unread: return nil
            case .read(let raw, let codes):
                var result = Self.stored(raw)
                result.nothingOnIt = raw.isEmpty && codes.isEmpty
                return result
            case .old(let raw): return Self.stored(raw)
            }
        }

        private static func stored(_ raw: String) -> TextResult {
            TextResult(text: TextAnalysis(text: TextMinimizer.storable(raw), source: .original), document: DocumentAnalyzer().analyze(text: raw))
        }
    }

    static let passport = "REISEPASS PASSPORT\nName/Surname MUSTERMANN\nVornamen/Given names MAX\nGeburtsdatum/Date of birth 01.01.1980"
    static let secrets = [passport, "WLAN-Kennwort: geheim123", "Ihre PIN: 4711"]

    static func facts(_ content: ContentAnalysis, _ text: Text = .unread, screenshot: Bool = false, video: Bool = false) -> AssetFacts {
        let asset = AssetSnapshot(id: "x", kind: video ? .video : .image, subtypes: screenshot ? .screenshot : [],
                                  creationDate: Date(timeIntervalSince1970: 1_750_000_000))
        return FactsAssembler.assemble(assets: [asset], places: [:], contents: ["x": content], texts: text.result.map { ["x": $0] } ?? [:],
                                       trips: [], frequentPlaces: [], groups: [], inventory: CollectionInventory([]))[0]
    }

    static func rank(_ content: ContentAnalysis, _ text: Text = .unread) -> PreviewRank { PreviewRank(facts(content, text)) }

    /// The photos of the reference that were a paper (`today`) and are one now (`new`).
    static func photos(today: Bool, new: Bool) throws -> [Photo] {
        try AlbumRuleReference.stored().photos.filter { $0.paperToday == today && isPaper($0) == new }
    }

    /// By the rule, or in doubt: the one photo of the reference with Vision's flag and a trace of `document` that the rule does not see
    /// (0.11, a cat; Z596).
    static func isPaper(_ photo: Photo) -> Bool { photo.paperNew || photo.nr == 64 }

    // MARK: The rule

    @Test("Every photo is a paper or none as the reference says, before and now")
    func papersAreTheReference() throws {
        let photos = try AlbumRuleReference.stored().photos
        for photo in photos {
            #expect(photo.content.isDocumentLike == photo.paperToday, "photo \(photo.nr)")
            #expect(photo.content.isPaper(textRead: true) == Self.isPaper(photo), "photo \(photo.nr)")
            // Until its text is read, no photo leaves the papers.
            #expect(photo.content.isPaper(textRead: false) == (photo.paperToday || photo.paperNew), "photo \(photo.nr)")
        }
        #expect(photos.count { $0.paperToday && !$0.paperNew } == 13 && photos.count { !$0.paperToday && $0.paperNew } == 15)
    }

    /// Z596: a bank card on a desk, `document` 0.15 beside the furniture. The rule took it for a room, and a digit read wrong for no card.
    @Test("What may be a document is one, once Vision calls the picture useful rather than memorable",
          arguments: ["document", "receipt", "printed_page", "envelope", "ticket"])
    func cardInARoom(_ label: String) {
        var room = ContentAnalysis(labels: [LabelScore("interior_room", 0.8), LabelScore("furniture", 0.8), LabelScore("table", 0.6)],
                                   aestheticsScore: 0.4, isUtility: true)
        #expect(!room.isPaper(textRead: true) && Self.rank(room, .read("")) == .photo)
        room.labels.append(LabelScore(label, 0.15))
        for text in ["", "4012 8888 8B88 1881", "HOTEL SONNE"] { #expect(Self.rank(room, .read(text)) == .sensitive, "\(text)") }
        // A picture Vision finds memorable stays one: a street with a sign far away.
        room.isUtility = false
        #expect(!room.isPaper(textRead: true))
    }

    @Test("Text that may be a card's, an ID's or a key's hides a photo the rule takes for none", arguments: [
        "4012 8888 8B88 1881", "MUSTERMANN\nERIKA\n12.08.1983 DEUTSCH\nBERLIN\n31.10.2029", "PERS0NALAUSWEIS", "Gesundheitskarte\nAOK\nX110411675",
        "WLAN-Netzwerkschlüssel (WPA2) 1234 5678 9012 3456 7890", "Safe Code 4711", "Code: 4711",
    ])
    func hiddenInDoubt(_ raw: String) throws {
        for photo in try Self.photos(today: true, new: false) {
            #expect(Self.rank(photo.content, .read(raw)) == .sensitive && Self.rank(photo.content, .old(raw)) == .sensitive, "photo \(photo.nr)")
        }
    }

    /// The utility check failed, a result from before a value was kept, or no label asked for: as before E30-149.
    @Test("Without one of Vision's answers a photo is what it was before")
    func missingAnswersChangeNothing() throws {
        for photo in try AlbumRuleReference.stored().photos {
            let whole = photo.content
            var noFlag = whole, noScore = whole, badScore = whole, endless = whole, noLabels = whole
            (noFlag.isUtility, noFlag.utilityCheckFailed, noScore.aestheticsScore) = (nil, true, nil)
            (badScore.aestheticsScore, endless.aestheticsScore, noLabels.labels) = (.nan, -.infinity, [])
            for content in [noFlag, noScore, badScore, endless, noLabels] {
                #expect(content.isPaper(textRead: true) == content.isDocumentLike, "photo \(photo.nr)")
                #expect(content.isPaper(textRead: false) == (content.isDocumentLike || content.hasTraceOfPaper), "photo \(photo.nr)")
            }
        }
    }

    @Test("A label of a document from 0.5 or of a card at any confidence makes a paper of any photo",
          arguments: [("document", 0.5, 0.49), ("receipt", 0.5, 0.49), ("printed_page", 0.5, 0.49), ("envelope", 0.5, 0.49), ("ticket", 0.5, 0.49),
                      ("credit_card", 0.01, nil), ("passport", 0.01, nil), ("checkbook", 0.01, nil)])
    func labelsOfPapers(_ label: String, enough: Double, tooLittle: Double?) throws {
        // A photo far from being a paper: what the weights say of the label alone does not matter.
        let lake = try #require(try Self.photos(today: false, new: false).min { $0.papersScore < $1.papersScore }).content
        func with(_ confidence: Double) -> ContentAnalysis {
            var content = lake
            content.labels.append(LabelScore(label, confidence))
            return content
        }
        #expect(!lake.isPaper(textRead: true) && with(enough).isPaper(textRead: true))
        if let tooLittle { #expect(!with(tooLittle).isPaper(textRead: true)) }
    }

    // MARK: The table

    /// A cat on a wooden floor, a motorbike, a sofa: a paper for Vision's flag alone.
    @Test("A good photo that was a paper shows once its text is read, and only then")
    func goodPhotosShow() throws {
        let photos = try Self.photos(today: true, new: false)
        #expect(!photos.isEmpty)
        for photo in photos {
            #expect(Self.rank(photo.content) == .sensitive, "photo \(photo.nr), never read")
            #expect(Self.rank(photo.content, .read("")) == .photo, "photo \(photo.nr), nothing on it")
            #expect(Self.rank(photo.content, .read("HOTEL SONNE")) == .photo, "photo \(photo.nr), a harmless text")
            #expect(Self.rank(photo.content, .old("HOTEL SONNE")) == .photo, "photo \(photo.nr), a harmless text read before")
            #expect(Self.rank(photo.content, .old("")) == .sensitive, "photo \(photo.nr), not looked at again yet")
            #expect(Self.rank(photo.content, .read("", codes: ["https://example.org"])) == .sensitive, "photo \(photo.nr), only a code")
        }
    }

    @Test("A photo whose text is withheld never shows, whatever the rule says", arguments: secrets)
    func withheldTextsStayHidden(_ raw: String) throws {
        #expect(TextMinimizer.storable(raw).isEmpty)
        for photo in try AlbumRuleReference.stored().photos {
            #expect(Self.rank(photo.content, .read(raw)) == .sensitive && Self.rank(photo.content, .old(raw)) == .sensitive, "photo \(photo.nr)")
        }
    }

    @Test("What is a paper by the rule never shows as a photo, a sign among them, also with nothing readable on it")
    func papersStayHidden() throws {
        for photo in try Self.photos(today: false, new: true) + Self.photos(today: true, new: true) {
            for text in [Text.unread, .read(""), .old("")] { #expect(Self.rank(photo.content, text) == .sensitive, "photo \(photo.nr)") }
            #expect(Self.rank(photo.content, .read("HOTEL SONNE")) == .sensitive, "photo \(photo.nr)")
        }
    }

    /// Build 36, a bank card among the previews, as today's results have it: with a score and labels. Glare, so nothing is readable.
    @Test("A bank card or an ID with glare stays hidden for its label alone",
          arguments: ["credit_card", "passport", "checkbook"], [("DKB\nVisa Debit\nMAX MUSTERMANN", true), ("", true), ("", false)])
    func cardsWithGlare(_ label: String, _ text: (raw: String, utility: Bool)) {
        let card = ContentAnalysis(labels: [LabelScore("wood_processed", 0.9), LabelScore(label, 0.1)], aestheticsScore: 0.5, isUtility: text.utility)
        #expect(Self.rank(card, .read(text.raw)) == .sensitive && Self.rank(card, .old(text.raw)) == .sensitive && Self.rank(card) == .sensitive)
    }

    /// Without a label or a score, as the pictures of build 36: hidden, also when nothing stood on it.
    @Test func aPictureTheRuleCannotJudgeStaysHidden() {
        for content in [ContentAnalysis(isUtility: true), ContentAnalysis(aestheticsScore: 0.5, isUtility: true)] {
            #expect([Text.unread, .read(""), .old("")].allSatisfy { Self.rank(content, $0) == .sensitive })
        }
        // The check failed: not looked at, as before.
        let failed = ContentAnalysis(labels: [LabelScore("lake", 0.9)], utilityCheckFailed: true)
        #expect(Self.rank(failed) == .unknown)
    }

    @Test("A poor photo is unfit, no paper; a screenshot without any text is a screenshot; a video is never read")
    func otherKinds() throws {
        let photo = try #require(try Self.photos(today: true, new: false).first)
        #expect(PreviewRank(Self.facts(photo.content, .read(""), screenshot: true)) == .document)
        #expect(PreviewRank(Self.facts(photo.content, .old(""), screenshot: true)) == .sensitive)
        #expect(PreviewRank(Self.facts(photo.content, video: true)) == .sensitive)
        let lake = ContentAnalysis(labels: [LabelScore("lake", 0.9), LabelScore("water", 0.9)], aestheticsScore: -0.6, isUtility: false)
        #expect(Self.rank(lake) == (lake.isPaper(textRead: true) ? .sensitive : .unfit))
    }

    // MARK: What stays

    /// But for a trace of a paper (Z785): one photo of the reference has one, `passport` 0.1.
    @Test("Whether a text is read still hangs on what it hung on before")
    func theTextStepReadsTheSame() throws {
        let asset = AssetSnapshot(id: "x", creationDate: Date(timeIntervalSince1970: 1_750_000_000))
        for photo in try AlbumRuleReference.stored().photos {
            #expect(photo.content.needsTextRecognition(for: asset) == (photo.paperToday || photo.nr == 302), "photo \(photo.nr)")
        }
    }

    /// A boarding pass before the tower (BEFUNDE Z785): Vision's `ticket` stays below 0.5, so nobody read it, and name and code could be the
    /// cover. Now it is read first; with nothing on it the photo comes back.
    @Test("A trace of a ticket, a letter or a card is read before the photo may be a cover",
          arguments: [("ticket", 0.1, true), ("receipt", 0.12, true), ("printed_page", 0.3, true), ("envelope", 0.2, true), ("credit_card", 0.1, true),
                      ("passport", 0.1, true), ("document", 0.3, true), ("document", 0.29, false)])
    func aTraceIsReadFirst(_ label: String, confidence: Double, isRead: Bool) throws {
        var tower = try #require(try Self.photos(today: false, new: false).min { $0.papersScore < $1.papersScore }).content
        #expect(Self.rank(tower) == .photo)
        tower.labels += [LabelScore("tower", 0.8), LabelScore(label, confidence)]
        #expect(tower.needsTextRecognition(for: AssetSnapshot(id: "x")) == isRead)
        #expect((Self.rank(tower) == .photo) == !isRead)
        guard isRead, !ContentAnalysis.cardLabels.contains(label) else { return }
        #expect(Self.rank(tower, .read("")) == .photo && Self.rank(tower, .read("EIFFEL")) == .photo)
        #expect(Self.rank(tower, .read("BOARDING PASS\nMUSTERMANN/ERIKA MS\nLH 1234  MUC CDG\nSEAT 12A", codes: ["M1MUSTERMANN/ERIKA"])) != .photo)
        for secret in Self.secrets { #expect(Self.rank(tower, .read(secret)) == .sensitive, "\(secret)") }
    }

    /// Read for a trace alone, the words of a sign make no paper of it: „Tickets“ held stations and mountains, and the hotel was missing
    /// in the film. A paper Vision sees as one, and a screenshot, keep theirs.
    @Test(arguments: ["Zug nach Hamburg\nGleis 5", "Gate 10 Boarding 14:30 Seat", "HOTEL SONNE\nUnterkunft", "Angebot: Material und Montage",
                      "Cafe Bar Roma\nAperitivo 18:00"])
    func aSignIsNoPaperForATrace(_ sign: String) {
        var mountain = ContentAnalysis(labels: [LabelScore("mountain", 0.9), LabelScore("ticket", 0.12)], aestheticsScore: 0.4, isUtility: false)
        #expect(mountain.needsTextRecognition(for: AssetSnapshot(id: "x")) && !mountain.isDocumentLike)
        let facts = Self.facts(mountain, .read(sign))
        #expect(facts.document == nil && facts.recognizedText == sign && PreviewRank(facts) == .photo)
        #expect(Self.facts(mountain, .read(sign), screenshot: true).document != nil)
        mountain.labels[1] = LabelScore("ticket", 0.6)
        #expect(Self.facts(mountain, .read(sign)).document != nil)
        // Facts without the image analysis, which has not looked yet or failed, keep what was read.
        let asset = AssetSnapshot(id: "x"), read = Text.read(sign).result.map { [asset.id: $0] } ?? [:]
        #expect(FactsAssembler.assemble(assets: [asset], places: [:], contents: [:], texts: read, trips: [], frequentPlaces: [], groups: [],
                                        inventory: CollectionInventory([]))[0].document != nil)
    }

    /// The journey runs before any text is read: what is no cover is not in it either.
    @Test func theJourneyShowsNoPapers() throws {
        let asset = AssetSnapshot(id: "x", creationDate: Date(timeIntervalSince1970: 1_750_000_000))
        let photos = try AlbumRuleReference.stored().photos, shown = photos.filter { JourneyScenery.shows($0.content, of: asset) }
        #expect(!shown.isEmpty && shown.allSatisfy { !$0.paperToday && !$0.paperNew })
        // A landscape beside a sign too small for the sign's own bar (0.3): the rule sees it.
        var sign = try #require(shown.max { $0.papersScore < $1.papersScore }).content
        sign.labels.append(LabelScore("passport", 0.1))
        #expect(!JourneyScenery.shows(sign, of: asset))
    }

    @Test func resultsOfOlderBuildsReadWithoutTheNewField() throws {
        let old = try JSONEncoder().encode(TextResult(text: TextAnalysis(text: "", source: .original)))
        #expect(String(bytes: old, encoding: .utf8)?.contains("nothingOnIt") == false)
        #expect(try JSONDecoder().decode(TextResult.self, from: old).nothingOnIt == nil)
        var new = TextResult(text: TextAnalysis(text: "", source: .original))
        new.nothingOnIt = true
        #expect(try JSONDecoder().decode(TextResult.self, from: JSONEncoder().encode(new)) == new)
    }
}
