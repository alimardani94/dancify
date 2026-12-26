import SceneKit
import SwiftUI

/// Films a dancer, with the result to be seen before it is made.
struct ClipView: View {
    @Environment(AppModel.self) private var model
    @State private var maker: ClipMaker

    init(spec: CharacterSpec, bpm: Double?) { _maker = State(initialValue: ClipMaker(spec, bpm: bpm)) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 20) {
                ClipPreview(maker: maker).frame(width: 260, height: 462)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clip of \(maker.spec.name)").font(.title2.weight(.semibold))
                    Text(maker.kind == .picture ? "Click Make Picture at the right moment." : "At \(Int(maker.bpm.rounded())) BPM and without sound, so you can put your own song under it.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    options.padding(.horizontal, -20).padding(.top, 4)
                    if let problem = maker.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor) }
                    Spacer(minLength: 0)
                }
            }
            .padding(20)
            Divider()
            HStack(spacing: 12) {
                if let progress = maker.progress { ProgressView(value: progress).frame(maxWidth: 220) }
                Spacer()
                if maker.progress != nil {
                    Button("Stop", role: .cancel) { maker.cancel() }.keyboardShortcut(.cancelAction)
                } else {
                    Button(maker.made == nil ? "Cancel" : "Done", role: .cancel) { model.filming = nil }.keyboardShortcut(.cancelAction)
                    if let file = maker.made {
                        Button("Save…") {
                            model.save(as: maker.fileName, maker.type, title: "Save Clip") { to in Task.detached { try Data(contentsOf: file).write(to: to, options: .atomic) } }
                        }
                        ShareLink(item: file) { Label("Share…", systemImage: "square.and.arrow.up") }.buttonStyle(.borderedProminent)
                    } else {
                        Button("Make \(maker.kind.title)") { maker.start() }.keyboardShortcut(.defaultAction).disabled(maker.stage == nil)
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 660)
        .interactiveDismissDisabled(maker.progress != nil)
        .tellsAboutProblems(model, when: model.filming != nil)
        .task {
            do { maker.open(try await model.stage(for: maker.spec)) } catch { maker.problem = error.localizedDescription }
        }
        .onDisappear { maker.close() }
    }

    private var options: some View {
        Form {
            Picker("Make a", selection: $maker.kind) { ForEach(ClipMaker.Kind.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            Picker("Shape", selection: $maker.shape) { ForEach(ClipMaker.Shape.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            Picker("Background", selection: $maker.backdrop) { ForEach(Backdrop.allCases) { Text($0.title).tag($0) } }
            LabeledContent("Dance") { MoveMenu(move: $maker.move, any: "A Bit of Everything") }
            if maker.kind != .picture { Picker("Length", selection: $maker.seconds) { ForEach([4, 8, 15], id: \.self) { Text("\($0) seconds").tag($0) } } }
            Toggle("Party lights and confetti", isOn: $maker.hasLights)
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .disabled(maker.progress != nil)
    }
}

private struct ClipPreview: View {
    let maker: ClipMaker

    var body: some View {
        GeometryReader { space in
            let size = maker.shape == .tall ? CGSize(width: space.size.width, height: space.size.width * 16 / 9) : CGSize(width: space.size.width, height: space.size.width)
            let (dancer, floor) = ClipMaker.frame(maker.shape, in: size), party = maker.party, backdrop = maker.backdrop
            ZStack {
                if backdrop == .clear { Checkers() }
                Canvas { context, size in
                    context.withCGContext { c in
                        c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1)
                        backdrop.draw(in: c, size: size, floor: floor, party: party)
                    }
                }
                Group {
                    if maker.progress != nil {
                        if let image = maker.latest { Image(decorative: image, scale: 1).resizable() }
                    } else if let stage = maker.stage { StageView(stage: stage) } else { ProgressView().controlSize(.small) }
                }
                .frame(width: dancer.width, height: dancer.height)
                .position(x: dancer.midX, y: size.height - dancer.midY)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: 14))
            .frame(width: space.size.width, height: space.size.height)
        }
        .accessibilityElement()
        .accessibilityLabel("Preview of \(maker.spec.name) dancing")
    }
}

/// The usual sign for see-through.
private struct Checkers: View {
    var body: some View {
        Canvas { context, size in
            for y in 0...Int(size.height / 10) { for x in 0...Int(size.width / 10) where (x + y) % 2 == 0 {
                context.fill(Path(CGRect(x: x * 10, y: y * 10, width: 10, height: 10)), with: .color(.gray.opacity(0.25)))
            } }
        }
    }
}

private struct StageView: NSViewRepresentable {
    let stage: StageScene

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        view.scene = stage.scene
        view.pointOfView = stage.cameraNode
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        return view
    }
    func updateNSView(_ view: SCNView, context: Context) {}
    static func dismantleNSView(_ view: SCNView, coordinator: ()) { view.scene = nil }
}
