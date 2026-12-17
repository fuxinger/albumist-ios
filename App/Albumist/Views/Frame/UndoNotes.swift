import SwiftUI
import UIKit.UIGestureRecognizerSubclass
import AlbumistCore

/// "Rückgängig" in every note right after a change (A159 point 7, Fuchs 17.12.2026, E30-90): one word and one symbol
/// everywhere, as the history's "Rückgängig machen" has them; before, the notes said "Widerrufen", which laypeople read as
/// the word of contracts and purchases. Its 44 pt to tap sit on the label, where the button takes the tap (H14).
struct UndoNoteButton: View {
    /// Waits while the change is being taken back (a spinner beside it, `checkingBeside`).
    var busy = false
    var action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Label("Rückgängig", systemImage: "arrow.uturn.backward")
                .labelStyle(.titleAndIcon)
                .checkingBeside(busy)
                .minimumHitTarget()
        }
        .font(.subheadline.weight(.semibold))
        .disabled(busy)
    }
}

/// The symbol of "Ignorieren" everywhere (A159 point 15): its own, not the crossed-out eye, which is "Ausblenden" in
/// Apple's Photos and "Vorschau ausgeblendet" here.
enum IgnoreSymbol {
    static let name = "nosign"
}

/// Where the notes are on the screen, in the window's points, so a tap on a note keeps it (`NextTapWatcher`).
@MainActor
final class UndoNoteFrames {
    static let shared = UndoNoteFrames()
    private var frames: [String: CGRect] = [:]

    func set(_ frame: CGRect?, for key: String) {
        frames[key] = frame
    }

    func contains(_ point: CGPoint) -> Bool {
        frames.values.contains { $0.contains(point) }
    }
}

extension View {
    /// Says where this note is on the screen (`UndoNoteFrames`): a tap there is no "next tap" (`UndoNote`).
    func undoNoteFrame(_ key: String) -> some View {
        onGeometryChange(for: CGRect.self) { proxy in
            GeometryCycleWatch.noteTransform("UndoNotes.frame", proxy.frame(in: .global))
        } action: { frame in
            UndoNoteFrames.shared.set(frame, for: key)
        }
        .onDisappear { UndoNoteFrames.shared.set(nil, for: key) }
    }

    /// Watches every touch of the window for the notes with "Rückgängig" (A159 point 20: „„Rückgängig“ bleibt sichtbar
    /// bis zum nächsten Tipp“): a tap anywhere but on a note takes away the notes that were there when it began
    /// (`UndoNote.gone`). Once per window; it never takes a touch from anything.
    func watchesTheNextTap() -> some View {
        background(NextTapWatcher())
    }
}

/// Puts `NextTapRecognizer` on the window this view is in, once, and tells it the model.
private struct NextTapWatcher: UIViewRepresentable {
    @Environment(AppModel.self) private var model

    func makeUIView(context: Context) -> WatcherView {
        let view = WatcherView()
        view.model = model
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: WatcherView, context: Context) {
        view.model = model
    }

    final class WatcherView: UIView {
        weak var model: AppModel?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else { return }
            let recognizer = window.gestureRecognizers?.compactMap { $0 as? NextTapRecognizer }.first ?? {
                let made = NextTapRecognizer(target: nil, action: nil)
                window.addGestureRecognizer(made)
                return made
            }()
            recognizer.shown = { [weak self] in self?.model?.undoNotesShown ?? [] }
            recognizer.ended = { [weak self] touch in
                guard let model = self?.model else { return }
                model.undoNotesGone(UndoNote.gone(after: touch))
            }
        }
    }
}

/// Sees every touch of the window and never recognises a gesture: it neither delays nor cancels a touch, and every other
/// recogniser works beside it. At the first finger down it asks which notes show; when the last finger lifts it says how
/// far the fingers moved and whether they lifted on a note.
private final class NextTapRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var shown: (@MainActor () -> Set<String>)?
    var ended: (@MainActor (UndoNote.Touch<String>) -> Void)?
    private var touch: UndoNote.Touch<String>?
    private var start = CGPoint.zero
    private var fingers = 0

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if fingers == 0, let first = touches.first {
            touch = UndoNote.Touch(shownAtDown: shown?() ?? [])
            start = first.location(in: view)
        }
        fingers += touches.count
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        note(touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        note(touches)
        fingers -= touches.count
        guard fingers <= 0 else { return }
        if var done = touch, let last = touches.first {
            done.liftedOnNote = UndoNoteFrames.shared.contains(last.location(in: view))
            ended?(done)
        }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        // The system took the touch (a call, an alert): no tap.
        state = .failed
    }

    override func reset() {
        super.reset()
        touch = nil
        fingers = 0
    }

    private func note(_ touches: Set<UITouch>) {
        for finger in touches {
            let point = finger.location(in: view)
            let moved = hypot(point.x - start.x, point.y - start.y)
            touch?.moved = max(touch?.moved ?? 0, Double(moved))
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// The note after a choice that changes no photo (`ChangeNote`): what the tap did, with its symbol, and "Rückgängig".
/// Above the tab bar like the one after "Anlegen" (`QuickCreateBar`), in the same place and look.
struct ChangeNoteBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let note = model.changeNote { bar(note) }
        }
        .animation(.smooth(duration: 0.35), value: model.changeNote?.id)
    }

    private func bar(_ note: ChangeNote) -> some View {
        AdaptiveStack(spacing: Theme.Spacing.m) {
            Label {
                Text(verbatim: note.text)
                    .compactLineLimit(2)
            } icon: {
                Image(systemName: note.symbol)
                    .foregroundStyle(Theme.accent)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            UndoNoteButton(busy: model.changeNoteUndoing) {
                Task { await model.undoChangeNote() }
            }
            .accessibilityIdentifier("changeNote.undo")
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.xs)
        .floatingPanel(cornerRadius: 22)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.s)
        .undoNoteFrame("change")
        // A container of its own: the button inside keeps "changeNote.undo".
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("changeNote.banner")
        .motionAwareTransition(.move(edge: .bottom).combined(with: .opacity))
    }
}
