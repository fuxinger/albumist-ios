import Foundation
import Testing
import AlbumistTestSupport

/// The three serious VoiceOver findings of senior review 4 (V-01 to V-03) and V-04, as the App
/// wires them: read as source, the App builds only on a Mac, and XCUITest cannot hear what
/// VoiceOver says. What only a device shows (the words heard, the focus) is on the review's list
/// for an iPhone with VoiceOver.
@Suite("VoiceOver: escape, waiting and announcements")
struct VoiceOverAnnouncementSourceTests {
    private static let world = "App/Albumist/Map/World/"

    private func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// V-01: the photo story never moves on or closes by itself with VoiceOver, its photo says
    /// place, date and position, VoiceOver's next never closes it, and escape does.
    @Test func thePhotoStoryWaitsForVoiceOver() throws {
        let source = try AppSource.read(Self.world + "PhotoStoryView.swift")
        let view = AppSource.code(try #require(AppSource.body(of: "struct PhotoStoryView", in: source)), keepStrings: true)
        #expect(view.contains("@Environment(\\.accessibilityVoiceOverEnabled) private var voiceOver"))
        // The clock asks the rule, with VoiceOver, before it moves on; and it starts again when VoiceOver comes on.
        let body = squeezed(AppSource.code(try #require(AppSource.body(of: ["struct PhotoStoryView", "var body: some View"], in: source))))
        #expect(body.contains(".task(id:StoryClock(index:index,voiceOver:voiceOver))"))
        #expect(body.contains("guardPhotoStoryStep.movesOnByItself(reduceMotion:reduceMotion,voiceOver:voiceOver,"))
        #expect(body.contains(".accessibilityAction(.escape){dismiss()}"))
        #expect(!view.contains("guard !reduceMotion"))

        // The photo: one adjustable image named by its page, and the bars say nothing of their own.
        let taps = AppSource.code(try #require(AppSource.body(of: ["struct PhotoStoryView", "private func taps("], in: source)),
                                  keepStrings: true)
        // Place and date in the value, read again after each swipe (Fable round 1, K5); one Text, no `Text + Text` (K3).
        #expect(taps.contains("let position = String(localized: \"Foto \\(index + 1) von \\(story.pages.count)\")"))
        #expect(taps.contains(".accessibilityValue(Text(verbatim: \"\\(page.title), \\(page.subtitle), \\(position)\"))"))
        #expect(!AppSource.code(source).contains(") + Text("))
        // Voice Control (K4).
        #expect(taps.contains(".accessibilityInputLabels([Text(\"Nächstes Foto\"), Text(\"Foto\")])"))
        #expect(taps.contains(".accessibilityAddTraits(.isImage)"))
        #expect(taps.contains(".accessibilityAdjustableAction"))
        #expect(taps.contains("\"worldmap.story.photo\""))
        // Every way VoiceOver moves on keeps the story open; only a seen tap closes after the last photo.
        #expect(AppSource.calls(of: "PhotoStoryStep.forward", in: taps).filter { $0.contains("closesAtEnd: true") }.count == 1)
        #expect(AppSource.calls(of: "PhotoStoryStep.forward", in: taps).filter { $0.contains("closesAtEnd: false") }.count == 3)
        #expect(squeezed(taps).contains(".accessibilityAction{go(PhotoStoryStep.forward(from:index,count:story.pages.count,closesAtEnd:false))}"))
        let bars = AppSource.code(try #require(AppSource.body(of: ["struct PhotoStoryView", "private var bars"], in: source)))
        #expect(bars.contains(".accessibilityHidden(true)"))
        // A name on the thumbnail is lost: it hides itself without a video length (`AssetThumbnail`).
        let thumbnail = try #require(view.range(of: "AssetThumbnail(id: page.photo"))
        let photo = try #require(view.range(of: "taps(page)", range: thumbnail.upperBound..<view.endIndex))
        #expect(!view[thumbnail.lowerBound..<photo.lowerBound].contains("accessibility"))
    }

    /// V-02: VoiceOver can always leave the map: escape on the map and on its sheet (back to the
    /// trips, then closed), and "Karte schließen" on every heading of the sheet.
    @Test func voiceOverCanAlwaysLeaveTheMap() throws {
        let map = try AppSource.read(Self.world + "WorldMapView.swift")
        let mapBody = squeezed(AppSource.code(try #require(AppSource.body(of: ["struct WorldMapView", "var body: some View"], in: map))))
        #expect(mapBody.contains(".accessibilityAction(.escape){ifplaying!=nil{stopFilm()}else{dismiss()}}"))
        #expect(mapBody.contains("onCloseMap:{dismiss()}"))

        let sheet = try AppSource.read(Self.world + "WorldMapSheet.swift")
        let sheetBody = squeezed(AppSource.code(try #require(AppSource.body(of: ["struct WorldMapSheet", "var body: some View"], in: sheet))))
        #expect(sheetBody.contains(".interactiveDismissDisabled().accessibilityAction(.escape){escape()}"))
        let escape = squeezed(AppSource.code(try #require(AppSource.body(of: ["struct WorldMapSheet", "private func escape()"], in: sheet))))
        #expect(escape == "{ifselection==.home{onCloseMap()}else{selection=.home}}")
        let header = AppSource.code(try #require(AppSource.body(of: ["struct WorldMapSheet", "private func header("], in: sheet)), keepStrings: true)
        #expect(header.contains(".accessibilityAction(named: Text(\"Karte schließen\")) { onCloseMap() }"))
        // Each part of the sheet starts with that heading (the parts: an extension of the sheet, for its length).
        let code = AppSource.code(sheet)
        for part in ["@ViewBuilder private var home", "@ViewBuilder private func country(", "@ViewBuilder private func tripView(",
                     "@ViewBuilder private func placeView("] {
            #expect(try #require(AppSource.body(of: ["extension WorldMapSheet", part], in: code)).contains("header("), "\(part)")
        }
    }

    /// V-03: the end of "Jetzt anlegen" and of "Rückgängig machen" is said as the result shows, in
    /// the result's words, and a stop with "Nicht alles hat geklappt" and its reason. Only said:
    /// the modifier changes nothing else.
    @Test func theEndOfARunIsSaid() throws {
        let source = try AppSource.read("App/Albumist/Views/PlanReviewView.swift")
        let body = AppSource.code(try #require(AppSource.body(of: ["struct PlanReviewView", "var body: some View"], in: source)))
        #expect(body.contains(".modifier(ExecutionAnnouncements(shown: shownResult))"))
        let shown = squeezed(AppSource.code(try #require(AppSource.body(of: ["struct PlanReviewView", "private var shownResult"], in: source))))
        #expect(shown == "{guardshow==nil,!model.execution.isRunningelse{returnnil}returnmodel.execution.finished?.id}")

        let said = AppSource.code(try #require(AppSource.body(of: "private struct ExecutionAnnouncements", in: source)), keepStrings: true)
        #expect(said.contains("ResultHeadline(receipt, plan: plan, albumistAlbums: model.albumistAlbums)"))
        #expect(said.contains("PlanReceipt(plan: plan, inventory: model.inventory)"))
        #expect(said.contains("ResultText.spoken(headline, failed: receipt.failedSteps, kept: ResultText.kept(receipt))"))
        #expect(said.contains("accessibilitySpeechAnnouncementPriority = .high"))
        #expect(said.contains("AccessibilityNotification.Announcement(spoken).post()"))
        // Only while on screen (Fable round 1, M1), by the rule tested in `ResultAnnouncementTests`.
        let squeezedSaid = squeezed(said)
        #expect(squeezedSaid.contains(".onAppear{onScreen=true}.onDisappear{onScreen=false}"))
        #expect(squeezedSaid.contains("guardResultAnnouncement.saysResult(old:old,new:new,onScreen:onScreen)"))
        // A failure once per event, by whichever screen shows it (M2, `ErrorAnnouncer`).
        #expect(squeezedSaid.contains(".onChange(of:model.executionFailures)"))
        #expect(squeezedSaid.contains("ErrorAnnouncer.say(ResultAnnouncement.sentence([String(localized:\"Nichtalleshatgeklappt\"),failure]),"
                                      + "event:event,of:.execution,onScreen:onScreen)"))
        // Nothing but saying (M3): the model is only read, and only these.
        let read: Set<String> = ["model.execution.finished", "model.execution.failure", "model.executionFailures", "model.inventory",
                                 "model.albumistAlbums"]
        let uses = AppSource.code(said).matches(of: /model(\s*\.\s*[A-Za-z_]+)+/).map { String($0.output.0).filter { !$0.isWhitespace } }
        #expect(!uses.isEmpty)
        for use in uses { #expect(read.contains(use), "\(use)") }
        // A call on the model shows as another name above; a write would be one of these.
        #expect(AppSource.code(said).matches(of: /model[.A-Za-z_\s]*(=[^=]|\+=|-=)/).isEmpty)
        for change in ["await ", "Task {", "Task.detached", "$model"] {
            #expect(!AppSource.code(said).contains(change), "\(change)")
        }

        // The words are the result's own (`ResultLead`, the note below it).
        let text = AppSource.code(try #require(AppSource.body(of: "enum ResultText", in: source)), keepStrings: true)
        let words = squeezed(try #require(AppSource.body(of: "private static func words(", in: text)))
        #expect(words.contains("case.partlyDone:String(localized:\"Teilweisefertig\")"))
        #expect(words.contains("noun(lead)"))
        #expect(words.contains("heading(lead,partly:partly)"))
        #expect(words.contains("detail(line)"))
        #expect(words.contains("failed(count,kind:kind)"))
        let lead = AppSource.code(try #require(AppSource.body(of: "private struct ResultLead", in: source)), keepStrings: true)
        #expect(lead.contains("Text(\"Teilweise fertig\")"))
    }

    /// V-04 with Fable round 1, M2: an error note says each error once, as it happens, while on
    /// screen; not an old one when a screen opens again, and the same words again when the error
    /// came again. The rule is `ErrorAnnouncement` (`ErrorAnnouncementTests`).
    @Test func anErrorNoteSaysEachErrorOnce() throws {
        let source = try AppSource.read("App/Albumist/DesignSystem/Theme.swift")
        let note = AppSource.code(try #require(AppSource.body(of: "struct ErrorNote", in: source)), keepStrings: true)
        #expect(note.contains(".accessibilityLabel(Text(\"Fehler: \\(text)\"))"))
        let squeezedNote = squeezed(note)
        #expect(squeezedNote.contains(".onAppear{onScreen=truesay(onScreen:true)}.onDisappear{onScreen=false}.onChange(of:event){say(onScreen:onScreen)}"))
        #expect(squeezedNote.contains("ErrorAnnouncer.say(String(localized:\"Fehler:\\(text)\"),event:event,of:source,onScreen:onScreen)"))
        #expect(!note.contains("onChange(of: text)"))

        let announcer = squeezed(AppSource.code(try AppSource.read("App/Albumist/DesignSystem/ErrorAnnouncer.swift")))
        #expect(announcer.contains("guardErrorAnnouncement.says(event:event,lastSaid:lastSaid[source],onScreen:onScreen)else{return}lastSaid[source]=event"))
        #expect(announcer.contains("spoken.accessibilitySpeechAnnouncementPriority=.high"))

        // Each place passes the count of its source.
        for (path, call) in [("App/Albumist/Views/Frame/UnlockSheet.swift", "ErrorNote(text: error, event: purchases.errorEvents, source: .purchases)"),
                             ("App/Albumist/Views/SettingsView.swift", "ErrorNote(text: error, event: purchases.errorEvents, source: .purchases)"),
                             ("App/Albumist/Views/OverviewView.swift", "ErrorNote(text: failure, event: model.executionFailures, source: .execution)")] {
            #expect(AppSource.code(try AppSource.read(path)).contains(call), "\(path)")
        }
        // The counts follow the errors and nothing else (display only: nothing that buys, runs or undoes reads them).
        let purchases = squeezed(AppSource.code(try AppSource.read("App/Albumist/Platform/Purchases.swift")))
        #expect(purchases.contains("varlastError:String?{didSet{letnext=ErrorAnnouncement.afterSet(errorEvents,new:lastError)"
                                   + "ifnext!=errorEvents{errorEvents=next}}}"))
        let model = squeezed(AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift")))
        #expect(model.contains("varexecution=ExecutionState(){didSet{letnext=ErrorAnnouncement.afterChange(executionFailures,"
                               + "old:oldValue.failure,new:execution.failure)ifnext!=executionFailures{executionFailures=next}}}"))
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = AppSource.code(try AppSource.read(path))
            let readers = code.components(separatedBy: "errorEvents").count + code.components(separatedBy: "executionFailures").count - 2
            guard readers > 0 else { continue }
            let allowed = ["Purchases.swift", "AppModel.swift", "UnlockSheet.swift", "SettingsView.swift", "OverviewView.swift", "PlanReviewView.swift"]
            #expect(allowed.contains { path.hasSuffix("/" + $0) }, "\(path) reads an announcement count")
        }
    }
}
