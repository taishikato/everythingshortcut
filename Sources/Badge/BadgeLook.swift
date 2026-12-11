import AppKit
import HintCore

@MainActor
public struct BadgeLook {
    public let font: NSFont
    public let padding: NSSize
    public let cornerRadius: CGFloat
    public let fill: NSColor
    public let gradient: CGGradient?
    public let backgroundOpacity: CGFloat
    public let border: (color: NSColor, width: CGFloat)?
    public let shadow: (color: NSColor, blur: CGFloat)?
    public let text: NSColor
    public let typedText: NSColor
    private let letterSpacing: CGFloat

    public init(_ appearance: LabelAppearance) {
        let appearance = appearance.clamped
        let palette = BadgePalette(appearance.color)
        let fillTop = palette.fill.mixed(with: palette.fillTop, by: appearance.gradient)
        let fillBottom = palette.fill.mixed(with: palette.fillBottom, by: appearance.gradient)
        font = Self.font(appearance.font, weight: appearance.fontWeight, pointSize: appearance.fontSize)
        padding = NSSize(width: appearance.horizontalPadding, height: appearance.verticalPadding)
        cornerRadius = appearance.cornerRadius
        letterSpacing = appearance.letterSpacing
        backgroundOpacity = appearance.backgroundOpacity
        fill = NSColor(appearance.gradient > 0 ? fillBottom : palette.fill)
        gradient = appearance.gradient > 0
            ? CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [NSColor(fillTop).cgColor, NSColor(fillBottom).cgColor] as CFArray, locations: [0, 1])
            : nil
        border = appearance.borderWidth > 0 ? (NSColor(appearance.borderColor ?? palette.border), CGFloat(appearance.borderWidth)) : nil
        shadow = appearance.shadowBlur > 0 && appearance.shadowOpacity > 0
            ? (NSColor(white: 0, alpha: appearance.shadowOpacity), CGFloat(appearance.shadowBlur))
            : nil
        text = NSColor(appearance.textColor ?? palette.text)
        typedText = NSColor(appearance.textColor.map { $0.mixed(with: palette.fill, by: 0.55) } ?? palette.typedText)
    }

    public func label(_ string: String, typedCount: Int) -> NSAttributedString {
        let label = NSMutableAttributedString(string: string, attributes: [.font: font, .foregroundColor: text])
        let length = (string as NSString).length
        label.addAttribute(.foregroundColor, value: typedText, range: NSRange(location: 0, length: min(max(typedCount, 0), length)))
        if letterSpacing != 0, length > 1 {
            label.addAttribute(.kern, value: letterSpacing, range: NSRange(location: 0, length: length - 1))
        }
        return label
    }

    public func badgeSize(text size: NSSize) -> NSSize {
        let height = ceil(size.height) + 2 * padding.height
        let width = ceil(size.width) + 2 * padding.width
        return NSSize(width: cornerRadius * 2 >= height ? max(width, height) : width, height: height)
    }

    public func badgeSize(for string: String) -> NSSize {
        badgeSize(text: label(string, typedCount: 0).size())
    }

    public func outline(of rect: NSRect, cornerRadius radius: CGFloat? = nil) -> CGPath {
        let inset = (border?.width ?? 0) / 2
        let shape = rect.insetBy(dx: inset, dy: inset)
        guard shape.width > 0, shape.height > 0 else { return CGPath(rect: rect, transform: nil) }
        let corner = max(0, min(radius ?? cornerRadius, shape.width / 2, shape.height / 2))
        return CGPath(roundedRect: shape, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }

    public func textOrigin(in rect: NSRect, textSize: NSSize) -> NSPoint {
        NSPoint(x: rect.minX + (rect.width - ceil(textSize.width)) / 2, y: rect.minY + padding.height)
    }

    public func drawBodies(_ bodies: [(rect: NSRect, outline: CGPath)], in context: CGContext) {
        guard !bodies.isEmpty else { return }
        let outlines = CGMutablePath()
        for body in bodies {
            outlines.addPath(body.outline)
        }

        if backgroundOpacity > 0 {
            context.saveGState()
            let translucent = backgroundOpacity < 1
            if translucent {
                let reach = (shadow?.blur ?? 0) + 2
                let area = bodies.reduce(NSRect.null) { $0.union($1.rect) }.insetBy(dx: -reach, dy: -reach)
                context.setAlpha(backgroundOpacity)
                context.beginTransparencyLayer(in: area, auxiliaryInfo: nil)
            }
            context.saveGState()
            // Shadow offsets are in device space, which is y up even in a flipped view.
            if let shadow {
                context.setShadow(offset: CGSize(width: 0, height: -1), blur: shadow.blur, color: shadow.color.cgColor)
            }
            context.addPath(outlines)
            context.setFillColor(fill.cgColor)
            context.fillPath()
            context.restoreGState()
            if let gradient {
                for body in bodies {
                    context.saveGState()
                    context.addPath(body.outline)
                    context.clip()
                    context.drawLinearGradient(gradient, start: CGPoint(x: body.rect.minX, y: body.rect.minY), end: CGPoint(x: body.rect.minX, y: body.rect.maxY), options: [])
                    context.restoreGState()
                }
            }
            if translucent {
                context.endTransparencyLayer()
            }
            context.restoreGState()
        }

        if let border {
            context.addPath(outlines)
            context.setStrokeColor(border.color.cgColor)
            context.setLineWidth(border.width)
            context.strokePath()
        }
    }

    private static func font(_ choice: LabelFont, weight: LabelFontWeight, pointSize: Double) -> NSFont {
        let size = CGFloat(pointSize)
        let system = NSFont.systemFont(ofSize: size, weight: weight.nsWeight)
        let heavy = weight.rawValue >= LabelFontWeight.semibold.rawValue
        switch choice {
        case .system: return system
        case .rounded: return system.withDesign(.rounded)
        case .serif: return system.withDesign(.serif)
        case .sfMono: return .monospacedSystemFont(ofSize: size, weight: weight.nsWeight)
        case .menlo: return NSFont(name: heavy ? "Menlo-Bold" : "Menlo-Regular", size: size) ?? system
        case .ptMono: return NSFont(name: heavy ? "PTMono-Bold" : "PTMono-Regular", size: size) ?? system
        }
    }
}

