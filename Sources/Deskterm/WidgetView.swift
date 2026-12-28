//
//  WidgetView.swift
//  Deskterm
//
//  The desktop widget: a card with the terminal in it and the idle rain on
//  top. No title, no buttons: on the desktop every row of text counts.
//

import AppKit

final class WidgetView: CardView {

    let terminal = ShellTerminalView(frame: .zero, fontSize: Settings.shared.fontSize)
    let rain = RainView(frame: .zero)

    /// Space between the card's edge and the text.
    private let padding = NSSize(width: 10, height: 10)

    init(frame frameRect: NSRect) {
        super.init(frame: frameRect, cornerRadius: Theme.cornerRadius)

        terminal.frame = bounds.insetBy(dx: padding.width, dy: padding.height)
        terminal.autoresizingMask = [.width, .height]
        rain.frame = bounds
        rain.autoresizingMask = [.width, .height]

        addContent(terminal)
        addContent(rain)
    }

    required init?(coder: NSCoder) {
        fatalError("WidgetView is created in code")
    }
}
