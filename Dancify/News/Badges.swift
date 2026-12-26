import AppKit

/// The little numbers on the icons in the Dock. They say how much is waiting in an app, and nothing about what.
enum Badges {
    /// What an app has on its icon, or nil when there is nothing. macOS has no nicer way to ask.
    static func label(of app: pid_t) async -> String? {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                let p = Process(), out = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
                p.arguments = ["-all", "info", "\(app)"]
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { return done.resume(returning: nil) }
                let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                done.resume(returning: read(text))
            }
        }
    }

    static func read(_ text: String) -> String? {
        guard let found = text.firstMatch(of: /"StatusLabel"=\{ "label"="([^"]*)"/) else { return nil }
        return found.1.isEmpty ? nil : String(found.1)
    }

    /// Whether going from one label to the next means that something new came in.
    static func isNews(from old: String?, to new: String?) -> Bool {
        guard let new, new != old else { return false }
        guard let old else { return true }
        guard let a = count(old), let b = count(new) else { return true }
        return b > a
    }

    /// "1,204" and "99+" are numbers too.
    static func count(_ label: String) -> Int? { Int(label.filter { !",.+  ".contains($0) }) }
}
