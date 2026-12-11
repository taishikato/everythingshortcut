/// The part of `HintConfig` the user edits in Settings.
public struct UserSettings: Hashable, Sendable {
    public var trigger: HotKey
    public var labelAppearance: LabelAppearance

    public init(trigger: HotKey, labelAppearance: LabelAppearance) {
        self.trigger = trigger
        self.labelAppearance = labelAppearance
    }

    public static let standard = HintConfig.standard.settings

    /// Parses what was persisted. Each missing or invalid field falls back to `standard` on its own.
    public init(stored: StoredSettings) {
        trigger = Self.trigger(stored) ?? Self.standard.trigger
        labelAppearance = Self.labelAppearance(stored)
    }

    public var stored: StoredSettings {
        var stored = StoredSettings(triggerKeyCode: Int(trigger.keyCode), triggerModifiers: Int(trigger.modifiers.rawValue))
        let label = labelAppearance
        stored.labelFontSize = label.fontSize
        stored.labelFont = label.font.rawValue
        stored.labelFontWeight = label.fontWeight.rawValue
        stored.labelLetterSpacing = label.letterSpacing
        stored.labelTextColor = label.textColor?.hex
        stored.labelColor = label.color.rawValue
        stored.labelBackgroundOpacity = label.backgroundOpacity
        stored.labelGradient = label.gradient
        stored.labelCornerRadius = label.cornerRadius
        stored.labelHorizontalPadding = label.horizontalPadding
        stored.labelVerticalPadding = label.verticalPadding
        stored.labelBorderWidth = label.borderWidth
        stored.labelBorderColor = label.borderColor?.hex
        stored.labelShadowBlur = label.shadowBlur
        stored.labelShadowOpacity = label.shadowOpacity
        return stored
    }

    private static func trigger(_ stored: StoredSettings) -> HotKey? {
        guard let code = stored.triggerKeyCode.flatMap(UInt16.init(exactly:)),
              let bits = stored.triggerModifiers, (0...Int(Modifiers.all.rawValue)).contains(bits)
        else { return nil }
        return try? HotKey.validated(keyCode: code, modifiers: Modifiers(rawValue: UInt8(bits))).get()
    }

    private static func labelAppearance(_ stored: StoredSettings) -> LabelAppearance {
        let standard = Self.standard.labelAppearance
        var label = standard
        label.fontSize = stored.labelFontSize ?? standard.fontSize
        label.font = stored.labelFont.flatMap(LabelFont.init(rawValue:)) ?? standard.font
        label.fontWeight = stored.labelFontWeight.flatMap(LabelFontWeight.init(rawValue:)) ?? standard.fontWeight
        label.letterSpacing = stored.labelLetterSpacing ?? standard.letterSpacing
        label.textColor = stored.labelTextColor.flatMap(SRGBColor.init(hex:))
        label.color = stored.labelColor.flatMap(LabelColor.init(rawValue:)) ?? standard.color
        label.backgroundOpacity = stored.labelBackgroundOpacity ?? standard.backgroundOpacity
        label.gradient = stored.labelGradient ?? standard.gradient
        label.cornerRadius = stored.labelCornerRadius ?? standard.cornerRadius
        label.horizontalPadding = stored.labelHorizontalPadding ?? standard.horizontalPadding
        label.verticalPadding = stored.labelVerticalPadding ?? standard.verticalPadding
        label.borderWidth = stored.labelBorderWidth ?? standard.borderWidth
        label.borderColor = stored.labelBorderColor.flatMap(SRGBColor.init(hex:))
        label.shadowBlur = stored.labelShadowBlur ?? standard.shadowBlur
        label.shadowOpacity = stored.labelShadowOpacity ?? standard.shadowOpacity
        return label.clamped
    }
}

/// `UserSettings` as persisted, before parsing. Any field may be missing or hold a value no version wrote.
public struct StoredSettings: Hashable, Sendable {
    public var triggerKeyCode: Int?
    public var triggerModifiers: Int?
    public var labelFontSize: Double?
    public var labelFont: String?
    public var labelFontWeight: Int?
    public var labelLetterSpacing: Double?
    public var labelTextColor: String?
    public var labelColor: String?
    public var labelBackgroundOpacity: Double?
    public var labelGradient: Double?
    public var labelCornerRadius: Double?
    public var labelHorizontalPadding: Double?
    public var labelVerticalPadding: Double?
    public var labelBorderWidth: Double?
    public var labelBorderColor: String?
    public var labelShadowBlur: Double?
    public var labelShadowOpacity: Double?

    public init(triggerKeyCode: Int? = nil, triggerModifiers: Int? = nil) {
        self.triggerKeyCode = triggerKeyCode
        self.triggerModifiers = triggerModifiers
    }
}

extension HintConfig {
    public func applying(_ settings: UserSettings) -> HintConfig {
        var config = self
        config.trigger = settings.trigger
        config.labelAppearance = settings.labelAppearance
        return config
    }

    public var settings: UserSettings { UserSettings(trigger: trigger, labelAppearance: labelAppearance) }
}
