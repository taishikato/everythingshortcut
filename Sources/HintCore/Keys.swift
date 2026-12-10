/// Modifier keys, independent of Carbon and CGEventFlags.
/// The shell converts at its two boundaries (Carbon hotkey registration, event tap flags).
public struct Modifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let command = Modifiers(rawValue: 1 << 0)
    public static let shift = Modifiers(rawValue: 1 << 1)
    public static let option = Modifiers(rawValue: 1 << 2)
    public static let control = Modifiers(rawValue: 1 << 3)

    /// Command, Control and Option. A key held with one of these is a shortcut, not typing.
    public static let shortcut: Modifiers = [.command, .control, .option]
    public static let all: Modifiers = [.command, .shift, .option, .control]
}

/// macOS virtual key codes (kVK_* in Carbon's Events.h) that the core needs by name.
public enum VirtualKey {
    public static let space: UInt16 = 49
    public static let escape: UInt16 = 53
    public static let delete: UInt16 = 51

    /// The key codes a trigger may use. Every kVK_* constant falls in this range.
    public static let codes: Range<UInt16> = 0..<128

    /// The name of a key that types no printable character, as macOS menus write it.
    /// Nil for keys whose name is their character in the current layout.
    public static func name(for keyCode: UInt16) -> String? { names[keyCode] }

    private static let names: [UInt16: String] = [
        space: "Space", escape: "⎋", delete: "⌫",
        36: "↩", 48: "⇥", 117: "⌦",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
}

/// A global trigger chord. Physical key code plus exact modifier set.
public struct HotKey: Hashable, Sendable {
    public let keyCode: UInt16
    public let modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Homerow's and Shortcat's default.
    public static let commandShiftSpace = HotKey(keyCode: VirtualKey.space, modifiers: [.command, .shift])

    /// A chord the user may choose as the trigger. `KeyRouting.route` passes the trigger through before
    /// anything else, so a chord without a shortcut modifier would shadow label typing, and an Escape or
    /// Delete chord would shadow cancel or Backspace.
    public static func validated(keyCode: UInt16, modifiers: Modifiers) -> Result<HotKey, TriggerError> {
        if !VirtualKey.codes.contains(keyCode) { return .failure(.unsupportedKey) }
        if keyCode == VirtualKey.escape || keyCode == VirtualKey.delete { return .failure(.reservedKey) }
        if modifiers.isDisjoint(with: .shortcut) { return .failure(.needsModifier) }
        return .success(HotKey(keyCode: keyCode, modifiers: modifiers))
    }

    /// The chord as macOS menus write it, modifiers in the order ⌃⌥⇧⌘, then `keyName`.
    public func displayName(keyName: String) -> String {
        let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyName
    }

    /// `displayName(keyName:)` without a keyboard layout, so a letter key reads "key N".
    public var displayName: String {
        displayName(keyName: VirtualKey.name(for: keyCode) ?? "key \(keyCode)")
    }
}

public enum TriggerError: Error, Hashable, Sendable {
    case needsModifier
    case reservedKey
    case unsupportedKey

    /// One line for the inline error label in Settings.
    public var message: String {
        switch self {
        case .needsModifier: "Hold ⌃, ⌥ or ⌘ with the key."
        case .reservedKey: "Escape and Delete can't be the shortcut. Labels use them."
        case .unsupportedKey: "This key can't be the shortcut. Pick another one."
        }
    }
}

/// What a key press means to the hint session. Everything else is swallowed and dropped.
public enum KeyInput: Hashable, Sendable {
    case letter(Character)
    case backspace
    case escape
}

/// The event tap's decision for one keyDown while hint mode is active.
public enum TapVerdict: Hashable, Sendable {
    /// Let the event continue to the system.
    case passThrough
    /// Consume the event. The frontmost app never sees it. Forward the input if non-nil.
    case swallow(KeyInput?)
}

public enum KeyRouting {
    /// Classifies one keyDown seen by the active event tap.
    ///
    /// The trigger chord passes through untouched. Carbon's hotkey is the single source of
    /// trigger presses, whichever order macOS runs hotkey matching and session taps in.
    /// If Carbon matches first, the tap never sees the chord. If the tap runs first, passing it on
    /// lets Carbon consume it. Either way one physical press yields exactly one `.trigger` event.
    ///
    /// Every other key is swallowed so typing labels never reaches the frontmost app.
    /// Command, Control and Option chords are swallowed and dropped, so Cmd-W cannot close
    /// a window mid-session. Shift is ignored so uppercase typing matches uppercase badges.
    ///
    /// A held key repeats as more keyDown events, which the shell marks with `isRepeat`.
    /// A repeated letter is swallowed and dropped, so holding a key never types the next letter of
    /// a label. Backspace still repeats, as it does in a text field.
    ///
    /// `character` is the key's character in the ASCII-capable keyboard layout, so a Japanese IME
    /// in kana mode still yields Latin letters. This function lowercases it.
    public static func route(
        keyCode: UInt16,
        modifiers: Modifiers,
        isRepeat: Bool,
        character: Character?,
        trigger: HotKey,
        alphabet: Alphabet
    ) -> TapVerdict {
        if keyCode == trigger.keyCode && modifiers == trigger.modifiers { return .passThrough }
        if keyCode == VirtualKey.escape { return .swallow(.escape) }
        if !modifiers.isDisjoint(with: .shortcut) { return .swallow(nil) }
        if keyCode == VirtualKey.delete { return .swallow(.backspace) }
        guard !isRepeat, let c = character.flatMap({ $0.lowercased().first }), alphabet.contains(c) else {
            return .swallow(nil)
        }
        return .swallow(.letter(c))
    }
}
