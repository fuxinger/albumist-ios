import SwiftUI
import AlbumistCore

/// What lies over the tabs now: sheets, films, the photo viewer (`OpenCovers`, finding Z483). Each says so itself (`closesForArrival`).
@MainActor @Observable
final class CoverStack {
    static let shared = CoverStack()

    private(set) var open = OpenCovers<UUID>()
    /// Goes up when all that closes is to close.
    private(set) var closing = 0

    func opened(_ id: UUID, _ kind: OpenCovers<UUID>.Kind) { open.opened(id, kind) }
    func closed(_ id: UUID) { open.closed(id) }
    func closeAll() { closing &+= 1 }
}

extension View {
    /// The content of a sheet or a full screen over the tabs: it closes when a notification, Siri or a Spotlight result leads elsewhere.
    /// Every sheet has it from its size (`sheetSize(_:)`). `close`: its own way to close; nil: the system's.
    func closesForArrival(_ kind: OpenCovers<UUID>.Kind = .closes, close: (@MainActor () -> Void)? = nil) -> some View {
        background { ClosesForArrival(kind: kind, close: close).accessibilityHidden(true) }
    }

    /// On the tabs: where `AppModel.arrival` leads opens once nothing lies over them. `showTrips`: the page "Reisen" itself, for a trip that
    /// is gone.
    func opensArrivals(showTrips: @escaping @MainActor () -> Void) -> some View { modifier(ArrivalGate(showTrips: showTrips)) }
}

/// Behind the content and not round it: what it reads redraws nothing of the sheet.
private struct ClosesForArrival: View {
    let kind: OpenCovers<UUID>.Kind
    let close: (@MainActor () -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID()
    @State private var covers = CoverStack.shared

    var body: some View {
        Color.clear
            .onAppear { covers.opened(id, kind) }
            .onDisappear { covers.closed(id) }
            .onChange(of: covers.closing) {
                guard kind == .closes else { return }
                if let close { close() } else { dismiss() }
            }
    }
}

private struct ArrivalGate: ViewModifier {
    let showTrips: @MainActor () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @State private var covers = CoverStack.shared

    private struct Waiting: Equatable {
        var arrival: AppModel.Arrival?
        var step: OpenCovers<UUID>.Step
    }

    func body(content: Content) -> some View {
        let waiting = Waiting(arrival: model.arrival, step: covers.open.step(makingAlbums: model.execution.isRunning, buying: purchases.isPurchasing))
        content.task(id: waiting) {
            guard let arrival = waiting.arrival else { return }
            switch waiting.step {
            case .waits:
                return
            case .closes:
                covers.closeAll()
                // Once they are gone this begins anew and goes. If one stays all the same, the page opens under it, as it did before.
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                go(to: arrival)
            case .goes:
                go(to: arrival)
            }
        }
    }

    private func go(to arrival: AppModel.Arrival) {
        model.arrival = nil
        // A film asked for before and not begun yet is not wanted any more.
        model.filmAtArrival = nil
        switch arrival {
        case .page(let route):
            model.route = route
        case .trip(let target), .film(let target):
            if let trip = model.trip(of: target) {
                if case .film = arrival { model.filmAtArrival = AppModel.AskedFilm(trip: trip) }
                model.route = .suggestion(trip)
            } else {
                showTrips()
                // While the trips are being made there is none yet: the page says how far they are.
                if model.knowsTrips { model.message = .tripGone }
            }
        }
    }
}
