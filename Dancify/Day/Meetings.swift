import EventKit
import Foundation
import Observation

/// Something in the calendar that is about to start.
struct Meeting: Equatable, Sendable {
    var id: String, title: String, start: Date
    var link: URL?

    /// They hear about it this long before it starts, and again when it does. Somebody who was away can still be this late.
    static let notice = 300.0
    enum Call: String, Sendable { case soon, now }
    func call(at now: Date) -> Call? {
        let left = start.timeIntervalSince(now)
        return left > Self.notice || left < -Self.notice ? nil : left > 0 ? .soon : .now
    }
    /// When there is something new to say about it.
    func nextCall(after now: Date) -> Date? { [start - Self.notice, start].first { $0 > now } }

    /// Where calls are held, and what the address of one looks like. Anybody can put a link into an invitation, so no other is opened.
    private static let calls: [(host: String, paths: [String])] = [
        ("zoom.us", ["/j/", "/my/", "/s/", "/w/"]), ("zoomgov.com", ["/j/", "/my/", "/s/", "/w/"]), ("meet.google.com", ["/"]),
        ("teams.microsoft.com", ["/l/meetup-join/", "/meet/"]), ("teams.live.com", ["/meet/"]), ("webex.com", ["/meet/", "/join/", "/j.php"]),
        ("facetime.apple.com", ["/join"]), ("whereby.com", ["/"]), ("meet.jit.si", ["/"]),
    ]

    /// The first link to a call in what an invitation says.
    static func callLink(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = match.url, url.scheme == "https", let host = url.host()?.lowercased(), url.path().count > 1 else { continue }
                if calls.contains(where: { c in (host == c.host || host.hasSuffix("." + c.host)) && c.paths.contains { url.path().contains($0) } }) { return url }
            }
        }
        return nil
    }
}

/// Has a look in the calendar, once the user has switched it on.
@MainActor @Observable
final class Meetings {
    private(set) var isOn: Bool { didSet { Setting.save("tellsMeetings", isOn) } }
    private(set) var problem: String?
    /// Called for everything that is about to start, and again when it does.
    @ObservationIgnored var onDue: (Meeting, Meeting.Call) -> Void = { _, _ in }
    /// Called when macOS keeps the calendar closed although the user wants to be reminded.
    @ObservationIgnored var onBlocked: () -> Void = {}
    @ObservationIgnored private lazy var store = EKEventStore()
    @ObservationIgnored private var rounds: Task<Void, Never>?
    /// What has been said, or needn't be, until when.
    @ObservationIgnored private var told: [String: Date] = [:]
    private static var isAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    private static let denied = "Allow Dancify in System Settings, under Privacy & Security, Calendars."

    init() { isOn = UserDefaults.standard.bool(forKey: "tellsMeetings") }

    func start() {
        guard isOn else { return }
        if Self.isAllowed { watch() } else { ask() }
    }

    /// macOS asks the user the first time.
    func set(_ on: Bool) {
        problem = nil
        isOn = on
        if on { ask() } else { rounds?.cancel(); rounds = nil }
    }

    /// A newer copy of the app may have to ask again.
    private func ask() {
        Task {
            let isAllowed = (try? await store.requestFullAccessToEvents()) ?? false
            guard isOn else { return }
            if isAllowed { watch() } else { block() }
        }
    }

    /// Never quietly: somebody counts on being reminded.
    private func block() {
        rounds?.cancel()
        rounds = nil
        problem = Self.denied
        onBlocked()
    }

    /// They are on their way, so there is no need to call them again.
    func join(_ id: String) { told["\(id) now"] = .now + 2 * Meeting.notice }

    private func watch() {
        rounds?.cancel()
        rounds = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.look() else { return }
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(1))
            }
        }
    }

    /// Seconds until the next look, or nil when there is no use in one.
    private func look() -> Double? {
        guard Self.isAllowed else { block(); return nil }
        let now = Date.now, all = upcoming(now)
        told = told.filter { $0.value > now }
        for m in all {
            guard let call = m.call(at: now), told["\(m.id) \(call)"] == nil else { continue }
            told["\(m.id) \(call)"] = now + 3 * Meeting.notice
            onDue(m, call)
        }
        // On the dot, and otherwise often enough for what was only just added.
        return min(30, max(0.2, all.compactMap { $0.nextCall(after: now) }.min().map { $0.timeIntervalSince(now) } ?? 30))
    }

    private func upcoming(_ now: Date) -> [Meeting] {
        store.events(matching: store.predicateForEvents(withStart: now - Meeting.notice, end: now + Meeting.notice + 60, calendars: nil)).compactMap { e in
            guard !e.isAllDay, e.status != .canceled, e.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true, let start = e.startDate else { return nil }
            let title = e.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Each day of something that repeats counts on its own.
            return Meeting(id: "meeting \(e.eventIdentifier ?? title) \(start.timeIntervalSince1970)", title: title.isEmpty ? "Something in your calendar" : title, start: start,
                           link: Meeting.callLink(in: [e.url?.absoluteString, e.location, e.notes]))
        }
    }
}
