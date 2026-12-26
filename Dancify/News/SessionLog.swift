import Foundation

/// A coding assistant whose sessions can be followed.
enum Assistant: String, CaseIterable, Sendable {
    case claude, codex
    var name: String { self == .claude ? "Claude" : "Codex" }
    var product: String { self == .claude ? "Claude Code" : "Codex" }
}

/// Something an assistant said happened in one of its sessions.
struct SessionEvent: Decodable, Equatable, Sendable {
    var event: String, session: String
    var folder: String?, tool: String?, kind: String?, lastMessage: String?
    /// The app the session runs in, to go back to.
    var app: String?
    var assistant = Assistant.claude

    enum CodingKeys: String, CodingKey {
        case event = "hook_event_name", session = "session_id", folder = "cwd", tool = "tool_name", kind = "notification_type", lastMessage = "last_assistant_message"
    }

    /// The hook writes the assistant and the app on the first line, and what it was given by the assistant after that.
    init?(_ data: Data) {
        guard let end = data.firstIndex(of: UInt8(ascii: "\n")), var e = try? JSONDecoder().decode(Self.self, from: data[data.index(after: end)...]) else { return nil }
        let from = String(decoding: data[..<end], as: UTF8.self).split(separator: " ")
        guard let assistant = from.first.flatMap({ Assistant(rawValue: String($0)) }) else { return nil }
        e.assistant = assistant
        e.app = from.count > 1 ? String(from[1]) : nil
        self = e
    }

    init(_ event: String, session: String, folder: String? = nil, tool: String? = nil, kind: String? = nil, lastMessage: String? = nil, app: String? = nil, from assistant: Assistant = .claude) {
        self.assistant = assistant
        (self.event, self.session, self.folder, self.tool, self.kind, self.lastMessage, self.app) = (event, session, folder, tool, kind, lastMessage, app)
    }
}

/// What a dancer has to say.
struct Notice: Identifiable, Equatable, Sendable {
    enum Reason: Equatable, Sendable { case permission(tool: String?), question, plan, finished, stopped, messages(Int?) }
    /// The session, or the app.
    let id: String
    var reason: Reason
    /// Who it is about: an assistant, or an app.
    var name: String
    /// Which project, for an assistant.
    var project: String?
    var detail: String?
    var app: String?

    /// The assistant can't go on without the user.
    var isAsking: Bool { switch reason { case .permission, .question, .plan: true; default: false } }

    var title: String {
        switch reason {
        case .permission: "\(name) needs your permission"
        case .question: "\(name) has a question"
        case .plan: "\(name) has a plan for you"
        case .finished: "\(name) is done"
        case .stopped: "\(name) had to stop"
        case .messages: "Something new in \(name)"
        }
    }
}

/// Follows what every session is up to, and works out what is worth interrupting somebody for.
struct SessionLog {
    /// Somebody sitting in front of it has answered by then.
    static let patience = 6.0
    /// Whoever asked for something this quick is still looking at it.
    static let quick = 20.0
    /// How long good news stays up.
    static let stay = 90.0
    /// Not every answer is reported, so questions don't stay for ever either.
    static let longest = 1800.0

    private struct Session {
        var startedAt: Double?
        var notice: Notice?, due = 0.0
    }
    private var sessions: [String: Session] = [:]

    /// Somebody is being waited for, so finished tools are worth hearing about.
    var isWaiting: Bool { sessions.values.contains { $0.notice?.isAsking == true } }

    /// What to show, with whatever holds Claude up first.
    func notices(at now: Double) -> [Notice] {
        sessions.values.filter { $0.notice != nil && $0.due <= now }
            .sorted { ($0.notice!.isAsking ? 0 : 1, $0.due, $0.notice!.id) < ($1.notice!.isAsking ? 0 : 1, $1.due, $1.notice!.id) }.compactMap(\.notice)
    }

    /// When there is something new to show or to take down.
    func nextChange(after now: Double) -> Double? {
        sessions.values.compactMap { s in s.notice.flatMap { s.due > now ? s.due : max(now, s.due + Self.stay($0)) } }.min()
    }

    mutating func hear(_ e: SessionEvent, at now: Double) {
        var s = sessions[e.session] ?? Session()
        defer { sessions[e.session] = s.notice == nil && s.startedAt == nil ? nil : s }
        func notice(_ reason: Notice.Reason, _ detail: String? = nil) -> Notice {
            let folder = e.folder.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
            return Notice(id: e.session, reason: reason, name: e.assistant.name, project: folder.isEmpty ? e.assistant.product : folder, detail: detail, app: e.app)
        }
        switch e.event {
        case "PermissionRequest":
            s.notice = notice(e.tool == "AskUserQuestion" ? .question : e.tool == "ExitPlanMode" ? .plan : .permission(tool: e.tool))
            s.due = now + Self.patience
        case "Notification" where e.kind == "permission_prompt":
            // Claude has already given them a moment.
            if s.notice?.isAsking != true { s.notice = notice(.permission(tool: nil)) ; s.due = now }
            s.due = min(s.due, now)
        case "PostToolUse":
            // Others may be running beside the one that needs an answer.
            switch s.notice?.reason {
            case let .permission(tool) where tool == nil || tool == e.tool: s.notice = nil
            case .question where e.tool == "AskUserQuestion", .plan where e.tool == "ExitPlanMode": s.notice = nil
            default: break
            }
        case "UserPromptSubmit":
            s.notice = nil
            s.startedAt = now
        case "Stop":
            s.notice = s.startedAt.map { now - $0 < Self.quick } == true ? nil : notice(.finished, Self.gist(e.lastMessage))
            s.due = now
            s.startedAt = nil
        case "StopFailure":
            s.notice = notice(.stopped)
            s.due = now
            s.startedAt = nil
        case "SessionEnd":
            s = Session()
        default: break
        }
    }

    /// The number on an app's icon went up.
    mutating func hear(_ count: Int?, from name: String, app: String, at now: Double) {
        sessions[app] = Session(notice: Notice(id: app, reason: .messages(count), name: name, app: app), due: now)
    }

    private static func stay(_ notice: Notice) -> Double { notice.isAsking ? longest : stay }

    /// Takes down what has been up long enough. It waits for somebody who is away.
    mutating func tidy(at now: Double, isAway: Bool) {
        for (id, s) in sessions {
            guard let notice = s.notice, now - s.due >= Self.stay(notice) - 0.01 else { continue }
            if isAway { sessions[id]!.due = now - Self.stay(notice) + 20 } else { dismiss(id) }
        }
    }

    mutating func dismiss(_ id: String) {
        sessions[id]?.notice = nil
        if sessions[id]?.startedAt == nil { sessions[id] = nil }
    }

    /// The first line of an answer, without its Markdown.
    static func gist(_ text: String?) -> String? {
        let lines = (text ?? "").split(whereSeparator: \.isNewline).lazy.map { line in
            line.trimmingCharacters(in: CharacterSet(charactersIn: "#>*-_` \t")).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        }
        return lines.first { !$0.isEmpty }.map { $0.count > 140 ? $0.prefix(139).trimmingCharacters(in: .whitespaces) + "…" : $0 }
    }
}
