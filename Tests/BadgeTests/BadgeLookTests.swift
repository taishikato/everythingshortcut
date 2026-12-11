import AppKit
import HintCore
import Testing
@testable import Badge

@MainActor
struct BadgeLookTests {
    private func look(_ change: (inout LabelAppearance) -> Void) -> BadgeLook {
        var appearance = LabelAppearance.standard
        change(&appearance)
        return BadgeLook(appearance)
    }

    private func centerAlpha(_ change: (inout LabelAppearance) -> Void) throws -> Double {
        let look = look(change)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 160,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let rect = NSRect(x: 0, y: 0, width: 40, height: 20)
        look.drawBodies([(rect: rect, outline: look.outline(of: rect))], in: context)
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return Double(pixels[10 * 160 + 20 * 4 + 3]) / 255
    }

    @Test func theStandardAppearanceDrawsTheOriginalBadge() {
        let look = BadgeLook(.standard)
        #expect(look.font.fontName == NSFont.boldSystemFont(ofSize: 11).fontName && look.font.pointSize == 11)
        #expect(look.padding == NSSize(width: 3, height: 1))
        #expect(SRGBColor(look.fill) == BadgePalette.vimium.fillBottom)
        #expect(SRGBColor(look.text) == BadgePalette.vimium.text && SRGBColor(look.typedText) == BadgePalette.vimium.typedText)
        #expect(look.gradient != nil && look.backgroundOpacity == 1)
        #expect(look.border.map { SRGBColor($0.color) } == BadgePalette.vimium.border && look.border?.width == 1)
        #expect(look.shadow?.blur == 3 && look.shadow?.color.alphaComponent == 0.3)
        let text = NSSize(width: 17.3, height: 13.2)
        let rect = NSRect(origin: .zero, size: look.badgeSize(text: text))
        #expect(rect.size == NSSize(width: 24, height: 16))
        #expect(look.outline(of: rect) == CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 3, cornerHeight: 3, transform: nil))
        #expect(look.textOrigin(in: rect, textSize: text) == NSPoint(x: 3, y: 1))
    }

    @Test func theGradientAmountBlendsFromFlatToFull() {
        let flat = look { $0.gradient = 0 }
        #expect(flat.gradient == nil)
        #expect(SRGBColor(flat.fill) == BadgePalette.vimium.fill, "a flat badge is the color the user picked")
        let half = look { $0.gradient = 0.5 }
        let vimium = BadgePalette.vimium
        let expected = (vimium.fill.green + vimium.fillBottom.green) / 2
        #expect(abs((SRGBColor(half.fill)?.green ?? 0) - expected) < 0.001)
    }

    @Test func zeroTurnsALayerOff() {
        #expect(look { $0.borderWidth = 0 }.border == nil)
        #expect(look { $0.shadowBlur = 0 }.shadow == nil)
        #expect(look { $0.shadowOpacity = 0 }.shadow == nil)
        let borderless = look { $0.borderWidth = 0 }
        let rect = NSRect(x: 0, y: 0, width: 30, height: 16)
        #expect(borderless.outline(of: rect).boundingBox == rect, "with no border the fill reaches the badge's edge")
    }

    @Test func customTextAndBorderColorsWin() {
        let white = SRGBColor.white
        let black = SRGBColor.black
        let custom = look {
            $0.textColor = white
            $0.borderColor = black
        }
        #expect(SRGBColor(custom.text) == white)
        #expect(custom.border.map { SRGBColor($0.color) } == black)
        let typed = SRGBColor(custom.typedText)
        #expect(typed != white && typed != BadgePalette.vimium.fill, "typed letters dim toward the background")
    }

