import SwiftUI

/// Everything the dancers respond to. Shown the first time the app opens, and from “How to Play”.
struct PlayGuide: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private static let tips: [(icon: String, title: String, detail: String)] = [
        ("music.note", "Play some music", "They dance to anything playing on your Mac. macOS asks you to allow this the first time."),
        ("hand.draw", "Drag", "Pick them up, or pull an arm or a leg and it follows you. Let go in the air and they fall. Throw them hard and they get hurt."),
        ("cursorarrow.click.2", "Click or double-click", "Every part of the body reacts in its own way. Double-click for a high five."),
        ("hand.wave", "Wave or stroke", "Move the pointer from side to side near them, or stroke their head."),
        ("arrow.triangle.2.circlepath", "Scroll", "Scroll on a dancer to turn them round."),
        ("figure.2", "Bring two together", "Bump one into another, then put them down gently and they spin around. Or drop one on another’s shoulders."),
        ("contextualmenu.and.cursorarrow", "Right-click", "Ask for a move, a nap, a fight or a spin with a neighbour."),
        ("tshirt", "Dress up and share", "In the gallery, the … on a dancer films a clip. Your own dancers also get new clothes, and can be shared."),
        ("bubble.left.fill", "Let them tell you", "In Settings, choose what they speak up about: meetings, Claude Code, Codex, or messages."),
        ("timer", "Focus together", "Start the timer in the menu bar. They keep quiet, then knock and dance through your break."),
        ("eye.slash", "Press ⌃⌥D", "Hides or shows everyone, from any app."),
        ("menubar.arrow.up.rectangle", "Find Dancify in the menu bar", "It has no Dock icon. Close this window and the dancers stay."),
    ]

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            Text("How to Play").font(.largeTitle.weight(.bold))
            Grid(alignment: .topLeading, horizontalSpacing: 28, verticalSpacing: 14) {
                ForEach(Array(stride(from: 0, to: Self.tips.count, by: 2)), id: \.self) { i in
                    GridRow { row(Self.tips[i]); if i + 1 < Self.tips.count { row(Self.tips[i + 1]) } }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding { model.meetings.isOn } set: { model.meetings.set($0) }) {
                    Text("Remind me of meetings")
                    Text(model.meetings.problem ?? "A dancer knocks five minutes before anything in your Calendar app, and again when it starts.")
                }
                Toggle(isOn: $model.opensAtLogin) {
                    Text("Open Dancify when I log in")
                    if let problem = model.loginProblem { Text(problem) } else if OpenAtLogin.needsApproval { Text("Allow Dancify in System Settings under Login Items.") }
                }
                Toggle(isOn: $model.makesRoom) {
                    Text("Move to the corners while I work in other apps")
                    Text("They come back when you’re on the desktop again.")
                }
                .disabled(!model.onTop)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
            HStack {
                Text("You can change these in Settings.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Start Dancing") { dismiss() }.keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .padding(24)
        .frame(width: 760)
    }

    private func row(_ tip: (icon: String, title: String, detail: String)) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: tip.icon).font(.title2).foregroundStyle(.tint).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tip.title).font(.headline)
                Text(tip.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
