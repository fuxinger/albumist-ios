#if ALBUMIST_OWNER
import Foundation
import QuartzCore
import UIKit
import WebKit
import AlbumistCore
import AlbumistMap

/// Our own landscape in place of Apple's map under the sample film (A244, Fuchs 28.12.2026, E30-186): a page that lies on the iPhone as a
/// file (`OwnWorldShelf`) and draws the island by itself, by the film's camera and clock. Over it lie the film's own markers and its light
/// line, as on Apple's map. Whatever goes wrong, Apple's map plays the film on, and the report says why.
///
/// Nothing of it needs the network, and nothing gets there: the page's address is answered by the app alone, it can go nowhere else, and
/// every other address is shut off by a rule before it loads.
@MainActor
final class OwnWorld: NSObject {
    /// What a film asks for: which landscape, seen how.
    struct Asked {
        var look: OwnWorldLook
        var number: Int?
        var files: OwnWorldFiles
        /// How the film may end in its photos; nil: the landscape does not say what is where in them.
        var landings: LandingResults?
        #if DEBUG
        /// The Mac proof looks at the page itself.
        var isWatched = false
        #endif
    }

    private enum Stage { case loads, draws, shows, failed }

    /// The page and, over it, the film's markers.
    let view: OwnWorldView
    private(set) var track: OwnWorldTrack
    /// How high it lies where the film puts its markers and its line.
    private(set) var ground: FilmWorldGround?
    /// The page draws the film's line in its own picture (`OwnWorldThread`): the film leaves its light line out.
    private(set) var drawsLine = false
    /// The stops whose photos the film ends softly in (`OwnWorldPhotos`), each with whether the page shows their place then.
    private(set) var softStops: [Int: Bool] = [:]
    var measurement: OwnWorldMeasurement
    /// Told once Apple's map has to take over.
    var gone: (@MainActor () -> Void)?
    /// The film's last picture as the page draws it, for the album that closes the film.
    private(set) var lastPicture: CGImage?
    /// The page has been asked for it and has not answered yet.
    private(set) var awaitsPicture = false

    private let flight: TripFlight
    private let soft: Set<Int>
    private let asked: Asked
    private let web: WKWebView
    private let made = CACurrentMediaTime()
    private var stage = Stage.loads
    private var clock = OwnWorldClock()
    private var work: Task<Void, Never>?
    private var hasAskedPicture = false
    /// The screen's clock when the page last said that it draws, and when the film last asked it to.
    private var heard = 0.0
    private var led = 0.0
    /// The album lies over it: it need not draw any more.
    private var rests = false
    #if DEBUG
    var log: (@MainActor (String) -> Void)?
    #endif

    /// Milliseconds the page draws ahead of its own clock: about so long until one of its pictures is on the screen.
    static let lead = 25.0
    /// It says so once a second; after so many without a word it draws no more.
    static let silence = 5.0

    /// How many pages this launch of the app has opened so far. After the first the app has gigabytes of addresses less until it is started
    /// again (`OwnWorldMeasurement.Addresses`): whatever needs much room asks here first.
    private(set) static var opened = 0

    /// The room for the next page, asked before it is made.
    static func addresses() -> OwnWorldMeasurement.Addresses { .init(opened: opened + 1, before: AddressSpace.now()) }

