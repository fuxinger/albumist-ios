import Foundation
import Testing
import AlbumistTestSupport

/// Pull down to close beside the pages' swipe (`PhotoViewerSourceTests`, A12), and what a UI run
/// records of the photo view's gestures when a swipe has no effect (Z9).
extension PhotoViewerSourceTests {
    /// A swipe to the next photo belongs to the pages (A12, Build 41: "erst beim 3.–4. Mal"; full
    /// UI run 45873786352, swipe 1: 1 -> 1). Pull down to close is a UIKit pan that begins only
    /// when the way moved is more down than sideways; no SwiftUI drag of the photo takes part in
    /// a touch at normal size.
    @Test func aSidewaysSwipeNeverReachesPullDown() throws {
        let viewer = AppSource.code(try Self.viewer(), keepStrings: true)
        #expect(!viewer.contains(".simultaneousGesture("), "a SwiftUI gesture beside the pages' swipe")
        #expect(viewer.contains(".highPriorityGesture(pan, isEnabled: scale > 1)"))
        let pull = AppSource.code(try Self.file("PullDownToClose.swift"))
        let begin = try #require(AppSource.body(of: "func gestureRecognizerShouldBegin(", in: pull))
        #expect(begin.filter { !$0.isWhitespace }.contains("letbegins=moved.y>0&&moved.y>abs(moved.x)"), "\(begin)")
        let ended = try #require(AppSource.body(of: "private func pullEnded(", in: viewer))
        // The rule, sideways swipes included, is `PullToClose.closes` (PullToCloseTests).
        #expect(ended.contains("PullToClose.closes(down:"), "the pull decides by its own rule")
        // Z9 (UI run 46245906671): the way moved before the pull began counts too.
        #expect(begin.contains("asked = begins ? moved : .zero"))
        let action = try #require(AppSource.body(of: "func handleUIGestureRecognizerAction(", in: pull))
        #expect(action.contains("PullToClose.lead(asked:"), "the lead is assumed, not measured")
        #expect(action.contains("PullToClose.travel(lead:"), "the first points of the pull are lost")
    }

    /// Z118 (UI run 48431996662): UIKit's pan ended at 0,50 at 232 pt/s on a lift that came with
    /// moves it never followed; the finger had pulled 115 pt. The pull's own pan reads its finger
    /// (`PullDownRecognizer`), the lift from the touch that lifted before UIKit ends the pan, and
    /// the lift decides by `PullToClose.atLift` (PullToCloseTests). The busy main thread that
    /// shows it on the Mac exists only in debug builds.
    @Test func theLiftCountsWhereTheFingerLifted() throws {
        let pull = AppSource.code(try Self.file("PullDownToClose.swift"))
        #expect(pull.contains("func makeUIGestureRecognizer(context: Context) -> PullDownRecognizer {"))
        let action = try #require(AppSource.body(of: "func handleUIGestureRecognizerAction(", in: pull))
        let ended = try #require(action.range(of: "case .ended:"), "\(action)").upperBound
        let next = try #require(action.range(of: "case .cancelled", range: ended..<action.endIndex), "\(action)").lowerBound
        let decided = action[ended..<next]
        #expect(decided.contains("PullToClose.atLift(uikit:") && decided.contains("own: recognizer.lift)"), "\(decided)")
        let held = try #require(action.range(of: "PullDownBusyHold.holdOnce()"), "\(action)").lowerBound
        #expect(action[..<held].hasSuffix("#if DEBUG\n        if recognizer.state == .began { "), "the busy hold outside a debug build")
        let recognizer = AppSource.code(try Self.file("PullDownRecognizer.swift"))
        let lifted = try #require(AppSource.body(of: "override func touchesEnded(", in: recognizer))
        let read = try #require(lifted.range(of: "readLift(touches, event)")).lowerBound
        let handed = try #require(lifted.range(of: "super.touchesEnded(touches, with: event)")).lowerBound
        #expect(read < handed, "the lift is read after UIKit ended the pan")
        let reading = try #require(AppSource.body(of: "private func readLift(", in: recognizer))
        #expect(reading.contains("event.coalescedTouches(for: finger)") && reading.contains("PullToClose.liftSpeed(samples:"), "\(reading)")
        let hold = try #require(recognizer.range(of: "enum PullDownBusyHold"), "the busy hold").lowerBound
        let debug = try #require(recognizer.range(of: "#if DEBUG", options: .backwards, range: recognizer.startIndex..<hold)).upperBound
        #expect(!recognizer[debug..<hold].contains("#endif") && recognizer[hold...].contains("#endif"), "the busy hold outside a debug build")
    }

