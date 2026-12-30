import SwiftUI
import UniformTypeIdentifiers

struct GalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var picksModel = false
    @State private var isDropTarget = false

    var body: some View {
        @Bindable var model = model
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 138, maximum: 200), spacing: 14)], alignment: .leading, spacing: 14) {
                if !model.imported.isEmpty { yours }
                Section {
                    ForEach(model.people) { DancerCard(spec: $0) }
                } header: { SectionTitle("People") }
                Section {
                    ForEach(CharacterSpec.roster) { DancerCard(spec: $0) }
                } header: { SectionTitle("Characters") }
                if !model.dances.isEmpty {
                    Section {
                        ForEach(model.dances) { DanceCard(dance: $0) }
                    } header: { SectionTitle("Recorded Dances", detail: "Everyone performs these when they suit the music") }
                }
                if model.imported.isEmpty { yours }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
        .background { SecretWord { withAnimation { model.saySecretWord() } } }
        .frame(minWidth: 620, minHeight: 440)
        .navigationSubtitle(model.onStage.isEmpty ? "Nobody on the desktop" : "\(model.onStage.count) on the desktop")
        .overlay { if isDropTarget { DropHint() } }
        .dropDestination(for: URL.self) { urls, _ in
            let photos = urls.filter(PhotoStudio.isPhoto), models = urls.filter { !PhotoStudio.isPhoto($0) }
            if !photos.isEmpty, model.studio.step == nil { model.studio.add(photos); model.studio.showsSheet = true }
            if !models.isEmpty { model.importModels(models) }
            return !urls.isEmpty
        } isTargeted: { isDropTarget = $0 }
        .fileImporter(isPresented: $picksModel, allowedContentTypes: ModelLibrary.pickable, allowsMultipleSelection: true) { result in
            if case let .success(urls) = result { model.importModels(urls) }
        }
        .tellsAboutProblems(model, when: model.editing == nil && model.filming == nil)
        .sheet(isPresented: $model.showsGuide) { PlayGuide() }
        .sheet(isPresented: Bindable(model.studio).showsSheet) { PhotoDancerView(studio: model.studio) }
        .sheet(isPresented: Binding(get: { model.editing != nil }, set: { if !$0 { model.editing = nil } })) {
            if let id = model.editing { WardrobeView(tailor: model.tailor, id: id) }
        }
        .sheet(isPresented: Binding(get: { model.filming != nil }, set: { if !$0 { model.filming = nil } })) {
            if let spec = model.cast.first(where: { $0.id == model.filming }) { ClipView(spec: spec, bpm: model.music.isPlaying ? model.music.bpm : nil) }
        }
        .toolbar {
            ToolbarItemGroup {
                if model.isImporting {
                    ProgressView().controlSize(.small).help("Adding…")
                } else {
                    Menu("Add", systemImage: "plus") {
                        Button("From a Photo…", systemImage: "person.crop.square.badge.camera") { model.studio.showsSheet = true }.keyboardShortcut("n")
                        Button("3D File…", systemImage: "cube") { picksModel = true }.keyboardShortcut("o")
                    }
                    .labelStyle(.titleAndIcon)
                    .help("Make a dancer from a photo, or add a 3D person or a recorded dance")
                }
                Menu("Everyone", systemImage: "person.3") {
                    Button("Drop from the Top", systemImage: "arrow.down.to.line") { model.dropEveryone() }.disabled(model.onStage.isEmpty)
                    Button("Line Up and Dance Together", systemImage: "figure.socialdance") { model.lineUp() }.disabled(!model.canLineUp)
                    Divider()
                    Button("Bring Everyone", systemImage: "person.3") { model.addEveryone() }
                    Button("Send Everyone Home", systemImage: "house") { model.removeEveryone() }.disabled(model.onStage.isEmpty)
                }
                .labelStyle(.titleAndIcon)
                .help("Do something with all the dancers at once")
                Toggle(isOn: $model.partyLights) { Label("Party Lights", systemImage: "party.popper") }
                    .help("Coloured lights on the beat, and confetti when the music drops")
                Toggle(isOn: Binding { model.focus.isRunning } set: { $0 ? model.focus.start() : model.focus.stop() }) { Label("Focus", systemImage: "timer") }
                    .help(model.focus.isRunning ? "Stop the timer" : "Focus for \(FocusTimer.minutes(model.focus.length)), while the dancers keep quiet")
                Toggle(isOn: $model.isHidden) { Label("Hide", systemImage: model.isHidden ? "eye.slash" : "eye") }
                    .help(model.isHidden ? "Show the dancers (⌃⌥D)" : "Hide the dancers (⌃⌥D)")
            }
            ToolbarItemGroup {
                Button("How to Play", systemImage: "questionmark.circle") { model.showsGuide = true }
                    .help("How to play with the dancers")
                Button("Settings", systemImage: "gearshape") { openSettings() }
                    .help("Settings (⌘,)")
            }
        }
        #if DEBUG
        .task { if CommandLine.arguments.contains("--settings") { openSettings() } }
        #endif
    }

    private var yours: some View {
        Section {
            ForEach(model.imported) { DancerCard(spec: $0.spec) }
            AddCard(title: "From a Photo", detail: "Turn someone into a dancer", icon: "camera", help: "Makes a 3D dancer from a photo, using your OpenAI account") { model.studio.showsSheet = true }
            AddCard(title: "Add Your Own", detail: "Choose or drop a 3D file", icon: "plus",
                    help: "A rigged person or a recorded dance: .glb, Collada (.dae) or USDZ, or a .zip or .rar with one inside") { picksModel = true }
        } header: { SectionTitle("Added by You") }
    }
}

