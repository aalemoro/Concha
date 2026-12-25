//
//  ConchaPanel.swift
//  Concha
//
//  Borderless, non-activating panel that hosts the widget. It can take the
//  keyboard without bringing the app (which has no Dock icon) to the front.
//

import AppKit

final class ConchaPanel: NSPanel {

    /// A key, a click or a scroll reached the widget.
    var onUserActivity: (() -> Void)?
    /// ⌘-shortcuts (⌘C, ⌘V, ⌘K…). Return true when the key was handled.
    var onCommandKey: ((String) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            onUserActivity?()
        default:
            break
        }

        // The widget's position is fixed, like a native widget's: ⌘-drag is
        // the explicit gesture that moves it. A ⌘-click that doesn't turn
        // into a drag still reaches the terminal, where it opens links.
        if event.type == .leftMouseDown,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let next = NSApp.nextEvent(
               matching: [.leftMouseDragged, .leftMouseUp],
               until: .distantFuture, inMode: .eventTracking, dequeue: false
           ),
           next.type == .leftMouseDragged {
            performDrag(with: event)
            return
        }

        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if flags == .command || flags == [.command, .shift],
           let key = event.charactersIgnoringModifiers?.lowercased(),
           onCommandKey?(key) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
