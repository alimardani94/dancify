import CoreGraphics
import Foundation
import Observation

/// Has OpenAI draw somebody from three sides, then builds the 3D figure on this Mac.
@MainActor @Observable
final class Sketcher {
    enum Step: Int, CaseIterable, Comparable {
        case front, around, body
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
        var label: String {
            switch self {
            case .front: "Drawing the front"
            case .around: "Drawing the back and side"
            case .body: "Building the 3D dancer"
            }
        }
    }

    /// What OpenAI gets to see and read for one drawing.
    struct Request: Sendable { var prompt: String, pictures: [Data] }

    /// What is being done right now, or nil.
    private(set) var step: Step?
    var problem: String?
    /// Kept until something changes, so trying again never pays for the same drawing twice.
    private(set) var drawings: [DancerPrompt.View: Data] = [:]
    @ObservationIgnored private var work: Task<Void, Never>?

    /// The drawings as they are sent along with the next request, and kept next to the dancer for a later change of clothes.
    var references: [DancerPrompt.View: Data] { drawings.compactMapValues { Picture.image($0).flatMap { Picture.jpeg($0, quality: 0.92) } } }

    func forget() { drawings = [:] }
    func cancel() { work?.cancel() }

    /// Makes the figure and hands the finished file to `deliver`. The back and side also get to see the new front, as their first picture.
    func start(with painter: OpenAIImages, quality: OpenAIImages.Quality, _ request: @escaping (DancerPrompt.View) async throws -> Request, deliver: @escaping (_ file: URL) async throws -> Void) {
        guard step == nil else { return }
        problem = nil
        step = .front
        work = Task {
            do {
                let file = try await make(painter, quality, request)
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                try await deliver(file)
            } catch {
                // Stopping is not a problem worth telling about.
                if !(error is CancellationError), !Task.isCancelled { problem = error.localizedDescription }
            }
            step = nil
            work = nil
        }
    }

    private func make(_ painter: OpenAIImages, _ quality: OpenAIImages.Quality, _ request: (DancerPrompt.View) async throws -> Request) async throws -> URL {
        let front: Data
        if let kept = drawings[.front] { front = kept } else {
            let ask = try await request(.front)
            front = try await painter.draw(ask.prompt, from: ask.pictures, quality: quality)
            try await Task.detached(priority: .userInitiated) {
                guard let image = Picture.image(front) else { throw OpenAIImages.Failure.noPicture }
                try PhotoBody.check(front: image)
            }.value
            drawings[.front] = front
        }

        step = .around
        guard let reference = Picture.image(front).flatMap({ Picture.jpeg($0, quality: 0.92) }) else { throw OpenAIImages.Failure.noPicture }
        var missing: [(DancerPrompt.View, Request)] = []
        for view in [DancerPrompt.View.back, .side] where drawings[view] == nil { missing.append((view, try await request(view))) }
        // When one fails the other is still paid for, so it is waited for and kept.
        var failure: (any Error)?
        await withTaskGroup(of: (DancerPrompt.View, Result<Data, any Error>).self) { group in
            for (view, ask) in missing {
                group.addTask {
                    do { return (view, .success(try await painter.draw(ask.prompt, from: [reference] + ask.pictures, quality: quality))) } catch { return (view, .failure(error)) }
                }
            }
            for await (view, result) in group {
                switch result {
                case let .success(data): drawings[view] = data
                case let .failure(error): failure = failure ?? error
                }
            }
        }
        if let failure { throw failure }

        step = .body
        guard let back = drawings[.back], let side = drawings[.side] else { throw OpenAIImages.Failure.noPicture }
        do {
            return try await Task.detached(priority: .userInitiated) {
                guard let f = Picture.image(front), let b = Picture.image(back), let s = Picture.image(side) else { throw OpenAIImages.Failure.noPicture }
                let file = FileManager.default.temporaryDirectory.appending(path: "Dancify-\(UUID().uuidString).glb")
                try PhotoBody(front: f, back: b, side: s).glb().write(to: file)
                return file
            }.value
        } catch {
            // The same drawings would only fail again.
            switch error as? PhotoBody.Failure {
            case .badSide, .noFigure(.side): drawings[.side] = nil
            case .noFigure(.back): drawings[.back] = nil
            default: drawings = [:]
            }
            throw error
        }
    }
}