private struct SectionTitle: View {
    let title: String, detail: String?
    init(_ title: String, detail: String? = nil) { self.title = title; self.detail = detail }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.title3.weight(.semibold))
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.top, 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The shape every card in the gallery shares.
private struct CardFace<Picture: View>: View {
    let title: String, detail: String
    @ViewBuilder let picture: Picture

    var body: some View {
        VStack(spacing: 2) {
            Color.clear.aspectRatio(1, contentMode: .fit).overlay { picture }
            Text(title).font(.headline).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 12)
        .contentShape(.rect(cornerRadius: 14))
    }
}

private struct DancerCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let spec: CharacterSpec
    @State private var isHovered = false
    @State private var asksToDelete = false

    private var isFromPhoto: Bool { if case let .model(m) = spec.look { m.isFromPhoto == true } else { false } }

    var body: some View {
        let isOn = model.isOnStage(spec.id), file = model.needsDownload(spec.id) ? CastFile.of(spec.id) : nil, arrived = model.downloads[spec.id]
        let detail = file.map { arrived == nil ? "Download, \($0.size)" : "Downloading \($0.size)…" } ?? spec.tagline
        Button { model.toggle(spec.id) } label: {
            CardFace(title: spec.name, detail: detail) {
                if let image = model.thumbnails[spec.id] {
                    // The pictures leave room for wide moves, which most portraits don't need.
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                        .scaleEffect(isHovered && !reducesMotion ? 1.42 : 1.35, anchor: UnitPoint(x: 0.5, y: 0.75))
                        .background {
                            // Lifts dark clothes off a dark card.
                            RadialGradient(colors: [.white.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: 85)
                        }
                        .opacity(file == nil ? 1 : 0.55)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .background(isOn ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.quaternary.opacity(isHovered ? 0.7 : 0.4)), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
            }
            .overlay(alignment: .topTrailing) {
                Group {
                    if let arrived {
                        ProgressView(value: arrived).progressViewStyle(.circular).controlSize(.small)
                    } else if file != nil {
                        Image(systemName: "arrow.down.circle.fill").symbolRenderingMode(.hierarchical).foregroundStyle(.tint).font(.title3)
                    } else if model.arriving.contains(spec.id) {
                        ProgressView().controlSize(.small)
                    } else if isOn {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .tint)
                            .font(.title3)
                    }
                }
                .padding(10)
            }
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityLabel("\(spec.name), \(detail)")
        .accessibilityHint(arrived != nil ? "Stops the download" : file != nil ? "Downloads them from GitHub and brings them to the desktop" : isOn ? "Sends them home" : "Brings them to the desktop")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .overlay(alignment: .topLeading) {
            Menu { DancerMenu(spec: spec, asksToDelete: $asksToDelete) } label: { Image(systemName: "ellipsis.circle.fill").symbolRenderingMode(.hierarchical).font(.title3) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .padding(9)
                .opacity(isHovered ? 1 : 0)
                .accessibilityLabel("More for \(spec.name)")
        }
        .onHover { isHovered = $0 }
        .contextMenu { DancerMenu(spec: spec, asksToDelete: $asksToDelete) }
        .confirmationDialog("Delete “\(spec.name)”?", isPresented: $asksToDelete) {
            Button("Move to Trash", role: .destructive) { model.deleteModel(spec.id) }
        } message: {
            Text(isFromPhoto ? "The whole wardrobe goes to the Trash. Making it again would use your OpenAI account again." : "Dancify’s copy goes to the Trash. The file you added it from stays where it is.")
        }
        .help(arrived != nil ? "Stop downloading \(spec.name)" : file != nil ? "Download \(spec.name) from GitHub" : isOn ? "Send \(spec.name) home" : "Bring \(spec.name) to the desktop")
    }
}

/// A recorded dance everybody can perform.
private struct DanceCard: View {
    @Environment(AppModel.self) private var model
    let dance: RecordedDance
    @State private var asksToDelete = false

    var body: some View {
        CardFace(title: dance.name, detail: "\(Int(dance.bpm.rounded())) BPM") {
            Image(systemName: "figure.dance").font(.system(size: 54)).foregroundStyle(.tint)
        }
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 14))
        .contextMenu { Button("Delete…", systemImage: "trash", role: .destructive) { asksToDelete = true } }
        .confirmationDialog("Delete “\(dance.name)”?", isPresented: $asksToDelete) {
            Button("Delete Dance", role: .destructive) { model.deleteDance(dance.id) }
        } message: {
            Text("Nobody will perform it any more. The file you added it from stays where it is.")
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AddCard: View {
    let title: String, detail: String, icon: String, help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            CardFace(title: title, detail: detail) {
                Image(systemName: icon).font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
            }
            .background(.quaternary.opacity(isHovered ? 0.5 : 0), in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

private struct DropHint: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "plus.circle.fill").font(.system(size: 44)).foregroundStyle(.tint)
            Text("Drop to Add").font(.title2.weight(.semibold))
            Text("A photo, a Dancify dancer, or a .glb, .dae, .usdz, .zip or .rar").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3).padding(6) }
        .allowsHitTesting(false)
    }
}

