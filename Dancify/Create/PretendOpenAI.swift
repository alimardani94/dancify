#if DEBUG
import Foundation
import os

/// Answers in OpenAI's place for tests and trial runs, so neither needs a key, a connection or money.
final class PretendOpenAI: URLProtocol, @unchecked Sendable {
    struct Script: Sendable {
        var drawings: [DancerPrompt.View: Data] = [:]
        /// Given out first, one per request for that view: status and body.
        var problems: [DancerPrompt.View: [(Int, String)]] = [:]
        /// How long drawings take. Problems come at once.
        var delay = 0.0
        /// Everything that was asked, in order.
        var asked: [(request: URLRequest, body: Data, view: DancerPrompt.View)] = []
    }
    static let script = OSAllocatedUnfairLock(initialState: Script())

    static func images(key: String) -> OpenAIImages {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [PretendOpenAI.self]
        return OpenAIImages(key: key, session: URLSession(configuration: c), pauses: [.milliseconds(5), .milliseconds(5)])
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    private let isStopped = OSAllocatedUnfairLock(initialState: false)
    override func stopLoading() { isStopped.withLock { $0 = true } }

    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var part = [UInt8](repeating: 0, count: 1 << 16)
            while case let n = stream.read(&part, maxLength: part.count), n > 0 { body.append(contentsOf: part[0..<n]) }
            stream.close()
        }
        let prompt = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["prompt"] as? String ?? ""
        let view: DancerPrompt.View = prompt.contains("Exactly from behind") ? .back : prompt.contains("Exact side profile") ? .side : .front
        let request = request, sent = body
        let (status, answer, delay) = Self.script.withLock { s -> (Int, Data, Double) in
            s.asked.append((request, sent, view))
            if var left = s.problems[view], !left.isEmpty {
                let (status, text) = left.removeFirst()
                s.problems[view] = left
                return (status, Data(text.utf8), 0)
            }
            return (200, Data(#"{"created":0,"data":[{"b64_json":"\#(s.drawings[view]?.base64EncodedString() ?? "")"}]}"#.utf8), s.delay)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            guard !isStopped.withLock({ $0 }) else { return }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: answer)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
#endif
