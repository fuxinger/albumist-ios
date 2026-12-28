#if ALBUMIST_OWNER
import Foundation
import Observation
import UIKit
import AlbumistCore
import AlbumistEngine

/// „Fremde Mediathek prüfen“ (A243, E30-185; Fuchs 28.12.2026: „Pack das gleich schnell hinein“): takes a list he opens himself, asks this iPhone
/// about each picture in it, works the libraries out in memory, and hands on one encrypted result. Everything of it lies in one folder of its own,
/// goes on after a pause, a new start or a night, and is removed once the result has arrived, by „Wegräumen“, or when the list's time is over.
///
/// It takes from the app only the map of the countries and whether his own photos are being analysed; it hands nothing back.
@MainActor @Observable
final class OwnerStrangersStore {
    static let shared = OwnerStrangersStore()

    private(set) var state = State.none
    private(set) var problem: Problem?
    private(set) var size: Size?
    /// Photos a minute, once there are enough to say so.
    private(set) var pace: Double?
    private(set) var isSending = false
    /// The result was handed to the share sheet; whether it arrived nobody knows.
    private(set) var isShared: Bool
    /// iOS does not let it go on behind other apps.
    private(set) var staysOpen = false
    /// When a result arrived in the inbox last.
    private(set) var sent: Date?

    @ObservationIgnored let inbox: OwnerInbox?
    @ObservationIgnored private let carrier: OwnerInbox.Carrier
    @ObservationIgnored private let load: OwnerStrangersAsk.Loader
    @ObservationIgnored private let look: OwnerStrangersAsk.Eyes
    @ObservationIgnored private let sees: @Sendable () async -> Bool
    @ObservationIgnored private let iphone: @MainActor (AppModel) -> OwnerStrangersWait.Iphone
    @ObservationIgnored private let goesOnBehind: @MainActor () -> Bool
    @ObservationIgnored private let recipient: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let kept: OwnerStrangersKept
    @ObservationIgnored private let file: OwnerReportFile
    @ObservationIgnored private var log = OwnerStrangersLog()
    @ObservationIgnored private var run: Task<Void, Never>?
    /// The charging window of the night holds it.
    @ObservationIgnored private var isNight = false
    /// The internet did not answer; it asks again in a while.
    @ObservationIgnored private var rests = false
    /// Keeps the screen on, only while it works: an iPhone that waits for power locks itself as ever.
    @ObservationIgnored private var awake: ExecutionGuard?
    @ObservationIgnored private var unsaved = 0
    private static let begunKey = "ownerCheck.strangers.begun", sharedKey = "ownerCheck.strangers.shared", sentKey = "ownerCheck.strangers.sent"

    private struct NightIsOver: Error {}

    var isRunning: Bool { run != nil }
    /// He tapped „prüfen“ and did not stop it: the night goes on with it.
    private var hasBegun: Bool { didSet { defaults.set(hasBegun, forKey: Self.begunKey) } }

    /// Everything here is the tests' own there, which ask no internet and no iOS.
    init(folder: URL? = nil, seal: OwnerStrangersSeal = OwnerStrangersKey.inKeychain(), defaults: UserDefaults = .standard,
         recipient: String = OwnerEnvelope.recipient,
         inbox: OwnerInbox? = OwnerInbox(Bundle.main.object(forInfoDictionaryKey: OwnerInbox.infoKey) as? String),
         carrier: @escaping OwnerInbox.Carrier = OwnerInbox.network(), load: @escaping OwnerStrangersAsk.Loader = OwnerStrangersNetwork.loader(),
         look: @escaping OwnerStrangersAsk.Eyes = { try await OwnerStrangersEyes.look($0, $1) },
         sees: @escaping @Sendable () async -> Bool = { await OwnerStrangersEyes.sees() },
         iphone: @escaping @MainActor (AppModel) -> OwnerStrangersWait.Iphone = OwnerStrangersStore.iphone,
         goesOnBehind: @escaping @MainActor () -> Bool = { OwnerStrangersTask.asks() }) {
        kept = OwnerStrangersKept(folder: folder ?? Self.usualFolder, seal: seal)
        file = kept.result
        (self.defaults, self.recipient, self.inbox, self.carrier, self.load) = (defaults, recipient, inbox, carrier, load)
        (self.look, self.sees) = (look, sees)
        (self.iphone, self.goesOnBehind) = (iphone, goesOnBehind)
        hasBegun = defaults.bool(forKey: Self.begunKey)
        isShared = defaults.bool(forKey: Self.sharedKey)
        sent = defaults.object(forKey: Self.sentKey) as? Date
        file.removeCopies()
        state = resting
    }

