import SwiftUI
import AlbumistMap

/// The sound (E30-146), pause and close, top right all the time, from the tap on (blind check 6: the buttons must not move). Like the
/// map's bar, they grow with the text up to the largest normal size, and a long press shows them in the large content
/// viewer. The whole round button answers a tap, not only its symbol (I-05).
struct FilmControls: View {
    let player: FilmPlayer?
    /// Before the film is worked out (`player` nil): whether the pause button was pressed.
    let pausedEarly: Bool
    let onEarlyPause: () -> Void
    let onClose: () -> Void
    let sound: FilmSoundPlayer
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            // Goes together with the pause button beside it, so that none of the others moves.
            if sound.isThere, player.map(Self.pauses) ?? true { soundSwitch }
            if let player {
                if Self.pauses(player) {
                    pause(running: player.isRunning) { if player.isRunning { player.pause() } else { player.resume() } }
                }
            } else {
                pause(running: !pausedEarly, action: onEarlyPause)
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: side, height: side)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.film.close")
            .accessibilityShowsLargeContentViewer { Label("Schließen", systemImage: "xmark") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Whether the pause button shows over the film that plays (`flight.edition`): today's film (E30-42: main's) until its
    /// clock ends; the new film only until „Nochmal“ and „Fertig“ show (review 4.12.2026, P36: pausing there stopped
    /// nothing one could see).
    static func pauses(_ player: FilmPlayer) -> Bool {
        guard player.flight.edition == .journey else { return !player.isFinished }
        return !player.isFinished && player.endButtons < 0.5
    }

    /// The film's sound on or off, kept for the next film. The silent switch always comes first.
    private var soundSwitch: some View {
        Button { sound.toggle() } label: {
            Image(systemName: sound.isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.body.weight(.semibold))
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel(sound.isOn ? Text("Ton aus") : Text("Ton an"))
        .accessibilityIdentifier("worldmap.film.sound")
        .accessibilityShowsLargeContentViewer {
            if sound.isOn { Label("Ton aus", systemImage: "speaker.wave.2.fill") } else { Label("Ton an", systemImage: "speaker.slash.fill") }
        }
    }

    /// "Anhalten" while the film runs, "Fortsetzen" while it stands (English "Resume", not the "Continue" of a step,
    /// second check 2.12.2026, K3).
    private func pause(running: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: running ? "pause.fill" : "play.fill")
                .font(.body.weight(.semibold))
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel(running ? Text("Anhalten") : Text("Fortsetzen"))
        .accessibilityIdentifier("worldmap.film.pause")
        .accessibilityShowsLargeContentViewer {
            if running { Label("Anhalten", systemImage: "pause.fill") } else { Label("Fortsetzen", systemImage: "play.fill") }
        }
    }
}