    init(_ asked: Asked, flight: TripFlight, fans: Set<Int>, soft: Set<Int>, size: CGSize, addresses: OwnWorldMeasurement.Addresses) {
        (self.asked, self.flight, self.soft) = (asked, flight, soft)
        track = OwnWorldTrack(flight, fans: fans)
        measurement = OwnWorldMeasurement(look: asked.look)
        (measurement.number, measurement.landings) = (asked.number, asked.landings)
        measurement.addresses = addresses
        Self.opened = addresses.opened
        let ear = OwnWorldEar(), librarian = OwnWorldLibrarian(files: asked.files), configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(librarian, forURLScheme: OwnWorldFiles.scheme)
        configuration.userContentController.add(ear, name: "welt")
        web = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: configuration)
        view = OwnWorldView(web: web, size: size)
        super.init()
        ear.world = self
        #if DEBUG
        librarian.gave = { [weak self] in self?.log?("OWN_WORLD gives \($0)") }
        #endif
        web.navigationDelegate = self
        measurement.memory.before = FilmMemory.megabytes()
        measurement.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        work = Task { [weak self] in await self?.open() }
    }

    /// For the film's clock (`FilmPlayback.frame`); nil: Apple's map plays the film.
    var state: FilmOwnGround? {
        switch stage {
        case .loads, .draws: .awaited
        case .shows: .shows
        case .failed: nil
        }
    }

    /// How far it is, for the title card's line.
    var progress: Double {
        switch stage {
        case .loads: 0.2
        case .draws: 0.6
        case .shows, .failed: 1
        }
    }

    // MARK: Loading

    private func open() async {
        guard await shutOff() else { return fail(.network) }
        guard let start = URL(string: OwnWorldFiles.start), stage == .loads else { return }
        #if DEBUG
        log?("OWN_WORLD the network is shut off, the page is asked for")
        #endif
        web.load(URLRequest(url: start))
    }

    /// Every address of the network is refused before the page exists.
    private func shutOff() async -> Bool {
        guard let store = WKContentRuleListStore.default() else { return false }
        do {
            let rules = OwnWorldFiles.shutOff
            let list: WKContentRuleList? = try await store.compileContentRuleList(forIdentifier: "ownWorld", encodedContentRuleList: rules)
            guard let list else { return false }
            web.configuration.userContentController.add(list)
            return true
        } catch {
            measurement.word = String((error as NSError).localizedDescription.prefix(120))
            return false
        }
    }

    fileprivate func hear(_ message: OwnWorldMessage) {
        #if DEBUG
        log?("OWN_WORLD says \(message)")
        #endif
        switch message {
        case .ready(let isRight, let rate):
            guard stage == .loads else { return }
            (measurement.ready, measurement.rate) = (since(), rate)
            guard isRight else { return fail(.wrongPicture) }
            stage = .draws
            work = Task { [weak self] in await self?.prepare() }
        case .flight:
            break
        case .beat(let beat):
            guard stage == .shows else { return }
            heard = CACurrentMediaTime()
            // Where the film was when the page drew that picture.
            let off = beat.clock.flatMap { clock.time(at: ($0 + (beat.lead ?? 0)) / 1_000 - Self.wall) }.map { beat.time - $0 }
            measurement.take(beat, off: off)
            measurement.heat.append(ProcessInfo.processInfo.thermalState.rawValue)
            weigh()
        case .failed(let word):
            fail(.page, word)
        }
    }

    /// The page draws: it tells how high its ground lies wherever the film puts something on it, then it gets the whole flight.
    private func prepare() async {
        let places = FilmWorldGround.places(flight).map { [$0.latitude, $0.longitude] }
        guard let list = (try? JSONEncoder().encode(places)).flatMap({ String(data: $0, encoding: .utf8) }),
              let heights = OwnWorldMessage.heights(await ask(OwnWorldWord.heights, ["orte": list])),
              let ground = FilmWorldGround(flight, heights: heights) else { return fail(.heights) }
        guard let way = OwnWorldWord.flight(track, look: asked.look, below: flight.lens.below, height: flight.lens.height, lead: Self.lead),
              let answer = await ask(OwnWorldWord.flight, ["werte": way]) else { return fail(.way) }
        if asked.look == .wide {
            guard let ways = OwnWorldMessage.ways(answer), track.take(ways) else { return fail(.way) }
        }
        if asked.files.drawsLine, let line = await Self.thread(flight) {
            drawsLine = await ask(OwnWorldWord.thread, ["weg": line]) as? Bool == true
        }
        let photos = OwnWorldPhotos(flight, stops: soft, ground: ground)
        if let list = photos.json {
            // The page's landscape goes out of focus behind them; where it does not take them, they come all the same.
            let answer = OwnWorldPhotosAnswer(await ask(OwnWorldWord.photos, ["fotos": list]), of: photos)
            softStops = answer.shown
            measurement.photos = photos.measured(answer, track: track, flight: flight, ground: ground)
        }
        guard stage == .draws else { return }
        measurement.drawsLine = drawsLine
        self.ground = ground
        measurement.flight = since()
        clock.forget()
        weigh()
        stage = .shows
    }

    /// Beside the screen's work: it goes through every moment of the film.
    @concurrent
    nonisolated private static func thread(_ flight: TripFlight) async -> String? { OwnWorldThread(flight).json }

    /// The page's answer; nil if it has none.
    private func ask(_ script: String, _ arguments: [String: Any]) async -> Any? {
        do {
            return try await web.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page)
        } catch {
            if stage != .failed, measurement.word == nil { measurement.word = String((error as NSError).localizedDescription.prefix(120)) }
            return nil
        }
    }

    // MARK: Playing

    /// The film shows `time` at `now` (the screen's clock): the page runs along, or stands with it.
    func follow(time: Double, now: Double, isRunning: Bool, pace: Double) {
        guard stage == .shows else {
            // The film sets off, and the page is not there.
            if stage != .failed, time > 0 { fail(.late) }
            return
        }
        guard !rests else { return }
        if measurement.from == nil, time > 0 { measurement.from = time }
        // A film that stood still has not listened. A page that makes its last picture says nothing meanwhile, and for that the film waits only
        // `FilmTimeline.longestStand` anyway.
        if awaitsPicture || now - led > 1 { heard = now }
        led = now
        if isRunning, now - heard > Self.silence { return fail(.silent) }
        guard let order = clock.order(time: time, now: now, isRunning: isRunning, pace: pace) else { return }
        (measurement.corrections, measurement.farthest) = (clock.corrections, clock.farthest)
        web.evaluateJavaScript(OwnWorldWord.order(order, clock: Self.wall * 1_000), completionHandler: nil)
    }

    /// The camera at `time` as the page has it, for whatever lies on its ground. `film`: the film's own, to see where the page was told wrong.
    func camera(at time: Double, film: FilmCamera) -> (camera: FilmCamera, field: Double?) {
        let view = track.view(at: time)
        if asked.look == .own, abs(Foundation.log(view.camera.distance / max(film.distance, 1))) > 0.01
            || abs(FilmCamera.turn(from: view.camera.heading, to: film.heading)) > 0.5 { measurement.strays += 1 }
        return view
    }

    /// The film stands still before its album closes: the page's picture for it. Asked once.
    func keepPicture() {
        guard stage == .shows, !hasAskedPicture else { return }
        (hasAskedPicture, awaitsPicture) = (true, true)
        let asked = CACurrentMediaTime()
        Task { [weak self] in
            let answer = OwnWorldMessage.Picture(await self?.ask(OwnWorldWord.picture, [:])), told = CACurrentMediaTime()
            let picture: CGImage? = if let answer { await OwnWorldFiles.picture(told: answer.told) } else { nil }
            guard let self else { return }
            awaitsPicture = false
            guard let picture, let answer else { return }
            lastPicture = picture
            let all = Int((CACurrentMediaTime() - asked) * 1_000), read = Int((CACurrentMediaTime() - told) * 1_000)
            measurement.picture = all
            measurement.pictureSteps = [answer.waited, answer.made, max(all - answer.waited - answer.made - read, 0), read]
        }
    }

    /// The closing album covers it wholly.
    func rest() {
        guard stage == .shows, !rests else { return }
        rests = true
        web.removeFromSuperview()
    }

    // MARK: The end

    /// Apple's map plays the film on, at once.
    func fail(_ problem: OwnWorldMeasurement.Problem, _ word: String? = nil) {
        guard stage != .failed else { return }
        #if DEBUG
        log?("OWN_WORLD failed \(problem.rawValue) \(word ?? measurement.word ?? "")")
        #endif
        measurement.problem = problem
        if let word { measurement.word = word }
        if problem == .ended { measurement.ends += 1 }
        letGo()
        gone?()
    }

    /// Closed with the film: the page and its memory go, and the report gets its lines.
    func close(at time: Double) {
        if stage == .shows {
            weigh()
            measurement.addresses?.film = AddressSpace.now()
        }
        letGo()
        let measured = measurement
        WorldMapDiagnostics.store(ownWorld: measured)
        // What the system still counts a moment later is what the page left behind.
        Task {
            try? await Task.sleep(for: .seconds(3))
            var measured = measured
            measured.memory.after = FilmMemory.megabytes()
            measured.addresses?.after = AddressSpace.now()
            WorldMapDiagnostics.store(ownWorld: measured)
        }
    }

    private func letGo() {
        stage = .failed
        work?.cancel()
        view.isHidden = true
        web.stopLoading()
        web.navigationDelegate = nil
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        web.removeFromSuperview()
    }

    private func since() -> Int { Int((CACurrentMediaTime() - made) * 1_000) }

    /// Seconds since 1970 of the screen's clock at 0.
    private static var wall: Double { Date().timeIntervalSince1970 - CACurrentMediaTime() }

    private func weigh() {
        guard let now = FilmMemory.megabytes() else { return }
        measurement.memory.most = max(measurement.memory.most ?? 0, now)
        if measurement.from == nil { measurement.memory.both = max(measurement.memory.both ?? 0, now) }
    }

    #if DEBUG
    /// The Mac proof asks the page itself.
    func look(_ script: String, _ arguments: [String: Any] = [:]) async -> Any? { await ask(script, arguments) }
    #endif
}

