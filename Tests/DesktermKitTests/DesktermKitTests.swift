import CoreGraphics
import Testing
@testable import DesktermKit

/// Deterministic generator, so the rain tests always see the same field.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Grid

@Suite struct WidgetGridTests {

    let grid = WidgetGrid.native
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func sizesAreMultiplesOfThePitch() {
        for size in WidgetSize.allCases {
            let dims = size.dimensions
            #expect(dims.width.truncatingRemainder(dividingBy: grid.pitch) == 0)
            #expect(dims.height.truncatingRemainder(dividingBy: grid.pitch) == 0)
        }
    }

    @Test func sizesMatchTheNativeMediumAndLargeWidgets() {
        #expect(WidgetSize.medium.dimensions == CGSize(width: 360, height: 180))
        #expect(WidgetSize.large.dimensions == CGSize(width: 360, height: 360))
    }

    @Test func snapsToTheNearestSlot() {
        // 20 pt right of the second column and 30 pt below the first row.
        let frame = CGRect(x: 8 + 180 + 20, y: 982 - 41 - 30 - 360, width: 360, height: 360)
        let snapped = grid.snapped(frame, in: screen)
        #expect(snapped.minX == CGFloat(8 + 180))
        #expect(snapped.maxY == CGFloat(982 - 41))
        #expect(snapped.size == frame.size)
    }

    @Test func aFrameAlreadyOnTheGridDoesNotMove() {
        let frame = CGRect(x: 8 + 360, y: 982 - 41 - 180 - 360, width: 360, height: 360)
        #expect(grid.snapped(frame, in: screen) == frame)
    }

    @Test func neverLeavesTheScreen() {
        let size = WidgetSize.large.dimensions
        let farOut = [
            CGRect(origin: CGPoint(x: -500, y: 2000), size: size),
            CGRect(origin: CGPoint(x: 5000, y: -900), size: size),
            CGRect(origin: CGPoint(x: 1400, y: 10), size: size)
        ]
        for frame in farOut {
            let snapped = grid.snapped(frame, in: screen)
            #expect(screen.contains(snapped), "\(frame) ended up at \(snapped)")
        }
    }

    @Test func respectsAScreenThatDoesNotStartAtTheOrigin() {
        // A second display to the right of the main one, and higher up.
        let second = CGRect(x: 1512, y: 200, width: 1920, height: 1080)
        let frame = CGRect(x: 1512 + 8 + 5, y: 200 + 1080 - 41 - 360 - 7, width: 360, height: 360)
        let snapped = grid.snapped(frame, in: second)
        #expect(snapped.minX == CGFloat(1512 + 8))
        #expect(snapped.maxY == CGFloat(200 + 1080 - 41))
    }

    @Test func defaultPlacementIsBottomRightOnTheGridAndClearOfTheDock() {
        let visible = CGRect(x: 0, y: 70, width: 1512, height: 982 - 70 - 33)
        let size = WidgetSize.large.dimensions
        let frame = grid.defaultFrame(size: size, visible: visible, in: screen)

        #expect(frame.size == size)
        #expect(frame == grid.snapped(frame, in: screen), "must sit on a grid slot")
        #expect(frame.minY >= visible.minY, "must not hide behind the Dock")
        #expect(frame.maxX <= screen.maxX)
        #expect(frame.midX > screen.midX, "right half of the screen")
        #expect(frame.midY < screen.midY, "bottom half of the screen")
    }
}

// MARK: - Idle

@Suite struct IdleTrackerTests {

    @Test func idleOnlyAfterTheTimeout() {
        let tracker = IdleTracker(timeout: 120, now: 1000)
        #expect(!tracker.isIdle(at: 1000))
        #expect(!tracker.isIdle(at: 1119.9))
        #expect(tracker.isIdle(at: 1120))
    }

    @Test func activityRestartsTheCountdown() {
        var tracker = IdleTracker(timeout: 120, now: 0)
        tracker.noteActivity(at: 100)
        #expect(!tracker.isIdle(at: 150))
        #expect(!tracker.isIdle(at: 219))
        #expect(tracker.isIdle(at: 220))
    }

    @Test func aDisabledTrackerIsNeverIdle() {
        let tracker = IdleTracker(timeout: nil, now: 0)
        #expect(!tracker.isIdle(at: 1_000_000))
    }

