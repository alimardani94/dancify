import AppKit
import Observation

/// The top of a file or folder on the desktop, for a dancer to climb onto. Screen points, +Y up.
struct Perch: Equatable, Sendable {
    var x: Double
    var y: Double
    /// Underside of the lowest icon in the same column: where the climbing starts.
    var base: Double
    /// Room for somebody on their feet, rather than only sitting.
    var canStand = true

    func isSame(as o: Perch) -> Bool { abs(x - o.x) < 4 && abs(y - o.y) < 4 }

    /// Those worth climbing for a dancer of the given size: high enough off the floor, with headroom, and not behind a window.
    static func all(icons: [CGRect], screens: [(frame: CGRect, visible: CGRect)], windows: [CGRect], metre: Double) -> [Perch] {
        icons.compactMap { icon -> Perch? in
            guard let screen = screens.first(where: { $0.frame.contains(CGPoint(x: icon.midX, y: icon.midY)) }) else { return nil }
            let room = screen.frame.maxY - icon.maxY, margin = 0.36 * metre
            guard icon.maxY > screen.visible.minY + 0.4 * metre, room > 1.02 * metre else { return nil }
            guard !windows.contains(where: { $0.intersects(icon.insetBy(dx: icon.width * 0.2, dy: icon.height * 0.2)) }) else { return nil }
            let column = icons.filter { abs($0.midX - icon.midX) < icon.width / 2 && $0.maxY <= icon.maxY && $0.minY >= screen.visible.minY }
            let x = min(max(icon.midX, screen.frame.minX + margin), screen.frame.maxX - margin)
            guard abs(x - icon.midX) < icon.width * 0.6 else { return nil }
            return Perch(x: x, y: icon.maxY, base: Double(column.map(\.minY).min() ?? icon.minY), canStand: room > 1.78 * metre)
        }
    }
}

/// Asks the Finder where the icons are. Only their places on the desktop are read: no names, nothing is opened or moved.
@MainActor @Observable
final class DesktopIcons {
    enum Status: Equatable { case off, asking, ready, stacked, denied, failed }
    private(set) var status = Status.off
    /// Pictures of files and folders, without their names underneath.
    @ObservationIgnored private(set) var icons: [CGRect] = []
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var askedAt = -100.0

    func stop() {
        asking?.cancel()
        asking = nil
        icons = []
        status = .off
        askedAt = -100
    }

    func refreshIfDue() {
        let now = CACurrentMediaTime()
        guard asking == nil, now - askedAt > (status == .denied ? 60 : 15) else { return }
        askedAt = now
        #if DEBUG
        if let fake = Self.pretended { icons = fake; status = .ready; return }
        // Trial runs never bother the Finder unless told to.
        if RenderSheet.isCapturing, !CommandLine.arguments.contains("--real-icons") { return }
        #endif
        if status == .off { status = .asking }
        asking = Task { [weak self] in
            let answer = await Self.ask()
            guard let self, !Task.isCancelled else { return }
            asking = nil
            switch answer {
            case let .success(text):
                guard let screen = NSScreen.screens.first else { return }
                let layout = Layout.current
                status = layout.isStacked ? .stacked : .ready
                // The Finder measures from the top left of the main screen.
                icons = layout.isStacked ? [] : Self.read(text, screenHeight: Double(screen.frame.height))
                if layout.isSorted, !layout.isStacked {
                    // Sorted icons keep telling where they were before, so go by the places they fill.
                    icons = Self.sorted(icons.count, size: icons.first.map { Double($0.width) } ?? 64, spacing: layout.spacing, frame: screen.frame, visible: screen.visibleFrame)
                }
                // Never placed.
                icons.removeAll { $0.midX <= 16 && $0.midY >= screen.frame.maxY - 16 }
            case let .failure(problem):
                icons = []
                status = problem == .denied ? .denied : .failed
            }
        }
    }

    enum Problem: Error { case denied, other }

    /// How the Finder lays the desktop out, from its settings.
    struct Layout {
        var isSorted = false, isStacked = false, spacing = 54.0

        static var current: Layout {
            var l = Layout()
            let all = CFPreferencesCopyAppValue("DesktopViewSettings" as CFString, "com.apple.finder" as CFString) as? [String: Any], view = all?["IconViewSettings"] as? [String: Any]
            if let by = view?["arrangeBy"] as? String { l.isSorted = !["none", "grid"].contains(by.lowercased()) }
            if let by = all?["GroupBy"] as? String { l.isStacked = by.lowercased() != "none" }
            if let gap = view?["gridSpacing"] as? Double { l.spacing = gap }
            return l
        }
    }

    /// Sorted icons fill the right edge from the top down. Only that first column, since it is the one that is sure to be there.
    nonisolated static func sorted(_ count: Int, size: Double, spacing: Double, frame: CGRect, visible: CGRect) -> [CGRect] {
        let across = size + spacing + 12, down = size + spacing + 28, x = frame.maxX - across / 2, top = visible.maxY - 8
        let rows = Int((top - visible.minY) / down)
        return (0..<max(0, min(count, rows))).map { CGRect(x: x - size / 2, y: top - Double($0) * down - size, width: size, height: size) }
    }

    /// First line: the size of the icons. After that, x and y of each one's middle.
    nonisolated static func read(_ text: String, screenHeight: Double) -> [CGRect] {
        let lines = text.split(separator: "\n"), size = lines.first.flatMap { Double(String($0)) } ?? 64
        return lines.dropFirst().compactMap { line in
            let n = line.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return n.count == 2 ? CGRect(x: n[0] - size / 2, y: screenHeight - n[1] - size / 2, width: size, height: size) : nil
        }
    }

    private nonisolated static let script = """
        tell application "Finder"
            set size_ to 64
            try
                set size_ to icon size of icon view options of window of desktop
            end try
            set places to desktop position of every item of desktop
        end tell
        set out to size_ as text
        repeat with p in places
            set out to out & linefeed & (item 1 of p) & "," & (item 2 of p)
        end repeat
        return out
        """

    /// In a process of its own, so a slow Finder or an open question from macOS never holds up the dancing.
    private nonisolated static func ask() async -> Result<String, Problem> {
        await withCheckedContinuation { done in
            let job = Process(), out = Pipe(), problems = Pipe()
            job.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            job.arguments = ["-e", script]
            job.standardOutput = out
            job.standardError = problems
            job.terminationHandler = { job in
                let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let trouble = String(decoding: problems.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                done.resume(returning: job.terminationStatus == 0 ? .success(text) : .failure(trouble.contains("-1743") ? .denied : .other))
            }
            do { try job.run() } catch { job.terminationHandler = nil; done.resume(returning: .failure(.other)) }
        }
    }

    #if DEBUG
    /// `--icons 1200,300;1200,400` pretends there are icons with their middles there, counted from the bottom left.
    private static let pretended: [CGRect]? = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--icons"), i + 1 < args.count else { return nil }
        return args[i + 1].split(separator: ";").compactMap { p in
            let n = p.split(separator: ",").compactMap { Double($0) }
            return n.count == 2 ? CGRect(x: n[0] - 32, y: n[1] - 32, width: 64, height: 64) : nil
        }
    }()
    #endif
}
