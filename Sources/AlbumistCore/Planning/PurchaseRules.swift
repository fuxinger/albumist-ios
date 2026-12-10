import Foundation

/// Which App Store entitlements unlock Albumist (one-time purchase, decision 2026-11-13).
/// Kept free of StoreKit so the rule is tested on Linux; the app maps StoreKit's
/// `Transaction.currentEntitlements` onto `Entitlement`.
public enum PurchaseRules {
    public struct Entitlement: Hashable, Sendable {
        public var productID: String
        /// StoreKit could verify the signed transaction (an unverified one never unlocks).
        public var isVerified: Bool
        /// Refunded, or no longer shared by the family organizer.
        public var isRevoked: Bool
        /// Bought by a family member and shared through Family Sharing (only delivered when
        /// Family Sharing is switched on for the product in App Store Connect).
        public var isFamilyShared: Bool
        /// StoreKit's transaction id, to match the list with what the app already saw.
        public var transactionID: UInt64?

        public init(productID: String, isVerified: Bool = true, isRevoked: Bool = false, isFamilyShared: Bool = false,
                    transactionID: UInt64? = nil) {
            self.productID = productID
            self.isVerified = isVerified
            self.isRevoked = isRevoked
            self.isFamilyShared = isFamilyShared
            self.transactionID = transactionID
        }
    }

    /// What the running app itself was told about the unlock's transactions: a purchase
    /// result, or an update (Ask to Buy approved, bought elsewhere, refunded, sharing ended).
    /// StoreKit's list of entitlements may lag behind both (in the Xcode test environment a
    /// purchase was missing from it right after it was made), and reads of the list run at
    /// the same time as purchases and updates (launch, restore, redeemed offer code). Merged
    /// with this, an older read can neither lock what was just bought nor unlock what was
    /// just refunded.
    public struct SessionKnowledge: Sendable, Equatable {
        /// Verified transactions of the unlock that the app was handed and that are not revoked.
        public private(set) var unlocking: Set<UInt64> = []
        /// Transactions of the unlock known to be revoked; the list never brings them back.
        public private(set) var revoked: Set<UInt64> = []

        public init() {}

        /// A verified transaction the app was handed. Others than the unlock are ignored. Returns whether it unlocks:
        /// the one rule for a purchase, an update and a list read (KAUF-01, audit 9.12.2026). A transaction known as
        /// refunded in this run does not unlock again when an update without the refund comes after it (Apple does
        /// not say in which order they arrive); "Kauf wiederherstellen" asks afresh (`forgetRevoked`).
        @discardableResult
        public mutating func saw(transactionID id: UInt64, productID: String, isRevoked: Bool, unlockProductID: String) -> Bool {
            guard productID == unlockProductID else { return false }
            if isRevoked {
                unlocking.remove(id)
                revoked.insert(id)
                return false
            }
            guard !revoked.contains(id) else { return false }
            unlocking.insert(id)
            return true
        }

        /// "Kauf wiederherstellen" asks the App Store afresh (KAUF-01): the refunds this run saw are forgotten, so a
        /// refund Apple took back unlocks with the read that follows. The read that follows the restore may lock:
        /// a refund still in force is missing from StoreKit's list and is StoreKit's latest transaction, revoked, so
        /// it is known again at once (`saw(latest:)`).
        public mutating func forgetRevoked() {
            revoked.removeAll()
        }

        /// StoreKit's latest transaction of the unlock (`Transaction.latest(for:)`), read with
        /// every list read that may lock. A refund takes the purchase out of StoreKit's list,
        /// so with the refund update missed (it never reached the listener in CI job
        /// 141111773431) the empty list looked like a list that lags behind a purchase, and the
        /// transaction the app saw bought kept it unlocked for the rest of the run. The latest
        /// transaction carries the refund as its revocation date: a verified, revoked one ends
        /// that transaction. Returns true only when that refund is new to this run (a refund already
        /// known does not let every later read lock again). Anything else changes nothing: a latest
        /// transaction that is not revoked never unlocks by itself (the list decides that).
        @discardableResult
        public mutating func saw(latest: Entitlement?, unlockProductID: String) -> Bool {
            guard let latest, latest.isVerified, latest.isRevoked, latest.productID == unlockProductID,
                  let id = latest.transactionID, !revoked.contains(id) else { return false }
            saw(transactionID: id, productID: latest.productID, isRevoked: true, unlockProductID: unlockProductID)
            return true
        }

        /// StoreKit's list merged with this knowledge. A transaction the list shows revoked is
        /// remembered as revoked; a known revoked one in the list is left out; a known
        /// unlocking one counts even when the list does not show it yet.
        public mutating func isUnlocked(listed: [Entitlement], productID: String) -> Bool {
            var counted: [Entitlement] = []
            for entitlement in listed {
                if let id = entitlement.transactionID {
                    if revoked.contains(id) { continue }
                    if entitlement.isRevoked && entitlement.isVerified && entitlement.productID == productID {
                        unlocking.remove(id)
                        revoked.insert(id)
                        continue
                    }
                }
                counted.append(entitlement)
            }
            return PurchaseRules.isUnlocked(by: counted, productID: productID) || !unlocking.isEmpty
        }
    }

    /// True when a verified, not revoked entitlement for `productID` exists. A purchase shared
    /// by the family counts like an own one: StoreKit only hands it out when sharing is on.
    public static func isUnlocked(by entitlements: [Entitlement], productID: String) -> Bool {
        entitlements.contains { $0.productID == productID && $0.isVerified && !$0.isRevoked }
    }

    /// What the unlock button shows (plugin review W7). Without a price from the App Store the
    /// button cannot buy anything: it says "Preis wird geladen …" and cannot be tapped, instead
    /// of "Freischalten" followed by "Der Kauf ist gerade nicht verfügbar" (App Review 2.1).
    public enum UnlockButton: Hashable, Sendable {
        case loadingPrice, buy, purchasing
        /// No price came within `priceWaitLimit` (A101 I-13, 2.12.2026: without the agreement for
        /// paid apps the App Store hands out no product, also in TestFlight, and the button said
        /// "Preis wird geladen …" for good). It says the purchase is not available right now; a
        /// tap loads the price again (`tapLoadsPrice`). The loading goes on meanwhile, and a price
        /// that comes turns it into `buy`.
        case unavailable

        /// Whether it can be tapped.
        public var isEnabled: Bool { self == .buy || self == .unavailable }
        /// A tap loads the price again instead of buying.
        public var tapLoadsPrice: Bool { self == .unavailable }
    }

    /// Seconds the button waits for a price before it says the purchase is not available (I-13):
    /// under the 10 seconds no display may stand still while work goes on.
    public static let priceWaitLimit = 8

    /// - Parameter waitedForPrice: seconds since the button began to wait for a price (since it
    ///   appeared, or since a tap loaded the price again).
    public static func unlockButton(hasPrice: Bool, isPurchasing: Bool, waitedForPrice: Double = 0) -> UnlockButton {
        if isPurchasing { return .purchasing }
        if hasPrice { return .buy }
        return waitedForPrice >= Double(priceWaitLimit) ? .unavailable : .loadingPrice
    }

    /// Seconds before the next try to load the price (offline at the start): 2, 4, 8, … 30.
    public static func priceRetryDelay(attempt: Int) -> Int {
        min(30, 2 << min(max(0, attempt), 4))
    }
}
