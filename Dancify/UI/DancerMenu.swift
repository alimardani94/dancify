import SwiftUI

/// Everything that can be done with a dancer: behind a right-click on their card, and behind the button that shows up on it.
struct DancerMenu: View {
    @Environment(AppModel.self) private var model
    let spec: CharacterSpec
    @Binding var asksToDelete: Bool

    var body: some View {
        if model.needsDownload(spec.id) {
            if model.downloads[spec.id] == nil {
                Button("Download", systemImage: "arrow.down.circle") { model.download(spec.id) }
            } else {
                Button("Stop Downloading", systemImage: "xmark.circle") { model.stopDownload(spec.id) }
            }
        } else {
            actions
        }
    }

    @ViewBuilder private var actions: some View {
        let isOn = model.isOnStage(spec.id)
        Button(isOn ? "Send Home" : "Bring to the Desktop", systemImage: isOn ? "house" : "plus") { model.toggle(spec.id) }
        if isOn { Button("Drop from the Top", systemImage: "arrow.down.to.line") { model.drop(spec.id) } }
        Divider()
        if let mine = model.model(spec.id) {
            Button("Edit and Change Clothes…", systemImage: "tshirt") { model.editing = spec.id }
            if let outfits = mine.outfits, !outfits.isEmpty {
                Picker("Outfit", systemImage: "hanger", selection: Binding(get: { mine.wearing }, set: { outfit in Task { await model.wear(outfit, spec.id) } })) {
                    Text("Original").tag(String?.none)
                    ForEach(outfits) { Text($0.name).tag(String?.some($0.id)) }
                }
            }
        }
        Button("Make a Clip…", systemImage: "video") { model.filming = spec.id }
        if let mine = model.model(spec.id) {
            Divider()
            ShareDancer(mine: mine)
            ExportMenu(mine: mine)
            Divider()
            Button("Delete…", systemImage: "trash", role: .destructive) { asksToDelete = true }
        }
        if model.downloaded.contains(spec.id) {
            Divider()
            Button("Remove Download", systemImage: "trash") { model.removeDownload(spec.id) }
        }
    }
}

struct ShareDancer: View {
    @Environment(AppModel.self) private var model
    let mine: ImportedModel

    var body: some View {
        ShareLink(item: SharedDancer(model: mine), preview: SharePreview(mine.name, image: Image(nsImage: model.thumbnails[mine.id] ?? NSImage()))) {
            Label("Share…", systemImage: "square.and.arrow.up")
        }
    }
}

struct ExportMenu: View {
    @Environment(AppModel.self) private var model
    let mine: ImportedModel

    var body: some View {
        Menu("Export", systemImage: "arrow.down.doc") {
            Button("Dancify Dancer…") { model.export(mine.id) }
            Button("3D Model…") { model.exportFigure(mine.id) }.disabled(!mine.isSingleFile)
        }
    }
}

/// Every move, sorted by style.
struct MoveMenu: View {
    @Binding var move: Move?
    /// What to call having no particular one, if that is allowed.
    var any: String?

    var body: some View {
        Menu(move?.title ?? any ?? "Choose") {
            if let any { Button(any) { move = nil }; Divider() }
            let named = Set(MusicStyle.allCases.filter { $0 != .general }.flatMap(\.moves))
            ForEach(MusicStyle.allCases, id: \.self) { style in
                Menu(style.title) {
                    ForEach(style.moves.filter { style != .general || !named.contains($0) }, id: \.self) { m in Button(m.title) { move = m } }
                }
            }
        }
    }
}

extension View {
    /// A sheet covers the gallery, so whichever of the two is in front tells about problems.
    func tellsAboutProblems(_ model: AppModel, when isInFront: Bool) -> some View {
        alert("That Didn’t Work", isPresented: Binding(get: { isInFront && model.importError != nil }, set: { if !$0 { model.importError = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.importError ?? "")
        }
    }
}
