import Foundation

/// Asks a coding assistant to tell Dancify what its sessions are up to, with hooks in its own settings file. Everything else in there is left alone.
struct AssistantHooks {
    enum Problem: LocalizedError {
        case unreadable(String)
        var errorDescription: String? { if case let .unreadable(file) = self { "\(file) isn’t valid JSON, so Dancify left it alone. Fix it and try again." } else { nil } }
    }

    let assistant: Assistant
    /// The assistant's own folder.
    let home: URL
    init(_ assistant: Assistant, home: URL? = nil) {
        self.assistant = assistant
        self.home = home ?? URL.homeDirectory.appending(path: ".\(assistant.rawValue)", directoryHint: .isDirectory)
    }

    /// Where the hooks leave their notes.
    static let folder = "Library/Application Support/Dancify/News"
    static var inbox: URL { ModelLibrary.folder.deletingLastPathComponent().appending(path: "News", directoryHint: .isDirectory) }
    /// Codex keeps its hooks in a file of their own.
    var file: String { assistant == .claude ? "settings.json" : "hooks.json" }
    private var settings: URL { home.appending(path: file).resolvingSymlinksInPath() }

    var isInstalled: Bool { FileManager.default.fileExists(atPath: home.path) }

    /// Leaves a note for Dancify, if it is running. Never gets in the assistant's way, whatever happens.
    private var note: String { """
        [ -d "$d" ] && pgrep -xq Dancify || exit 0; f=$(mktemp "$d/in.XXXXXXXX") || exit 0; \
        { printf '%s %s\\n' \(assistant.rawValue) "$__CFBundleIdentifier"; cat; } > "$f" && mv "$f" "$f.json"; exit 0
        """ }
    private static let start = "d=\"$HOME/\(folder)\"; "
    private var events: [String] { ["PermissionRequest", "PostToolUse", "UserPromptSubmit", "Stop", "SessionEnd"] + (assistant == .claude ? ["Notification", "StopFailure"] : []) }

    func command(for event: String) -> String {
        // Codex wants to read something back when it stops; this means nothing special.
        (assistant == .codex && event == "Stop" ? "echo '{}'; " : "")
            // This one comes with every tool, so it only looks for a file unless somebody is being waited for.
            + Self.start + (event == "PostToolUse" ? "[ -e \"$d/waiting\" ] || exit 0; " : "") + note
    }

    private func group(for event: String) -> [String: Any] {
        var hook: [String: Any] = ["type": "command", "command": command(for: event), "timeout": event == "SessionEnd" ? 3 : 10]
        if assistant == .claude, event != "SessionEnd" { hook["async"] = true }
        return event == "Notification" ? ["matcher": "permission_prompt", "hooks": [hook]] : ["hooks": [hook]]
    }

    private func read() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: settings) else {
            if FileManager.default.fileExists(atPath: settings.path) { throw Problem.unreadable("~/.\(assistant.rawValue)/\(file)") }
            return [:]
        }
        if data.allSatisfy({ [9, 10, 13, 32].contains($0) }) { return [:] }
        guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], all["hooks"] == nil || all["hooks"] is [String: Any] else { throw Problem.unreadable("~/.\(assistant.rawValue)/\(file)") }
        return all
    }

    private static func isOurs(_ hook: Any) -> Bool { ((hook as? [String: Any])?["command"] as? String)?.contains(folder) == true }

    var isOn: Bool {
        guard let hooks = (try? read())?["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { (($0 as? [[String: Any]]) ?? []).contains { (($0["hooks"] as? [Any]) ?? []).contains(where: Self.isOurs) } }
    }

    func set(_ on: Bool) throws {
        let before = try read()
        var all = before, hooks = all["hooks"] as? [String: Any] ?? [:]
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let left = groups.compactMap { group -> [String: Any]? in
                guard let list = group["hooks"] as? [Any], list.contains(where: Self.isOurs) else { return group }
                var group = group
                let others = list.filter { !Self.isOurs($0) }
                group["hooks"] = others
                return others.isEmpty ? nil : group
            }
            hooks[event] = left.isEmpty && !groups.isEmpty ? nil : left
        }
        if on { for event in events { hooks[event] = (hooks[event] as? [Any] ?? []) + [group(for: event)] } }
        all["hooks"] = hooks.isEmpty ? nil : hooks
        guard !NSDictionary(dictionary: all).isEqual(to: before) else { return }
        // Keep what was there the first time, just in case.
        let spare = home.appending(path: file.replacingOccurrences(of: ".json", with: ".before-dancify.json")), fm = FileManager.default
        if on, fm.fileExists(atPath: settings.path), !fm.fileExists(atPath: spare.path) { try fm.copyItem(at: settings, to: spare) }
        try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: settings, options: .atomic)
    }
}
