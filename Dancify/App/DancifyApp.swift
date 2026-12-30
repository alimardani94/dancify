import SwiftUI

@main
struct DancifyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Dancify", id: "gallery") {
            GalleryView().environment(model)
        }
        .defaultSize(width: 820, height: 680)

        MenuBarExtra(isInserted: .constant(!AppDelegate.isTesting)) {
            MenuContent().environment(model)
        } label: {
            MenuIcon().environment(model)
        }

        Settings { SettingsView().environment(model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Unit tests are hosted in the app; they should not fill the desktop with dancers.
    nonisolated static var isTesting: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if RenderSheet.runIfRequested() { return }
        #endif
        guard !Self.isTesting else {
            // Nor should anybody click on them by mistake, which would hold up the tests.
            NSApp.setActivationPolicy(.prohibited)
            NSApp.windows.forEach { $0.orderOut(nil) }
            return
        }
        guard !handOverToRunningCopy() else { return }
        AppModel.shared.launch()
        #if DEBUG
        if RenderSheet.captureIfRequested() { return }
        #endif
        NSApp.activate()
    }

    /// Dancers opened from the Finder, or straight from AirDrop.
    func application(_ application: NSApplication, open files: [URL]) {
        guard !Self.isTesting else { return }
        AppModel.shared.importModels(files.filter(\.isFileURL))
        if let open = AppModel.shared.openGallery { open() } else { AppModel.shared.wantsGallery = true }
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

    /// Opening the app again brings the gallery back. The dancers count as windows, so AppKit wouldn't.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard let open = AppModel.shared.openGallery else { return true }
        open()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { AppModel.shared.music.stop() }
}

/// Always there, unlike the gallery: opened with a dancer from the Finder, Dancify starts without any window.
private struct MenuIcon: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 4) {
            Image("MenuFigure")
            // How much longer, so nobody has to open the menu.
            if model.focus.isRunning { Text("\(model.focus.minutesLeft) min") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.focus.message.map { "Dancify. \($0)" } ?? "Dancify")
        .onAppear {
            model.openGallery = { [openWindow] in
                openWindow(id: "gallery")
                NSApp.activate()
            }
            if model.wantsGallery { model.wantsGallery = false; model.openGallery?() }
        }
    }
}

private struct MenuContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        Text(model.isHidden ? "Dancers Hidden" : model.pause?.label ?? model.musicMessage)
        Divider()
        Button("Open Dancify…") { openGallery() }
        if let new = model.updates.available { Button("Get Dancify \(new.version)…") { NSWorkspace.shared.open(new.page) } }
        Divider()
        switch model.focus.phase {
        case .focus: Button("Stop Focusing") { model.focus.stop() }
        case .rest:
            Button("End the Break") { model.focus.stop() }
            Button("Focus Again for \(FocusTimer.minutes(model.focus.length))") { model.focus.start() }
        case nil: Button("Focus for \(FocusTimer.minutes(model.focus.length))") { model.focus.start() }
        }
        Divider()
        Menu("Dancers") {
            if !model.imported.isEmpty { Section("Added by You") { toggles(model.imported.map(\.spec)) } }
            Section("People") { toggles(CharacterSpec.realistic) }
            Section("Characters") { toggles(CharacterSpec.roster) }
        }
        StylePicker()
        Toggle("Party Lights", isOn: $model.partyLights)
        Divider()
        Button(model.isHidden ? "Show Dancers" : "Hide Dancers") { model.isHidden.toggle() }.keyboardShortcut("d", modifiers: [.control, .option])
        Button("Drop Everyone from the Top") { model.dropEveryone() }.disabled(model.onStage.isEmpty)
        Button("Line Up and Dance Together") { model.lineUp() }.disabled(!model.canLineUp)
        Button("Send Everyone Home") { model.removeEveryone() }.disabled(model.onStage.isEmpty)
        Divider()
        Button("How to Play") { model.showsGuide = true; openGallery() }
        Button("Settings…") {
            openSettings()
            NSApp.activate()
        }
        .keyboardShortcut(",")
        Divider()
        Button("Quit Dancify") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func openGallery() {
        openWindow(id: "gallery")
        NSApp.activate()
    }

    private func toggles(_ specs: [CharacterSpec]) -> some View {
        ForEach(specs) { spec in
            if model.needsDownload(spec.id) {
                Button(model.downloads[spec.id] == nil ? "Download \(spec.name)" : "Stop Downloading \(spec.name)") { model.toggle(spec.id) }
            } else {
                Toggle(spec.name, isOn: Binding(get: { model.isOnStage(spec.id) }, set: { _ in model.toggle(spec.id) }))
            }
        }
    }
}
