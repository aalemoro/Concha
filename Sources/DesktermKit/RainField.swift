//
//  RainField.swift
//  DesktermKit
//
//  The model behind the idle animation: one falling "drop" per column, each
//  with a bright head and a fading trail of glyphs. No drawing here — the
//  view asks every cell for its glyph and brightness and paints the result.
//  Randomness is injected so a seeded generator makes it deterministic.
//

import Foundation

public struct RainField: Sendable {

    public struct Drop: Sendable, Equatable {
        /// Row of the leading glyph. Fractional while it falls, negative
        /// while the drop is still above the top edge.
        public var head: Double
        /// Rows per second.
        public var speed: Double
        /// Length of the trail, in rows.
        public var length: Int
    }

    public private(set) var columns: Int
    public private(set) var rows: Int
    /// How many different glyphs a cell can show (cells hold indices).
    public let glyphCount: Int
    public private(set) var drops: [Drop]

    private var glyphs: [UInt16]

    /// Slow on purpose: this is a resting state, not a screensaver show.
    private static let speedRange = 2.5...7.0

    public init<R: RandomNumberGenerator>(columns: Int, rows: Int, glyphCount: Int, using rng: inout R) {
        self.columns = max(0, columns)
        self.rows = max(0, rows)
        self.glyphCount = max(1, min(glyphCount, Int(UInt16.max)))

        let count = self.glyphCount
        glyphs = (0..<(self.columns * self.rows)).map { _ in
            UInt16(Int.random(in: 0..<count, using: &rng))
        }
        let rowCount = self.rows
        drops = (0..<self.columns).map { _ in
            Self.makeDrop(rows: rowCount, scattered: true, using: &rng)
        }
    }

    /// A new drop. `scattered` spreads the heads over the whole height (and
    /// above it) so the very first frame is not a flat line at the top.
    private static func makeDrop<R: RandomNumberGenerator>(rows: Int, scattered: Bool, using rng: inout R) -> Drop {
        let height = Double(max(rows, 1))
        let shortest = max(3, rows / 4)
        let longest = max(shortest, rows * 3 / 4)
        let head = scattered
            ? Double.random(in: -height...height, using: &rng)
            : -Double.random(in: 0...height, using: &rng)
        return Drop(
            head: head,
            speed: Double.random(in: speedRange, using: &rng),
            length: Int.random(in: shortest...longest, using: &rng)
        )
    }

    /// Advances the animation by `dt` seconds.
    public mutating func step<R: RandomNumberGenerator>(dt: Double, using rng: inout R) {
        guard columns > 0, rows > 0, dt > 0 else { return }

        for column in 0..<columns {
            var drop = drops[column]
            let before = Int(drop.head.rounded(.down))
            drop.head += drop.speed * dt
            let after = Int(drop.head.rounded(.down))

            // Every cell the head enters gets a fresh glyph.
            let first = max(before + 1, 0)
            let last = min(after, rows - 1)
            if first <= last {
                for row in first...last {
                    glyphs[row * columns + column] = randomGlyph(using: &rng)
                }
            }

            // Once the whole trail has left the bottom, start again from above.
            if drop.head - Double(drop.length) >= Double(rows) {
                drop = Self.makeDrop(rows: rows, scattered: false, using: &rng)
            }
            drops[column] = drop
        }

        // A light shimmer: now and then a glyph in a trail changes.
        let flips = Int((Double(columns * rows) * 0.5 * dt).rounded(.up))
        for _ in 0..<flips {
            glyphs[Int.random(in: 0..<glyphs.count, using: &rng)] = randomGlyph(using: &rng)
        }
    }

    private func randomGlyph<R: RandomNumberGenerator>(using rng: inout R) -> UInt16 {
        UInt16(Int.random(in: 0..<glyphCount, using: &rng))
    }

    /// 0 = dark, 1 = the head of a drop. Trail cells fade towards the tail.
    public func brightness(column: Int, row: Int) -> Double {
        guard column >= 0, column < columns, row >= 0, row < rows else { return 0 }
        let drop = drops[column]
        let distance = drop.head - Double(row)
        if distance < 0 { return 0 }
        if distance < 1 { return 1 }
        let length = Double(drop.length)
        if distance >= length { return 0 }
        let t = 1 - distance / length
        return 0.85 * t * t
    }

    /// Index (in `0..<glyphCount`) of the glyph shown in a cell.
    public func glyph(column: Int, row: Int) -> Int {
        guard column >= 0, column < columns, row >= 0, row < rows else { return 0 }
        return Int(glyphs[row * columns + column])
    }
}
