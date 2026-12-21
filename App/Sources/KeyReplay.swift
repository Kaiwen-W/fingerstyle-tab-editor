import AppKit

/// Presses keys in a window as if typed (screenshot mode's --keys, and tests). ⌘ combinations
/// are offered as key equivalents first, as the app does with real typing; other keys go to the
/// focused view.
enum KeyReplay {
    @MainActor static func press(_ keys: [KeyStroke], in window: NSWindow) {
        for key in keys {
            guard let event = key.event(in: window) else { continue }
            if key.modifiers.contains(.command), window.performKeyEquivalent(with: event) {
                continue
            }
            window.sendEvent(event)
        }
    }
}
