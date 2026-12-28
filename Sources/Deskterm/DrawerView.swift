//
//  DrawerView.swift
//  Deskterm
//
//  The edge drawer's card: a slim header (where you are, what is running,
//  a pin to keep it open) above a roomier terminal.
//

import AppKit

final class DrawerView: CardView {

    static let headerHeight: CGFloat = 38

    let terminal = ShellTerminalView(frame: .zero, fontSize: Settings.shared.drawerFontSize)

    /// The pin in the header was clicked.
    var onTogglePin: (() -> Void)?

    private let header = NSView()
    private let mark = PromptMarkView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let badge = BadgeView()
    private let pinButton = HeaderButton()
    private let separator = NSView()

    /// Space between the card's edge and the text.
    private let padding = NSSize(width: 14, height: 12)

    init(frame frameRect: NSRect) {
        super.init(frame: frameRect, cornerRadius: Theme.drawerCornerRadius)

        header.translatesAutoresizingMaskIntoConstraints = false
        addContent(header)

        terminal.translatesAutoresizingMaskIntoConstraints = false
        addContent(terminal)

        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = Theme.foreground.withAlphaComponent(0.88)
        titleLabel.lineBreakMode = .byTruncatingHead
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.07).cgColor

        pinButton.target = self
        pinButton.action = #selector(pinClicked)

        for view in [mark, titleLabel, badge, pinButton, separator] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(view)
        }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            mark.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            mark.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            mark.widthAnchor.constraint(equalToConstant: 20),
            mark.heightAnchor.constraint(equalToConstant: 14),

            titleLabel.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 9),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            badge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 9),
            badge.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            badge.trailingAnchor.constraint(lessThanOrEqualTo: pinButton.leadingAnchor, constant: -10),

            pinButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -9),
            pinButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            pinButton.widthAnchor.constraint(equalToConstant: 26),
            pinButton.heightAnchor.constraint(equalToConstant: 24),

            separator.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),

            terminal.topAnchor.constraint(equalTo: header.bottomAnchor, constant: padding.height - 2),
            terminal.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding.width),
            terminal.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding.width),
            terminal.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding.height)
        ])

        setPinned(false)
        setLocation(directory: nil, program: nil, isShell: true)
    }

    required init?(coder: NSCoder) {
        fatalError("DrawerView is created in code")
    }

    @objc private func pinClicked() {
        onTogglePin?()
    }

    func setPinned(_ pinned: Bool) {
        pinButton.setOn(pinned)
        pinButton.toolTip = pinned
            ? L("Let it slide back", "Lascialo rientrare")
            : L("Keep open", "Tieni aperto")
    }

    /// The header's text: the shell's folder and the program in front.
    func setLocation(directory: String?, program: String?, isShell: Bool) {
        if let directory {
            titleLabel.stringValue = Self.displayPath(directory)
        } else {
            titleLabel.stringValue = "Deskterm"
        }
        badge.set(text: program, highlighted: !isShell)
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

// MARK: - Header pieces

/// The app's mark: a prompt chevron and the cursor waiting next to it.
private final class PromptMarkView: NSView {

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let height = bounds.height

        context.setStrokeColor(Theme.accent.cgColor)
        context.setLineWidth(2.2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.move(to: CGPoint(x: 2, y: height - 2.5))
        context.addLine(to: CGPoint(x: 7.5, y: height / 2))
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
private final class BadgeView: NSView {

    private let label = NSTextField(labelWithString: "")

    private(set) var text = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.cornerCurve = .continuous

        label.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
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

/// The pin: a borderless symbol button that brightens under the pointer.
private final class HeaderButton: NSButton {

    private var isOn = false
    private var isHovered = false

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

    private func refresh() {
        let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        image = NSImage(systemSymbolName: isOn ? "pin.fill" : "pin", accessibilityDescription: L("Keep open", "Tieni aperto"))?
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
