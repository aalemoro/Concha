//
//  TerminalPanel.swift
//  Deskterm
//
//  Borderless, non-activating panel that hosts a terminal: the desktop
//  widget and the edge drawer are both one of these. It can take the
//  keyboard without bringing the app to the front: the app you were in
//  stays the active one.
//

import AppKit

class TerminalPanel: NSPanel {

    /// A key, a click or a scroll reached the panel.
    var onUserActivity: (() -> Void)?
    /// ⌘-shortcuts (⌘C, ⌘V, ⌘K…). Return true when the key was handled.
    var onCommandKey: ((String) -> Bool)?
    /// The widget's position is fixed, like a native widget's: ⌘-drag is
    /// the explicit gesture that moves it. The drawer does not move at all.
    var movesWithCommandDrag = true

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            onUserActivity?()
        default:
            break
        }

        // A ⌘-click that doesn't turn into a drag still reaches the
        // terminal, where it opens links.
        if movesWithCommandDrag,
           event.type == .leftMouseDown,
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
        if super.performKeyEquivalent(with: event) {
            return true
        }
        // What the panel does not handle would go on to Deskterm's menu bar,
        // which belongs to its Settings window. A terminal that has the
        // keyboard while another app is in front must not quit or hide
        // Deskterm on ⌘Q, ⌘W, ⌘H or ⌘M: those are swallowed here.
        return flags == .command
            && ["q", "w", "h", "m"].contains(event.charactersIgnoringModifiers?.lowercased() ?? "")
    }
}

/// The drawer's panel: it has to be able to wait past the edge of the screen.
final class DrawerPanel: TerminalPanel {

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
