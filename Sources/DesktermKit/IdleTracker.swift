//
//  IdleTracker.swift
//  DesktermKit
//
//  Decides when the widget is "at rest". Activity is anything that touches
//  the terminal's content: a key, a click, or new output from the shell.
//  Time is injected (seconds, monotonic) so the rule can be tested.
//

import Foundation

public struct IdleTracker: Sendable, Equatable {

    /// Seconds without activity before the widget counts as idle.
    /// `nil` turns the idle animation off: the widget is never idle.
    public var timeout: TimeInterval?

    public private(set) var lastActivity: TimeInterval

    public init(timeout: TimeInterval?, now: TimeInterval) {
        self.timeout = timeout
        self.lastActivity = now
    }

    public mutating func noteActivity(at now: TimeInterval) {
        lastActivity = max(lastActivity, now)
    }

    public func isIdle(at now: TimeInterval) -> Bool {
        guard let timeout else { return false }
        return now - lastActivity >= timeout
    }
}
