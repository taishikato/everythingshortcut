public struct LabelAppearance: Hashable, Sendable {
    public var fontSize: Double = 11
    public var font: LabelFont = .system
    public var fontWeight: LabelFontWeight = .bold
    public var letterSpacing: Double = 0
    public var textColor: SRGBColor?
    public var color: LabelColor = .yellow
    public var backgroundOpacity: Double = 1
    public var gradient: Double = 1
    public var cornerRadius: Double = 3
    public var horizontalPadding: Double = 3
    public var verticalPadding: Double = 1
    public var borderWidth: Double = 1
    public var borderColor: SRGBColor?
    public var shadowBlur: Double = 3
    public var shadowOpacity: Double = 0.3

    public init() {}

    public static let standard = LabelAppearance()

    public static let fontSizes: ClosedRange<Double> = 8...32
    public static let letterSpacings: ClosedRange<Double> = -1...4
    public static let backgroundOpacities: ClosedRange<Double> = 0...1
    public static let gradients: ClosedRange<Double> = 0...1
    public static let cornerRadii: ClosedRange<Double> = 0...20
    public static let horizontalPaddings: ClosedRange<Double> = 0...16
    public static let verticalPaddings: ClosedRange<Double> = 0...10
    public static let borderWidths: ClosedRange<Double> = 0...4
    public static let shadowBlurs: ClosedRange<Double> = 0...16
    public static let shadowOpacities: ClosedRange<Double> = 0...1

    public var clamped: LabelAppearance {
        var appearance = self
        appearance.fontSize = Self.clamp(fontSize, to: Self.fontSizes, standard: Self.standard.fontSize)
        appearance.letterSpacing = Self.clamp(letterSpacing, to: Self.letterSpacings, standard: Self.standard.letterSpacing)
        appearance.backgroundOpacity = Self.clamp(backgroundOpacity, to: Self.backgroundOpacities, standard: Self.standard.backgroundOpacity)
        appearance.gradient = Self.clamp(gradient, to: Self.gradients, standard: Self.standard.gradient)
        appearance.cornerRadius = Self.clamp(cornerRadius, to: Self.cornerRadii, standard: Self.standard.cornerRadius)
        appearance.horizontalPadding = Self.clamp(horizontalPadding, to: Self.horizontalPaddings, standard: Self.standard.horizontalPadding)
        appearance.verticalPadding = Self.clamp(verticalPadding, to: Self.verticalPaddings, standard: Self.standard.verticalPadding)
        appearance.borderWidth = Self.clamp(borderWidth, to: Self.borderWidths, standard: Self.standard.borderWidth)
        appearance.shadowBlur = Self.clamp(shadowBlur, to: Self.shadowBlurs, standard: Self.standard.shadowBlur)
        appearance.shadowOpacity = Self.clamp(shadowOpacity, to: Self.shadowOpacities, standard: Self.standard.shadowOpacity)
        return appearance
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>, standard: Double) -> Double {
        guard value.isFinite else { return standard }
        guard value != 0 else { return 0 }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

public enum LabelFont: String, CaseIterable, Hashable, Sendable {
    case system
    case rounded
    case serif
    case sfMono
    case menlo
    case ptMono

    public var title: String {
        switch self {
        case .system: "System"
        case .rounded: "Rounded"
        case .serif: "Serif"
        case .sfMono: "SF Mono"
        case .menlo: "Menlo"
        case .ptMono: "PT Mono"
        }
    }

    public var isMonospaced: Bool {
        switch self {
        case .system, .rounded, .serif: false
        case .sfMono, .menlo, .ptMono: true
        }
    }
}

public enum LabelFontWeight: Int, CaseIterable, Hashable, Sendable {
    case ultraLight = 100
    case thin = 200
    case light = 300
    case regular = 400
    case medium = 500
    case semibold = 600
    case bold = 700
    case heavy = 800
    case black = 900

    public var title: String {
        switch self {
        case .ultraLight: "Ultralight"
        case .thin: "Thin"
        case .light: "Light"
        case .regular: "Regular"
        case .medium: "Medium"
        case .semibold: "Semibold"
        case .bold: "Bold"
        case .heavy: "Heavy"
        case .black: "Black"
        }
    }
}

public enum LabelColor: RawRepresentable, Hashable, Sendable {
    case red
    case orange
    case yellow
    case green
    case blue
    case purple
    case pink
    case graphite
    case custom(SRGBColor)

    public static let presets: [LabelColor] = [.red, .orange, .yellow, .green, .blue, .purple, .pink, .graphite]

    public init?(rawValue: String) {
        if let preset = Self.presets.first(where: { $0.rawValue == rawValue }) {
            self = preset
        } else if let color = SRGBColor(hex: rawValue) {
            self = .custom(color)
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .red: "red"
        case .orange: "orange"
        case .yellow: "yellow"
        case .green: "green"
        case .blue: "blue"
        case .purple: "purple"
        case .pink: "pink"
        case .graphite: "graphite"
        case .custom(let color): color.hex
        }
    }

    public var title: String {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .graphite: "Graphite"
        case .custom: "Custom"
        }
    }
}

public struct SRGBColor: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = Self.clamped(red)
        self.green = Self.clamped(green)
        self.blue = Self.clamped(blue)
    }

    public init?(hex: String) {
        let digits = hex.dropFirst()
        guard hex.first == "#", digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    public var hex: String {
        "#" + [red, green, blue].map { component in
            let digits = String(Int((component * 255).rounded()), radix: 16, uppercase: true)
            return digits.count == 1 ? "0" + digits : digits
        }.joined()
    }

    public var quantized: SRGBColor { SRGBColor(hex: hex) ?? self }

    public static let white = SRGBColor(red: 1, green: 1, blue: 1)
    public static let black = SRGBColor(red: 0, green: 0, blue: 0)

    private static func clamped(_ component: Double) -> Double {
        component.isNaN ? 0 : min(max(component, 0), 1)
    }
}
