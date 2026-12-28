//
//  EdgeDrawer.swift
//  DesktermKit
//
//  The terminal that grows out of a screen edge: where it sits, the shape
//  it takes on the way out and back, and the rule that opens and closes it.
//  Pure geometry and timing:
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

    /// Space left between the drawer and the edge it came from. None: the
    /// drawer is a tab of the edge itself, not a card floating next to it.
    public var gap: CGFloat = 0
    /// How far the tab's outline flares along the edge on either side,
    /// where it meets it.
    public var flare: CGFloat = 12
    /// Room past the free side for the tab to land a little long and settle.
    public var landing: CGFloat = 20
    /// Room all round the tab for the shadow it casts.
    public var shadowRoom: CGFloat = 36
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

    /// The window that holds the drawer: the drawer itself, the flares
    /// along the edge, the landing room past the free side, and room for
    /// its shadow. Nothing of it reaches past the edge the drawer is on.
    public func windowFrame(shown: CGRect, edge: ScreenEdge) -> CGRect {
        let along = max(flare, shadowRoom)
        let away = landing + shadowRoom
        var frame = shown
        switch edge {
        case .left:
            frame = frame.insetBy(dx: 0, dy: -along)
            frame.size.width += away
        case .right:
            frame = frame.insetBy(dx: 0, dy: -along)
            frame.origin.x -= away
            frame.size.width += away
        case .top:
            frame = frame.insetBy(dx: -along, dy: 0)
            frame.origin.y -= away
            frame.size.height += away
        case .bottom:
            frame = frame.insetBy(dx: -along, dy: 0)
            frame.size.height += away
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

// MARK: - Shape

/// The outline of the drawer at one moment: a tab on a screen edge. It is
/// described along the edge (`lower` to `upper`) and away from it (`depth`),
/// so the same numbers serve all four edges.
public struct TabShape: Sendable, Equatable {

    public var edge: ScreenEdge
    /// Where the edge is: an x for the left and right edges, a y for the
    /// top and bottom ones.
    public var line: CGFloat
    public var lower: CGFloat
    public var upper: CGFloat
    public var depth: CGFloat
    /// Radius of the two free corners.
    public var corner: CGFloat
    /// Radius of the two curves that join the tab to its edge.
    public var flare: CGFloat

    public init(
        edge: ScreenEdge, line: CGFloat, lower: CGFloat, upper: CGFloat,
        depth: CGFloat, corner: CGFloat, flare: CGFloat
    ) {
        self.edge = edge
        self.line = line
        self.lower = lower
        self.upper = upper
        self.depth = depth
        self.corner = corner
        self.flare = flare
    }

    /// The point `along` the edge and `away` from it.
    public func point(along: CGFloat, away: CGFloat) -> CGPoint {
        switch edge {
        case .left: return CGPoint(x: line + away, y: along)
        case .right: return CGPoint(x: line - away, y: along)
        case .top: return CGPoint(x: along, y: line - away)
        case .bottom: return CGPoint(x: along, y: line + away)
        }
    }

    /// The tab without its flares.
    public var body: CGRect {
        let a = point(along: lower, away: 0)
        let b = point(along: upper, away: depth)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// A strip lying on the edge, `thickness` deep, pulled in by `inset`
    /// at both ends: the lit seam the tab grows from.
    public func seam(thickness: CGFloat, inset: CGFloat) -> CGRect {
        let a = point(along: lower + inset, away: 0)
        let b = point(along: max(lower + inset, upper - inset), away: thickness)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// The outline: out from the edge in a curve, round the two free
    /// corners, and back into the edge in a curve. Empty while the tab is
    /// too shallow to have one.
    public func path() -> CGPath {
        let path = CGMutablePath()
        guard depth > 0.5, upper - lower > 1 else { return path }
        let f = min(flare, depth / 2)
        let r = max(0, min(corner, depth - f, (upper - lower) / 2))

        path.move(to: point(along: lower - f, away: 0))
        path.addArc(tangent1End: point(along: lower, away: 0), tangent2End: point(along: lower, away: f), radius: f)
        path.addLine(to: point(along: lower, away: depth - r))
        path.addArc(tangent1End: point(along: lower, away: depth), tangent2End: point(along: lower + r, away: depth), radius: r)
        path.addLine(to: point(along: upper - r, away: depth))
        path.addArc(tangent1End: point(along: upper, away: depth), tangent2End: point(along: upper, away: depth - r), radius: r)
        path.addLine(to: point(along: upper, away: f))
        path.addArc(tangent1End: point(along: upper, away: 0), tangent2End: point(along: upper + f, away: 0), radius: f)
        path.closeSubpath()
        return path
    }
}

/// How the drawer comes out of its edge and goes back into it. Nothing
/// slides: a short lit seam under the pointer swells into the terminal,
/// and the terminal sinks back into the seam.
public struct DrawerBloom: Sendable, Equatable {

    /// Length of the seam that lights up under the pointer before the
    /// drawer opens, and that the drawer grows from.
    public var seamLength: CGFloat = 64
    public var corner: CGFloat = 20
    public var flare: CGFloat = 12

    /// How long the way out takes to come to rest, and the way back.
    public var openDuration: TimeInterval = 0.46
    public var closeDuration: TimeInterval = 0.17

    public init() {}

    /// The shape at `openness`: 0 is the bare seam, 1 the drawer at rest in
    /// `shown`. Just above 1 on the way out, while it lands. `anchor` is
    /// where along the edge the pointer was when it began.
    public func shape(shown: CGRect, edge: ScreenEdge, anchor: CGFloat, openness: CGFloat) -> TabShape {
        let low = edge.isVertical ? shown.minY : shown.minX
        let high = edge.isVertical ? shown.maxY : shown.maxX
        let full = edge.isVertical ? shown.width : shown.height
        let line: CGFloat
        switch edge {
        case .left: line = shown.minX
        case .right: line = shown.maxX
        case .top: line = shown.maxY
        case .bottom: line = shown.minY
        }

        // The seam never pokes out past the drawer it will become.
        let half = min(seamLength, high - low) / 2
        let centre = min(max(anchor, low + half), high - half)
        // It spreads along the edge ahead of pushing away from it, like a
        // drop on glass, and never spreads past its resting length.
        let spread = CGFloat(pow(Double(min(1, max(0, openness))), 0.62))
        let lower = centre - half + (low - (centre - half)) * spread
        let upper = centre + half + (high - (centre + half)) * spread
        let depth = max(0, full * openness)
        return TabShape(
            edge: edge, line: line, lower: lower, upper: upper, depth: depth,
            corner: min(corner, depth, (upper - lower) / 2),
            flare: min(flare, depth / 2)
        )
    }

    /// The way out, `elapsed` seconds in: a spring that arrives fast,
    /// lands a hair long and settles.
    public func opening(_ elapsed: TimeInterval) -> CGFloat {
        guard elapsed < openDuration else { return 1 }
        let t = max(0, elapsed)
        let damping = 0.76
        let omega = 2 * Double.pi / 0.30
        let damped = omega * (1 - damping * damping).squareRoot()
        let envelope = exp(-damping * omega * t)
        return CGFloat(1 - envelope * (cos(damped * t) + (damping * omega / damped) * sin(damped * t)))
    }

    /// The way back from `start`, `elapsed` seconds in: it leaves at once
    /// and keeps gathering speed. A curve that began slowly would read as
    /// the drawer hesitating before it goes.
    public func closing(_ elapsed: TimeInterval, from start: CGFloat) -> CGFloat {
        let t = min(1, max(0, elapsed / closeDuration))
        return start * CGFloat(1 - (0.40 * t + 0.60 * t * t))
    }

    /// How much of the terminal's content shows at `openness`. On the way
    /// out it arrives once there is a shape to hold it; on the way back
    /// (`leaving`) it is the first thing to go.
    public func contentOpacity(openness: CGFloat, leaving: Bool = false) -> CGFloat {
        let (from, span): (CGFloat, CGFloat) = leaving ? (0.55, 0.40) : (0.30, 0.50)
        let t = min(1, max(0, (openness - from) / span))
        return t * t * (3 - 2 * t)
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