    /// Z9 (full UI run 46179044148: the first flick left photo 1 on screen, the next ones went
    /// through; cause not known): in a UI run that asks (`-AlbumistUITestProgressLog`) the photo
    /// view marks when it appeared and closed, the pull down asked to begin, began and ended, the
    /// Live Photo press began and ended, the pages held still, and each page change. Every mark
    /// asks first whether a UI run wants it: otherwise nothing runs but that question.
    @Test func theViewersGesturesAreRecordedOnlyWhenAUIRunAsks() throws {
        let paths = PhotoViewerSource.views + ["\(Self.folder)/PullDownToClose.swift", "\(Self.folder)/PullDownRecognizer.swift",
                                               "\(Self.folder)/LivePress.swift"]
        var all = 0
        for path in paths {
            let source = try AppSource.read(path)
            let code = AppSource.code(source).filter { !$0.isWhitespace }
            let marks = code.components(separatedBy: "ProgressLineLog.mark(").count - 1
            let asked = Self.count(#"ifProgressLineLog\.isOn[^{}]*\{ProgressLineLog\.mark\("#, in: code)
            #expect(marks == asked, "\(path) writes to the record without asking whether a UI run wants it")
            let named = AppSource.code(source, keepStrings: true).components(separatedBy: "ProgressLineLog.mark(\"viewer gesture ").count - 1
            #expect(named == marks, "\(path): a mark without the prefix the UI test reads")
            all += marks
        }
        #expect(all >= 7, "\(all) marks")
        let pull = AppSource.code(try Self.file("PullDownToClose.swift"))
        for declaration in ["func handleUIGestureRecognizerAction(", "func gestureRecognizerShouldBegin("] {
            #expect(try #require(AppSource.body(of: declaration, in: pull)).contains("ProgressLineLog.mark("), "pull: \(declaration)")
        }
        let press = AppSource.code(try Self.file("LivePress.swift"))
        #expect(try #require(AppSource.body(of: "func handleUIGestureRecognizerAction(", in: press)).contains("ProgressLineLog.mark("))
        let viewer = AppSource.code(try Self.viewer())
        #expect(try #require(AppSource.body(of: ".onChange(of: current)", in: viewer)).contains("ProgressLineLog.mark("))
        #expect(try #require(AppSource.body(of: "private func opened(", in: viewer)).contains("ProgressLineLog.mark("))
        // The pages' hold is watched only in a UI run: outside one the value never changes.
        #expect(viewer.contains(".onChange(of: ProgressLineLog.isOn && pressing != nil)"))
    }

    /// The flow test's swipes in the photo view (Z9): besides the flick and a finger's slow swipe,
    /// a thumb that rests shorter than the Live Photo press needs to begin, then swipes quickly.
    /// Each kind is counted alike, a swipe without effect fails the test and is never tried
    /// again, and it prints what the app saw of it from the record the class's launch asks for.
    @Test func theFlowTestAlsoSwipesWithAThumbThatRests() throws {
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let swipes = try #require(AppSource.body(of: "private func viewerSwipes(", in: flow))
        #expect(swipes.contains(#"("flick", { self.app.swipeLeft() }), ("finger", finger), ("resting", resting)]"#), "\(swipes)")
        let resting = try #require(swipes.range(of: "let resting = {"), "\(swipes)").upperBound
        let held = try #require(swipes.range(of: "from.press(forDuration: ", range: resting..<swipes.endIndex)).upperBound
        let seconds = try #require(Double(swipes[held...].prefix { $0.isNumber || $0 == "." }))
        let press = AppSource.code(try Self.file("LivePress.swift"))
        let minimum = try #require(press.range(of: "recognizer.minimumPressDuration = ")).upperBound
        let needed = try #require(Double(press[minimum...].prefix { $0.isNumber || $0 == "." }))
        #expect(seconds > 0.1 && seconds < needed, "the thumb rests \(seconds) s, the press begins at \(needed) s")
        #expect(swipes[held...].contains("withVelocity: .fast, thenHoldForDuration: 0)"))
        let test = try #require(AppSource.body(of: "private func swipesGoToTheNextPhoto(", in: flow))
        let missed = try #require(AppSource.body(of: "if !moved", in: test))
        #expect(missed.contains("missed.append(index)") && missed.contains("explainSwipe("), "\(missed)")
        #expect(!missed.contains("swipe()"), "a swipe without effect is tried again")
        let launch = try #require(AppSource.body(of: "private func launch(", in: flow))
        #expect(launch.contains(#""-AlbumistUITestProgressLog", Self.viewerRecord"#), "\(launch)")
        let explain = try #require(AppSource.body(of: "private func explainSwipe(", in: flow))
        #expect(explain.contains(#"prefix: "viewer gesture""#) && explain.contains("UI_FACT viewer"), "\(explain)")
    }

    /// Z179 (flow test1b, jobs 148030138477 and 150786918969): a quick flick left the photo on screen, and the record
    /// said nothing of the pages' own pan. `PagerPanRecord` marks the touch down, that pan and where the pages rest, in a
    /// debug build of a UI run that asks only, and it only listens: it adds a target to the pan and sets nothing. The
    /// flow test prints the marks of its first flick too, to set beside one without effect.
    @Test func thePagesOwnPanIsRecordedOnlyWhenAUIRunAsks() throws {
        let source = try Self.file("PagerPanRecord.swift")
        #expect(source.hasPrefix("#if DEBUG\n") && source.hasSuffix("#endif\n"), "the record outside a debug build")
        let code = AppSource.code(source, keepStrings: true)
        for declaration in ["static func touched(", "@objc private func panned("] {
            // The body with its braces: the first statement follows "{".
            let body = try #require(AppSource.body(of: declaration, in: code)).dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(body.hasPrefix("guard ProgressLineLog.isOn"), "\(declaration) runs before it asks whether a UI run wants it")
        }
        let marks = code.components(separatedBy: "ProgressLineLog.mark(").count - 1
        let named = code.components(separatedBy: "ProgressLineLog.mark(\"viewer gesture ").count - 1
        #expect(marks == named && marks >= 4, "\(named) of \(marks) marks with the prefix the UI test reads")
        #expect(code.contains("pages.panGestureRecognizer.addTarget(record, action: #selector(panned(_:)))"))
        for change in ["isScrollEnabled =", "contentOffset =", "setContentOffset(", "isPagingEnabled =", "delegate =", "removeTarget("] {
            #expect(!code.contains(change), "the record changes the pages: \(change)")
        }
        let recognizer = AppSource.code(try Self.file("PullDownRecognizer.swift"))
        let began = try #require(AppSource.body(of: "override func touchesBegan(", in: recognizer))
        let call = try #require(began.range(of: "PagerPanRecord.touched(touch)"), "\(began)").lowerBound
        let debug = try #require(began.range(of: "#if DEBUG", options: .backwards, range: began.startIndex..<call), "\(began)").upperBound
        #expect(!began[debug..<call].contains("#endif") && began[call...].contains("#endif"), "the record outside a debug build")
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let test = try #require(AppSource.body(of: "private func swipesGoToTheNextPhoto(", in: flow))
        #expect(test.contains(#"} else if kind == "flick", index == 1 {"#), "the first flick's marks are not printed")
    }
}
