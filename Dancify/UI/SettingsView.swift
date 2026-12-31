import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Dancers") {
                SizeSlider()
                Toggle(isOn: $model.onTop) {
                    Text("Keep in front of windows")
                    Text("When off, they dance on the desktop, behind your windows.")
                }
                Toggle(isOn: $model.gravity) {
                    Text("Gravity")
                    Text("When off, dancers stay where you put them.")
                }
                Toggle(isOn: $model.climbsIcons) {
                    Text("Climb onto files and folders")
                    switch model.icons.status {
                    case .denied: Text("Allow Dancify to control Finder in System Settings, under Privacy & Security, Automation.")
                    case .stacked: Text("Your desktop uses Stacks, so there’s nothing to climb. Turn them off in Finder, under View, Use Stacks.")
                    case .failed: Text("Finder didn’t say where your icons are. Dancify will keep trying.")
                    default: Text("On the desktop, while no music plays. macOS asks you to allow this, so Dancify can ask Finder where the icons are.")
                    }
                }
                .disabled(!model.gravity)
            }
            Section {
                Toggle(isOn: $model.noticesDay) {
                    Text("Notice the time of day")
                    Text("Sleepy late at night, pleased when you plug in the charger, and in a hat on special days.")
                }
            }
            Section("Dancing") {
                Picker("When to dance", selection: $model.danceMode) {
                    ForEach(AppModel.DanceMode.allCases) { Text($0.label).tag($0) }
                }
                Toggle(isOn: $model.dancesInSilence) {
                    Text("Dance without music now and then")
                    Text("While it’s quiet, one of them calls “Let’s start dancing!” and everybody joins in for a while.")
                }
                .disabled(model.danceMode == .always)
                StylePicker()
                Toggle("Everyone dances the same routine", isOn: $model.inSync)
                Toggle(isOn: $model.partyLights) {
                    Text("Party lights")
                    Text("Coloured lights on the beat, and confetti when the music drops.")
                }
                Toggle(isOn: $model.extraSmooth) {
                    Text("Extra-smooth dancing")
                    Text("Uses more power.")
                }
            }
            NewsSection(news: model.news, meetings: model.meetings)
            FocusSection(focus: model.focus)
            Section("While You Work") {
                Toggle(isOn: $model.makesRoom) {
                    Text("Move to the corners")
                    Text("In other apps, they shrink into the bottom corners until you’re back on the desktop.")
                }
                .disabled(!model.onTop)
                Toggle("Hide when an app is full screen", isOn: $model.hidesInFullScreen)
                LabeledContent("Hide or show the dancers yourself", value: "⌃⌥D")
            }
            KeySection(studio: model.studio, isInSettings: true)
            Section("Dancify") {
                Toggle("Pause when the battery is below 15%", isOn: $model.pausesItself)
                Toggle(isOn: $model.opensAtLogin) {
                    Text("Open at login")
                    if let problem = model.loginProblem { Text(problem) } else if OpenAtLogin.needsApproval { Text("Allow Dancify in System Settings under Login Items.") }
                }
                UpdateRow(updates: model.updates)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
    }
}

/// What a dancer speaks up about.
private struct NewsSection: View {
    @Bindable var news: NewsDesk
    let meetings: Meetings

