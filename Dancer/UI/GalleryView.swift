import SwiftUI
import UniformTypeIdentifiers

struct GalleryView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSettings = false
    @State private var picksModel = false
    @State private var isDropTarget = false

    var body: some View {
        @Bindable var model = model
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14)], spacing: 14) {
                ForEach(model.cast) { spec in DancerCard(spec: spec) }
                ForEach(model.dances) { dance in DanceCard(dance: dance) }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { MusicBar() }
        .frame(minWidth: 520, minHeight: 420)
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3).padding(6).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.importModels(urls)
            return !urls.isEmpty
        } isTargeted: { isDropTarget = $0 }
        .fileImporter(isPresented: $picksModel, allowedContentTypes: ModelLibrary.pickable, allowsMultipleSelection: true) { result in
            if case let .success(urls) = result { model.importModels(urls) }
        }
        .alert("Couldn’t Add Dancer", isPresented: Binding(get: { model.importError != nil }, set: { if !$0 { model.importError = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.importError ?? "")
        }
        .toolbar {
            ToolbarItemGroup {
                if model.isImporting {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Add Person or Dance", systemImage: "plus") { picksModel = true }
                        .help("Add a rigged 3D person or a recorded dance: a .glb, Collada (.dae) or USDZ file, or a .zip or .rar with one inside")
                }
                Button("Drop Everyone", systemImage: "arrow.down.to.line") { model.dropEveryone() }
                    .help("Drop everyone from the top of the screen")
                    .disabled(model.onStage.isEmpty)
                Menu("Stage", systemImage: "person.3") {
                    Button("Add Everyone") { model.addEveryone() }
                    Button("Line Up and Dance Together") { model.lineUp() }.disabled(!model.canLineUp)
                    Button("Send Everyone Home") { model.removeEveryone() }.disabled(model.onStage.isEmpty)
                }
                Button("Settings", systemImage: "slider.horizontal.3") { showsSettings.toggle() }
                    .popover(isPresented: $showsSettings, arrowEdge: .bottom) { SettingsPanel() }
            }
        }
    }
}

private struct DancerCard: View {
    @Environment(AppModel.self) private var model
    let spec: CharacterSpec

    var body: some View {
        let isOn = model.isOnStage(spec.id)
        Button { model.toggle(spec.id) } label: {
            VStack(spacing: 2) {
                ZStack {
                    if let image = model.thumbnails[spec.id] {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                Text(spec.name).font(.headline)
                Text(spec.tagline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.bottom, 12)
            .background(.quaternary.opacity(isOn ? 0.9 : 0.4), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
            }
            .overlay(alignment: .topTrailing) {
                if isOn {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .tint)
                        .font(.title3)
                        .padding(10)
                }
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(spec.name), \(spec.tagline)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu {
            if case let .model(m) = spec.look, !m.isBuiltIn {
                Button("Move to Trash", systemImage: "trash", role: .destructive) { model.deleteModel(spec.id) }
            }
        }
        .help(isOn ? "Send \(spec.name) home" : "Bring \(spec.name) to the desktop")
    }
}

/// A recorded dance everybody can perform.
private struct DanceCard: View {
    @Environment(AppModel.self) private var model
    let dance: RecordedDance

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "figure.dance")
                .font(.system(size: 54))
                .foregroundStyle(.tint)
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
            Text(dance.name).font(.headline).lineLimit(1)
            Text("Recorded dance, \(Int(dance.bpm.rounded())) bpm").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.bottom, 12)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 14))
        .contentShape(.rect(cornerRadius: 14))
        .contextMenu {
            Button("Remove Dance", systemImage: "trash", role: .destructive) { model.deleteDance(dance.id) }
        }
        .help("Everybody performs this when it suits the music")
        .accessibilityElement(children: .combine)
    }
}

private struct SettingsPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Slider(value: $model.size, in: 140...520) {
                Text("Size")
            } minimumValueLabel: {
                Image(systemName: "figure.stand").imageScale(.small)
            } maximumValueLabel: {
                Image(systemName: "figure.stand").imageScale(.large)
            }
            Picker("Dance", selection: $model.danceMode) {
                ForEach(AppModel.DanceMode.allCases) { Text($0.label).tag($0) }
            }
            Picker("Style", selection: $model.style) {
                Text("Match the music").tag(MusicStyle?.none)
                Text("Arabic").tag(MusicStyle?.some(.arabic))
                Text("Persian").tag(MusicStyle?.some(.persian))
                Text("Pop and club").tag(MusicStyle?.some(.general))
            }
            Toggle("Dance the same routine", isOn: $model.inSync)
            Toggle(isOn: $model.gravity) {
                Text("Gravity")
                Text("When off, dancers stay where you put them.")
            }
            Toggle("Keep in front of windows", isOn: $model.onTop)
            Toggle(isOn: $model.extraSmooth) {
                Text("Extra-smooth dancing")
                Text("Uses more power.")
            }
            Toggle(isOn: $model.pausesItself) {
                Text("Pause automatically")
                Text("While an app is full screen, or the battery is below 15%.")
            }
            Toggle(isOn: $model.opensAtLogin) {
                Text("Open at login")
                if let problem = model.loginProblem { Text(problem) } else if OpenAtLogin.needsApproval { Text("Allow Dancer in System Settings under Login Items.") }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct MusicBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(isProblem ? .orange : .secondary)
            Text(message).foregroundStyle(isProblem ? .primary : .secondary)
            Spacer()
            if isProblem {
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
                Button("Try Again") { model.music.start() }
            }
        }
        .font(.callout)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var isProblem: Bool {
        switch model.music.status {
        case .needsPermission, .failed: true
        default: false
        }
    }

    private var icon: String {
        switch model.music.status {
        case .listening: "music.note"
        case .needsPermission, .failed: "exclamationmark.triangle.fill"
        default: "music.note.list"
        }
    }

    private var message: String {
        switch model.music.status {
        case .starting: "Getting ready to listen…"
        case .silent: "Play some music and they’ll dance."
        case let .listening(bpm):
            if bpm == 0 { "Finding the beat…" } else {
                switch model.style ?? model.music.heardStyle {
                case .general: "Dancing at \(bpm) BPM"
                case .arabic: "Dancing Arabic style at \(bpm) BPM"
                case .persian: "Dancing Persian style at \(bpm) BPM"
                }
            }
        case .needsPermission: "Can’t hear your music. Allow Dancer under System Audio Recording."
        case .failed: "Couldn’t listen to system audio."
        }
    }
}
