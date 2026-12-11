import Testing
@testable import HintCore

struct TriggerValidationTests {
    @Test func aChordNeedsCommandControlOrOption() {
        #expect(HotKey.validated(keyCode: 38, modifiers: []) == .failure(.needsModifier))
        #expect(HotKey.validated(keyCode: 38, modifiers: [.shift]) == .failure(.needsModifier))
        #expect(HotKey.validated(keyCode: 38, modifiers: [.option]) == .success(HotKey(keyCode: 38, modifiers: [.option])))
        #expect(HotKey.validated(keyCode: VirtualKey.space, modifiers: [.command, .shift]) == .success(.commandShiftSpace))
    }

    @Test func escapeAndDeleteAreReserved() {
        #expect(HotKey.validated(keyCode: VirtualKey.escape, modifiers: [.command]) == .failure(.reservedKey))
        #expect(HotKey.validated(keyCode: VirtualKey.delete, modifiers: [.control, .option]) == .failure(.reservedKey))
    }

    @Test func aValidTriggerIsTheTriggerTheNextLaunchReadsBack() {
        for code: UInt16 in [0, 127, 128, 200, .max] {
            guard let trigger = try? HotKey.validated(keyCode: code, modifiers: [.command]).get() else { continue }
            #expect(UserSettings(stored: UserSettings(trigger: trigger, labelAppearance: .standard).stored).trigger == trigger, "code \(code)")
        }
        #expect((try? HotKey.validated(keyCode: 127, modifiers: [.command]).get()) != nil)
        #expect(HotKey.validated(keyCode: 200, modifiers: [.command]) == .failure(.unsupportedKey))
        #expect(HotKey.validated(keyCode: 200, modifiers: []) == .failure(.unsupportedKey), "no modifier fixes this key")
    }

    @Test func everyValidTriggerPassesThroughRoutingAndNoTypedKeyDoes() throws {
        let trigger = try HotKey.validated(keyCode: 38, modifiers: [.control, .option, .command]).get()
        func route(_ code: UInt16, _ mods: Modifiers, _ c: Character?) -> TapVerdict {
            KeyRouting.route(keyCode: code, modifiers: mods, isRepeat: false, character: c, trigger: trigger, alphabet: .homeRow)
        }
        #expect(route(38, [.control, .option, .command], "j") == .passThrough)
        #expect(route(38, [], "j") == .swallow(.letter("j")))
        #expect(route(VirtualKey.escape, [], nil) == .swallow(.escape))
        #expect(route(VirtualKey.delete, [], nil) == .swallow(.backspace))
    }
}

struct KeyNameTests {
    @Test func keysWithoutACharacterHaveNames() {
        #expect(VirtualKey.name(for: VirtualKey.space) == "Space")
        #expect(VirtualKey.name(for: 36) == "↩")
        #expect(VirtualKey.name(for: 122) == "F1")
        #expect(VirtualKey.name(for: 90) == "F20")
        #expect(VirtualKey.name(for: 126) == "↑")
        #expect(VirtualKey.name(for: 38) == nil, "a letter key is named by the layout")
    }

    @Test func displayNameComposesModifiersAndKeyName() {
        let chord = HotKey(keyCode: 38, modifiers: [.command, .option, .control])
        #expect(chord.displayName(keyName: "J") == "⌃⌥⌘J")
        #expect(chord.displayName == "⌃⌥⌘key 38")
        #expect(HotKey(keyCode: 122, modifiers: [.control]).displayName == "⌃F1")
    }
}

struct UserSettingsTests {
    private static let customAppearance: LabelAppearance = {
        var label = LabelAppearance()
        label.fontSize = 14.5
        label.font = .menlo
        label.fontWeight = .heavy
        label.letterSpacing = 0.5
        label.textColor = SRGBColor(red: 1, green: 1, blue: 1)
        label.color = .custom(SRGBColor(red: 0.2, green: 0.4, blue: 0.6))
        label.backgroundOpacity = 0.75
        label.gradient = 0.4
        label.cornerRadius = 9
        label.horizontalPadding = 6
        label.verticalPadding = 2.5
        label.borderWidth = 0
        label.borderColor = SRGBColor(red: 0, green: 0, blue: 0)
        label.shadowBlur = 8
        label.shadowOpacity = 0.6
        return label
    }()

    private let custom = UserSettings(trigger: HotKey(keyCode: 38, modifiers: [.control, .option, .command]), labelAppearance: customAppearance)

    private func stored(_ code: Int?, _ mods: Int?) -> StoredSettings {
        StoredSettings(triggerKeyCode: code, triggerModifiers: mods)
    }

    private func parsed(_ change: (inout StoredSettings) -> Void) -> UserSettings {
        var stored = custom.stored
        change(&stored)
        return UserSettings(stored: stored)
    }

    private func custom(_ change: (inout LabelAppearance) -> Void) -> UserSettings {
        var settings = custom
        change(&settings.labelAppearance)
        return settings
    }

    @Test func standardMatchesTheStandardConfig() {
        #expect(UserSettings.standard == UserSettings(trigger: HintConfig.standard.trigger, labelAppearance: HintConfig.standard.labelAppearance))
        #expect(UserSettings.standard.labelAppearance == .standard)
        #expect(LabelAppearance.standard.clamped == .standard, "the standard look sits inside every range")
    }

