import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AlbumistOwnerCheck

/// The way to the strangers' pictures (A243), with a made-up server: only the piece that was asked for ever comes in.
struct OwnerStrangersNetworkTests {
    @Test(arguments: ["piece", "whole", "away", "flood", "more"]) func onlyAPieceComesIn(_ place: String) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Answering.self]
        let load = OwnerStrangersNetwork.loader(configuration)
        var request = URLRequest(url: try #require(URL(string: "https://example.org/\(place)")))
        request.setValue("bytes=2-5", forHTTPHeaderField: "Range")
        switch place {
        case "piece":
            let answer = try await load(request)
            #expect(answer.status == 206 && answer.data == Data("2345".utf8) && answer.range == "bytes 2-5/10")
        case "whole":
            let answer = try await load(request)
            #expect(answer.status == 200 && answer.data.isEmpty && answer.wait == 7)
        case "flood", "more":
            // More than was asked for is cut off, whether it was announced or not, and is no piece of the archive.
            let answer = try await load(request)
            #expect(answer.status == OwnerStrangersNetwork.tooMuch && answer.data.isEmpty)
        default: await #expect(throws: (any Error).self) { _ = try await load(request) }
        }
        #expect(configuration.urlCache == nil && configuration.timeoutIntervalForResource == 600)
    }

    /// Stopped before it even began, it ends too: „Pause“ waits for it.
    @Test func stoppedBeforeItBeganItEnds() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Answering.self]
        let load = OwnerStrangersNetwork.loader(configuration), request = URLRequest(url: try #require(URL(string: "https://example.org/never")))
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<40 {
                group.addTask {
                    while !Task.isCancelled { await Task.yield() }
                    await #expect(throws: (any Error).self) { _ = try await load(request) }
                }
            }
            group.cancelAll()
            try await group.waitForAll()
        }
    }

    /// (On Linux Foundation follows no redirection of a made-up server, so the rule is asked itself.)
    @Test func itFollowsTheArchiveOnlyToAnEncryptedPlace() throws {
        let strangers = try OwnerStrangersWorld().strangers(), request = strangers.request(for: try #require(strangers.pieces(without: []).first))
        let next = try #require(OwnerStrangersNetwork.leadsOn(to: URL(string: "https://files.example.net/a?signed=1"), from: request))
        #expect(next.url?.host() == "files.example.net" && next.allHTTPHeaderFields == request.allHTTPHeaderFields && !next.allowsCellularAccess)
        for place in ["http://example.org/a", "file:///etc/hosts", "ftp://example.org/a"] {
            #expect(OwnerStrangersNetwork.leadsOn(to: URL(string: place), from: request) == nil, "\(place)")
        }
        #expect(OwnerStrangersNetwork.leadsOn(to: nil, from: request) == nil)
    }

    /// An archive of ten bytes at `/piece`; `/whole` gives all of it, `/flood` far more than it says, `/more` says so, `/away` and `/never` nothing.
    private final class Answering: URLProtocol {
        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let url = request.url else { return }
            func answer(_ status: Int, _ headers: [String: String]) -> HTTPURLResponse {
                guard let answer = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers) else { fatalError("no answer") }
                return answer
            }
            switch url.lastPathComponent {
            case "never": break
            case "flood":
                client?.urlProtocol(self, didReceive: answer(206, ["Content-Range": "bytes 2-5/10"]), cacheStoragePolicy: .notAllowed)
                for _ in 0..<64 { client?.urlProtocol(self, didLoad: Data(count: 1_000_000)) }
                client?.urlProtocolDidFinishLoading(self)
            case "more":
                let headers = ["Content-Range": "bytes 2-5/10", "Content-Length": "5000000"]
                client?.urlProtocol(self, didReceive: answer(206, headers), cacheStoragePolicy: .notAllowed)
                client?.urlProtocolDidFinishLoading(self)
            case "away": client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            case "whole":
                client?.urlProtocol(self, didReceive: answer(200, ["Retry-After": "7"]), cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data("0123456789".utf8))
                client?.urlProtocolDidFinishLoading(self)
            default:
                let isAsked = request.value(forHTTPHeaderField: "Range") == "bytes=2-5"
                client?.urlProtocol(self, didReceive: answer(isAsked ? 206 : 200, ["Content-Range": "bytes 2-5/10"]), cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data("2345".utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
        override func stopLoading() {}
    }
}