    var body: some View {
        Section {
            ForEach(Assistant.allCases, id: \.self) { assistant in
                Toggle(isOn: Binding { news.followed.contains(assistant) } set: { news.follow(assistant, $0) }) {
                    Text(assistant.product)
                    Text(detail(assistant))
                }
                .disabled(!news.isInstalled(assistant) && !news.followed.contains(assistant))
            }
            LabeledContent {
                Menu("Add App") {
                    ForEach(running, id: \.0) { id, name in Button(name) { news.add(app: id) } }
                    Divider()
                    Button("Other…") { choose() }
                }
                .fixedSize()
            } label: {
                Text("Other apps")
                Text("Mail, messages or anything else that shows a number in the Dock. Dancify sees the number, never what is in there.")
            }
            ForEach(news.apps, id: \.self) { id in
                LabeledContent {
                    Button("Remove", systemImage: "minus.circle.fill") { news.remove(app: id) }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                } label: {
                    HStack {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                            Text(FileManager.default.displayName(atPath: url.path))
                        } else { Text(id) }
                    }
                }
            }
            Toggle(isOn: Binding { meetings.isOn } set: { meetings.set($0) }) {
                Text("Meetings")
                Text(meetings.problem ?? "Five minutes before anything in your Calendar app, and again when it starts. A click joins the call. macOS asks you to allow this, and nothing leaves your Mac.")
            }
            Toggle("Play a sound", isOn: $news.hasSound)
            Button("Show an Example") { news.pretend([SessionEvent("PermissionRequest", session: "example", folder: "/Example Project", tool: "Bash")]) }
        } header: {
            Text("Tell Me When Something Needs Me")
        } footer: {
            Text("A dancer speaks up, and a click on the bubble takes you there. Sessions in the cloud can’t be followed.")
        }
    }

    private func detail(_ assistant: Assistant) -> String {
        if let problem = news.problems[assistant] { return problem }
        if !news.isInstalled(assistant) { return "Hasn’t been used on this Mac yet." }
        return switch assistant {
        case .claude: "When a session needs your permission, has a question or finishes a longer task. Adds hooks to ~/.claude/settings.json."
        case .codex: "When a session needs your approval or finishes a longer task. Adds hooks to ~/.codex/hooks.json, which Codex asks you to trust: type /\u{2060}hooks there, or look under Hooks in its settings."
        }
    }

    /// The apps that are open, by name.
    private var running: [(String, String)] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != .current }
            .compactMap { app in app.bundleIdentifier.flatMap { news.apps.contains($0) || $0 == "com.apple.finder" ? nil : ($0, app.localizedName ?? $0) } }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let id = panel.url.flatMap(Bundle.init(url:))?.bundleIdentifier else { return }
        news.add(app: id)
    }
}

private struct FocusSection: View {
    @Bindable var focus: FocusTimer

    var body: some View {
        Section {
            Picker("Focus for", selection: $focus.length) { ForEach(FocusTimer.lengths, id: \.self) { Text(FocusTimer.minutes($0)).tag($0) } }
            Picker("Then a break of", selection: $focus.rest) { ForEach(FocusTimer.breaks, id: \.self) { Text(FocusTimer.minutes($0)).tag($0) } }
        } header: {
            Text("Focus Timer")
        } footer: {
            Text("Start it from the menu bar. The dancers keep quiet, even with music on, and messages from other apps wait until your break.")
        }
    }
}

private struct UpdateRow: View {
    @Bindable var updates: UpdateCheck

    var body: some View {
        Toggle(isOn: $updates.isOn) {
            Text("Look for new versions")
            Text("Asks GitHub once a day, and tells you. Nothing is installed by itself.")
        }
        LabeledContent(message) {
            if let new = updates.available { Button("See What’s New") { NSWorkspace.shared.open(new.page) } } else {
                Button("Check Now") { Task { await updates.look() } }.disabled(updates.outcome == .checking)
            }
        }
    }

    private var message: String {
        if let new = updates.available { return "Dancify \(new.version) is out" }
        return switch updates.outcome {
        case .checking: "Checking…"
        case .failed: "GitHub couldn’t be reached"
        case .upToDate: "You have the newest version, \(UpdateCheck.current)"
        case nil: "Version \(UpdateCheck.current)"
        }
    }
}

struct SizeSlider: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Slider(value: $model.size, in: 140...520) {
            Text("Size")
        } minimumValueLabel: {
            Image(systemName: "figure.stand").imageScale(.small)
        } maximumValueLabel: {
            Image(systemName: "figure.stand").imageScale(.large)
        }
    }
}

struct StylePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("Style", selection: $model.style) {
            Text("Match the Music").tag(MusicStyle?.none)
            Divider()
            ForEach(MusicStyle.allCases, id: \.self) { Text($0.title).tag(MusicStyle?.some($0)) }
        }
    }
}