/// What is going on, and the two settings people reach for most.
private struct StatusBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(model.music.isProblem ? AnyShapeStyle(.orange) : isDancing ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .symbolEffect(.variableColor.iterative, isActive: isDancing && !reducesMotion)
                Text(message).foregroundStyle(model.music.isProblem ? .primary : .secondary).lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if model.isHidden {
                Button("Show Dancers") { model.isHidden = false }
            } else if model.music.isProblem {
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
                Button("Try Again") { model.music.start() }
            } else {
                StylePicker().fixedSize()
                SizeSlider().labelsHidden().controlSize(.small).frame(width: 150).help("Size of the dancers")
            }
        }
        .font(.callout)
        .padding(.horizontal, 20)
        .frame(minHeight: 46)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var isDancing: Bool { if case .listening = model.music.status { !model.isOutOfSight && !model.onStage.isEmpty } else { false } }

    private var icon: String {
        if model.isOutOfSight { return "eye.slash" }
        return model.music.isProblem ? "exclamationmark.triangle.fill" : isDancing ? "waveform" : "music.note"
    }

    private var message: String {
        if model.isHidden { return "The dancers are hidden." }
        if let pause = model.pause { return pause.label + "." }
        if model.onStage.isEmpty, !model.music.isProblem { return "Click a dancer to bring them to your desktop." }
        return model.musicMessage
    }
}