extension OwnWorld: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.request.url?.scheme == OwnWorldFiles.scheme ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { fail(.page, error.localizedDescription) }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        fail(.page, error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { fail(.ended) }
}

/// Hears the page without holding the world: WebKit keeps whoever listens for as long as the page lives.
private final class OwnWorldEar: NSObject, WKScriptMessageHandler {
    weak var world: OwnWorld?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let heard = OwnWorldMessage(message.body) { world?.hear(heard) }
    }
}

/// Hands the page its files (`OwnWorldFiles`), read beside the screen's work.
private final class OwnWorldLibrarian: NSObject, WKURLSchemeHandler {
    private let files: OwnWorldFiles
    private var running: Set<ObjectIdentifier> = []
    #if DEBUG
    /// The Mac proof sees by it how far a page came that is late.
    var gave: (@MainActor (String) -> Void)?
    #endif

    init(files: OwnWorldFiles) { self.files = files }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let address = task.request.url, let answer = files.answer(to: address) else {
            return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        let id = ObjectIdentifier(task)
        running.insert(id)
        Task {
            let data = await Self.read(answer.file)
            // A task WebKit has stopped must not be answered any more: that would end the app.
            guard running.remove(id) != nil else { return }
            let head = ["Content-Type": answer.type, "Content-Length": "\(data?.count ?? 0)", "Cache-Control": "no-store"]
            guard let data, let response = HTTPURLResponse(url: address, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head) else {
                return task.didFailWithError(URLError(.cannotOpenFile))
            }
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
            #if DEBUG
            gave?(answer.file.lastPathComponent)
            #endif
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { running.remove(ObjectIdentifier(task)) }

    @concurrent
    nonisolated private static func read(_ file: URL) async -> Data? { try? Data(contentsOf: file) }
}
#endif
