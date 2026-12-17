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

/// Where the notes are on the screen, in the window's points, one frame for each copy shown (`UndoNote.Frames`), so a tap
/// on any copy keeps the notes (`NextTapWatcher`).
@MainActor
final class UndoNoteFrames {
    static let shared = UndoNoteFrames()
    private var frames = UndoNote.Frames<UUID>()

    func set(_ frame: CGRect?, for copy: UUID) {
        frames.set(frame, for: copy)
    }

    func contains(_ point: CGPoint) -> Bool {
        frames.contains(point)
    }
}

/// Says where one copy of a note is on the screen: the same note stands on every tab, a sheet's stack and the photo
/// viewer at once, and each copy keeps and takes away only its own frame (second review of A159 D1, S1).
private struct UndoNoteFrame: ViewModifier {
    @State private var copy = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                GeometryCycleWatch.noteTransform("UndoNotes.frame", proxy.frame(in: .global))
            } action: { frame in
                UndoNoteFrames.shared.set(frame, for: copy)
            }
            .onDisappear { UndoNoteFrames.shared.set(nil, for: copy) }
    }
}

extension View {
    /// Says where this note is on the screen (`UndoNoteFrames`): a tap there is no "next tap" (`UndoNote`).
    func undoNoteFrame() -> some View {
        modifier(UndoNoteFrame())
    }

    /// VoiceOver's escape (two fingers in a Z) on a note ends the notes: VoiceOver, Switch Control and Voice Control
    /// make no touch the watcher sees, so without it only another tab ends them (second review of A159 D1, B-M1).
    func endsTheNotesOnEscape(_ model: AppModel) -> some View {
        accessibilityAction(.escape) { model.undoNotesLeft() }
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
/// recogniser works beside it. At the first finger down it asks which notes show and whether the finger is on one; when
/// the last finger lifts it says how far the fingers moved and whether they lifted on a note.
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
            start = first.location(in: view)
            touch = UndoNote.Touch(shownAtDown: shown?() ?? [], downOnNote: UndoNoteFrames.shared.contains(start))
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
        // A copy, written back once: `touch?.moved = max(touch?.moved …)` reads `touch` while it is being written
        // (Swift's exclusive access, CI 50111550770).
        guard var current = touch else { return }
        for finger in touches {
            let point = finger.location(in: view)
            current.moved = max(current.moved, Double(hypot(point.x - start.x, point.y - start.y)))
        }
        touch = current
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
                Task { await model.undoChangeNote(note) }
            }
            .accessibilityIdentifier("changeNote.undo")
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.xs)
        .floatingPanel(cornerRadius: 22)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.bottom, Theme.Spacing.s)
        .undoNoteFrame()
        // A container of its own: the button inside keeps "changeNote.undo".
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("changeNote.banner")
        .endsTheNotesOnEscape(model)
        .motionAwareTransition(.move(edge: .bottom).combined(with: .opacity))
    }
}
