//
//  EdgeDrawer.swift
//  DesktermKit
//
//  The terminal that slides out of a screen edge: where it sits, where it
//  hides, and the rule that opens and closes it. Pure geometry and timing:
//  every rect is in AppKit screen coordinates (origin at the bottom-left,
//  y growing upwards) and time is injected, so all of it can be tested.
//

import CoreGraphics
import Foundation

/// The side of the screen the drawer comes out of.
public enum ScreenEdge: String, CaseIterable, Sendable {
    case left, right, top, bottom

    /// True for the two edges that run top to bottom.
    public var isVertical: Bool { self == .left || self == .right }
}

/// How much room the drawer takes once it is out.
public enum DrawerSize: String, CaseIterable, Sendable {
    case small, medium, large

    /// A side drawer is tall, a top or bottom one is wide.
    public func dimensions(on edge: ScreenEdge) -> CGSize {
        switch (self, edge.isVertical) {
        case (.small, true): return CGSize(width: 400, height: 340)
        case (.medium, true): return CGSize(width: 500, height: 440)
        case (.large, true): return CGSize(width: 660, height: 600)
        case (.small, false): return CGSize(width: 540, height: 220)
        case (.medium, false): return CGSize(width: 700, height: 280)
        case (.large, false): return CGSize(width: 920, height: 380)
        }
    }
}

// MARK: - Geometry

public struct DrawerLayout: Sendable, Equatable {

    /// Space left between the drawer and the edge it came from.
    public var gap: CGFloat = 10
    /// Smallest distance from the other sides of the usable area.
    public var margin: CGFloat = 16
    /// The pointer must be this close to the edge to count as pressing it.
    public var triggerDepth: CGFloat = 2
    /// The ends of each edge are left alone: that is where macOS's hot
    /// corners (and the Apple menu, and the clock) live.
    public var cornerExclusion: CGFloat = 72
    /// Slack around the drawer before the pointer counts as "moved away".
    public var keepTolerance: CGFloat = 14

    public init() {}

    /// The screen whose `edge` the pointer is pressing against, if any.
    /// Only outer edges count: where two displays touch, the pointer just
    /// crosses over and there is nothing to press.
    public func pressedScreen(pointer: CGPoint, edge: ScreenEdge, screens: [CGRect]) -> Int? {
        for (index, screen) in screens.enumerated() {
            let along: ClosedRange<CGFloat>
            let position: CGFloat
            let distance: CGFloat
            var beyond = pointer

            switch edge {
            case .left:
                along = (screen.minY + cornerExclusion)...max(screen.minY + cornerExclusion, screen.maxY - cornerExclusion)
                position = pointer.y
                distance = pointer.x - screen.minX
                beyond.x = screen.minX - 4
            case .right:
                along = (screen.minY + cornerExclusion)...max(screen.minY + cornerExclusion, screen.maxY - cornerExclusion)
                position = pointer.y
                distance = screen.maxX - pointer.x
                beyond.x = screen.maxX + 4
            case .top:
                along = (screen.minX + cornerExclusion)...max(screen.minX + cornerExclusion, screen.maxX - cornerExclusion)
                position = pointer.x
                distance = screen.maxY - pointer.y
                beyond.y = screen.maxY + 4
            case .bottom:
                along = (screen.minX + cornerExclusion)...max(screen.minX + cornerExclusion, screen.maxX - cornerExclusion)
                position = pointer.x
                distance = pointer.y - screen.minY
                beyond.y = screen.minY - 4
            }

            // The pointer stops on the last row of pixels, which is reported
            // as either just inside the screen or exactly on its boundary.
            guard distance >= -1, distance <= triggerDepth, along.contains(position) else { continue }
            let hasNeighbour = screens.enumerated().contains { other, frame in
                other != index && frame.contains(beyond)
            }
            if !hasNeighbour { return index }
        }
        return nil
    }

    /// The drawer's size on a screen whose usable area is `visible`:
    /// the chosen size, shrunk when the screen is too small for it.
    public func size(_ size: DrawerSize, edge: ScreenEdge, visible: CGRect) -> CGSize {
        let wanted = size.dimensions(on: edge)
        let across = edge.isVertical ? gap + margin : 2 * margin
        let along = edge.isVertical ? 2 * margin : gap + margin
        return CGSize(
            width: max(200, min(wanted.width, visible.width - across)),
            height: max(120, min(wanted.height, visible.height - along))
        )
    }

    /// Where the drawer rests when it is out: against `edge` of the usable
    /// area, centred on the pointer along that edge, never off the screen.
    public func shownFrame(size: CGSize, edge: ScreenEdge, pointer: CGPoint, visible: CGRect) -> CGRect {
        func clamped(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            high < low ? (low + high) / 2 : min(max(value, low), high)
        }
        let centredX = clamped(pointer.x - size.width / 2, visible.minX + margin, visible.maxX - margin - size.width)
        let centredY = clamped(pointer.y - size.height / 2, visible.minY + margin, visible.maxY - margin - size.height)

        let origin: CGPoint
        switch edge {
        case .left: origin = CGPoint(x: visible.minX + gap, y: centredY)
        case .right: origin = CGPoint(x: visible.maxX - gap - size.width, y: centredY)
        case .top: origin = CGPoint(x: centredX, y: visible.maxY - gap - size.height)
        case .bottom: origin = CGPoint(x: centredX, y: visible.minY + gap)
        }
        return CGRect(origin: origin, size: size).integral
    }

