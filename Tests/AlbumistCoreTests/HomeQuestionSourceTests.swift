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
        #expect(restored.upperBound < slot.lowerBound && slot.upperBound < rechecked.lowerBound)
        // `StartTopCards`, which the page draws before everything else but the big trip's photo (A204): first on the sheet.
        let top = try #require(AppSource.body(of: ["struct StartTopCards", "var body: some View"], in: overview))
        #expect(top.contains("HomeQuestionSlot()"))
        let page = try Self.code("App/Albumist/Views/Start/StartSections.swift")
        let body = try #require(AppSource.body(of: ["struct StartSections", "var body: some View"], in: page))
        let drawn = try #require(body.firstRange(of: /\n +top\n/)), sections = try #require(body.range(of: "ForEach(trips)"))
        #expect(drawn.upperBound < sections.lowerBound)
        #expect(overview.components(separatedBy: "HomeQuestionSlot()").count == 2)
    }

    /// "Stimmt" chooses the home Albumist found from the day shown on the card (`chooseHome`, so the photos of the
    /// past up to that day are repaired too); not `confirmDetectedHome`, which holds only from the tap (Bau thread
    /// 16.12.2026). The other answers go through the calls of "Dein Zuhause" and of the question on a trip. The year is
    /// turned on the card itself, so no sheet of "Dein Zuhause" opens for it.
    @Test func theAnswersAreTheSettingsOwn() throws {
        let model = Self.squeezed(try Self.code(Self.model))
        #expect(model.contains("awaitself.chooseHome(candidate,since:since)"))
        #expect(model.contains("awaitself.chooseNoHome()"))
        #expect(model.contains("awaitself.answerRecurringPlace(oftenHere,at:candidate.center,name:name)"))
        #expect(!model.contains("confirmDetectedHome"))
        let card = Self.squeezed(try Self.code(Self.card))
        #expect(!card.contains("confirmDetectedHome") && !card.contains("model.chooseHome("))
        #expect(card.contains("HomePlacePicker(purpose:.current)"))
        #expect(!card.contains("HomeSinceSheet("))
    }

    /// The title asks "Dein Zuhause?" beside the house in the app's tile (Fuchs 17.12.2026: „Dein Zuhause? Mit einem
    /// schöneren Haus Icon“; before "Ist das dein Zuhause?" beside the outline of a house), and one sentence says what
    /// the answer does („Das reicht : Fotos von deinem Zuhause werden nicht als Reise abgelegt.“). The place card wears
    /// the same tile.
    @Test func theTitleAndItsOneSentence() throws {
        let card = Self.squeezed(try Self.code(Self.card, keepStrings: true))
        #expect(card.contains("Label{Text(\"DeinZuhause?\")}icon:{IconTile(systemName:\"house.fill\",tint:Theme.accent)}"))
        #expect(card.contains("icon:{IconTile(systemName:\"mappin.and.ellipse\",tint:Theme.accent)}"))
        #expect(card.contains("Text(\"FotosvondeinemZuhausewerdennichtalsReiseabgelegt.\")"))
        #expect(!card.contains("IstdasdeinZuhause?") && !card.contains("systemImage:\"house\""))
    }

    /// The home by its town alone, no radius on the card (Fuchs 17.12.2026: „Nur München obwohl es München und Umgebung
    /// ist“; before "München und Umgebung", for a few hours "Umkreis 30 km" under it). How far around, the footer of
    /// "Dein Zuhause" says, from the trip detection's radius (before "etwa 30 km" as a fixed text).
    @Test func theHomeIsItsTownAlone() throws {
        let texts = Self.squeezed(try Self.code("App/Albumist/Views/HomeSettingsView.swift", keepStrings: true))
        #expect(texts.contains("iflettown=name.town{returntown}"))
        #expect(texts.contains("staticletradiusMeters=TripDetector.Configuration().homeRadiusMeters"))
        #expect(texts.contains("Text(\"FotosimUmkreisvon\\(HomeText.radiusKilometers)kmumdeinZuhause"))
        #expect(!texts.contains("undUmgebung") && !texts.contains("etwa30km") && !texts.contains("Umkreis\\(radiusKilometers)km"))
        let card = Self.squeezed(try Self.code(Self.card, keepStrings: true))
        #expect(card.contains("Text(HomeText.area(candidate.components)).font(.title2.weight(.bold))"
                              + ".fixedSize(horizontal:false,vertical:true).accessibilityIdentifier(\"homeQuestion.place\")"))
        #expect(!card.contains("Umkreis") && !card.contains("HomeText.radius"))
    }

    /// At the largest text both cards' titles put their tile above the words at the leading edge (UI run 49932779919:
    /// the house took a column of its own beside the title), and "Seit September" stands above its wheel at the leading
    /// edge instead of beside it.
    @Test func theLargestTextStaysAtTheLeadingEdge() throws {
        let card = Self.squeezed(try Self.code(Self.card, keepStrings: true))
        #expect(card.components(separatedBy: ".labelStyle(WholeWordsLabelStyle(alignment:.leading))").count == 3)
        #expect(card.contains("typeSize.isAccessibilitySize?AnyLayout(VStackLayout(alignment:.leading,spacing:0))"
                              + ":AnyLayout(HStackLayout(alignment:.center,spacing:Theme.Spacing.s))layout{Text(\"Seit\\(month)\")"))
    }

    /// "Seit September 2023" is on the card before "Stimmt": the month proposed from the photos, the year on Apple's
    /// wheel right there (Fuchs 17.12.2026: „Seit September 2023 aber man kann die Jahre direkt dort scrollen“; before a
    /// sheet behind "Seit …"), only years whose month has begun (`HomeQuestion.sinceYears`), turnable only while the
    /// answers can be given. "Stimmt" waits for the proposal and stores the day of the year shown (`sinceDay`).
    @Test func theYearTurnsOnTheCardBeforeStimmt() throws {
        let squeezed = Self.squeezed(try Self.code(Self.card, keepStrings: true))
        #expect(squeezed.contains("letmonth=proposedDay.formatted(.dateTime.month(.wide))"))
        #expect(squeezed.contains("letday=awaitmodel.homeStayStart(candidate)"))
        #expect(squeezed.contains("HomeQuestion.sinceDay(proposed:$0,year:turnedYear(for:candidate),calendar:.current)"))
        #expect(squeezed.contains("years:HomeQuestion.sinceYears(proposed:proposedDay,now:.now,calendar:.current)"))
        #expect(squeezed.contains("label:String(localized:\"Seit\\(month)\"),identifier:\"homeQuestion.since\").disabled(!canAnswer)"))
        let wheel = Self.squeezed(try Self.code("App/Albumist/Views/Start/YearWheel.swift"))
        #expect(wheel.contains("letpicker=UIPickerView()") && wheel.contains("picker.accessibilityIdentifier=identifier"))
        #expect(wheel.contains("picker.isUserInteractionEnabled=enabled") && wheel.contains("guardenabledelse{"))
        #expect(squeezed.contains(".disabled(!canAnswer||since==nil)"))
        let row = try #require(squeezed.range(of: "sinceRow(proposedDay,of:candidate)"))
        let answers = try #require(squeezed.range(of: "answers(candidate,since:since)"))
        #expect(row.upperBound < answers.lowerBound)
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

    /// „Bist du öfter in …?“: its two answers under each other at every size, each as wide as the card, as on the trip
    /// card (Fuchs 17.12.2026 on his iPhone: „Beim rechten Button ist der Text abgeschnitten“): side by side „Nein, das
    /// sind Reisen“ did not fit on one line even at the standard size. That nothing on the card is cut, the screen check
    /// draws (`ScreenImageTests.thePlaceQuestionKeepsItsAnswersWhole`).
    @Test func theAnswersAboutAPlaceStandUnderEachOther() throws {
        let card = Self.squeezed(try Self.code(Self.card, keepStrings: true))
        let start = try #require(card.range(of: "privatestructHomeQuestionPlaceCard:View{"))
        let end = try #require(card.range(of: "privatestructHomeQuestionWorking:View{"))
        let place = String(card[start.upperBound..<end.lowerBound])
        #expect(place.contains("privatefuncanswers(_name:String)->someView{VStack(alignment:.leading,spacing:Theme.Spacing.s){"
                               + "VStack(spacing:Theme.Spacing.s){Button(\"Ja,dabinichöfter\")"))
        #expect(place.contains(".accessibilityIdentifier(\"homeQuestion.oftenHere.no\")}.buttonStyle(CardActionButtonStyle())"
                               + ".environment(\\.cardActionFillsWidth,true)"))
        #expect(!place.contains("HStackLayout") && !place.contains("HStack("))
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
