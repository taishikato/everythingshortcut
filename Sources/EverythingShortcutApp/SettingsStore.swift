import Foundation
import HintCore

/// `UserSettings` and the setup flags in `UserDefaults.standard`. Settings reads go through `StoredSettings`,
/// so a value of the wrong type or out of range falls back per field instead of reaching the app.
enum SettingsStore {
    private static var integers: [(key: String, field: WritableKeyPath<StoredSettings, Int?>)] {
        [("triggerKeyCode", \.triggerKeyCode), ("triggerModifiers", \.triggerModifiers), ("labelFontWeight", \.labelFontWeight)]
    }

    private static var numbers: [(key: String, field: WritableKeyPath<StoredSettings, Double?>)] {
        [
            ("labelFontSize", \.labelFontSize),
            ("labelLetterSpacing", \.labelLetterSpacing),
            ("labelBackgroundOpacity", \.labelBackgroundOpacity),
            ("labelGradient", \.labelGradient),
            ("labelCornerRadius", \.labelCornerRadius),
            ("labelHorizontalPadding", \.labelHorizontalPadding),
            ("labelVerticalPadding", \.labelVerticalPadding),
            ("labelBorderWidth", \.labelBorderWidth),
            ("labelShadowBlur", \.labelShadowBlur),
            ("labelShadowOpacity", \.labelShadowOpacity),
        ]
    }

    private static var strings: [(key: String, field: WritableKeyPath<StoredSettings, String?>)] {
        [("labelFont", \.labelFont), ("labelTextColor", \.labelTextColor), ("labelColor", \.labelColor), ("labelBorderColor", \.labelBorderColor)]
    }

    static func load() -> UserSettings {
        let defaults = UserDefaults.standard
        var stored = StoredSettings()
        for (key, field) in integers { stored[keyPath: field] = defaults.object(forKey: key) as? Int }
        for (key, field) in numbers { stored[keyPath: field] = defaults.object(forKey: key) as? Double }
        for (key, field) in strings { stored[keyPath: field] = defaults.object(forKey: key) as? String }
        return UserSettings(stored: stored)
    }

    static func save(_ settings: UserSettings) {
        let defaults = UserDefaults.standard
        let stored = settings.stored
        for (key, field) in integers { defaults.set(stored[keyPath: field], forKey: key) }
        for (key, field) in numbers { defaults.set(stored[keyPath: field], forKey: key) }
        for (key, field) in strings { defaults.set(stored[keyPath: field], forKey: key) }
    }

    /// Setup was finished or skipped once. A missing or non-Bool value reads false, so setup shows again.
    static var setupComplete: Bool {
        get { UserDefaults.standard.object(forKey: "setupComplete") as? Bool == true }
        set { UserDefaults.standard.set(newValue, forKey: "setupComplete") }
    }

    /// Sharing is on until the user turns it off. A missing or non-Bool value reads true.
    static var shareDiagnostics: Bool {
        get { UserDefaults.standard.object(forKey: "shareDiagnostics") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "shareDiagnostics") }
    }

    /// A random UUID made on the first read, so records from one Mac can be told apart and nothing more.
    /// A stored value that is not a UUID is replaced.
    static var installID: String {
        let defaults = UserDefaults.standard
        if let stored = defaults.object(forKey: "installID") as? String, UUID(uuidString: stored) != nil { return stored }
        let id = UUID().uuidString
        defaults.set(id, forKey: "installID")
        return id
    }

    /// The system Accessibility prompt has been requested once. macOS shows it only while it has no entry
    /// for the app, so later requests open the pane as well.
    static var accessibilityPrompted: Bool {
        get { UserDefaults.standard.object(forKey: "accessibilityPrompted") as? Bool == true }
        set { UserDefaults.standard.set(newValue, forKey: "accessibilityPrompted") }
    }
}
