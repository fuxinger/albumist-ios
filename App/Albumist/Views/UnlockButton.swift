import SwiftUI
import AlbumistCore

/// The one-time purchase button, on the purchase sheet (`UnlockSheet`) and in the settings (plugin
/// review W7).
/// Without a price from the App Store it says "Preis wird geladen …" and cannot be tapped, and
/// the price is loaded again with growing pauses while the button is on screen (a start
/// without network). Rules: `PurchaseRules.unlockButton`.
struct UnlockButton: View {
    @Environment(Purchases.self) private var purchases
    /// The big accent button of the purchase sheet; plain in the settings list.
    var prominent = false

    var body: some View {
        if prominent {
            button.buttonStyle(PrimaryButtonStyle())
        } else {
            button
        }
    }

    @ViewBuilder
    private var button: some View {
        let state = PurchaseRules.unlockButton(hasPrice: purchases.displayPrice != nil, isPurchasing: purchases.isPurchasing)
        Button {
            Task { await purchases.purchase() }
        } label: {
            switch state {
            case .purchasing:
                ProgressView().tint(prominent ? Theme.onAccent : nil)
                    .accessibilityLabel(Text("Kauf läuft"))
            case .buy:
                if let price = purchases.displayPrice {
                    Text("Für \(price) freischalten")
                }
            case .loadingPrice:
                HStack(spacing: Theme.Spacing.s) {
                    ProgressView().tint(prominent ? Theme.onAccent : nil)
                        .accessibilityHidden(true) // the text beside it says what runs
                    Text("Preis wird geladen …")
                }
            }
        }
        .disabled(!state.isEnabled)
        .accessibilityIdentifier("unlock.buy")
        .task {
            var attempt = 0
            while purchases.displayPrice == nil, !Task.isCancelled {
                await purchases.loadProductIfNeeded()
                guard purchases.displayPrice == nil else { break }
                try? await Task.sleep(for: .seconds(PurchaseRules.priceRetryDelay(attempt: attempt)))
                attempt += 1
            }
        }
    }
}
