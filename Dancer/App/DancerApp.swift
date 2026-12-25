import SwiftUI

@main
struct DancerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Dancer", id: "gallery") {
            GalleryView().environment(model)
        }
        .defaultSize(width: 780, height: 640)

        MenuBarExtra("Dancer", systemImage: "figure.dance") {
            MenuContent().environment(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Unit tests are hosted in the app; they should not fill the desktop with dancers.
    private var isTesting: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if RenderSheet.runIfRequested() { return }
        #endif
        guard !isTesting, !handOverToRunningCopy() else { return }
        AppModel.shared.launch()
        #if DEBUG
        if RenderSheet.captureIfRequested() { return }
        #endif
        NSApp.activate()
    }

    /// Two copies would double the work and put two sets of dancers on the desktop.
    @MainActor private func handOverToRunningCopy() -> Bool {
        #if DEBUG
        if RenderSheet.isCapturing { return false }
        #endif
        guard let id = Bundle.main.bundleIdentifier,
              let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { $0 != .current && !$0.isTerminated }) else { return false }
        other.activate()
        NSApp.terminate(nil)
        return true
    }

    /// Closing the gallery leaves the dancers on the desktop.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) { AppModel.shared.music.stop() }
}

private struct MenuContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        Button("Choose Dancers…") {
            openWindow(id: "gallery")
            NSApp.activate()
        }
        Menu("Dancers") {
            ForEach(model.cast) { spec in
                Toggle(spec.name, isOn: Binding(get: { model.isOnStage(spec.id) }, set: { _ in model.toggle(spec.id) }))
            }
        }
        Divider()
        Button("Drop Everyone from Top") { model.dropEveryone() }.disabled(model.onStage.isEmpty)
        Button("Line Up and Dance Together") { model.lineUp() }.disabled(!model.canLineUp)
        Toggle("Hide Dancers (⌃⌥D)", isOn: $model.isHidden)
        if let pause = model.pause { Text(pause.label) }
        Divider()
        Button("Quit Dancer") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
