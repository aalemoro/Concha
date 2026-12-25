//
//  WidgetView.swift
//  Concha
//
//  The widget card: blurred wallpaper, a dark tint, the terminal, the idle
//  rain on top and a hairline border that lights up when the widget has
//  the keyboard.
//

import AppKit

final class WidgetView: NSView {

    let terminal = ShellTerminalView(frame: .zero)
    let rain = RainView(frame: .zero)

    private let blur = NSVisualEffectView()
    private let tint = NSView()
    private let border = BorderView()

    /// Space between the card's edge and the text.
    private let padding = NSSize(width: 10, height: 10)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Theme.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        // The blur is composited by the window server, which ignores layer
        // masks: it needs its own rounded mask.
        blur.maskImage = Self.roundedMask(radius: Theme.cornerRadius)

        tint.wantsLayer = true
        tint.layer?.backgroundColor = Theme.card.withAlphaComponent(Theme.cardOpacity).cgColor

        for view in [blur, tint, rain, border] as [NSView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
        }
        terminal.frame = bounds.insetBy(dx: padding.width, dy: padding.height)
        terminal.autoresizingMask = [.width, .height]

        addSubview(blur)
        addSubview(tint)
        addSubview(terminal)
        addSubview(rain)
        addSubview(border)

        setFocused(false)
    }

    required init?(coder: NSCoder) {
        fatalError("WidgetView is created in code")
    }

    /// Shows whether keystrokes currently go to the widget.
    func setFocused(_ focused: Bool) {
        border.layer?.borderColor = focused
            ? Theme.accent.withAlphaComponent(0.55).cgColor
            : NSColor.white.withAlphaComponent(0.10).cgColor
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// A hairline drawn above everything else; never takes a click.
private final class BorderView: NSView {

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Theme.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
    }

    required init?(coder: NSCoder) {
        fatalError("BorderView is created in code")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
