import AppKit
import Observation

/// Listens for news from coding assistants and other apps, and has a dancer pass it on.
@MainActor @Observable
final class NewsDesk {
    /// The assistants whose sessions are followed.
    private(set) var followed: Set<Assistant> = []
    private(set) var problems: [Assistant: String] = [:]
    /// Bundle identifiers of the apps whose badges are watched.
    private(set) var apps: [String] { didSet { save("newsApps", apps) } }
    var hasSound: Bool { didSet { save("newsSound", hasSound) } }
    private(set) var notices: [Notice] = []

    @ObservationIgnored private let hooks: [AssistantHooks]
    @ObservationIgnored private let inbox: URL
    @ObservationIgnored private var log = SessionLog()
    @ObservationIgnored private var watch: (any DispatchSourceFileSystemObject)?
    @ObservationIgnored private var alarm: Timer?
    @ObservationIgnored private var rounds: Task<Void, Never>?
    /// Called with what is new, whenever anything changes.
    @ObservationIgnored var onChange: (_ new: [Notice]) -> Void = { _ in }
    /// Called when the user wants to work again after a break.
    @ObservationIgnored var onBackToWork: () -> Void = {}
    /// Called when they go to a meeting.
    @ObservationIgnored var onJoin: (_ id: String) -> Void = { _ in }
    /// Holds back whatever can wait.
    @ObservationIgnored private var isFocusing = false
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    init(hooks: [AssistantHooks] = Assistant.allCases.map { AssistantHooks($0) }, inbox: URL = AssistantHooks.inbox) {
        self.hooks = hooks
        self.inbox = inbox
        apps = UserDefaults.standard.stringArray(forKey: "newsApps") ?? []
        hasSound = UserDefaults.standard.object(forKey: "newsSound") as? Bool ?? true
        #if DEBUG
        if RenderSheet.isCapturing { apps = []; hasSound = false }
        #endif
    }

    private func save(_ key: String, _ value: Any) {
        #if DEBUG
        if RenderSheet.isCapturing || AppDelegate.isTesting { return }
        #endif
        UserDefaults.standard.set(value, forKey: key)
    }

    func start() {
        // A newer Dancify may ask for something else.
        for h in hooks where h.isOn { follow(h.assistant, true) }
        watchApps()
    }

    // MARK: Assistants

    func isInstalled(_ assistant: Assistant) -> Bool { hooks.first { $0.assistant == assistant }?.isInstalled == true }

    func follow(_ assistant: Assistant, _ on: Bool) {
        guard let h = hooks.first(where: { $0.assistant == assistant }) else { return }
        do {
            try h.set(on)
            problems[assistant] = nil
        } catch { problems[assistant] = error.localizedDescription }
        if h.isOn { followed.insert(assistant) } else { followed.remove(assistant) }
        if followed.isEmpty { stopListening() } else { listen() }
    }

    private func listen() {
        guard watch == nil else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: inbox, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Old news.
        for file in (try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: file) }
        let handle = Darwin.open(inbox.path, O_EVTONLY)
        guard handle >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.collect() } }
        source.setCancelHandler { close(handle) }
        source.resume()
        watch = source
    }

    private func stopListening() {
        guard watch != nil else { return }
        watch?.cancel()
        watch = nil
        // Without this folder, a hook that is still around does nothing.
        try? FileManager.default.removeItem(at: inbox)
        log = SessionLog()
        refresh()
    }

    private func collect() {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: [.creationDateKey])) ?? []).filter { $0.pathExtension == "json" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }.sorted { $0.1 < $1.1 }
        guard !files.isEmpty else { return }
        for (file, _) in files {
            // Read once and gone: these can hold what the assistant wrote.
            if let event = (try? Data(contentsOf: file)).flatMap(SessionEvent.init) { log.hear(event, at: Self.now) }
            try? fm.removeItem(at: file)
        }
        refresh()
    }

    // MARK: Other apps

    func add(app: String) { if !apps.contains(app) { apps.append(app); watchApps() } }
    func remove(app: String) { apps.removeAll { $0 == app }; log.dismiss(app); refresh(); watchApps() }

    /// Has a look at their icons every few seconds. Nothing runs while there is nothing to watch.
    private func watchApps() {
        rounds?.cancel()
        rounds = apps.isEmpty ? nil : Task { [weak self, apps] in
            var seen: [String: String?] = [:]
            while !Task.isCancelled {
                for id in apps {
                    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { seen[id] = nil; continue }
                    let label = await Badges.label(of: app.processIdentifier)
                    guard !Task.isCancelled else { return }
                    // What was already there isn't news, nor is what they are looking at.
                    if let old = seen[id], !app.isActive, Badges.isNews(from: old, to: label) {
                        self?.report(label.flatMap(Badges.count), app.localizedName ?? id, id)
                    } else if label == nil || app.isActive { self?.withdraw(id) }
                    seen[id] = .some(label)
                }
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
            }
        }
    }

    private func report(_ count: Int?, _ name: String, _ app: String) {
        log.hear(count, from: name, app: app, at: Self.now)
        refresh()
    }

    private func withdraw(_ app: String) {
        guard notices.contains(where: { $0.id == app }) else { return }
        log.dismiss(app)
        refresh()
    }

    // MARK: Showing

    /// For trying it out, and for trial runs.
    func pretend(_ events: [SessionEvent]) {
        for e in events { log.hear(e, at: Self.now - SessionLog.patience) }
        refresh()
    }

    /// Something Dancify noticed by itself.
    func say(_ notice: Notice) {
        log.hear(notice, at: Self.now)
        refresh()
    }

    /// While the user focuses, messages wait. `notice` is what there is to say about it.
    func focus(_ on: Bool, saying notice: Notice?) {
        isFocusing = on
        log.dismiss("focus")
        if let notice { log.hear(notice, at: Self.now) }
        refresh()
    }

    func dismiss(_ notice: Notice) {
        log.dismiss(notice.id)
        refresh()
    }

    /// Back to wherever the session is running, to the app, or to the call.
    func open(_ notice: Notice) {
        dismiss(notice)
        if case .breakOver = notice.reason { return onBackToWork() }
        if case .meeting = notice.reason { onJoin(notice.id) }
        if let link = notice.link { NSWorkspace.shared.open(link); return }
        guard let id = notice.app, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    private func refresh() {
        let now = Self.now
        let idle = CGEventType(rawValue: ~0).map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) } ?? 0
        log.tidy(at: now, isAway: idle > 60, isFocusing: isFocusing)
        let waiting = inbox.appending(path: "waiting"), fm = FileManager.default
        if watch != nil, log.isWaiting != fm.fileExists(atPath: waiting.path) {
            if log.isWaiting { fm.createFile(atPath: waiting.path, contents: nil) } else { try? fm.removeItem(at: waiting) }
        }
        let old = notices, next = log.notices(at: now, isFocusing: isFocusing)
        if next != old {
            notices = next
            let new = next.filter { n in !old.contains { $0.id == n.id && $0.reason == n.reason } }
            if hasSound, let first = new.first { NSSound(named: first.isUrgent ? "Ping" : "Glass")?.play() }
            onChange(new)
        }
        alarm?.invalidate()
        alarm = log.nextChange(after: now).map { at in
            Timer.scheduledTimer(withTimeInterval: max(0.1, at - now), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        }
    }
}
