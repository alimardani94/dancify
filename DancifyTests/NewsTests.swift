import Foundation
import Testing
@testable import Dancify

@Suite struct NewsTests {
    private func event(_ name: String, _ session: String = "a", tool: String? = nil, kind: String? = nil, said: String? = nil) -> SessionEvent {
        SessionEvent(name, session: session, folder: "/Users/me/Projects/Shop", tool: tool, kind: kind, lastMessage: said)
    }

    @Test func asksOnlyWhenNobodyAnswers() {
        var s = SessionLog()
        s.hear(event("UserPromptSubmit"), at: 0)
        s.hear(event("PermissionRequest", tool: "Bash"), at: 10)
        #expect(s.isWaiting && s.notices(at: 11).isEmpty, "give them a moment")
        #expect(s.nextChange(after: 11) == 16)
        #expect(s.notices(at: 16).map(\.reason) == [.permission(tool: "Bash")])
        #expect(s.notices(at: 16).first?.project == "Shop")
        s.hear(event("PostToolUse", tool: "Read"), at: 17)
        #expect(!s.notices(at: 17).isEmpty, "another tool finished, but it still waits")
        s.hear(event("PostToolUse", tool: "Bash"), at: 18)
        #expect(s.notices(at: 18).isEmpty && !s.isWaiting)
    }

    @Test func tellsQuestionsAndPlansApart() {
        var s = SessionLog()
        s.hear(event("PermissionRequest", "q", tool: "AskUserQuestion"), at: 0)
        s.hear(event("PermissionRequest", "p", tool: "ExitPlanMode"), at: 1)
        s.hear(event("Notification", "n", kind: "permission_prompt"), at: 2)
        s.hear(event("Notification", "i", kind: "idle_prompt"), at: 2)
        #expect(s.notices(at: 2).map(\.id) == ["n"], "Claude Code has waited already")
        #expect(s.notices(at: 9).map(\.reason) == [.permission(tool: nil), .question, .plan])
        s.hear(event("Notification", "q", kind: "permission_prompt"), at: 3)
        #expect(s.notices(at: 3).contains { $0.reason == .question }, "still known to be a question")
    }

    @Test func onlyLongerTasksAreAnnounced() {
        var s = SessionLog()
        s.hear(event("UserPromptSubmit"), at: 0)
        s.hear(event("Stop", said: "Hi"), at: 5)
        #expect(s.notices(at: 5).isEmpty)
        s.hear(event("UserPromptSubmit"), at: 100)
        s.hear(event("Stop", said: "\n## **All tests** pass\nMore"), at: 160)
        #expect(s.notices(at: 160).first?.reason == .finished)
        #expect(s.notices(at: 160).first?.detail == "All tests pass")
        s.tidy(at: 250, isAway: true)
        #expect(!s.notices(at: 250).isEmpty, "waits for somebody who is away")
        s.tidy(at: 270, isAway: false)
        #expect(s.notices(at: 270).isEmpty)
    }

    @Test func urgentThingsComeFirst() {
        var s = SessionLog()
        s.hear(event("Stop", "done"), at: 0)
        s.hear(event("StopFailure", "broken"), at: 1)
        s.hear(event("PermissionRequest", "ask", tool: "Edit"), at: 2)
        #expect(s.notices(at: 10).map(\.id) == ["ask", "done", "broken"])
        s.hear(event("UserPromptSubmit", "done"), at: 11)
        s.hear(event("SessionEnd", "ask"), at: 11)
        #expect(s.notices(at: 12).map(\.id) == ["broken"])
        s.dismiss("broken")
        #expect(s.notices(at: 12).isEmpty)
    }

    @Test func namesWhoIsAsking() {
        var s = SessionLog()
        s.hear(SessionEvent("PermissionRequest", session: "x", folder: "/a/Shop", tool: "Bash", from: .codex), at: 0)
        #expect(s.notices(at: 6).first?.title == "Codex needs your permission")
        s.tidy(at: 1900, isAway: false)
        #expect(s.notices(at: 1900).isEmpty, "not every answer is reported")
    }