    @Test func theStandardLookIsTheOriginalBadge() {
        let label = LabelAppearance.standard
        #expect(label.fontSize == 11 && label.font == .system && label.fontWeight == .bold && label.letterSpacing == 0)
        #expect(label.color == .yellow && label.textColor == nil && label.borderColor == nil)
        #expect(label.backgroundOpacity == 1 && label.gradient == 1)
        #expect(label.cornerRadius == 3 && label.horizontalPadding == 3 && label.verticalPadding == 1)
        #expect(label.borderWidth == 1 && label.shadowBlur == 3 && label.shadowOpacity == 0.3)
    }

    @Test func storedFormRoundTrips() {
        #expect(UserSettings(stored: custom.stored) == custom)
        #expect(UserSettings(stored: UserSettings.standard.stored) == .standard)
        let stored = custom.stored
        #expect(stored.labelColor == "#336699" && stored.labelTextColor == "#FFFFFF" && stored.labelBorderColor == "#000000")
        #expect(stored.labelFont == "menlo" && stored.labelFontWeight == 800 && stored.labelFontSize == 14.5)
        #expect(UserSettings.standard.stored.labelTextColor == nil, "automatic text color stores nothing")
        for font in LabelFont.allCases {
            #expect(UserSettings(stored: custom { $0.font = font }.stored).labelAppearance.font == font)
        }
        for weight in LabelFontWeight.allCases {
            #expect(UserSettings(stored: custom { $0.fontWeight = weight }.stored).labelAppearance.fontWeight == weight)
        }
        for color in LabelColor.presets {
            #expect(UserSettings(stored: custom { $0.color = color }.stored).labelAppearance.color == color)
        }
    }

    @Test func nothingStoredMeansStandard() {
        #expect(UserSettings(stored: stored(nil, nil)) == .standard)
    }

    @Test func aBadTriggerFallsBackToStandard() {
        let cases: [(Int?, Int?)] = [
            (nil, 13), (38, nil), (-1, 13), (128, 13), (70000, 13), (38, -1), (38, 16), (38, 256), (38, 0), (38, 2), (53, 1), (51, 1),
        ]
        for (code, mods) in cases {
            let parsed = UserSettings(stored: stored(code, mods))
            #expect(parsed.trigger == UserSettings.standard.trigger, "code \(String(describing: code)) mods \(String(describing: mods))")
        }
    }

    @Test func eachFieldFallsBackOnItsOwn() {
        let standard = LabelAppearance.standard
        #expect(parsed { $0.labelFontSize = nil } == custom { $0.fontSize = standard.fontSize })
        #expect(parsed { $0.labelFont = "Comic Sans" } == custom { $0.font = standard.font })
        #expect(parsed { $0.labelFontWeight = 750 } == custom { $0.fontWeight = standard.fontWeight })
        #expect(parsed { $0.labelTextColor = "white" } == custom { $0.textColor = nil })
        #expect(parsed { $0.labelColor = "teal" } == custom { $0.color = standard.color })
        #expect(parsed { $0.labelColor = "#33669" } == custom { $0.color = standard.color })
        #expect(parsed { $0.labelGradient = nil } == custom { $0.gradient = standard.gradient })
        #expect(parsed { $0.labelBorderColor = "#GG0000" } == custom { $0.borderColor = nil })
        #expect(parsed { $0.labelShadowOpacity = .nan } == custom { $0.shadowOpacity = standard.shadowOpacity })
        #expect(parsed { $0.labelCornerRadius = .infinity } == custom { $0.cornerRadius = standard.cornerRadius })
        let badTrigger = parsed {
            $0.triggerKeyCode = 53
            $0.triggerModifiers = 1
        }
        #expect(badTrigger.trigger == UserSettings.standard.trigger)
        #expect(badTrigger.labelAppearance == Self.customAppearance)
    }

    @Test func outOfRangeNumbersClampToTheirRange() {
        let low = parsed {
            $0.labelFontSize = 1
            $0.labelLetterSpacing = -9
            $0.labelBackgroundOpacity = -1
            $0.labelCornerRadius = -3
            $0.labelBorderWidth = -1
            $0.labelShadowBlur = -5
        }.labelAppearance
        #expect(low.fontSize == LabelAppearance.fontSizes.lowerBound)
        #expect(low.letterSpacing == LabelAppearance.letterSpacings.lowerBound)
        #expect(low.backgroundOpacity == 0 && low.cornerRadius == 0 && low.borderWidth == 0 && low.shadowBlur == 0)
        let high = parsed {
            $0.labelFontSize = 400
            $0.labelGradient = 7
            $0.labelHorizontalPadding = 99
            $0.labelVerticalPadding = 99
            $0.labelShadowOpacity = 2
        }.labelAppearance
        #expect(high.fontSize == LabelAppearance.fontSizes.upperBound)
        #expect(high.gradient == 1 && high.shadowOpacity == 1)
        #expect(high.horizontalPadding == LabelAppearance.horizontalPaddings.upperBound)
        #expect(high.verticalPadding == LabelAppearance.verticalPaddings.upperBound)
    }

    @Test func applyingReplacesOnlyTheUserSettings() {
        let config = HintConfig.standard.applying(custom)
        #expect(config.settings == custom)
        #expect(config.labelAppearance == Self.customAppearance)
        #expect(config.alphabet == HintConfig.standard.alphabet)
        #expect(config.scanBudget == HintConfig.standard.scanBudget)
        #expect(config.clickPolicy == HintConfig.standard.clickPolicy)
    }
}
