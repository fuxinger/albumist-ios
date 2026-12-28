import Foundation
import Testing
@testable import AlbumistOwnerCheck
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The way of the report to the project's inbox and when it goes there by itself (A226, E30-162). The address in here is made up.
struct OwnerInboxTests {
    static let address = "https://objectstorage.eu-frankfurt-1.oraclecloud.com/p/made-up_SECRET/n/space/b/inbox/o/"
    static let sealed = Data((OwnerEnvelope.mark + "rest").utf8)
    static let made = Date(timeIntervalSince1970: 1_798_416_000)

    @Test func theTwoFormsOfTheAddress() throws {
        #expect(try #require(OwnerInbox(Self.address)).base.absoluteString == Self.address)
        #expect(OwnerInbox(" \(Self.address)\n") != nil, "a line break from pasting")
        #expect(OwnerInbox("https://space.objectstorage.eu-frankfurt-1.oci.customer-oci.com/p/made-up/n/space/b/inbox/o/") != nil)
    }

    @Test(arguments: [
        nil, "", "OWNER_INBOX", "http://objectstorage.eu-frankfurt-1.oraclecloud.com/p/a/n/b/b/c/o/", "https://example.org/p/a/n/b/b/c/o/",
        "https://oraclecloud.com.example.org/p/a/n/b/b/c/o/", "https://evil-oraclecloud.com/p/a/n/b/b/c/o/",
        "https://a@x.oraclecloud.com/p/a/n/b/b/c/o/", "https://x.oraclecloud.com:8443/p/a/n/b/b/c/o/",
        "https://x.oraclecloud.com/p/a/n/b/b/c/o/?x=1", "https://x.oraclecloud.com/p/a/n/b/b/c/o/file", "https://x.oraclecloud.com/p/a/n/b/b/c/o",
        "https://x.oraclecloud.com/p//n/b/b/c/o/", "https://x.oraclecloud.com/n/b/b/c/o/", "$(ALBUMIST_OWNER_INBOX)",
    ])
    func anythingElseIsNoInbox(_ text: String?) { #expect(OwnerInbox(text) == nil) }

    @Test func aNameSaysTimeAndBuildOnly() {
        #expect(OwnerInbox.name(made: Self.made, version: "0.1.0 (125)", random: 0xAB12) == "20261228T000000Z-b125-ab12.albumist")
        #expect(OwnerInbox.name(made: Self.made, version: "?", random: 1) == "20261228T000000Z-b0-1.albumist")
        #expect(OwnerInbox.name(made: Self.made, version: "1 (7)") != OwnerInbox.name(made: Self.made, version: "1 (7)"))
    }

    @Test func itPutsTheFileUnderItsName() throws {
        let request = try #require(OwnerInbox(Self.address)).request(for: "a.albumist")
        #expect(request.httpMethod == "PUT" && request.url?.absoluteString == Self.address + "a.albumist")
        #expect(request.allHTTPHeaderFields == ["Content-Type": "application/octet-stream"] && !request.httpShouldHandleCookies)
    }

    /// Only the answer 200 counts as sent; no answer and every other one do not.
    @Test func onlyAYesIsSent() async throws {
        let inbox = try #require(OwnerInbox(Self.address)), sealed = Self.sealed
        try await inbox.send(sealed, named: "a") { _, body in body == sealed ? 200 : 500 }
        for status in [201, 204, 301, 401, 404, 413, 429, 500, 503] {
            await #expect(throws: OwnerInbox.Failure.refused(status)) { try await inbox.send(sealed, named: "a") { _, _ in status } }
        }
        await #expect(throws: OwnerInbox.Failure.offline) { try await inbox.send(sealed, named: "a") { _, _ in throw URLError(.notConnectedToInternet) } }
    }

    /// The way there as the app takes it: only the inbox's own answer counts. Led elsewhere (Oracle never does), the report stays (second
    /// check 28.12.2026, M1). That it does not even go there needs iOS: `OwnerCheckTests.aDetourIsNotTaken`.
    @Test(arguments: ["here", "elsewhere"])
    func onlyTheInboxItselfAnswers(_ place: String) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Answering.self]
        let inbox = try #require(OwnerInbox(Self.address)), carry = OwnerInbox.network(configuration), sealed = Self.sealed
        if place == "here" {
            try await inbox.send(sealed, named: place, by: carry)
        } else {
            await #expect(throws: OwnerInbox.Failure.offline) { try await inbox.send(sealed, named: place, by: carry) }
        }
        #expect(configuration.timeoutIntervalForResource == 600, "a line that only trickles ends")
    }

    /// Says yes to everything, for „elsewhere“ from another address, as after a redirection.
    private final class Answering: URLProtocol {
        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let url = request.url, let other = URL(string: "https://example.org/"),
                  let answer = HTTPURLResponse(url: url.lastPathComponent == "here" ? url : other, statusCode: 200, httpVersion: nil, headerFields: nil)
            else { return }
            client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// After a tap that does not speak of sending, or with the switch off, the report waits (second check 28.12.2026, M2).
    @Test func itGoesOnlyAfterATapThatSaysSoOrByItself() {
        for (isOn, hasBegun) in [(true, false), (false, true), (false, false)] {
            let sending = OwnerSending(isOn: isOn, hasBegun: hasBegun)
            #expect(sending.mayGo(asked: true) && !sending.mayGo(asked: false) && sending.next(version: "1 (7)", hasReport: true) == .nothing)
        }
        #expect(OwnerSending(isOn: true, hasBegun: true).mayGo(asked: false))
    }

    @Test func nothingUnencryptedIsSent() async throws {
        let inbox = try #require(OwnerInbox(Self.address))
        for file in [Data(), Data("{\"photos\":[]}".utf8), Data(OwnerEnvelope.mark.utf8.dropLast(2))] {
            await #expect(throws: OwnerInbox.Failure.notEncrypted) {
                try await inbox.send(file, named: "a") { _, _ in Issue.record("it went out"); return 200 }
            }
        }
    }

    @Test func aBuildLooksOnceByItselfAfterTheFirstTap() {
        var sending = OwnerSending()
        #expect(sending.next(version: "1 (7)", hasReport: true) == .nothing, "never before the first tap")
        sending.hasBegun = true
        #expect(sending.next(version: "1 (7)", hasReport: false) == .check)
        sending.checked = "1 (7)"
        #expect(sending.next(version: "1 (7)", hasReport: false) == .nothing)
        #expect(sending.next(version: "1 (7)", hasReport: true) == .sendAgain, "it did not arrive yet")
        #expect(sending.next(version: "1 (8)", hasReport: true) == .check)
        sending.isOn = false
        #expect(sending.next(version: "1 (8)", hasReport: true) == .nothing)
    }

    @Test func whatWasKeptIsReadBack() throws {
        let sent = OwnerSending.Sent(date: Self.made, version: "1 (6)", bytes: 9)
        let sending = OwnerSending(isOn: false, hasBegun: true, checked: "1 (7)", sent: sent, failure: .refused(404))
        #expect(try JSONDecoder().decode(OwnerSending.self, from: JSONEncoder().encode(sending)) == sending)
    }
}
