import Foundation
import Testing
import AlbumistTestSupport

/// The question after the first analysis on the start page (A154, Fuchs 16.12.2026: „gleich am Anfang bei der Analyse …
/// das zu Hause vorschlagen und abfragen ob das zuhause stimmt und auch gleich zum Beispiel Eltern als zweites abfragen
/// falls sinnvoll . Mit dem Hinweis das es in den Einstellungen eingetragen werden kann.“), read in the app's source (the
/// app is not built on Linux). When it asks and what each answer stores is `HomeQuestionTests`; the card on the iPhone
/// `WorldMapUITests.testWorldMapStartPageAsksForTheHome`.
@Suite("Home question: the card on the start page")
struct HomeQuestionSourceTests {
    static let card = "App/Albumist/Views/Start/HomeQuestionCard.swift"
    static let model = "App/Albumist/Model/AppModel+HomeQuestion.swift"

    static func code(_ path: String, keepStrings: Bool = false) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: keepStrings)
    }

    static func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// At the top of the start page, after the cards about a stopped plan and a restored backup (they say what happened
    /// to the user's albums), before everything else.
    @Test func itSitsAtTheTopOfTheStartPage() throws {
        let overview = try Self.code("App/Albumist/Views/OverviewView.swift")
        let slot = try #require(overview.range(of: "HomeQuestionSlot()"))
        let restored = try #require(overview.range(of: "RestoredFromBackupCard(restore: restore)"))
        let rechecked = try #require(overview.range(of: "RecheckedSuggestionsCard(count:"))
        let sections = try #require(overview.range(of: "StartSections("))
        #expect(restored.upperBound < slot.lowerBound && slot.upperBound < rechecked.lowerBound)
        #expect(slot.upperBound < sections.lowerBound)
        #expect(overview.components(separatedBy: "HomeQuestionSlot()").count == 2)
    }

    /// "Stimmt" chooses the home Albumist found from the day shown on the card (`chooseHome`, so the photos of the
    /// past up to that day are repaired too); not `confirmDetectedHome`, which holds only from the tap (Bau thread
    /// 16.12.2026). The other answers go through the calls of "Dein Zuhause" and of the question on a trip.
    @Test func theAnswersAreTheSettingsOwn() throws {
        let model = Self.squeezed(try Self.code(Self.model))
        #expect(model.contains("awaitself.chooseHome(candidate,since:since)"))
        #expect(model.contains("awaitself.chooseNoHome()"))
        #expect(model.contains("awaitself.answerRecurringPlace(oftenHere,at:candidate.center,name:name)"))
        #expect(!model.contains("confirmDetectedHome"))
        let card = Self.squeezed(try Self.code(Self.card))
        #expect(!card.contains("confirmDetectedHome") && !card.contains("model.chooseHome("))
        #expect(card.contains("HomePlacePicker(purpose:.current)"))
        #expect(card.contains("HomeSinceSheet(candidate:question.candidate,proposed:question.proposed)"))
    }

    /// The home by its town alone, the radius under it (Fuchs 17.12.2026 on the card: „wenn dann nur München als Vorschlag
    /// mit einem bestimmten Radius“; before "München und Umgebung"), read by VoiceOver as one ("München, Umkreis 30 km").
    /// The radius is the trip detection's, also in the footer of "Dein Zuhause" (before "etwa 30 km" as a fixed text).
    @Test func theHomeIsItsTownWithTheRadius() throws {
        let texts = Self.squeezed(try Self.code("App/Albumist/Views/HomeSettingsView.swift", keepStrings: true))
        #expect(texts.contains("iflettown=name.town{returntown}"))
        #expect(texts.contains("staticletradiusMeters=TripDetector.Configuration().homeRadiusMeters"))
        #expect(texts.contains("staticvarradius:String{String(localized:\"Umkreis\\(radiusKilometers)km\")}"))
        #expect(texts.contains("Text(\"FotosimUmkreisvon\\(HomeText.radiusKilometers)kmumdeinZuhause"))
        #expect(!texts.contains("undUmgebung") && !texts.contains("etwa30km"))
        let card = Self.squeezed(try Self.code(Self.card, keepStrings: true))
        let place = try #require(card.range(of: "Text(HomeText.area(candidate.components))"))
        let radius = try #require(card.range(of: "Text(HomeText.radius)"))
        let one = try #require(card.range(of: ".accessibilityElement(children:.combine).accessibilityIdentifier(\"homeQuestion.place\")"))
        #expect(place.upperBound < radius.lowerBound && radius.upperBound < one.lowerBound)
    }

    /// At the largest text both cards' titles put their symbol above the words at the leading edge, and "Seit …" reads
    /// from the leading edge (UI run 49932779919: the house took a column of its own beside „Ist das dein Zuhause?“,
    /// "Seit / September / 2023" stood in the middle of the card).
    @Test func theLargestTextStaysAtTheLeadingEdge() throws {
        let card = Self.squeezed(try Self.code(Self.card, keepStrings: true))
        #expect(card.components(separatedBy: ".labelStyle(WholeWordsLabelStyle(alignment:.leading))").count == 3)
        #expect(card.contains("Text(\"Seit\\(since.formatted(.dateTime.month(.wide).year()))\").multilineTextAlignment(.leading)"))
        #expect(card.contains("HStack(alignment:.firstTextBaseline,spacing:Theme.Spacing.xs){Text(\"Seit"))
    }

    /// The day the answer holds from is on the card before "Stimmt" ("Seit März 2019"), proposed from the photos and
    /// changeable; "Stimmt" waits for it.
    @Test func theDayIsShownBeforeStimmt() throws {
        let card = try Self.code(Self.card, keepStrings: true)
        let squeezed = Self.squeezed(card)
        #expect(card.contains("Text(\"Seit \\(since.formatted(.dateTime.month(.wide).year()))\")"))
        #expect(squeezed.contains("letday=awaitmodel.homeStayStart(candidate)"))
        #expect(squeezed.contains(".disabled(!canAnswer||since==nil)"))
        let since = try #require(card.range(of: "homeQuestion.since"))
        let confirm = try #require(card.range(of: "homeQuestion.confirm"))
        #expect(since.upperBound < confirm.lowerBound)
    }

    /// Every card says where an answer can be given or changed any time (Fuchs: „Mit dem Hinweis das es in den
    /// Einstellungen eingetragen werden kann.“). The home has no way to put it off („zwingen“), a place can be skipped,
    /// on a 44 pt area around its word (`HitTargetSourceTests`).
    @Test func theHintAndSkippingAPlace() throws {
        let card = try Self.code(Self.card, keepStrings: true)
        #expect(card.contains("Text(\"Du kannst es jederzeit in den Einstellungen unter „Dein Zuhause“ ändern.\")"))
        #expect(card.components(separatedBy: "HomeQuestionSettingsHint()").count == 3)
        #expect(!card.contains("Später"))
        let squeezed = Self.squeezed(card)
        #expect(squeezed.contains("model.skipPlaceQuestion(candidate)}label:{Text(\"Überspringen\").frame(minHeight:44,alignment:.leading)"))
    }

    /// A place is asked about by its town, never by the region alone ("Bist du öfter in Bayern?" would ask about a
    /// whole region): places without a town's name stay on their trips.
    @Test func placesOnlyByTheirTown() throws {
        let model = Self.squeezed(try Self.code(Self.model))
        #expect(model.contains("store.named(id,HomeName(components).town)"))
        #expect(model.contains("filter{!store.unnamed.contains($0.id)}"))
        #expect(!model.contains(".region"))
    }

    /// "Bewegung reduzieren" needs nothing of its own: the card has no animation or transition of its own, only the
    /// system's spinner. Its colours are the theme's and the system's, which have their "Kontrast erhöhen" forms.
    @Test func noMotionOfItsOwn() throws {
        let card = try Self.code(Self.card)
        for motion in ["withAnimation", ".animation(", ".transition(", "matchedGeometryEffect", "phaseAnimator", "keyframeAnimator"] {
            #expect(!card.contains(motion), "\(motion)")
        }
        #expect(!card.contains("Color(") && !card.contains(".opacity("))
    }

    /// UI runs see the card only when a test asks for it, and every launch begins the question afresh: the start page
    /// would change under every other test and its audits.
    @Test func uiRunsSeeItOnlyWhenAsked() throws {
        let model = Self.squeezed(try Self.code(Self.model))
        #expect(model.contains("guard!UITestSupport.isRunning||UITestSupport.asksHomeQuestionelse{returnnil}"))
        let switches = Self.squeezed(try Self.code("App/Albumist/Platform/UITestSwitches.swift", keepStrings: true))
        #expect(switches.contains("staticletasksHomeQuestion=flag(\"-AlbumistUITestHomeQuestion\")"))
        #expect(switches.contains("HomeQuestionStore.forgetForUITests()"))
    }

    /// Kept on this iPhone in the user defaults, never in the database (like the film offer): a value of a later version
    /// is not read and not written over.
    @Test func keptInTheUserDefaults() throws {
        let store = Self.squeezed(try Self.code("App/Albumist/Model/HomeQuestionStore.swift", keepStrings: true))
        #expect(store.contains("privatestaticletkey=\"start.homeQuestion\""))
        #expect(store.contains("question=.overforeign=true"))
        #expect(store.contains("guard!foreignelse{return}"))
    }
}
