import AppKit

/// Up to version 1.0 the app was called Dancer. Its settings and the dancers people added move in here.
enum PreviousName {
    private static let bundleID = "com.example.Dancer", folder = "Dancer"

    @MainActor static func moveInIfNeeded() {
        guard !AppDelegate.isTesting else { return }
        #if DEBUG
        // Trial runs leave the real files alone.
        if CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) { return }
        #endif
        // The two would put two sets of dancers on the desktop.
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach { $0.terminate() }
        moveIn(support: .applicationSupportDirectory, to: .standard, settings: UserDefaults.standard.persistentDomain(forName: bundleID) ?? [:])
    }

    /// Never replaces anything Dancify already has.
    static func moveIn(support: URL, to defaults: UserDefaults, settings: [String: Any]) {
        guard !defaults.bool(forKey: "movedIn") else { return }
        let fm = FileManager.default, old = support.appending(path: folder), new = support.appending(path: "Dancify")
        if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) {
            // Try again next time if it doesn't work out.
            do { try fm.moveItem(at: old, to: new) } catch { return }
        }
        for (key, value) in settings where defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        defaults.set(true, forKey: "movedIn")
    }
}
