import SwiftUI
import AlbumistCore

/// The one-time purchase button, on the purchase sheet (`UnlockSheet`) and in the settings (plugin
/// review W7).
/// Without a price from the App Store it says "Preis wird geladen …" and cannot be tapped, and
/// the price is loaded again with growing pauses while the button is on screen (a start
/// without network). With no price after `PurchaseRules.priceWaitLimit` seconds it says
/// "Gerade nicht verfügbar – nochmal versuchen", and a tap loads the price again (A101 I-13).
/// Rules: `PurchaseRules.unlockButton`.
struct UnlockButton: View {
    @Environment(Purchases.self) private var purchases
    /// The big accent button of the purchase sheet; plain in the settings list.
    var prominent = false
    /// No price came within the wait since the button appeared or a tap loaded it again (I-13: without the agreement
    /// for paid apps the App Store hands out no product, also in TestFlight).
    @State private var waitedForPrice = false

    var body: some View {
        if prominent {
            button.buttonStyle(PrimaryButtonStyle())
        } else {
            button
        }
    }

    @ViewBuilder
    private var button: some View {
        let state = PurchaseRules.unlockButton(hasPrice: purchases.displayPrice != nil, isPurchasing: purchases.isPurchasing,
                                               waitedForPrice: waitedForPrice ? Double(PurchaseRules.priceWaitLimit) : 0)
        Button {
            if state.tapLoadsPrice {
                // Loads the price again and waits anew (I-13).
                waitedForPrice = false
                Task { await purchases.loadProduct() }
            } else {
                Task { await purchases.purchase() }
            }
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
            case .unavailable:
                Text("Gerade nicht verfügbar – nochmal versuchen")
            }
        }
        .disabled(!state.isEnabled)
        .accessibilityIdentifier("unlock.buy")
        .task { await purchases.loadPriceUntilShown() }
        // No price within the wait: the button says so (I-13). A price that comes later turns it into "Für … freischalten".
        .task(id: waitedForPrice) {
            guard !waitedForPrice else { return }
            try? await Task.sleep(for: .seconds(PurchaseRules.priceWaitLimit))
            if !Task.isCancelled { waitedForPrice = true }
        }
    }
}
