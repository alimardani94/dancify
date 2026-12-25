import Foundation

/// Asks OpenAI to redraw pictures. Talks to one address only, with the user's own key.
struct OpenAIImages: Sendable {
    enum Failure: LocalizedError, Equatable {
        case badKey, noCredit, busy, refused, offline, noPicture
        case notAllowed(String), other(String)

        var errorDescription: String? {
            switch self {
            case .badKey: "OpenAI didn’t accept your API key. Check it in Settings, or create a new one."
            case .noCredit: "Your OpenAI account has no credit left, or has reached its spending limit. API use is paid for separately from ChatGPT."
            case .busy: "OpenAI is busy, or your account has reached its rate limit. Wait a minute and try again."
            case .refused: "OpenAI’s safety system turned this request down. Try another photo, or change your notes."
            case .offline: "OpenAI couldn’t be reached. Check your internet connection and try again."
            case .noPicture: "OpenAI answered without a picture. Try again."
            case let .notAllowed(why): "Your OpenAI account can’t use this image model yet. \(why)"
            case let .other(why): "OpenAI couldn’t draw this. \(why)"
            }
        }
    }

    enum Quality: String, CaseIterable, Identifiable, Sendable {
        case best, quick
        var id: Self { self }
        var title: String { self == .best ? "Best likeness" : "Faster and cheaper" }
        var model: String { self == .best ? "gpt-image-2.6-sunburst" : "gpt-image-2.6-flare" }
        var setting: String { self == .best ? "high" : "medium" }
    }

    static let address = URL(string: "https://api.openai.com/v1/images/edits")!

    let key: String
    var session: URLSession = Self.privateSession
    /// Pause before the second and third try when OpenAI is busy.
    var pauses: [Duration] = [.seconds(4), .seconds(12)]

    /// Leaves nothing behind on disk: no cache, no cookies.
    static let privateSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.timeoutIntervalForRequest = 600       // one picture can take minutes, with silence until it is done
        c.timeoutIntervalForResource = 900
        return URLSession(configuration: c)
    }()

    private struct Body: Encodable {
        struct Image: Encodable { var image_url: String }
        var model: String, prompt: String, images: [Image], size: String, quality: String
        var background = "transparent", output_format = "png", n = 1
        /// Keeps OpenAI from holding on to the pictures for later edits.
        var store = false
    }
    private struct Answer: Decodable {
        struct Picture: Decodable { var b64_json: String? }
        var data: [Picture]
    }
    private struct Problem: Decodable {
        struct Detail: Decodable { var message: String?, code: String?, type: String? }
        var error: Detail
    }

    /// Draws a new picture (PNG) from JPEG references.
    func draw(_ prompt: String, from pictures: [Data], quality: Quality) async throws -> Data {
        var request = URLRequest(url: Self.address)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(
            model: quality.model, prompt: prompt, images: pictures.map { .init(image_url: "data:image/jpeg;base64,\($0.base64EncodedString())") },
            size: "2048x2048", quality: quality.setting))

        for pause in pauses {
            do { return try await send(request) } catch Failure.busy { try await Task.sleep(for: pause) }
        }
        return try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw Failure.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw failure(status, data) }
        guard let text = (try? JSONDecoder().decode(Answer.self, from: data))?.data.first?.b64_json, let picture = Data(base64Encoded: text) else { throw Failure.noPicture }
        return picture
    }

    private func failure(_ status: Int, _ data: Data) -> Failure {
        let detail = (try? JSONDecoder().decode(Problem.self, from: data))?.error
        // Some answers quote the key back.
        let why = (detail?.message ?? "Error \(status).").replacingOccurrences(of: key, with: "your key")
        switch (status, detail?.code ?? detail?.type ?? "") {
        case (_, "insufficient_quota"), (_, "billing_hard_limit_reached"), (_, "billing_not_active"): return .noCredit
        case (_, "moderation_blocked"), (_, "content_policy_violation"): return .refused
        case (401, _): return .badKey
        case (403, _), (404, _): return .notAllowed(why)
        case (429, _), (500..., _): return .busy
        default: return .other(why)
        }
    }
}