    @Test func badges() {
        #expect(Badges.read(#"{ "LSDisplayName"="Mail", "StatusLabel"={ "label"="3" }, "pid"=44750 }"#) == "3")
        #expect(Badges.read(#"{ "StatusLabel"={ "label"="" } }"#) == nil && Badges.read(#"{ "pid"=1 }"#) == nil)
        #expect(Badges.count("1,204") == 1204 && Badges.count("99+") == 99 && Badges.count("•") == nil)
        #expect(Badges.isNews(from: nil, to: "1") && Badges.isNews(from: "3", to: "4") && Badges.isNews(from: nil, to: "•"))
        #expect(!Badges.isNews(from: "4", to: "3") && !Badges.isNews(from: "4", to: nil) && !Badges.isNews(from: "4", to: "4"))
        var s = SessionLog()
        s.hear(4, from: "Mail", app: "com.apple.mail", at: 0)
        #expect(s.notices(at: 0).map(\.title) == ["Something new in Mail"] && !s.isWaiting)
    }

    private func home(_ settings: String?, _ assistant: Assistant = .claude) throws -> AssistantHooks {
        let home = FileManager.default.temporaryDirectory.appending(path: "assistant-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let hooks = AssistantHooks(assistant, home: home)
        try settings?.write(to: home.appending(path: hooks.file), atomically: true, encoding: .utf8)
        return hooks
    }
    private func object(_ hooks: AssistantHooks) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: hooks.home.appending(path: hooks.file))) as? NSDictionary)
    }

    @Test(arguments: Assistant.allCases) func leavesOtherSettingsAlone(assistant: Assistant) throws {
        let mine = #"{"theme":"dark","env":{"A":"1/2"},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[]}}"#
        let hooks = try home(mine, assistant), before = try object(hooks)
        #expect(!hooks.isOn)
        try hooks.set(true)
        try hooks.set(true)
        #expect(hooks.isOn)
        let all = try object(hooks), stop = try #require((all["hooks"] as? NSDictionary)?["Stop"] as? [Any])
        #expect(stop.count == 2, "theirs, and ours just once")
        #expect(all["theme"] as? String == "dark")
        try hooks.set(false)
        #expect(!hooks.isOn)
        #expect(try object(hooks) == before)
    }

    @Test func startsAFreshFileAndRefusesABrokenOne() throws {
        let fresh = try home(nil)
        try fresh.set(true)
        #expect(fresh.isOn)
        let broken = try home("{ oops")
        #expect(throws: AssistantHooks.Problem.self) { try broken.set(true) }
        #expect(try String(contentsOf: broken.home.appending(path: "settings.json"), encoding: .utf8) == "{ oops")
    }

    /// Runs the real shell line, the way Claude Code does.
    @Test(arguments: Assistant.allCases) func theHookLeavesANote(assistant: Assistant) throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID().uuidString)"), inbox = home.appending(path: AssistantHooks.folder)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        // The real pgrep leaves out whoever started it, which is Dancify in a test. This one says what it is told.
        let tools = home.appending(path: "bin"), pgrep = tools.appending(path: "pgrep")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        func pretend(isRunning: Bool) throws {
            try "#!/bin/sh\nexit \(isRunning ? 0 : 1)\n".write(to: pgrep, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pgrep.path)
        }
        func run(_ event: String) throws -> [URL] {
            let p = Process(), input = Pipe(), output = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", AssistantHooks(assistant).command(for: event)]
            p.environment = ["HOME": home.path, "PATH": "\(tools.path):/usr/bin:/bin", "__CFBundleIdentifier": "com.apple.Terminal"]
            p.standardInput = input
            p.standardOutput = output
            try p.run()
            input.fileHandleForWriting.write(Data(#"{"hook_event_name":"\#(event)","session_id":"s","cwd":"/a/b","tool_name":"Bash"}"#.utf8))
            try input.fileHandleForWriting.close()
            p.waitUntilExit()
            #expect(p.terminationStatus == 0)
            let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            #expect(said == (assistant == .codex && event == "Stop" ? "{}\n" : ""), "the assistant would read it")
            return try FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        }
        try pretend(isRunning: false)
        #expect(try run("PermissionRequest").isEmpty, "nobody is there to read it")
        try pretend(isRunning: true)
        #expect(try run("PostToolUse").isEmpty, "nobody is waiting")
        let note = try #require(try run("PermissionRequest").first), event = try #require(SessionEvent(Data(contentsOf: note)))
        #expect(event.assistant == assistant && event.app == "com.apple.Terminal" && event.tool == "Bash" && event.session == "s")
        try Data().write(to: inbox.appending(path: "waiting"))
        #expect(try run("PostToolUse").count == 2)
        try FileManager.default.removeItem(at: inbox)
        _ = try? run("Stop")
        #expect(!FileManager.default.fileExists(atPath: inbox.path))
    }
}
