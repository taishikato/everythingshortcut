import AppKit
import Badge
import CoreGraphics
import Desktop
import HintCore

/// The badges on screen. One borderless, transparent, non-activating panel per display with badges.
///
/// Declarative. `render` makes the screen match its argument and keeps no other state, so a repeated
/// or late render cannot stack overlays. Panels are keyed by display id, so two panels on one display
/// cannot exist. `render([])` removes every panel.
@MainActor
final class Overlay {
    private var panels: [DisplayID: OverlayPanel] = [:]

    func render(_ layout: [DisplayBadges], primaryDisplayHeight: Double, appearance: LabelAppearance) {
        let wanted = Set(layout.map(\.display.id))
        for (id, panel) in panels where !wanted.contains(id) {
            panel.orderOut(nil)
            panels[id] = nil
        }
        for entry in layout {
            let panel = panels[entry.display.id] ?? OverlayPanel()
            panels[entry.display.id] = panel
            panel.setFrame(entry.display.bounds.appKitRect(primaryDisplayHeight: primaryDisplayHeight).nsRect, display: false)
            panel.canvas.labelAppearance = appearance
            panel.canvas.badges = entry.badges
            panel.orderFrontRegardless()
        }
    }

    var panelFrames: [AppKitRect] { panels.values.map { AppKitRect($0.frame) } }
}

/// Never key, never main, never activates, ignores the mouse, follows every Space.
/// The screen-saver level is above menus, the menu bar, status items and the Dock.
final class OverlayPanel: NSPanel {
    let canvas = BadgeCanvas()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = canvas
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A one-line notice in the badge style, centered near the top of the display that holds the mouse,
/// just below the menu bar. It stays 2.5 s, fades out, and a new one replaces the current one.
/// The panel sits at the overlay's level, so the scan treats it like the badge panels: transparent, never planned.
@MainActor
final class Notice {
    private let panel = NoticePanel()
    private var hiding: Task<Void, Never>?

    func show(_ text: String, appearance: LabelAppearance) {
        hiding?.cancel()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        panel.pill.look = BadgeLook(appearance)
        panel.pill.message = text
        let size = panel.pill.intrinsicContentSize
        let top = screen.visibleFrame.maxY - 8
        panel.setFrame(NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height), display: true)
        // A zero-length group replaces a fade still running from the notice this one replaces.
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }, completionHandler: nil)
        panel.orderFrontRegardless()
        hiding = Task { [panel] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }
}

final class NoticePanel: NSPanel {
    let pill = NoticePill()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = pill
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class NoticePill: NSView {
    private static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let padding = NSSize(width: 14, height: 6)
    private var text = NSAttributedString()

    var look = BadgeLook(.standard)

    var message = "" {
        didSet {
            text = NSAttributedString(string: message, attributes: [.font: Self.font, .foregroundColor: look.text])
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    private var shadowRoom: CGFloat { max(4, (look.shadow?.blur ?? 0) + 2) }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        let size = text.size()
        return NSSize(
            width: ceil(size.width) + 2 * (Self.padding.width + shadowRoom),
            height: ceil(size.height) + 2 * (Self.padding.height + shadowRoom)
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = bounds.insetBy(dx: shadowRoom, dy: shadowRoom)
        look.drawBodies([(rect: rect, outline: look.outline(of: rect, cornerRadius: rect.height / 2))], in: context)
        text.draw(at: NSPoint(x: rect.minX + Self.padding.width, y: rect.minY + Self.padding.height))
    }
}

/// Draws every badge of one display in one `draw(_:)`, with no view per badge.
/// Flipped, so `Badge.origin` (display-local, y down) is the drawing coordinate with no conversion.
///
/// The shadow and the border each cost one path operation for all badges together. Only the gradient
/// and the text are per badge. Text layout is cached per label and typed count, so a keystroke
/// redraws without laying out text again.
final class BadgeCanvas: NSView {
    var badges: [Badge] = [] {
        didSet { needsDisplay = true }
    }

    var labelAppearance = LabelAppearance.standard {
        didSet {
            guard labelAppearance != oldValue else { return }
            look = BadgeLook(labelAppearance)
            labels = [:]
            needsDisplay = true
        }
    }

    private var look = BadgeLook(.standard)

    private var labels: [LabelKey: (text: NSAttributedString, size: NSSize)] = [:]

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard !badges.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        let placed = badges.map { badge in
            let (text, size) = label(for: badge)
            let badgeSize = look.badgeSize(text: size)
            // Clamped inside the display, so badges at its right or bottom edge stay readable.
            let x = min(max(badge.origin.x, bounds.minX), bounds.maxX - badgeSize.width)
            let y = min(max(badge.origin.y, bounds.minY), bounds.maxY - badgeSize.height)
            let rect = NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: badgeSize)
            return (rect: rect, outline: look.outline(of: rect), text: text, textOrigin: look.textOrigin(in: rect, textSize: size))
        }

        look.drawBodies(placed.map { (rect: $0.rect, outline: $0.outline) }, in: context)

        for badge in placed {
            badge.text.draw(at: badge.textOrigin)
        }
    }

    private func label(for badge: Badge) -> (text: NSAttributedString, size: NSSize) {
        let key = LabelKey(text: badge.text, typedCount: badge.typedCount)
        if let cached = labels[key] { return cached }
        let text = look.label(badge.text, typedCount: badge.typedCount)
        let entry = (text: text, size: text.size())
        labels[key] = entry
        return entry
    }
}

private struct LabelKey: Hashable {
    let text: String
    let typedCount: Int
}
