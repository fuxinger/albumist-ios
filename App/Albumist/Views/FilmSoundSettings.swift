import SwiftUI
import AlbumistMap

/// Whether trip films have sound (E30-146): the same switch as in the film.
struct FilmSoundSection: View {
    @AppStorage(FilmSoundSwitch.key) private var isOn = true

    var body: some View {
        Section {
            Toggle("Ton im Reisefilm", isOn: $isOn)
                .accessibilityIdentifier("settings.filmSound")
        } footer: {
            Text("Geräusche vom Ort und leise Musik. Ist dein iPhone stumm, bleibt es auch der Film.")
        }
    }
}

/// Whose music and sounds the trip film plays. Those who ask to be named are named, in their own words (`FilmSoundCredits`).
struct FilmSoundCreditsRow: View {
    var body: some View {
        NavigationLink { FilmSoundCreditsView() } label: {
            Text("Musik im Reisefilm: Josh Woodward. Geräusche von Freesound.")
                .font(.footnote).foregroundStyle(.noteText)
        }
        .accessibilityIdentifier("settings.about.soundCredits")
    }
}

private struct FilmSoundCreditsView: View {
    var body: some View {
        List {
            // As they ask for it, so in English.
            Section {
                Text(verbatim: FilmSoundCredits.music)
                ForEach(FilmSoundCredits.named, id: \.self) { Text(verbatim: FilmSoundCredits.line($0)) }
            } footer: {
                Text(verbatim: FilmSoundCredits.licences)
            }
            Section {
                ForEach(FilmSoundCredits.free, id: \.self) { Text(verbatim: FilmSoundCredits.line($0)) }
            }
        }
        .onPageGround()
        .font(.footnote)
        .textSelection(.enabled)
        .environment(\.locale, Locale(identifier: "en"))
        .navigationTitle("Musik und Geräusche")
        .navigationBarTitleDisplayMode(.inline)
    }
}
