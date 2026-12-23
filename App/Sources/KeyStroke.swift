import AppKit

/// One key press, with the modifier keys held for it, as named on the command line.
struct KeyStroke: Equatable {
    enum Key: Equatable {
        case left, right, up, down, home, end, pageUp, pageDown, tab, returnKey, escape
        case delete, forwardDelete
        case character(Character)
    }

    struct Modifiers: OptionSet, Equatable {
        let rawValue: Int
        static let command = Modifiers(rawValue: 1)
        static let option = Modifiers(rawValue: 2)
        static let shift = Modifiers(rawValue: 4)
        static let control = Modifiers(rawValue: 8)
    }

    var key: Key
    var modifiers: Modifiers

    init(_ key: Key, _ modifiers: Modifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }
}

extension KeyStroke {
    /// Reads names like `right`, `opt+left`, `opt+cmd+right`, `tab`, `space`, `delete` (⌫),
    /// `forwarddelete` (⌦), `cmd+f` or `5`: modifiers
    /// (`cmd`, `opt`, `shift`, `ctrl`) joined by `+` to one key name or a single character.
    init?(name: String) {
        var parts = name.lowercased().split(separator: "+", omittingEmptySubsequences: false)
        guard let last = parts.popLast() else { return nil }
        var modifiers: Modifiers = []
        for part in parts {
            switch part {
            case "cmd": modifiers.insert(.command)
            case "opt": modifiers.insert(.option)
            case "shift": modifiers.insert(.shift)
            case "ctrl": modifiers.insert(.control)
            default: return nil
            }
        }
        let key: Key
        switch last {
        case "left": key = .left
        case "right": key = .right
        case "up": key = .up
        case "down": key = .down
        case "home": key = .home
        case "end": key = .end
        case "pageup": key = .pageUp
        case "pagedown": key = .pageDown
        case "tab": key = .tab
        case "return": key = .returnKey
        case "esc": key = .escape
        case "delete": key = .delete
        case "forwarddelete": key = .forwardDelete
        case "space": key = .character(" ")
        default:
            guard last.count == 1, let character = last.first else { return nil }
            key = .character(character)
        }
        self.init(key, modifiers)
    }
}

extension KeyStroke {
    /// The key press an event stands for. ⌃ combinations and keys we have no name for give nil.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.control) { modifiers.insert(.control) }
        let key: Key
        switch event.specialKey {
        case .leftArrow?: key = .left
        case .rightArrow?: key = .right
        case .upArrow?: key = .up
        case .downArrow?: key = .down
        case .home?: key = .home
        case .end?: key = .end
        case .pageUp?: key = .pageUp
        case .pageDown?: key = .pageDown
        case .tab?, .backTab?: key = .tab
        case .carriageReturn?, .enter?, .newline?: key = .returnKey
        case .delete?: key = .delete
        case .deleteForward?: key = .forwardDelete
        default:
            if event.keyCode == 53 {
                key = .escape
            } else if let character = event.charactersIgnoringModifiers?.lowercased().first,
                event.charactersIgnoringModifiers?.count == 1
            {
                key = .character(character)
            } else {
                return nil
            }
        }
        self.init(key, modifiers)
    }

    /// A key-down event for this key press in `window`, as the keyboard would send it.
    @MainActor func event(in window: NSWindow) -> NSEvent? {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.control) { flags.insert(.control) }
        let (characters, keyCode): (String, UInt16)
        switch key {
        case .left: (characters, keyCode) = (Self.function(NSLeftArrowFunctionKey), 123)
        case .right: (characters, keyCode) = (Self.function(NSRightArrowFunctionKey), 124)
        case .down: (characters, keyCode) = (Self.function(NSDownArrowFunctionKey), 125)
        case .up: (characters, keyCode) = (Self.function(NSUpArrowFunctionKey), 126)
        case .home: (characters, keyCode) = (Self.function(NSHomeFunctionKey), 115)
        case .end: (characters, keyCode) = (Self.function(NSEndFunctionKey), 119)
        case .pageUp: (characters, keyCode) = (Self.function(NSPageUpFunctionKey), 116)
        case .pageDown: (characters, keyCode) = (Self.function(NSPageDownFunctionKey), 121)
        // A keyboard sends a character of its own for ⇧Tab.
        case .tab: (characters, keyCode) = (modifiers.contains(.shift) ? "\u{19}" : "\t", 48)
        case .returnKey: (characters, keyCode) = ("\r", 36)
        case .escape: (characters, keyCode) = ("\u{1b}", 53)
        case .delete: (characters, keyCode) = ("\u{7f}", 51)
        case .forwardDelete: (characters, keyCode) = (Self.function(NSDeleteFunctionKey), 117)
        case .character(let character): (characters, keyCode) = (String(character), 0)
        }
        switch key {
        case .left, .right, .up, .down: flags.formUnion([.function, .numericPad])
        case .home, .end, .pageUp, .pageDown, .forwardDelete: flags.insert(.function)
        default: break
        }
        return NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: modifiers.contains(.shift) ? characters.uppercased() : characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
    }

    private static func function(_ key: Int) -> String {
        String(utf16CodeUnits: [UInt16(key)], count: 1)
    }
}