    private var resting: State { file.isThere ? .finished : kept.isThere ? .ready : .none }

    /// The page opened, or a night began: what is there, and whether its time is over.
    func looks(now: Date = Date()) async {
        guard run == nil else { return }
        let kept = kept, file = file
        let size = await Task.detached(priority: .userInitiated) { () -> Size? in
            kept.removeIfOver(now: now)
            guard !file.isThere, let strangers = kept.strangers(now: now) else { return nil }
            return Size(strangers, without: Set(kept.answers().keys))
        }.value
        guard run == nil else { return }
        self.size = size
        state = resting
    }

    /// The list he opened. Another one than before begins anew; the same one goes on, or keeps its result.
    func take(_ data: Data, now: Date = Date()) async {
        guard run == nil else { return }
        let kept = kept
        let taken = await Task.detached(priority: .userInitiated) { () -> Result<Bool, any Error> in
            Result {
                let isNew = !kept.has(data)
                try kept.take(data, now: now)
                return isNew
            }
        }.value
        switch taken {
        case .success(let isNew):
            problem = nil
            if isNew { forget() }
        case .failure(let error as OwnerStrangers.Refusal): problem = .list(error)
        case .failure(let error): problem = Self.problem(error)
        }
        await looks(now: now)
    }

    private func forget() {
        (hasBegun, isShared, pace) = (false, false, nil)
        defaults.removeObject(forKey: Self.sharedKey)
    }

    // MARK: The check

    func start(_ model: AppModel) {
        guard run == nil, state == .ready else { return }
        hasBegun = true
        begins(model, priority: .userInitiated)
        staysOpen = !goesOnBehind()
    }

    /// The app is on the screen again: iOS may have taken back the time behind other apps, so it is asked again.
    func cameBack() {
        guard run != nil, !isNight else { return }
        staysOpen = !goesOnBehind()
    }

    /// „Pause“: what has its answer keeps it.
    func pause() {
        hasBegun = false
        run?.cancel()
    }

    /// „Wegräumen“: the list, the answers and the result.
    func remove() async {
        hasBegun = false
        run?.cancel()
        await run?.value
        try? kept.remove()
        forget()
        (size, problem) = (nil, nil)
        state = resting
    }

    /// The charging window of the night, after his own photos and the self-test: goes on with what he began, and ends with the window.
    func night(_ model: AppModel) async {
        await looks()
        if hasBegun, run != nil || state == .ready, !Task.isCancelled {
            isNight = true
            defer { isNight = false }
            if run == nil { begins(model, priority: .utility) }
            await withTaskCancellationHandler { await run?.value } onCancel: { Task { @MainActor in self.run?.cancel() } }
        }
        if state == .finished, !Task.isCancelled { await send() }
    }

