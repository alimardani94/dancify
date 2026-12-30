import AppKit
import SwiftUI

/// Some dancers only show up once somebody types a certain word in the gallery. Typing it again sends them away.
struct SecretWord: NSViewRepresentable {
    static let word = "hocuspocus"
    let said: () -> Void

    func makeNSView(context: Context) -> NSView { Ear(said) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Ear: NSView {
        private let said: () -> Void
        private var typed = "", last = 0.0, monitor: Any?
        init(_ said: @escaping () -> Void) { self.said = said; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.take(event) == true } ? nil : event
            }
        }

        /// Whether the key was for us. Nothing else in the gallery wants letters, so all they would do is make the Mac beep.
        private func take(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.attachedSheet == nil, !(window.firstResponder is NSText),
                  event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
                  let letters = event.charactersIgnoringModifiers?.lowercased(), !letters.isEmpty, letters.allSatisfy(\.isLetter) else { return false }
            if event.timestamp - last > 3 { typed = "" }
            last = event.timestamp
            typed = String((typed + letters).suffix(SecretWord.word.count))
            if typed == SecretWord.word { typed = ""; said() }
            return true
        }
    }
}
