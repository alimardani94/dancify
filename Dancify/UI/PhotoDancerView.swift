import SwiftUI
import UniformTypeIdentifiers

/// Makes a dancer from photos, with the user's own OpenAI account.
struct PhotoDancerView: View {
    @Environment(AppModel.self) private var model
    @Bindable var studio: PhotoStudio
    @State private var picksPhotos = false
    @State private var isDropTarget = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Dancer from a Photo").font(.title2.weight(.semibold))
                Text("OpenAI draws the person from three sides, and Dancify turns that into a 3D dancer.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding([.horizontal, .top], 20)

            if studio.step != nil { StudioProgress(sketcher: studio.sketcher).padding(20) } else { form }

            if let problem = studio.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            Divider()
            HStack {
                if studio.step == nil {
                    Text("Paid for by your OpenAI account.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(studio.step == nil ? "Cancel" : "Stop", role: .cancel) {
                    if studio.step == nil { studio.showsSheet = false } else { studio.cancel() }
                }
                .keyboardShortcut(.cancelAction)
                if studio.step == nil {
                    Button(studio.drawings.isEmpty ? "Create Dancer" : "Try Again") { studio.start(model.addFromPhoto) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!studio.canStart)
                }
            }
            .padding(16)
        }
        .frame(width: 520)
        .interactiveDismissDisabled(studio.step != nil)
        .fileImporter(isPresented: $picksPhotos, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if case let .success(files) = result { studio.add(files) }
        }
        .onDisappear { studio.problem = nil }
    }

    private var form: some View {
        Form {
            if !studio.hasKey { KeySection(studio: studio) }
            Section {
                photos
            } footer: {
                Text("A sharp, well-lit photo works best, ideally from head to toe. More photos of the same person improve the likeness. Your photos are sent to OpenAI, so only use ones of yourself or of people who agreed to it.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                TextField("Name", text: $studio.name, prompt: Text("Dancer"))
                TextField("Changes", text: $studio.notes, prompt: Text("Optional, such as “wearing a red suit”"), axis: .vertical).lineLimit(1...3)
                Picker("Quality", selection: $studio.quality) { ForEach(OpenAIImages.Quality.allCases) { Text($0.title).tag($0) } }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var photos: some View {
        HStack(spacing: 10) {
            ForEach(studio.photos) { photo in
                Image(nsImage: photo.image).resizable().scaledToFill()
                    .frame(width: 92, height: 116).clipShape(.rect(cornerRadius: 8))
                    .overlay(alignment: .topTrailing) {
                        Button("Remove Photo", systemImage: "xmark.circle.fill") { studio.remove(photo) }
                            .labelStyle(.iconOnly).buttonStyle(.plain)
                            .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                            .font(.title3).padding(4)
                    }
            }
            if studio.photos.count < PhotoStudio.mostPhotos {
                Button { picksPhotos = true } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus").font(.system(size: 26, weight: .light))
                        Text(studio.photos.isEmpty ? "Choose or drop a photo" : "Add another").font(.callout).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: studio.photos.isEmpty ? .infinity : 92).frame(height: 116)
                    .background(isDropTarget ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(isDropTarget ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if !studio.photos.isEmpty { Spacer(minLength: 0) }
        }
        .dropDestination(for: URL.self) { files, _ in
            studio.add(files)
            return !files.isEmpty
        } isTargeted: { isDropTarget = $0 }
    }
}

/// Which step it has got to, with the drawings as they arrive.
struct StudioProgress: View {
    let sketcher: Sketcher
    private var step: Sketcher.Step { sketcher.step ?? .front }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                ForEach(DancerPrompt.View.allCases, id: \.self) { view in
                    ZStack {
                        RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5))
                        if let image = sketcher.drawings[view].flatMap(NSImage.init(data:)) {
                            Image(nsImage: image).resizable().scaledToFit().padding(4)
                                .accessibilityLabel("Drawing from the \(view.rawValue)")
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Sketcher.Step.allCases, id: \.self) { s in
                    HStack(spacing: 8) {
                        Group {
                            if s < step { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) } else if s == step { ProgressView().controlSize(.small) } else { Image(systemName: "circle").foregroundStyle(.tertiary) }
                        }
                        .frame(width: 18)
                        Text(s.label).foregroundStyle(s == step ? .primary : .secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Each drawing can take a couple of minutes. The dancers carry on meanwhile.").font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// Where the user's OpenAI key is entered or removed.
struct KeySection: View {
    let studio: PhotoStudio
    /// In Settings the field stays away until asked for; it would take the focus and scroll the window down to it.
    var isInSettings = false
    @State private var text = ""
    @State private var isEntering = false

    var body: some View {
        Section {
            if studio.hasKey {
                LabeledContent("API key") {
                    HStack {
                        Text("Saved in your Keychain").foregroundStyle(.secondary)
                        Button("Remove") { studio.deleteKey() }.disabled(studio.step != nil)
                    }
                }
            } else if isInSettings, !isEntering {
                LabeledContent("API key") { Button("Enter Key…") { isEntering = true } }
            } else {
                HStack {
                    SecureField("API key", text: $text, prompt: Text("sk-…")).onSubmit(save)
                    Button("Save", action: save).disabled(OpenAIKey.tidy(text) == nil)
                }
            }
            if isInSettings, let problem = studio.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor) }
        } header: {
            Text("OpenAI")
        } footer: {
            HStack(spacing: 4) {
                Text(studio.hasKey ? "Used to make dancers from photos, and new outfits." : "Making dancers from photos and new outfits needs your own key. It stays in your Keychain.").foregroundStyle(.secondary)
                if !studio.hasKey { Link("Get a key", destination: OpenAIKey.page) }
                Spacer(minLength: 0)
            }
        }
    }

    private func save() { if studio.saveKey(text) { text = ""; isEntering = false } }
}