    /// Where the drawer waits while hidden: just past `edge` of the screen.
    public func hiddenFrame(shown: CGRect, edge: ScreenEdge, screen: CGRect) -> CGRect {
        var frame = shown
        switch edge {
        case .left: frame.origin.x = screen.minX - shown.width - 2
        case .right: frame.origin.x = screen.maxX + 2
        case .top: frame.origin.y = screen.maxY + 2
        case .bottom: frame.origin.y = screen.minY - shown.height - 2
        }
        return frame
    }

    /// The area the pointer can roam without closing the drawer: the drawer
    /// itself, the strip between it and its edge, and a little slack.
    public func keepRect(shown: CGRect, edge: ScreenEdge, screen: CGRect) -> CGRect {
        var rect = shown
        switch edge {
        case .left:
            rect.size.width = shown.maxX - screen.minX
            rect.origin.x = screen.minX
        case .right:
            rect.size.width = screen.maxX - shown.minX
        case .top:
            rect.size.height = screen.maxY - shown.minY
        case .bottom:
            rect.size.height = shown.maxY - screen.minY
            rect.origin.y = screen.minY
        }
        return rect.insetBy(dx: -keepTolerance, dy: -keepTolerance)
    }
}

// MARK: - Open / close rule

/// Decides when the drawer comes out and when it goes back.
///
/// Out: the pointer rests against the edge for a moment (`dwell`), with no
/// mouse button held — a drag that reaches the edge must not open it.
/// Back: the pointer has left the drawer, unless the drawer is pinned, a
/// button is held (a selection in progress) or a menu is open. `linger` is
/// only long enough to forgive a pointer that slips past the border and
/// comes straight back: any longer and the drawer feels like it is in the way.
public struct DrawerTracker: Sendable, Equatable {

    public enum Phase: Sendable, Equatable {
        case hidden
        case arming(since: TimeInterval)
        case shown
        case leaving(since: TimeInterval)
    }

    public enum Action: Sendable, Equatable {
        case show, hide
    }

    public struct Input: Sendable, Equatable {
        public var pressingEdge: Bool
        public var insideDrawer: Bool
        public var buttonDown: Bool
        public var pinned: Bool
        public var menuOpen: Bool

        public init(
            pressingEdge: Bool = false, insideDrawer: Bool = false,
            buttonDown: Bool = false, pinned: Bool = false, menuOpen: Bool = false
        ) {
            self.pressingEdge = pressingEdge
            self.insideDrawer = insideDrawer
            self.buttonDown = buttonDown
            self.pinned = pinned
            self.menuOpen = menuOpen
        }
    }

    /// Seconds the pointer must rest against the edge.
    public var dwell: TimeInterval
    /// Seconds the pointer must stay away before the drawer goes back.
    public var linger: TimeInterval

    public private(set) var phase: Phase = .hidden
    /// Opened from the keyboard, with the pointer somewhere else: the drawer
    /// waits for the pointer to come in before "moved away" can mean anything.
    public private(set) var held = false

    public init(dwell: TimeInterval = 0.16, linger: TimeInterval = 0.07) {
        self.dwell = dwell
        self.linger = linger
    }

    /// True from the moment the drawer starts coming out until it is told to go back.
    public var isOut: Bool {
        switch phase {
        case .shown, .leaving: return true
        case .hidden, .arming: return false
        }
    }

    /// Feeds the current state of the pointer; returns what to do, if anything.
    public mutating func update(_ input: Input, at now: TimeInterval) -> Action? {
        switch phase {
        case .hidden:
            guard input.pressingEdge, !input.buttonDown else { return nil }
            if dwell <= 0 {
                phase = .shown
                return .show
            }
            phase = .arming(since: now)
            return nil

        case .arming(let since):
            guard input.pressingEdge, !input.buttonDown else {
                phase = .hidden
                return nil
            }
            guard now - since >= dwell else { return nil }
            phase = .shown
            return .show

        case .shown:
            if held {
                if input.insideDrawer { held = false }
                return nil
            }
            if staysOut(input) { return nil }
            phase = .leaving(since: now)
            return nil

        case .leaving(let since):
            if staysOut(input) {
                phase = .shown
                return nil
            }
            guard now - since >= linger else { return nil }
            phase = .hidden
            return .hide
        }
    }

    /// Opens the drawer right away (the keyboard shortcut).
    public mutating func open(held: Bool) -> Action? {
        let wasOut = isOut
        phase = .shown
        self.held = held
        return wasOut ? nil : .show
    }

    /// Closes the drawer right away.
    public mutating func close() -> Action? {
        let wasOut = isOut
        phase = .hidden
        held = false
        return wasOut ? .hide : nil
    }

    private func staysOut(_ input: Input) -> Bool {
        input.insideDrawer || input.pinned || input.buttonDown || input.menuOpen
    }
}
