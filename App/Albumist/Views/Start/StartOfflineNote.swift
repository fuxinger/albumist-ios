import SwiftUI

/// Under the shelf with the map off: where the map and the films are (draft 1), until it is hidden.
struct StartOfflineNote: View {
    var onHide: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Text("Karte und Reise-Filme gibt es mit „Orte online genauer bestimmen“ (Einstellungen › Datenschutz).")
                .font(.footnote)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onHide) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.noteText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Hinweis ausblenden"))
            .accessibilityIdentifier("startPage.offlineNote.hide")
        }
        .padding(.leading, Theme.Spacing.l)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay { CardEdge(shape: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.offlineNote")
    }
}
