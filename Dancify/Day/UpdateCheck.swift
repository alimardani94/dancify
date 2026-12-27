import Foundation
import Observation

/// Looks on GitHub for a newer Dancify. It only asks, and never downloads or installs anything.
@MainActor @Observable
final class UpdateCheck {
    struct Release: Decodable, Equatable, Sendable {
        var tag: String, page: URL
        var version: String { tag.hasPrefix("v") ? String(tag.dropFirst()) : tag }
        enum CodingKeys: String, CodingKey { case tag = "tag_name", page = "html_url" }
        /// Whatever the answer says, only a page on GitHub is ever opened.
        var isGenuine: Bool { page.scheme == "https" && page.host() == "github.com" && page.path().hasPrefix("/alimardani94/dancify/") }
    }
    enum Outcome: Equatable { case checking, upToDate, failed }

    private static let latest = URL(string: "https://api.github.com/repos/alimardani94/dancify/releases/latest")!
    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    var isOn: Bool { didSet { Setting.save("checksForUpdates", isOn); isOn ? start() : stop() } }
    private(set) var available: Release?
    /// How asking went, for whoever pressed the button.
    private(set) var outcome: Outcome?
    @ObservationIgnored private var rounds: Task<Void, Never>?
    /// Called once for every new version.
    @ObservationIgnored var onNews: (Release) -> Void = { _ in }

    init() { isOn = UserDefaults.standard.object(forKey: "checksForUpdates") as? Bool ?? true }

    /// A minute after opening, and then once a day.
    func start() {
        rounds?.cancel()
        guard isOn else { return }
        rounds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
            while !Task.isCancelled {
                await self?.look()
                try? await Task.sleep(for: .seconds(86_400), tolerance: .seconds(3600))
            }
        }
    }

    private func stop() { rounds?.cancel(); rounds = nil }

    func look() async {
        outcome = .checking
        var request = URLRequest(url: Self.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, answer) = try? await URLSession.shared.data(for: request), (answer as? HTTPURLResponse)?.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data), release.isGenuine else { outcome = .failed; return }
        hear(release)
    }

    func hear(_ release: Release) {
        guard Self.isNewer(release.version, than: Self.current) else { available = nil; outcome = .upToDate; return }
        available = release
        outcome = nil
        guard UserDefaults.standard.string(forKey: "toldVersion") != release.version else { return }
        Setting.save("toldVersion", release.version)
        onNews(release)
    }

    /// 1.10 comes after 1.9, and 1.4 is the same as 1.4.0.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}
