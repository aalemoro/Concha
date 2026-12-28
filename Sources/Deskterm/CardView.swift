//
//  CardView.swift
//  Deskterm
//
//  The look shared by the desktop widget and the edge drawer: blurred
//  wallpaper, a black-to-violet gradient, a faint glow in the top corner and
//  a hairline border that lights up when the card has the keyboard.
//

import AppKit

class CardView: NSView {

    let cornerRadius: CGFloat

    private let blur = NSVisualEffectView()
    private let tint = GradientView()
    private let sheen = GradientView()
    private let border: BorderView

    init(frame frameRect: NSRect, cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        border = BorderView(cornerRadius: cornerRadius)
        super.init(frame: frameRect)

        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        // The blur is composited by the window server, which ignores layer
        // masks: it needs its own rounded mask.
        blur.maskImage = Self.roundedMask(radius: cornerRadius)

        // Lighter at the top, like light falling on glass.
        tint.gradient.colors = [
            Theme.cardTop.withAlphaComponent(Theme.cardOpacity).cgColor,
            Theme.cardBottom.withAlphaComponent(Theme.cardOpacity + 0.06).cgColor
        ]
        tint.gradient.startPoint = CGPoint(x: 0.5, y: 1)
        tint.gradient.endPoint = CGPoint(x: 0.5, y: 0)

        sheen.gradient.type = .radial
        sheen.gradient.colors = [
            Theme.accent.withAlphaComponent(0.13).cgColor,
            Theme.accent.withAlphaComponent(0).cgColor
        ]
        sheen.gradient.startPoint = CGPoint(x: 0, y: 1)
        sheen.gradient.endPoint = CGPoint(x: 0.8, y: 0.2)

        for view in [blur, tint, sheen, border] as [NSView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        setFocused(false)
    }

    required init?(coder: NSCoder) {
        fatalError("CardView is created in code")
    }

    /// Adds a view above the background and below the border.
    func addContent(_ view: NSView) {
        addSubview(view, positioned: .below, relativeTo: border)
    }

    /// Shows whether keystrokes currently go to this card.
    func setFocused(_ focused: Bool) {
        border.setLit(focused)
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

/// A view that is just a gradient; never takes a click.
final class GradientView: NSView {

    var gradient: CAGradientLayer { layer as! CAGradientLayer }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("GradientView is created in code")
    }

    override func makeBackingLayer() -> CALayer { CAGradientLayer() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A hairline drawn above everything else; never takes a click.
private final class BorderView: NSView {

    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.shadowOffset = .zero
        layer?.shadowRadius = 7
        layer?.shadowColor = Theme.accent.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("BorderView is created in code")
    }

    /// Lit: a violet line with a soft glow. Unlit: a quiet rim of light.
    func setLit(_ lit: Bool) {
        let colour = lit
            ? Theme.accent.withAlphaComponent(0.60).cgColor
            : NSColor.white.withAlphaComponent(0.10).cgColor
        let glow: Float = lit ? 0.55 : 0
        // The light comes up and goes down; it does not switch.
        if let layer, layer.borderColor != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            for (key, from, to) in [
                ("borderColor", layer.presentation()?.borderColor as Any, colour as Any),
                ("shadowOpacity", layer.presentation()?.shadowOpacity as Any, glow as Any)
            ] {
                let fade = CABasicAnimation(keyPath: key)
                fade.fromValue = from
                fade.toValue = to
                fade.duration = lit ? 0.18 : 0.30
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(fade, forKey: key)
            }
        }
        layer?.borderColor = colour
        layer?.shadowOpacity = glow
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
