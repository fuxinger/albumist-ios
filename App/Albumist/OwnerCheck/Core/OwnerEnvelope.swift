#if ALBUMIST_OWNER
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The report as it leaves the iPhone (A226): packed and encrypted with Apple's CryptoKit for one public key, by HPKE (RFC 9180, base
/// mode, X25519, HKDF-SHA256, ChaCha20-Poly1305), which makes a new key for each report. Only the private key opens it; it lies in the
/// project's private folder and nowhere else, not even on the iPhone, so nobody can read a report that got lost.
///
/// The file: `mark`, the 32 bytes of the encapsulated key, then the sealed content with its tag. The content: one byte (`Packing`),
/// then the JSON of `OwnerReport`. `mark` is also HPKE's `info`, so a file of another kind or version does not open.
enum OwnerEnvelope {
    /// Also what the check before the upload looks for in the finished app: it is in every build that can make a report.
    static let mark = "albumist-owner-report-envelope/1\n"
    /// The public key (base64), made on 27.12.2026.
    static let recipient = "3H+IhO1BjP4jUQ5LlrHul+JymOXiGNwQ51EqN7w2ISk="
    static let encapsulatedKeyBytes = 32

    enum Packing: UInt8 {
        case none = 0
        /// Raw DEFLATE (`NSData.CompressionAlgorithm.zlib` writes no zlib header).
        case deflate = 1
    }

    struct Unreadable: Error {}

    static func content(_ json: Data) -> Data {
        #if canImport(CryptoKit)
        if let packed = try? (json as NSData).compressed(using: .zlib) as Data { return Data([Packing.deflate.rawValue]) + packed }
        #endif
        return Data([Packing.none.rawValue]) + json
    }

    #if canImport(CryptoKit)
    private static let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly

    static func seal(_ json: Data, for recipient: String = recipient) throws -> Data {
        guard let raw = Data(base64Encoded: recipient) else { throw Unreadable() }
        let key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw), mark = Data(mark.utf8)
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: mark)
        return try mark + sender.encapsulatedKey + sender.seal(content(json))
    }

    /// Only for the tests: the app has no private key.
    static func open(_ file: Data, with key: Curve25519.KeyAgreement.PrivateKey) throws -> Data {
        let mark = Data(mark.utf8)
        guard file.starts(with: mark), file.count > mark.count + encapsulatedKeyBytes else { throw Unreadable() }
        let rest = Data(file.dropFirst(mark.count))
        var opened = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: mark, encapsulatedKey: Data(rest.prefix(encapsulatedKeyBytes)))
        let content = try opened.open(Data(rest.dropFirst(encapsulatedKeyBytes)))
        guard let packing = content.first.flatMap(Packing.init(rawValue:)) else { throw Unreadable() }
        let packed = Data(content.dropFirst())
        switch packing {
        case .none: return packed
        case .deflate: return try (packed as NSData).decompressed(using: .zlib) as Data
        }
    }
    #endif
}
#endif