    private func begins(_ model: AppModel, priority: TaskPriority) {
        problem = nil
        state = .asking(nil)
        run = Task(priority: priority) { [weak self] in
            let ticks = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    self?.ticks()
                }
            }
            do {
                try await self?.checks(model)
            } catch is CancellationError {
                self?.log.ends(self?.isNight == true ? "window" : "paused", Date())
            } catch is NightIsOver {
            } catch {
                self?.problem = Self.problem(error)
                self?.log.ends("problem", Date())
            }
            ticks.cancel()
            self?.ended()
        }
    }

    private func ended() {
        save()
        staysOn(false)
        run = nil
        state = resting
        if state == .finished { hasBegun = false }
        shows()
        // At night the window waits for it itself.
        if state == .finished, !isNight { Task { await send() } }
    }

    private func checks(_ model: AppModel) async throws {
        let kept = kept, map = model.worldMap
        OwnerMemoryWatch.shared.enters("strangers' pictures")
        defer { OwnerMemoryWatch.shared.ends() }
        // Right after a start of the app, as in the night, iOS has not said yet whether there is Wi-Fi.
        await NetworkStatus.shared.settled()
        let there = await Task.detached { () -> (OwnerStrangers, [OwnerStrangersStretch])? in kept.strangers().map { ($0, kept.stretches()) } }.value
        guard let (strangers, stretches) = there else { return }
        log = OwnerStrangersLog(stretches)
        var ask = OwnerStrangersAsk(strangers: strangers, load: load, look: look)
        ask.isReady = { [weak self] in try await self?.ready(model) }
        ask.sees = sees
        ask.sleep = { [weak self] pause in
            await self?.restsAWhile()
            try await Task.sleep(for: pause)
        }
        asking: while true {
            let done = await Task.detached { Set(kept.answers().keys) }.value
            size = Size(strangers, without: done)
            shows()
            switch try await ask.run(without: done, keep: { [weak self] event in
                if case .answered(let answer) = event { try kept.keep(answer) }
                await self?.hears(event, strangers)
            }) {
            case .whole: break asking
            case .offline: throw Problem.offline
            case .refused: throw Problem.refused
            case .noAnswers: try await waitsForTheScreen()
            }
        }
        log.ends("whole", Date())
        save()
        state = .working(0, nil)
        shows()
        var work = OwnerStrangersWork(strangers: strangers, answers: await Task.detached { kept.answers() }.value, map: map, app: Self.app)
        let memory = OwnerMemoryWatch.shared
        memory.ends()
        work.tooHot = { memory.isShort() || [.serious, .critical].contains(ProcessInfo.processInfo.thermalState) }
        work.begins = { memory.enters("strangers' library \($0)") }
        work.isReady = { [weak self] in try await self?.mayWork(model) }
        let result = try await work.run(stretches: log.stretches) { [weak self] part in Task { @MainActor in self?.works(part) } }
        let recipient = recipient, file = file
        try await Task.detached {
            try file.write(OwnerEnvelope.seal(result.encoded(), for: recipient))
            kept.removeAllButTheResult()
        }.value
    }

    /// Returns when the next picture may be loaded or looked at.
    private func ready(_ model: AppModel) async throws {
        while let wait = OwnerStrangersWait(iphone(model), left: size?.left ?? 0) { try await waits(wait) }
        try Task.checkCancellation()
        rests = false
        staysOn(true)
        state = .asking(nil)
        goesOn()
    }

    /// The pictures are all there; between two libraries his own photos still go first.
    private func mayWork(_ model: AppModel) async throws {
        while let wait = OwnerStrangersWait(iphone(model), left: 0) {
            if isNight { throw NightIsOver() }
            staysOn(false)
            if case .working(let part, let before) = state, before != wait { state = .working(part, wait) }
            try await Task.sleep(for: .seconds(2))
        }
        staysOn(true)
        if case .working(let part, _?) = state { state = .working(part, nil) }
    }

    private func staysOn(_ isOn: Bool) {
        if isOn { awake = awake ?? ExecutionGuard() } else {
            awake?.end()
            awake = nil
        }
    }

    private func waits(_ wait: OwnerStrangersWait) async throws {
        if state != .asking(wait) {
            log.ends(wait.rawValue, Date())
            save()
            state = .asking(wait)
            shows()
        }
        staysOn(false)
        // The window of the night is for what can go on now; the next one looks again.
        if isNight { throw NightIsOver() }
        try await Task.sleep(for: .seconds(2))
    }
}