public struct BadgePalette: Hashable, Sendable {
    public let fill: SRGBColor
    public let fillTop: SRGBColor
    public let fillBottom: SRGBColor
    public let border: SRGBColor
    public let text: SRGBColor
    public let typedText: SRGBColor

    public static let vimium = BadgePalette(
        fill: SRGBColor(red: 1.0, green: 0.87, blue: 0.39),
        fillTop: SRGBColor(red: 1.0, green: 0.97, blue: 0.52),
        fillBottom: SRGBColor(red: 1.0, green: 0.77, blue: 0.26),
        border: SRGBColor(red: 0.76, green: 0.54, blue: 0.13),
        text: SRGBColor(red: 0.19, green: 0.15, blue: 0.02),
        typedText: SRGBColor(red: 0.83, green: 0.67, blue: 0.23)
    )

    public init(_ color: LabelColor) {
        switch color {
        case .yellow: self = .vimium
        case .red: self.init(base: SRGBColor(red: 0.96, green: 0.33, blue: 0.30))
        case .orange: self.init(base: SRGBColor(red: 1.0, green: 0.62, blue: 0.18))
        case .green: self.init(base: SRGBColor(red: 0.36, green: 0.80, blue: 0.42))
        case .blue: self.init(base: SRGBColor(red: 0.0, green: 0.40, blue: 0.90))
        case .purple: self.init(base: SRGBColor(red: 0.52, green: 0.28, blue: 0.82))
        case .pink: self.init(base: SRGBColor(red: 1.0, green: 0.50, blue: 0.72))
        case .graphite: self.init(base: SRGBColor(red: 0.33, green: 0.34, blue: 0.37))
        case .custom(let base): self.init(base: base)
        }
    }

    public init(base: SRGBColor) {
        let darkText = base.mixed(with: .black, by: 0.82)
        let lightText = SRGBColor.white
        let usesLightText = base.contrast(with: lightText) > base.contrast(with: darkText)
        fill = base
        fillTop = base.mixed(with: .white, by: usesLightText ? 0.1 : 0.25)
        fillBottom = base.mixed(with: .black, by: usesLightText ? 0.12 : 0.08)
        border = base.mixed(with: .black, by: 0.3)
        text = usesLightText ? lightText : darkText
        typedText = usesLightText ? base.mixed(with: .white, by: 0.45) : base.mixed(with: .black, by: 0.2)
    }

    private init(fill: SRGBColor, fillTop: SRGBColor, fillBottom: SRGBColor, border: SRGBColor, text: SRGBColor, typedText: SRGBColor) {
        self.fill = fill
        self.fillTop = fillTop
        self.fillBottom = fillBottom
        self.border = border
        self.text = text
        self.typedText = typedText
    }
}

extension SRGBColor {
    public init?(_ color: NSColor) {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(srgb.redComponent), green: Double(srgb.greenComponent), blue: Double(srgb.blueComponent))
    }

    func mixed(with other: SRGBColor, by amount: Double) -> SRGBColor {
        if amount <= 0 { return self }
        if amount >= 1 { return other }
        return SRGBColor(
            red: red + (other.red - red) * amount,
            green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount
        )
    }

    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func contrast(with other: SRGBColor) -> Double {
        let (a, b) = (luminance + 0.05, other.luminance + 0.05)
        return max(a, b) / min(a, b)
    }
}

extension LabelFontWeight {
    var nsWeight: NSFont.Weight {
        switch self {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        }
    }
}

extension NSColor {
    public convenience init(_ color: SRGBColor) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }
}

private extension NSFont {
    func withDesign(_ design: NSFontDescriptor.SystemDesign) -> NSFont {
        fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: pointSize) } ?? self
    }
}