    @Test func changingTheTimeoutAppliesToTheCurrentWait() {
        var tracker = IdleTracker(timeout: 600, now: 0)
        #expect(!tracker.isIdle(at: 60))
        tracker.timeout = 30
        #expect(tracker.isIdle(at: 60))
    }

    @Test func activityNeverMovesBackwardsInTime() {
        var tracker = IdleTracker(timeout: 10, now: 0)
        tracker.noteActivity(at: 50)
        tracker.noteActivity(at: 20)
        #expect(tracker.lastActivity == 50)
    }
}

// MARK: - Rain

@Suite struct RainFieldTests {

    func field(columns: Int = 40, rows: Int = 20, seed: UInt64 = 7) -> (RainField, SeededGenerator) {
        var rng = SeededGenerator(state: seed)
        let field = RainField(columns: columns, rows: rows, glyphCount: 50, using: &rng)
        return (field, rng)
    }

    @Test func everyCellStaysInRange() {
        var (rain, rng) = field()
        for _ in 0..<600 {
            rain.step(dt: 0.05, using: &rng)
            for column in 0..<rain.columns {
                for row in 0..<rain.rows {
                    let b = rain.brightness(column: column, row: row)
                    #expect(b >= 0 && b <= 1)
                    #expect((0..<rain.glyphCount).contains(rain.glyph(column: column, row: row)))
                }
            }
        }
    }

    @Test func theHeadIsTheBrightestCellAndTheTrailFadesUpwards() {
        var (rain, rng) = field()
        rain.step(dt: 0.05, using: &rng)
        // Pick a column whose drop is fully on screen.
        guard let column = rain.drops.firstIndex(where: {
            $0.head >= Double($0.length) && $0.head < Double(rain.rows)
        }) else {
            Issue.record("no drop fully on screen with this seed")
            return
        }
        let drop = rain.drops[column]
        let headRow = Int(drop.head.rounded(.down))

        #expect(rain.brightness(column: column, row: headRow) == 1)
        #expect(rain.brightness(column: column, row: headRow + 1) == 0, "nothing ahead of the head")

        var previous = 1.0
        for offset in 1..<drop.length {
            let b = rain.brightness(column: column, row: headRow - offset)
            #expect(b < previous, "the trail must fade, row offset \(offset)")
            previous = b
        }
        #expect(rain.brightness(column: column, row: headRow - drop.length - 1) == 0, "nothing past the tail")
    }

    @Test func dropsFallAndStartAgainFromAbove() {
        var (rain, rng) = field()
        let start = rain.drops
        rain.step(dt: 0.1, using: &rng)
        for (before, after) in zip(start, rain.drops) where after.speed == before.speed {
            #expect(after.head > before.head)
        }
        // Long enough for every drop to cross the field several times.
        for _ in 0..<2000 {
            rain.step(dt: 0.05, using: &rng)
            for drop in rain.drops {
                #expect(drop.head - Double(drop.length) < Double(rain.rows), "a finished drop was not restarted")
            }
        }
    }

    @Test func itKeepsRaining() {
        var (rain, rng) = field()
        var litFrames = 0
        for _ in 0..<400 {
            rain.step(dt: 0.05, using: &rng)
            let lit = (0..<rain.columns).contains { column in
                (0..<rain.rows).contains { rain.brightness(column: column, row: $0) > 0 }
            }
            if lit { litFrames += 1 }
        }
        #expect(litFrames > 380)
    }

    @Test func sameSeedSameRain() {
        var (a, rngA) = field(seed: 99)
        var (b, rngB) = field(seed: 99)
        for _ in 0..<50 {
            a.step(dt: 0.05, using: &rngA)
            b.step(dt: 0.05, using: &rngB)
        }
        #expect(a.drops == b.drops)
    }

    @Test func emptyAndOutOfRangeAreHarmless() {
        var rng = SeededGenerator(state: 1)
        var empty = RainField(columns: 0, rows: 0, glyphCount: 0, using: &rng)
        empty.step(dt: 0.05, using: &rng)
        #expect(empty.brightness(column: 0, row: 0) == 0)

        var (rain, rng2) = field(columns: 3, rows: 2)
        rain.step(dt: 0, using: &rng2)
        rain.step(dt: 30, using: &rng2)
        #expect(rain.brightness(column: -1, row: 0) == 0)
        #expect(rain.brightness(column: 3, row: 0) == 0)
        #expect(rain.glyph(column: 0, row: 9) == 0)
    }
}