// MARK: What happens meanwhile

extension OwnerStrangersStore {
    /// Without Apple's right iOS keeps the Neural Engine from an app behind others (Z670): it goes on when the app is on the screen again.
    private func waitsForTheScreen() async throws {
        guard UIApplication.shared.applicationState != .active else { throw Problem.noAnswers }
        repeat { try await waits(.behind) } while UIApplication.shared.applicationState != .active
    }

    private func restsAWhile() {
        rests = true
        log.ends("internet", Date())
    }

    private func hears(_ event: OwnerStrangersAsk.Event, _ strangers: OwnerStrangers) {
        switch event {
        case .loaded(let bytes): log.loaded(bytes)
        case .answered(let answer):
            log.answered()
            size?.answered += 1
            let library = strangers.libraries.first { $0.id == answer.photo.library }
            size?.bytesLeft -= library?.pictures[answer.photo.id]?.bytes ?? 0
            _ = OwnerMemoryWatch.shared.isShort()
            unsaved += 1
            if unsaved >= 25 { save() }
            shows()
        }
    }

    private func ticks() {
        guard case .asking(nil) = state, !rests else { return }
        goesOn()
    }

    private func goesOn() {
        let battery = UIDevice.current.batteryLevel
        log.goes(on: place, Date(), battery: battery < 0 ? nil : Double(battery), warmth: ProcessInfo.processInfo.thermalState.rawValue)
    }

    private var place: OwnerStrangersStretch.Place {
        isNight ? .night : UIApplication.shared.applicationState == .background ? .behind : .front
    }

    private func works(_ part: Double) {
        guard case .working(let before, let wait) = state, part > before else { return }
        state = .working(part, wait)
        shows()
    }

    private func save() {
        unsaved = 0
        // After „Wegräumen“ there is nothing to write into.
        if kept.isThere { try? kept.keep(log.stretches) }
        if let last = log.stretches.last, last.photos >= 30, last.seconds > 0 { pace = Double(last.photos) / last.seconds * 60 }
    }

    /// How far it is, 0 to 1: working the libraries out is the last twentieth.
    var fraction: Double {
        if case .working(let part, _) = state { return 0.95 + 0.05 * part }
        guard let size, size.photos > 0 else { return 0 }
        return 0.95 * Double(size.answered) / Double(size.photos)
    }

    private func shows() {
        OwnerStrangersTask.shows(.init(isRunning: run != nil, fraction: fraction, words: OwnerStrangersText.short(state, size), isWhole: state == .finished))
    }

}

// MARK: Handing the result on

extension OwnerStrangersStore {
    /// Everything goes from the iPhone once the inbox said it has the result.
    func send() async {
        guard let inbox, state == .finished, !isSending, let result = try? file.read() else { return }
        isSending = true
        defer { isSending = false }
        do throws(OwnerInbox.Failure) {
            try await inbox.send(result, named: OwnerInbox.name(made: Date(), version: AppInfo.version), by: carrier)
        } catch {
            problem = switch error {
            case .offline: .offline
            case .refused: .inbox
            case .notEncrypted: .somethingElse
            }
            return
        }
        problem = nil
        sent = Date()
        defaults.set(sent, forKey: Self.sentKey)
        await remove()
    }

    func archive() -> URL? { try? file.archive(made: Date(), named: "albumist-fremde-mediathek") }

    /// The share sheet closed. The list and the answers go; the result, which only the project's key opens, stays until he says it has arrived.
    func shared(handedOn: Bool) {
        file.removeCopies()
        guard handedOn else { return }
        kept.removeAllButTheResult()
        isShared = true
        defaults.set(true, forKey: Self.sharedKey)
    }

    #if DEBUG
    /// AlbumistTests only: until the work that runs has ended.
    func rested() async { await run?.value }
    #endif
}
#endif
