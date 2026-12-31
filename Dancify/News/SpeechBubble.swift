import SwiftUI

/// What a dancer has to say, floating over their head. Without a dancer in sight it sits in the corner of the screen.
@MainActor
final class SpeechBubble {
    private let panel: NSPanel
    private let desk: NewsDesk
    private let host: NSHostingView<BubbleView>
    /// The dancer who is speaking.
    private(set) var speaker: String?
    var isShown: Bool { panel.isVisible }

    init(_ desk: NewsDesk) {
        self.desk = desk
        host = NSHostingView(rootView: BubbleView(desk: desk, hasTail: true))
        host.sizingOptions = [.intrinsicContentSize]
        panel = BubblePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = host
    }

    func show(from speaker: String?) {
        self.speaker = speaker
        host.rootView = BubbleView(desk: desk, hasTail: speaker != nil)
        host.layoutSubtreeIfNeeded()
        panel.setContentSize(host.fittingSize)
        if speaker == nil, let area = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.maxX - panel.frame.width - 12, y: area.maxY - panel.frame.height - 12))
        }
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    func hide() {
        speaker = nil
        if panel.isVisible { panel.orderOut(nil) }
    }

    /// Keeps the bubble over a head, and on the screen.
    func follow(_ head: SIMD2<Double>, on area: NSRect) {
        let size = panel.frame.size
        let x = min(max(head.x - size.width / 2, area.minX + 8), area.maxX - size.width - 8), y = min(max(head.y, area.minY + 8), area.maxY - size.height - 8)
        let origin = NSPoint(x: x.rounded(), y: y.rounded())
        // Breathing and small steps shouldn't make it tremble.
        if abs(origin.x - panel.frame.minX) > 3 || abs(origin.y - panel.frame.minY) > 3 { panel.setFrameOrigin(origin) }
    }

    #if DEBUG
    var status: String { "\(speaker ?? "corner"), \(isShown ? "\(panel.frame)" : "hidden")" }
    #endif
}

/// A few words over a dancer's head. Nothing to click, so clicks go through it.
@MainActor
final class ShoutBubble {
    private let panel = BubblePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let host = NSHostingView(rootView: ShoutView(text: ""))
    private(set) var speaker: String?
    private var text: String?

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .utilityWindow
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = host
    }

    func say(_ line: String, from id: String) {
        speaker = id
        guard line != text else { return }
        text = line
        host.rootView = ShoutView(text: line)
        host.layoutSubtreeIfNeeded()
        panel.setContentSize(host.fittingSize)
    }

    func hide() {
        speaker = nil
        text = nil
        if panel.isVisible { panel.orderOut(nil) }
    }

    /// Goes along with the head, a little behind it so that it doesn't shake with every beat.
    func follow(_ head: SIMD2<Double>, on area: NSRect) {
        let size = panel.frame.size
        let x = min(max(head.x - size.width / 2, area.minX + 8), area.maxX - size.width - 8), y = min(max(head.y, area.minY + 8), area.maxY - size.height - 8)
        let from = panel.frame.origin
        let to = panel.isVisible ? NSPoint(x: from.x + (x - from.x) * 0.2, y: from.y + (y - from.y) * 0.2) : NSPoint(x: x, y: y)
        if !panel.isVisible || abs(to.x - from.x) + abs(to.y - from.y) > 0.5 { panel.setFrameOrigin(to) }
        if !panel.isVisible { panel.orderFrontRegardless(); panel.invalidateShadow() }
    }

    #if DEBUG
    var status: String { "\(speaker ?? "nobody"): \(text ?? "-")" }
    #endif
}

private struct ShoutView: View {
    let text: String

    var body: some View {
        VStack(spacing: 0) {
            Text(text).font(.system(.title3, design: .rounded).weight(.semibold)).fixedSize()
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.background, in: .rect(cornerRadius: 16))
            Tail().fill(.background).frame(width: 18, height: 9)
        }
    }
}

private final class BubblePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct BubbleView: View {
    let desk: NewsDesk
    var hasTail: Bool
    private static let most = 3

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(desk.notices.prefix(Self.most)) { NoticeRow(notice: $0, desk: desk) }
                if desk.notices.count > Self.most { Text("and \(desk.notices.count - Self.most) more").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(12)
            .frame(width: 290, alignment: .leading)
            .background(.background, in: .rect(cornerRadius: 14))
            if hasTail { Tail().fill(.background).frame(width: 22, height: 11) }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct NoticeRow: View {
    let notice: Notice
    let desk: NewsDesk
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { desk.open(notice) } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon).font(.title3).foregroundStyle(tint).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.title).font(.headline)
                        if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                        if let detail = notice.detail { Text(detail).font(.callout).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(help)
            Button("Dismiss", systemImage: "xmark.circle.fill") { desk.dismiss(notice) }
                .buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(isHovered ? .secondary : .tertiary)
        }
        .onHover { isHovered = $0 }
    }

    private var help: String {
        switch notice.reason {
        case .focusOver: "Dismiss"
        case .breakOver: "Focus again"
        case .meeting: notice.link == nil ? "Open Calendar" : "Join the call"
        case .calendarBlocked: "Open System Settings"
        case .update: "See what’s new"
        default: notice.project == nil ? "Open \(notice.name)" : "Go to the session"
        }
    }

    private var subtitle: String? {
        switch notice.reason {
        case let .focusOver(worked, rest): return "\(FocusTimer.minutes(worked)) done. Back in \(rest)."
        case let .breakOver(next): return "Click to focus for \(FocusTimer.minutes(next))."
        case let .meeting(start, call):
            return "\(call == .soon ? "Starts" : "Started") at \(start.formatted(date: .omitted, time: .shortened))" + (notice.link == nil ? "" : ". Click to join.")
        case .calendarBlocked: return "Click to allow it, or you’ll miss meetings."
        case .update: return "Click to see what’s new."
        default: break
        }
        if case let .messages(count) = notice.reason { return count.map { "\($0.formatted()) waiting" } }
        if case let .permission(tool?) = notice.reason, let project = notice.project { return "\(project), to use \(tool)" }
        return notice.project
    }

    private var icon: String {
        switch notice.reason {
        case .permission: "hand.raised.fill"
        case .question: "questionmark.bubble.fill"
        case .plan: "list.bullet.clipboard.fill"
        case .finished: "checkmark.circle.fill"
        case .stopped: "exclamationmark.triangle.fill"
        case .messages: "envelope.badge.fill"
        case .focusOver: "cup.and.saucer.fill"
        case .breakOver: "timer"
        case .meeting: notice.link == nil ? "calendar" : "video.fill"
        case .calendarBlocked: "calendar.badge.exclamationmark"
        case .update: "sparkles"
        }
    }

    private var tint: Color {
        switch notice.reason {
        case .finished: .green
        case .stopped: .red
        case .messages, .meeting(_, .soon): .blue
        case .meeting(_, .now): .red
        case .focusOver: .green
        case .update: .purple
        default: .orange
        }
    }
}

private struct Tail: SwiftUI.Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.midX - 2, y: r.minY + 2))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX + 2, y: r.minY + 2))
        }
    }
}
