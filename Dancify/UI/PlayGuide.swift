import SwiftUI

/// Everything the dancers respond to. Shown the first time the app opens, and from “How to Play”.
struct PlayGuide: View {
    @Environment(\.dismiss) private var dismiss

    private static let tips: [(icon: String, title: String, detail: String)] = [
        ("music.note", "Play some music", "They dance to anything playing on your Mac. macOS asks you to allow this the first time."),
        ("hand.draw", "Drag", "Pick them up by any part of the body. Let go in the air and they fall. Throw them hard and they get hurt."),
        ("cursorarrow.click.2", "Click or double-click", "Click to poke them, double-click for a high five."),
        ("hand.wave", "Wave or stroke", "Move the pointer from side to side near them, or stroke their head."),
        ("arrow.triangle.2.circlepath", "Scroll", "Scroll on a dancer to turn them round."),
        ("figure.2", "Bring two together", "Bump one into another and up go the hands. Put them down gently and they spin around. Or drop one on another’s shoulders or back."),
        ("contextualmenu.and.cursorarrow", "Right-click", "Ask for a move, a nap, a fight or a spin with a neighbour."),
        ("tshirt", "Dress up and share", "In the gallery, the … on a dancer films a clip. Dancers you added also get new clothes, and can be sent to friends."),
        ("bubble.left.fill", "Let them tell you", "In Settings, choose what they speak up about: Claude Code, Codex, or messages in other apps."),
        ("eye.slash", "Press ⌃⌥D", "Hides or shows everyone, from any app."),
        ("menubar.arrow.up.rectangle", "Find Dancify in the menu bar", "It has no Dock icon. Close this window and the dancers stay."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("How to Play").font(.largeTitle.weight(.bold))
            Grid(alignment: .topLeading, horizontalSpacing: 28, verticalSpacing: 18) {
                ForEach(Array(stride(from: 0, to: Self.tips.count, by: 2)), id: \.self) { i in
                    GridRow { row(Self.tips[i]); if i + 1 < Self.tips.count { row(Self.tips[i + 1]) } }
                }
            }
            HStack {
                Spacer()
                Button("Start Dancing") { dismiss() }.keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .padding(28)
        .frame(width: 600)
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