    @Test func everyShapeStaysInsideItsBadge() {
        for radius in [0.0, 3, 8, 20] {
            for size in [8.0, 11, 20, 32] {
                for border in [0.0, 1, 4] {
                    for padding in [0.0, 16] {
                        let look = look {
                            $0.cornerRadius = radius
                            $0.fontSize = size
                            $0.borderWidth = border
                            $0.horizontalPadding = padding
                            $0.verticalPadding = padding / 2
                        }
                        for string in ["J", "AS", "WWW"] {
                            let text = look.label(string, typedCount: 0).size()
                            let rect = NSRect(origin: .zero, size: look.badgeSize(text: text))
                            #expect(look.outline(of: rect).boundingBox == rect.insetBy(dx: border / 2, dy: border / 2))
                            let origin = look.textOrigin(in: rect, textSize: text)
                            #expect(origin.x >= rect.minX && origin.x + ceil(text.width) <= rect.maxX, "\(radius) \(size) \(border) \(padding) \(string)")
                            if radius * 2 >= rect.height {
                                #expect(rect.width >= rect.height, "a fully rounded one-letter badge is a circle, not a squeezed pill")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func letterSpacingWidensOnlyTheGapsBetweenLetters() {
        let tight = look { $0.letterSpacing = 0 }
        let loose = look { $0.letterSpacing = 4 }
        let gained = loose.label("ASD", typedCount: 0).size().width - tight.label("ASD", typedCount: 0).size().width
        #expect(abs(gained - 8) < 0.01, "two gaps, no trailing space after the last letter")
        #expect(loose.label("J", typedCount: 0).size() == tight.label("J", typedCount: 0).size())
    }

    @Test func eachFontIsItsOwnFace() {
        let fonts = LabelFont.allCases.map { choice in look { $0.font = choice }.font }
        #expect(Set(fonts.map(\.fontName)).count == LabelFont.allCases.count, "no choice falls back to another face")
        for (choice, font) in zip(LabelFont.allCases, fonts) {
            #expect(font.isFixedPitch == choice.isMonospaced, "\(choice)")
        }
        #expect(look { $0.font = .menlo }.font.fontName == "Menlo-Bold")
        #expect(look {
            $0.font = .menlo
            $0.fontWeight = .regular
        }.font.fontName == "Menlo-Regular")
        #expect(look {
            $0.font = .ptMono
            $0.fontWeight = .light
        }.font.fontName == "PTMono-Regular")
        let systemWeights = LabelFontWeight.allCases.map { weight in look { $0.fontWeight = weight }.font }
        #expect(Set(systemWeights.map(\.fontName)).count == LabelFontWeight.allCases.count, "every weight is its own system face")
        #expect(look { $0.fontSize = 23.5 }.font.pointSize == 23.5)
    }

    @Test func aTranslucentBackgroundIsDrawnOnce() throws {
        let plain: (inout LabelAppearance) -> Void = {
            $0.borderWidth = 0
            $0.shadowBlur = 0
        }
        let half = try centerAlpha {
            plain(&$0)
            $0.backgroundOpacity = 0.5
        }
        #expect(abs(half - 0.5) < 0.02, "the gradient over its base fill must not stack past the chosen opacity")
        #expect(try centerAlpha { plain(&$0) } == 1)
        #expect(try centerAlpha {
            plain(&$0)
            $0.backgroundOpacity = 0
        } == 0)
    }

    @Test func everyPresetIsReadable() {
        for color in LabelColor.presets {
            let palette = BadgePalette(color)
            #expect(palette.fill.contrast(with: palette.text) >= 4.5, "\(color.title)")
            #expect(palette.fillTop.contrast(with: palette.text) >= 4.4, "\(color.title)")
            #expect(palette.typedText != palette.text, "\(color.title)")
        }
    }

    @Test func aCustomColorGetsTheTextThatReadsBest() {
        let steps = stride(from: 0.0, through: 1.0, by: 0.125)
        for red in steps {
            for green in steps {
                for blue in steps {
                    let base = SRGBColor(red: red, green: green, blue: blue)
                    let palette = BadgePalette(base: base)
                    let darkText = base.mixed(with: .black, by: 0.82)
                    let best = max(base.contrast(with: darkText), base.contrast(with: .white))
                    #expect(base.contrast(with: palette.text) == best, "\(base.hex)")
                    #expect(best >= 4, "\(base.hex)")
                }
            }
        }
        #expect(BadgePalette(base: .white).text != .white)
        #expect(BadgePalette(base: .black).text == .white)
    }

    @Test func colorsBridgeThroughNSColor() {
        let color = SRGBColor(red: 0.2, green: 0.4, blue: 0.6)
        #expect(SRGBColor(NSColor(color)) == color)
        #expect(SRGBColor(NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1))?.red == 1, "a wide-gamut pick clamps into sRGB")
    }
}
