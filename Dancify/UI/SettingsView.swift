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
            Text("Pop and Club").tag(MusicStyle?.some(.general))
            Text("Arabic").tag(MusicStyle?.some(.arabic))
            Text("Persian").tag(MusicStyle?.some(.persian))
        }
    }
}
