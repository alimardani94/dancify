import SwiftUI

/// Where a dancer the user added gets another name, a favourite move, and new clothes.
struct WardrobeView: View {
    @Environment(AppModel.self) private var model
    @Bindable var tailor: Tailor
    let id: String
    @State private var name = ""
    @FocusState private var isNaming: Bool

    var body: some View {
        if let mine = model.model(id) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    header(mine)
                    if tailor.isWorking, tailor.client?.id == id {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Making “\(tailor.outfitName)”").font(.headline)
                            StudioProgress(sketcher: tailor.sketcher)
                        }
                    } else {
                        rail(mine)
                        order
                    }
                    if let problem = tailor.sketcher.problem ?? (model.studio.hasKey ? nil : model.studio.problem) {
                        Label(problem, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(20)
                Divider()
                HStack {
                    if tailor.isWorking {
                        Spacer()
                        Button("Stop", role: .cancel) { tailor.sketcher.cancel() }.keyboardShortcut(.cancelAction)
                    } else {
                        ShareDancer(mine: mine)
                        ExportMenu(mine: mine).fixedSize()
                        Button("Make a Clip…", systemImage: "video") { finish(); model.openClipMaker(id) }
                        Spacer()
                        Button("Done") { finish(); model.editing = nil }.keyboardShortcut(.defaultAction)
                    }
                }
                .padding(16)
            }
            .frame(width: 620)
            .interactiveDismissDisabled(tailor.isWorking)
            .tellsAboutProblems(model, when: model.editing != nil)
            .onAppear { name = mine.name; tailor.measure(mine) }
            // Or the name would be selected, and gone with the first key.
            .task {
                try? await Task.sleep(for: .milliseconds(50))
                NSApp.windows.compactMap(\.attachedSheet).forEach { $0.makeFirstResponder(nil) }
            }
            .onChange(of: mine.wearing) { if let now = model.model(id) { tailor.measure(now) } }
            .onChange(of: tailor.isWorking) { if let now = model.model(id) { tailor.measure(now) } }
            .onChange(of: isNaming) { if !isNaming { finish() } }
            .onDisappear { tailor.sketcher.problem = nil }
        }
    }

    private func finish() { model.rename(id, to: name) }

    private func header(_ mine: ImportedModel) -> some View {
        HStack(spacing: 18) {
            Portrait(image: model.thumbnails[id]).frame(width: 150, height: 170)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
                .overlay { if model.arriving.contains(id) { ProgressView().controlSize(.small) } }
            VStack(alignment: .leading, spacing: 12) {
                TextField("Name", text: $name).textFieldStyle(.plain).font(.largeTitle.weight(.semibold)).focused($isNaming).onSubmit(finish)
                LabeledContent("Favourite move") {
                    MoveMenu(move: Binding(get: { mine.spec.signature }, set: { if let move = $0 { model.setFavourite(id, move) } })).fixedSize()
                }
                .fixedSize()
                Text(mine.isFromPhoto == true ? "From your photo" : "Your model").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func rail(_ mine: ImportedModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Wardrobe").font(.headline)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    OutfitCard(mine: mine, outfit: nil)
                    ForEach(mine.outfits ?? []) { OutfitCard(mine: mine, outfit: $0) }
                }
                .padding(2)
            }
            .scrollIndicators(.automatic)
        }
    }

    private var order: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New Outfit").font(.headline)
            if !model.studio.hasKey { Form { KeySection(studio: model.studio) }.formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true).padding(.horizontal, -20) }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    Button("Surprise Me", systemImage: "dice") { tailor.wish = Tailor.ideas.filter { $0.wish != tailor.wish }.randomElement()!.wish }
                    ForEach(Tailor.ideas) { idea in
                        Button(idea.name, systemImage: idea.icon) { tailor.wish = idea.wish }.tint(tailor.wish == idea.wish ? .accentColor : nil)
                    }
                }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .padding(.bottom, 2)
            }
            .scrollIndicators(.never)
            TextField("Clothes", text: $tailor.wish, prompt: Text("Describe the clothes, such as “a green silk bomber jacket and jeans”, or “the same, but in blue”"), axis: .vertical)
                .lineLimit(2...4).textFieldStyle(.roundedBorder).labelsHidden()
            HStack {
                Picker("Quality", selection: $tailor.quality) { ForEach(OpenAIImages.Quality.allCases) { Text($0.title).tag($0) } }.fixedSize()
                Spacer()
                Button(tailor.sketcher.drawings.isEmpty ? "Make Outfit" : "Try Again", systemImage: "wand.and.stars") { model.makeOutfit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!tailor.canStart || !model.studio.hasKey)
            }
            Text("It starts from what they have on now. Pictures of the dancer go to OpenAI, and your account there pays for three drawings. Only do this with yourself, or with adults who agreed to it.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The pictures leave room for wide moves, which most portraits don't need.
struct Portrait: View {
    let image: NSImage?

    var body: some View {
        Color.clear.overlay {
            if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFill().scaleEffect(1.08, anchor: UnitPoint(x: 0.5, y: 0.8)) } else { ProgressView().controlSize(.small) }
        }
        .clipShape(.rect(cornerRadius: 12))
    }
}

private struct OutfitCard: View {
    @Environment(AppModel.self) private var model
    let mine: ImportedModel
    let outfit: ImportedModel.Outfit?
    @State private var image: NSImage?
    @State private var asksToDelete = false

    var body: some View {
        let isOn = mine.wearing == outfit?.id, name = outfit?.name ?? "Original"
        Button { Task { await model.wear(outfit?.id, mine.id) } } label: {
            VStack(spacing: 4) {
                Portrait(image: image).frame(width: 92, height: 104)
                Text(name).font(.caption).lineLimit(1).frame(width: 92)
            }
            .padding(6)
            .background(isOn ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.quaternary.opacity(0.4)), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help("Put on “\(name)”")
        .contextMenu { if outfit != nil { Button("Delete…", systemImage: "trash", role: .destructive) { asksToDelete = true } } }
        .confirmationDialog("Delete “\(name)”?", isPresented: $asksToDelete) {
            Button("Move to Trash", role: .destructive) { if let outfit { Task { await model.deleteOutfit(outfit.id, of: mine.id) } } }
        } message: {
            Text("It goes to the Trash. Making it again would use your OpenAI account again.")
        }
        // The original's picture is saved again when somebody is first drawn, so look every time.
        .task(id: mine.wearing) { image = NSImage(contentsOf: mine.picture(of: outfit?.id)) }
    }
}
