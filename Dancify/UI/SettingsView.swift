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
            Section("Dancing") {
                Picker("When to dance", selection: $model.danceMode) {
                    ForEach(AppModel.DanceMode.allCases) { Text($0.label).tag($0) }
                }
                StylePicker()
                Toggle("Everyone dances the same routine", isOn: $model.inSync)
                Toggle(isOn: $model.extraSmooth) {
                    Text("Extra-smooth dancing")
                    Text("Uses more power.")
                }
            }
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
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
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
