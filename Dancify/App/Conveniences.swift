import AppKit
import Carbon.HIToolbox
import IOKit.ps
import ServiceManagement

/// ⌃⌥D anywhere on the Mac hides the dancers, or brings them back. Needs no permission.
@MainActor
final class HideShortcut {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
            MainActor.assumeIsolated { AppModel.shared.isHidden.toggle() }
            return noErr
        }, 1, &kind, nil, &handler)
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4443_4E52, id: 1), GetEventDispatcherTarget(), 0, &key)
    }
}

/// Settings kept between launches.
enum Setting {
    @MainActor static func save(_ key: String, _ value: Any) {
        #if DEBUG
        if RenderSheet.isCapturing || AppDelegate.isTesting { return }   // test runs leave the real settings alone
        #endif
        UserDefaults.standard.set(value, forKey: key)
    }
}

enum OpenAtLogin {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    /// macOS may still want the user to allow it in System Settings.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }
    static func set(_ on: Bool) throws { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
}

/// Reasons for the dancers to step aside by themselves.
enum PauseReason: Equatable, Sendable {
    case fullScreen, lowBattery
    var label: String { self == .fullScreen ? "Paused While an App Is Full Screen" : "Paused While the Battery Is Low" }

    @MainActor static func current(onLowBattery: Bool, inFullScreen: Bool) -> PauseReason? {
        if onLowBattery, isBatteryLow { return .lowBattery }
        return inFullScreen && isFullScreenInFront ? .fullScreen : nil
    }

    /// Running on the charger, as a Mac without a battery always is.
    static var isPluggedIn: Bool { IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo().takeRetainedValue())?.takeUnretainedValue() as String? == kIOPMACPowerKey }

    private static var isBatteryLow: Bool {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        guard IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey else { return false }
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        return sources.contains { source in
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { return false }
            return now * 100 / full < 15
        }
    }

    @MainActor private static var isFullScreenInFront: Bool {
        guard let windows = windowsWhileElsewhere else { return false }
        return isFullScreen(windows, screens: NSScreen.screens.map { (size: $0.frame.size, notch: $0.safeAreaInsets.top) })
    }

    /// Somebody is working in another app, rather than looking at the desktop.
    @MainActor static var isElsewhere: Bool { windowsWhileElsewhere.map(isWorking) ?? false }

    /// The app in front has a window to work in here. One whose windows are on another desktop, or swept aside to show this one, doesn't count.
    static func isWorking(_ windows: [Window]) -> Bool {
        windows.contains { $0.isFront && $0.layer == 0 && $0.frame.width > 240 && $0.frame.height > 160 }
    }

    /// Everything on screen, or nil when the desktop or Dancify itself is in front.
    @MainActor private static var windowsWhileElsewhere: [Window]? {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current, app.bundleIdentifier != "com.apple.finder",
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return list.compactMap { w -> Window? in
            guard let box = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: box),
                  let layer = w[kCGWindowLayer as String] as? Int, let owner = w[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            return Window(frame: frame, layer: layer, isFront: owner == app.processIdentifier)
        }
    }

    /// Ordinary windows of any app, in screen points from the bottom left. They hide the desktop behind them.
    @MainActor static var windowsInTheWay: [CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let height = NSScreen.screens.first?.frame.height else { return [] }
        return list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let box = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: box) else { return nil }
            return CGRect(x: f.minX, y: height - f.maxY, width: f.width, height: f.height)
        }
    }

    /// A window as the window server lists it, measured from the top left.
    struct Window { var frame: CGRect, layer = 0, isFront = false }

    /// The front app has an ordinary window covering a whole screen. Beside a notch the top strip stays black,
    /// which only differs from a maximised window in that there is no menu bar.
    static func isFullScreen(_ windows: [Window], screens: [(size: CGSize, notch: CGFloat)]) -> Bool {
        windows.contains { w in
            guard w.isFront, w.layer == 0 else { return false }
            return screens.contains { size, notch in
                guard abs(size.width - w.frame.width) < 1 else { return false }
                if abs(size.height - w.frame.height) < 1 { return true }
                guard notch > 0, abs(size.height - notch - w.frame.height) < 4 else { return false }
                return !windows.contains { bar in
                    bar.layer == CGWindowLevelForKey(.mainMenuWindow) && abs(bar.frame.minX - w.frame.minX) < 1
                        && bar.frame.maxY <= w.frame.minY + 4 && bar.frame.minY > w.frame.minY - 60
                }
            }
        }
    }
}
