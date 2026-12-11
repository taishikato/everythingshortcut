import Testing
@testable import HintCore

struct LabelAppearanceTests {
    @Test func hexRoundTripsInUppercase() {
        #expect(SRGBColor(hex: "#1A2B3C")?.hex == "#1A2B3C")
        #expect(SRGBColor(hex: "#ff8800")?.hex == "#FF8800")
        #expect(SRGBColor(hex: "#336699") == SRGBColor(red: 0.2, green: 0.4, blue: 0.6))
        #expect(SRGBColor(red: 1, green: 0.5, blue: 0).hex == "#FF8000")
        #expect(SRGBColor.black.hex == "#000000" && SRGBColor.white.hex == "#FFFFFF")
    }

    @Test func malformedHexIsRejected() {
        for bad in ["", "#", "FF8800", "#FF880", "#FF88000", "#GG8800", "#+F8800", "#-F8800", "# F8800", "#ＦＦ8800"] {
            #expect(SRGBColor(hex: bad) == nil, "\(bad)")
        }
    }

    @Test func componentsClampToTheUnitRange() {
        #expect(SRGBColor(red: -1, green: 2, blue: .nan) == SRGBColor(red: 0, green: 1, blue: 0))
        #expect(SRGBColor(red: .infinity, green: -.infinity, blue: 0.5) == SRGBColor(red: 1, green: 0, blue: 0.5))
    }

    @Test func labelColorsRoundTripThroughTheirRawValue() {
        for color in LabelColor.presets + [.custom(SRGBColor(red: 0.2, green: 0.4, blue: 0.6))] {
            #expect(LabelColor(rawValue: color.rawValue) == color, "\(color.rawValue)")
        }
        #expect(LabelColor(rawValue: "#336699") == .custom(SRGBColor(red: 0.2, green: 0.4, blue: 0.6)))
        #expect(LabelColor(rawValue: "Yellow") == nil, "raw values are case-sensitive")
        #expect(LabelColor(rawValue: "custom") == nil)
    }

    @Test func everyChoiceHasADistinctNameAndTitle() {
        let colors = LabelColor.presets + [.custom(.black)]
        #expect(Set(colors.map(\.rawValue)).count == colors.count)
        #expect(Set(colors.map(\.title)).count == colors.count)
        #expect(Set(LabelFont.allCases.map(\.title)).count == LabelFont.allCases.count)
        #expect(Set(LabelFontWeight.allCases.map(\.title)).count == LabelFontWeight.allCases.count)
    }

    @Test func weightsRunFromUltralightToBlackInHundreds() {
        #expect(LabelFontWeight.allCases.map(\.rawValue) == Array(stride(from: 100, through: 900, by: 100)))
    }

    @Test func theFontListOffersMonospacedFaces() {
        #expect(LabelFont.allCases.filter(\.isMonospaced).count == 3)
        #expect(!LabelAppearance.standard.font.isMonospaced)
    }

    @Test func negativeZeroClampsToPositiveZero() {
        var appearance = LabelAppearance.standard
        appearance.letterSpacing = -0.0
        #expect(appearance.clamped.letterSpacing.sign == .plus)
        #expect(UserSettings(stored: UserSettings(trigger: .commandShiftSpace, labelAppearance: appearance).stored).labelAppearance.letterSpacing.sign == .plus)
    }

    @Test func quantizingKeepsWhatTheHexCanSay() {
        let picked = SRGBColor(red: 0.2001, green: 0.4, blue: 0.6)
        #expect(picked.quantized == SRGBColor(red: 0.2, green: 0.4, blue: 0.6))
        #expect(picked.quantized.quantized == picked.quantized)
    }
}
