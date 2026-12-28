//
//  DrawerView.swift
//  Deskterm
//
//  The edge drawer's look: a tab of the screen edge. A lit seam lies along
//  the edge; the tab grows out of it, black with a breath of violet, with a
//  slim header (where you are, what is running, a pin, a way back) above
//  the terminal.
//
//  The terminal and the header never change size or get redrawn while the
//  tab grows and shrinks: they sit where they will be at rest, and the
//  tab's outline is a mask that uncovers them.
//

import AppKit
import DesktermKit

final class DrawerView: NSView {

    static let headerHeight: CGFloat = 36

    let terminal = ShellTerminalView(frame: .zero, fontSize: Settings.shared.drawerFontSize)

    /// The pin in the header was clicked.
    var onTogglePin: (() -> Void)?
    /// The arrow in the header was clicked: send the drawer back.
    var onClose: (() -> Void)?

    /// The shadow the tab casts on what is behind it.
    private let shade = TabShadowView()
    /// Everything the tab's outline cuts: the colours and the content.
    private let clip = NSView()
    private let tint = GradientView()
    /// Light from the seam, fading into the tab.
    private let glow = GradientView()
    /// The header and the terminal, at the size of the drawer at rest.
    private let content = NSView()
    private let overlay = TabOverlayView()
    private let outline = CAShapeLayer()

    private let header = NSView()
    private let mark = PromptMarkView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let badge = BadgeView()
    private let pinButton = HeaderButton()
    private let closeButton = HeaderButton()
    private let separator = NSView()

    /// Space between the tab's outline and the text.
    private let padding = NSSize(width: 14, height: 12)

    private var edge = ScreenEdge.right
    /// Where the drawer rests, in this view's coordinates.
    private var body = NSRect.zero
    private var focused = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        shade.frame = bounds
        shade.autoresizingMask = [.width, .height]
        addSubview(shade)

        clip.wantsLayer = true
        clip.frame = bounds
        clip.autoresizingMask = [.width, .height]
        outline.fillColor = NSColor.black.cgColor
        clip.layer?.mask = outline
        addSubview(clip)

        // Lighter at the top, like light falling on glass. Nearly opaque:
        // a terminal is read, and a desktop showing through gets in the way.
        tint.gradient.colors = [
            Theme.cardTop.withAlphaComponent(0.97).cgColor,
            Theme.cardBottom.withAlphaComponent(0.985).cgColor
        ]
        tint.gradient.startPoint = CGPoint(x: 0.5, y: 1)
        tint.gradient.endPoint = CGPoint(x: 0.5, y: 0)

        glow.gradient.colors = [
            Theme.accent.withAlphaComponent(0.20).cgColor,
            Theme.accent.withAlphaComponent(0.05).cgColor,
            Theme.accent.withAlphaComponent(0).cgColor
        ]
        glow.gradient.locations = [0, 0.22, 0.6]

        for view in [tint, glow] as [NSView] {
            view.frame = clip.bounds
            view.autoresizingMask = [.width, .height]
            clip.addSubview(view)
        }
        content.wantsLayer = true
        clip.addSubview(content)

        overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)

        header.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(header)
        terminal.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(terminal)

        titleLabel.lineBreakMode = .byTruncatingHead
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.07).cgColor

        pinButton.target = self
        pinButton.action = #selector(pinClicked)
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.toolTip = L("Send it back", "Fallo rientrare")

        for view in [mark, titleLabel, badge, pinButton, closeButton, separator] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(view)
        }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor),
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            mark.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 15),
            mark.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            mark.widthAnchor.constraint(equalToConstant: 20),
            mark.heightAnchor.constraint(equalToConstant: 14),

            titleLabel.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 9),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            badge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 9),
            badge.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            badge.trailingAnchor.constraint(lessThanOrEqualTo: pinButton.leadingAnchor, constant: -10),

            closeButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -9),
            closeButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 26),
            closeButton.heightAnchor.constraint(equalToConstant: 24),

            pinButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            pinButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            pinButton.widthAnchor.constraint(equalToConstant: 26),
            pinButton.heightAnchor.constraint(equalToConstant: 24),

            separator.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),

            terminal.topAnchor.constraint(equalTo: header.bottomAnchor, constant: padding.height - 2),
            terminal.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: padding.width),
            terminal.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -padding.width),
            terminal.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -padding.height)
        ])

        setPinned(false)
        setLocation(directory: nil, program: nil, isShell: true)
        setFocused(false)
    }

    required init?(coder: NSCoder) {
        fatalError("DrawerView is created in code")
    }

    // MARK: - Shape

    /// Tells the view which edge it grows from and where, in its own
    /// coordinates, the drawer rests. The terminal takes that size now.
    func configure(edge: ScreenEdge, body: NSRect) {
        self.edge = edge
        self.body = body
        content.frame = body

        // The light comes from the seam.
        let from: CGPoint
        let to: CGPoint
        switch edge {
        case .left: (from, to) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
        case .right: (from, to) = (CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5))
        case .top: (from, to) = (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0))
        case .bottom: (from, to) = (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))
        }
        glow.gradient.startPoint = from
        glow.gradient.endPoint = to

        let symbol: String
        switch edge {
        case .left: symbol = "chevron.left"
        case .right: symbol = "chevron.right"
        case .top: symbol = "chevron.up"
        case .bottom: symbol = "chevron.down"
        }
        closeButton.setSymbols(off: symbol, on: symbol)
    }

    /// Draws one moment of the drawer: its outline, how much of its content
    /// shows and how lit the seam is. `drift` is how far the content still
    /// is from its resting place, towards the edge (a little the other way
    /// while the tab lands long).
    func render(_ shape: TabShape, contentOpacity: CGFloat, drift: CGFloat, seam: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = shape.path()
        outline.path = path
        shade.render(path, depth: shape.depth)
        overlay.render(shape, path: path, seam: seam, focused: focused)
        CATransaction.commit()

        content.alphaValue = contentOpacity
        var origin = body.origin
        switch edge {
        case .left: origin.x -= drift
        case .right: origin.x += drift
        case .top: origin.y += drift
        case .bottom: origin.y -= drift
        }
        if content.frame.origin != origin {
            content.setFrameOrigin(origin)
        }
    }

    /// Shows whether keystrokes currently go to the drawer.
    func setFocused(_ focused: Bool) {
        self.focused = focused
        overlay.setFocused(focused)
    }

    // MARK: - Header

    @objc private func pinClicked() {
        onTogglePin?()
    }

    @objc private func closeClicked() {
        onClose?()
    }

    func setPinned(_ pinned: Bool) {
        pinButton.setOn(pinned)
        pinButton.toolTip = pinned
            ? L("Let it go back", "Lascialo rientrare")
            : L("Keep open", "Tieni aperto")
    }

    /// The header's text: the shell's folder and the program in front.
    func setLocation(directory: String?, program: String?, isShell: Bool) {
        titleLabel.attributedStringValue = Self.breadcrumb(directory.map(Self.displayPath) ?? "Deskterm", size: 12)
        badge.set(text: program, highlighted: !isShell)
    }

    /// A path with the folder you are in bright and the way to it dim.
    static func breadcrumb(_ path: String, size: CGFloat) -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: size, weight: .medium)
        let dim: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: Theme.foreground.withAlphaComponent(0.42)
        ]
        let bright: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: Theme.foreground.withAlphaComponent(0.94)
        ]
        guard let slash = path.lastIndex(of: "/"), path.index(after: slash) < path.endIndex else {
            return NSAttributedString(string: path, attributes: bright)
        }
        let text = NSMutableAttributedString(string: String(path[...slash]), attributes: dim)
        text.append(NSAttributedString(string: String(path[path.index(after: slash)...]), attributes: bright))
        return text
    }

    /// The shell's home folder, as the system spells it once every symbolic
    /// link is resolved: the form in which it reports the working directory.
    private static let home: String = {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        guard let resolved = realpath(home, nil) else { return home }
        defer { free(resolved) }
        return String(cString: resolved)
    }()

    /// A path the way a prompt would show it: `~` for the home folder.
    static func displayPath(_ path: String) -> String {
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    /// The header's own text, for the self-test.
    var headerText: String {
        [titleLabel.stringValue, badge.text].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Shadow, outline and seam

/// The tab's shadow. The window has none of its own: the system's follows
/// a shape that changes with every frame only roughly, in steps.
private final class TabShadowView: NSView {

    private let shadowLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // The fill itself is hidden by the tab drawn on top of it.
        shadowLayer.fillColor = NSColor.black.withAlphaComponent(0.9).cgColor
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowRadius = 18
        shadowLayer.shadowOffset = CGSize(width: 0, height: -6)
        layer?.addSublayer(shadowLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("TabShadowView is created in code")
    }

    func render(_ path: CGPath, depth: CGFloat) {
        shadowLayer.path = path
        shadowLayer.shadowPath = path
        // A shallow tab casts next to nothing.
        shadowLayer.shadowOpacity = Float(0.5 * min(1, depth / 120))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The hairline round the tab and the lit seam on the edge, drawn above
/// everything else; never takes a click.
private final class TabOverlayView: NSView {

    private let rim = CAShapeLayer()
    private let seam = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        rim.fillColor = nil
        rim.lineWidth = 1
        rim.shadowOffset = .zero
        rim.shadowRadius = 7
        rim.shadowColor = Theme.accent.cgColor

        seam.fillColor = Theme.accent.cgColor
        seam.shadowOffset = .zero
        seam.shadowRadius = 9
        seam.shadowOpacity = 1
        seam.shadowColor = Theme.accent.cgColor

        layer?.addSublayer(rim)
        layer?.addSublayer(seam)
    }

    required init?(coder: NSCoder) {
        fatalError("TabOverlayView is created in code")
    }

    func render(_ shape: TabShape, path: CGPath, seam amount: CGFloat, focused: Bool) {
        rim.path = path
        // The hairline arrives with the shape, not before it.
        rim.opacity = Float(min(1, shape.depth / 28))

        // Before the tab opens the seam is all there is: short, and
        // growing as the pointer rests. Once out it runs the tab's length.
        let length = shape.upper - shape.lower
        let inset = shape.depth < 1 ? length * (1 - 0.3 - 0.7 * amount) / 2 : min(12, length / 4)
        let strip = shape.seam(thickness: 3, inset: inset)
        seam.path = CGPath(roundedRect: strip, cornerWidth: min(1.5, strip.width / 2), cornerHeight: min(1.5, strip.height / 2), transform: nil)
        seam.opacity = Float(amount) * (focused || shape.depth < 1 ? 1 : 0.45)
    }

    /// Lit: a violet line with a soft glow. Unlit: a quiet rim of light.
    func setFocused(_ focused: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rim.strokeColor = focused
            ? Theme.accent.withAlphaComponent(0.55).cgColor
            : NSColor.white.withAlphaComponent(0.11).cgColor
        rim.shadowOpacity = focused ? 0.5 : 0
        seam.opacity = focused ? 1 : 0.45
        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Header pieces

/// The app's mark: a prompt chevron and the cursor waiting next to it.
/// Drawn for a box of 20 by 14 points and scaled to the box it is given.
final class PromptMarkView: NSView {

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = bounds.height / 14
        context.scaleBy(x: scale, y: scale)

        context.setStrokeColor(Theme.accent.cgColor)
        context.setLineWidth(2.2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.move(to: CGPoint(x: 2, y: 11.5))
        context.addLine(to: CGPoint(x: 7.5, y: 7))
        context.addLine(to: CGPoint(x: 2, y: 2.5))
        context.strokePath()

        context.setFillColor(Theme.accentBright.cgColor)
        context.addPath(CGPath(
            roundedRect: CGRect(x: 11, y: 1.4, width: 7.5, height: 2.4),
            cornerWidth: 1.2, cornerHeight: 1.2, transform: nil
        ))
        context.fillPath()
    }
}

/// A small rounded label: the name of the program in the foreground.
final class BadgeView: NSView {

    private let label = NSTextField(labelWithString: "")

    private(set) var text = ""

    init(fontSize: CGFloat = 10) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.cornerCurve = .continuous

        label.font = .monospacedSystemFont(ofSize: fontSize, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        ])
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) {
        fatalError("BadgeView is created in code")
    }

    /// `highlighted` when something other than the shell itself is running.
    func set(text: String?, highlighted: Bool) {
        self.text = text ?? ""
        isHidden = self.text.isEmpty
        label.stringValue = self.text
        label.textColor = highlighted ? Theme.accent : Theme.foreground.withAlphaComponent(0.50)
        layer?.backgroundColor = (highlighted ? Theme.accent.withAlphaComponent(0.16) : NSColor.white.withAlphaComponent(0.07)).cgColor
    }
}

/// The pin and the way back: a borderless symbol button that brightens
/// under the pointer.
private final class HeaderButton: NSButton {

    private var isOn = false
    private var isHovered = false
    private var symbols = (off: "pin", on: "pin.fill")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        title = ""
        imagePosition = .imageOnly
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        setButtonType(.momentaryChange)
        refusesFirstResponder = true
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("HeaderButton is created in code")
    }

    func setOn(_ on: Bool) {
        isOn = on
        refresh()
    }

    func setSymbols(off: String, on: String) {
        symbols = (off, on)
        refresh()
    }

    private func refresh() {
        let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        image = NSImage(systemSymbolName: isOn ? symbols.on : symbols.off, accessibilityDescription: toolTip)?
            .withSymbolConfiguration(configuration)
        contentTintColor = isOn ? Theme.accent : Theme.foreground.withAlphaComponent(isHovered ? 0.95 : 0.55)
        let background: NSColor = isOn
            ? Theme.accent.withAlphaComponent(isHovered ? 0.26 : 0.16)
            : NSColor.white.withAlphaComponent(isHovered ? 0.10 : 0)
        layer?.backgroundColor = background.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refresh()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refresh()
    }

    /// The drawer may not be the key window yet: the first click still counts.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
