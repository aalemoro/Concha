//
//  WidgetView.swift
//  Deskterm
//
//  The desktop widget: a card with the terminal in it, a one-line strip
//  underneath that says where the shell is and what is running, and the
//  idle rain on top of both. No buttons: on the desktop every row counts.
//

import AppKit

final class WidgetView: CardView {

    static let stripHeight: CGFloat = 22

    let terminal = ShellTerminalView(frame: .zero, fontSize: Settings.shared.fontSize)
    let rain = RainView(frame: .zero)

    private let strip = NSView()
    private let mark = PromptMarkView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let badge = BadgeView(fontSize: 9)
    private let separator = NSView()

    /// Space between the card's edge and the text.
    private let padding = NSSize(width: 10, height: 10)

    init(frame frameRect: NSRect) {
        super.init(frame: frameRect, cornerRadius: Theme.cornerRadius)

        let stripHeight = Self.stripHeight
        terminal.frame = NSRect(
            x: padding.width, y: stripHeight + 4,
            width: bounds.width - 2 * padding.width,
            height: bounds.height - stripHeight - 4 - padding.height
        )
        terminal.autoresizingMask = [.width, .height]
        strip.frame = NSRect(x: 0, y: 0, width: bounds.width, height: stripHeight)
        strip.autoresizingMask = [.width]
        rain.frame = bounds
        rain.autoresizingMask = [.width, .height]

        addContent(terminal)
        addContent(strip)
        addContent(rain)

        titleLabel.lineBreakMode = .byTruncatingHead
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor

        for view in [mark, titleLabel, badge, separator] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            strip.addSubview(view)
        }
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: strip.topAnchor),
            separator.leadingAnchor.constraint(equalTo: strip.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: strip.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),

            // Clear of the card's round corner.
            mark.leadingAnchor.constraint(equalTo: strip.leadingAnchor, constant: 14),
            mark.centerYAnchor.constraint(equalTo: strip.centerYAnchor, constant: 0.5),
            mark.widthAnchor.constraint(equalToConstant: 14),
            mark.heightAnchor.constraint(equalToConstant: 10),

            titleLabel.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: strip.centerYAnchor, constant: 0.5),

            badge.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8),
            badge.trailingAnchor.constraint(equalTo: strip.trailingAnchor, constant: -13),
            badge.centerYAnchor.constraint(equalTo: strip.centerYAnchor, constant: 0.5)
        ])
        setLocation(directory: nil, program: nil, isShell: true)
    }

    required init?(coder: NSCoder) {
        fatalError("WidgetView is created in code")
    }

    /// The strip's text: the shell's folder and the program in front.
    func setLocation(directory: String?, program: String?, isShell: Bool) {
        titleLabel.attributedStringValue = DrawerView.breadcrumb(
            directory.map(DrawerView.displayPath) ?? "Deskterm", size: 10
        )
        badge.set(text: program, highlighted: !isShell)
    }

    /// The strip's own text, for the self-test.
    var stripText: String {
        [titleLabel.stringValue, badge.text].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
