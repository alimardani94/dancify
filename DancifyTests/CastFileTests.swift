import AppKit
import CryptoKit
import Foundation
import Testing
import os
@testable import Dancify

/// Getting the people in the gallery from GitHub.
@Suite(.serialized) struct CastFileTests {
    /// Answers in GitHub's place.
    private final class PretendGitHub: URLProtocol, @unchecked Sendable {
        static let answer = OSAllocatedUnfairLock(initialState: (status: 200, body: Data()))
        static let asked = OSAllocatedUnfairLock(initialState: [URLRequest]())
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            let (status, body) = Self.answer.withLock { $0 }, request = request
            Self.asked.withLock { $0.append(request) }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private let body = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0) })
    private let target = URL.cachesDirectory.appending(path: "DancifyTests-\(UUID().uuidString)/Cast/cast-test.glb")
    private var file: CastFile { CastFile(id: "cast-test", bytes: Int64(body.count), sha256: SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()) }

    private func fetch(_ status: Int, _ sent: Data) async throws {
        PretendGitHub.answer.withLock { $0 = (status, sent) }
        PretendGitHub.asked.withLock { $0 = [] }
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [PretendGitHub.self]
        try await file.fetch(to: target, with: URLSession(configuration: c))
    }
    private func tidy() { try? FileManager.default.removeItem(at: target.deletingLastPathComponent().deletingLastPathComponent()) }

    @Test func aWholeFileIsPutInPlace() async throws {
        defer { tidy() }
        try await fetch(200, body)
        #expect(try Data(contentsOf: target) == body)
        #expect(PretendGitHub.asked.withLock { $0.map(\.url?.absoluteString) } == ["https://raw.githubusercontent.com/alimardani94/dancify/main/Dancers/cast-test.glb"])
        try await fetch(200, body)      // over the one that is there
        #expect(try Data(contentsOf: target) == body)
    }

    @Test func anythingElseIsThrownAway() async throws {
        defer { tidy() }
        await #expect(throws: CastFile.Failure.damaged) { try await fetch(200, body.dropLast()) }
        await #expect(throws: CastFile.Failure.notThere) { try await fetch(404, Data("404: Not Found".utf8)) }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    /// What the app asks for is what is in the repository, and none of it is in the app.
    @MainActor @Test func theListMatchesTheRepository() throws {
        #expect(CastFile.all.map(\.id) == (CharacterSpec.realistic + CharacterSpec.hidden).map(\.id))
        for file in CastFile.all {
            let data = try Data(contentsOf: file.url, options: .mappedIfSafe)
            #expect(Int64(data.count) == file.bytes && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == file.sha256, "\(file.id)")
            #expect(Bundle.main.url(forResource: file.id, withExtension: "glb") == nil && Bundle.main.url(forResource: file.id, withExtension: "png") != nil)
        }
    }
}
