import CoreGraphics
import Testing
@testable import DesktermKit

// MARK: - Where the pointer has to be

@Suite struct DrawerTriggerTests {

    let layout = DrawerLayout()
    /// A MacBook display, in points.
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func thePointerOnTheLastPixelOfTheEdgeCounts() {
        // macOS reports the right-most column as width - 1, the top row as height.
        #expect(layout.pressedScreen(pointer: CGPoint(x: 1511, y: 500), edge: .right, screens: [screen]) == 0)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 0, y: 500), edge: .left, screens: [screen]) == 0)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 700, y: 982), edge: .top, screens: [screen]) == 0)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 700, y: 0.5), edge: .bottom, screens: [screen]) == 0)
    }

    @Test func aPointerMerelyNearTheEdgeDoesNot() {
        #expect(layout.pressedScreen(pointer: CGPoint(x: 1500, y: 500), edge: .right, screens: [screen]) == nil)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 8, y: 500), edge: .left, screens: [screen]) == nil)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 700, y: 970), edge: .top, screens: [screen]) == nil)
    }

    @Test func onlyTheChosenEdgeCounts() {
        let atRight = CGPoint(x: 1511, y: 500)
        #expect(layout.pressedScreen(pointer: atRight, edge: .left, screens: [screen]) == nil)
        #expect(layout.pressedScreen(pointer: atRight, edge: .top, screens: [screen]) == nil)
        #expect(layout.pressedScreen(pointer: atRight, edge: .bottom, screens: [screen]) == nil)
    }

    @Test func cornersAreLeftToMacOS() {
        // Hot corners, the Apple menu, the clock.
        #expect(layout.pressedScreen(pointer: CGPoint(x: 1511, y: 981), edge: .right, screens: [screen]) == nil)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 1511, y: 10), edge: .right, screens: [screen]) == nil)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 20, y: 982), edge: .top, screens: [screen]) == nil)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 1500, y: 0), edge: .bottom, screens: [screen]) == nil)
    }

    @Test func anEdgeSharedWithAnotherDisplayIsNotAnEdge() {
        let second = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let screens = [screen, second]
        // Between the two displays the pointer just crosses over…
        #expect(layout.pressedScreen(pointer: CGPoint(x: 1511, y: 500), edge: .right, screens: screens) == nil)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 1512, y: 500), edge: .left, screens: screens) == nil)
        // …the outer edges still work, each on its own display.
        #expect(layout.pressedScreen(pointer: CGPoint(x: 3431, y: 500), edge: .right, screens: screens) == 1)
        #expect(layout.pressedScreen(pointer: CGPoint(x: 0, y: 500), edge: .left, screens: screens) == 0)
        // The taller display's top edge, past where the smaller one ends.
        #expect(layout.pressedScreen(pointer: CGPoint(x: 2400, y: 1080), edge: .top, screens: screens) == 1)
    }
}

// MARK: - Where the drawer goes

@Suite struct DrawerLayoutTests {

    let layout = DrawerLayout()
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    /// Menu bar on top, Dock at the bottom.
    let visible = CGRect(x: 0, y: 70, width: 1512, height: 875)

    @Test func sideDrawersAreTallAndTopOnesAreWide() {
        for size in DrawerSize.allCases {
            let side = size.dimensions(on: .right)
            let top = size.dimensions(on: .top)
            #expect(side.height > 0 && side.width > 0)
            #expect(size.dimensions(on: .left) == side)
            #expect(size.dimensions(on: .bottom) == top)
            #expect(top.width > top.height)
        }
        #expect(DrawerSize.small.dimensions(on: .right).width < DrawerSize.large.dimensions(on: .right).width)
    }

    @Test func restsAgainstItsEdgeWithAGap() {
        let size = layout.size(.medium, edge: .right, visible: visible)
        let pointer = CGPoint(x: 1511, y: 500)

        let right = layout.shownFrame(size: size, edge: .right, pointer: pointer, visible: visible)
        #expect(right.maxX == visible.maxX - layout.gap)
        #expect(right.size == size)

        let left = layout.shownFrame(size: size, edge: .left, pointer: CGPoint(x: 0, y: 500), visible: visible)
        #expect(left.minX == visible.minX + layout.gap)

        let wide = layout.size(.medium, edge: .top, visible: visible)
        let top = layout.shownFrame(size: wide, edge: .top, pointer: CGPoint(x: 700, y: 982), visible: visible)
        #expect(top.maxY == visible.maxY - layout.gap)
        let bottom = layout.shownFrame(size: wide, edge: .bottom, pointer: CGPoint(x: 700, y: 0), visible: visible)
        #expect(bottom.minY == visible.minY + layout.gap)
    }

    @Test func comesOutWhereThePointerIs() {
        let size = layout.size(.small, edge: .right, visible: visible)
        let frame = layout.shownFrame(size: size, edge: .right, pointer: CGPoint(x: 1511, y: 500), visible: visible)
        #expect(frame.midY == 500)

        let wide = layout.size(.small, edge: .top, visible: visible)
        let top = layout.shownFrame(size: wide, edge: .top, pointer: CGPoint(x: 700, y: 982), visible: visible)
        #expect(top.midX == 700)
    }

    @Test func neverLeavesTheUsableArea() {
        let size = layout.size(.medium, edge: .right, visible: visible)
        for y in [CGFloat(80), 300, 900] {
            let frame = layout.shownFrame(size: size, edge: .right, pointer: CGPoint(x: 1511, y: y), visible: visible)
            #expect(frame.minY >= visible.minY + layout.margin)
            #expect(frame.maxY <= visible.maxY - layout.margin)
        }
        let wide = layout.size(.large, edge: .bottom, visible: visible)
        for x in [CGFloat(80), 756, 1440] {
            let frame = layout.shownFrame(size: wide, edge: .bottom, pointer: CGPoint(x: x, y: 0), visible: visible)
            #expect(frame.minX >= visible.minX + layout.margin)
            #expect(frame.maxX <= visible.maxX - layout.margin)
        }
    }

    @Test func shrinksOnASmallScreen() {
        let small = CGRect(x: 0, y: 40, width: 1024, height: 600)
        let side = layout.size(.large, edge: .left, visible: small)
        #expect(side.height == 600 - 2 * layout.margin)
        #expect(side.width == 760)
        let top = layout.size(.large, edge: .top, visible: small)
        #expect(top.width == 1024 - 2 * layout.margin)

        let frame = layout.shownFrame(size: side, edge: .left, pointer: CGPoint(x: 0, y: 300), visible: small)
        #expect(small.contains(frame))
    }

    @Test func hidesCompletelyPastItsEdge() {
        let size = layout.size(.medium, edge: .right, visible: visible)
        for edge in ScreenEdge.allCases {
            let dims = layout.size(.medium, edge: edge, visible: visible)
            let shown = layout.shownFrame(size: dims, edge: edge, pointer: CGPoint(x: 756, y: 500), visible: visible)
            let hidden = layout.hiddenFrame(shown: shown, edge: edge, screen: screen)
            #expect(!hidden.intersects(screen))
            #expect(hidden.size == shown.size)
            // It only travels across its edge, never along it.
            if edge.isVertical {
                #expect(hidden.minY == shown.minY)
            } else {
                #expect(hidden.minX == shown.minX)
            }
        }
        #expect(size.width == 600)
    }

    @Test func thePointerAtTheEdgeIsStillWithTheDrawer() {
        for (edge, pointer) in [
            (ScreenEdge.right, CGPoint(x: 1511, y: 500)), (.left, CGPoint(x: 0, y: 500)),
            (.top, CGPoint(x: 700, y: 982)), (.bottom, CGPoint(x: 700, y: 0))
        ] {
            let dims = layout.size(.medium, edge: edge, visible: visible)
            let shown = layout.shownFrame(size: dims, edge: edge, pointer: pointer, visible: visible)
            let keep = layout.keepRect(shown: shown, edge: edge, screen: screen)
            #expect(keep.contains(pointer), "pointer at the \(edge) edge")
            #expect(keep.contains(CGPoint(x: shown.midX, y: shown.midY)))
        }
    }

    @Test func farFromTheDrawerIsAway() {
        let dims = layout.size(.medium, edge: .right, visible: visible)
        let shown = layout.shownFrame(size: dims, edge: .right, pointer: CGPoint(x: 1511, y: 500), visible: visible)
        let keep = layout.keepRect(shown: shown, edge: .right, screen: screen)
        #expect(!keep.contains(CGPoint(x: shown.minX - 40, y: 500)))
        #expect(!keep.contains(CGPoint(x: shown.midX, y: shown.maxY + 40)))
        // A little slack, so brushing the border does not close it.
        #expect(keep.contains(CGPoint(x: shown.minX - 5, y: 500)))
    }
}

// MARK: - When it opens and closes

@Suite struct DrawerTrackerTests {

    typealias Input = DrawerTracker.Input

    let atEdge = Input(pressingEdge: true, insideDrawer: true)
    let inside = Input(insideDrawer: true)
    let away = Input()

    /// A tracker whose drawer has just been opened by the pointer.
    func opened() -> DrawerTracker {
        var tracker = DrawerTracker(dwell: 0.2, linger: 0.3)
        _ = tracker.update(Input(pressingEdge: true), at: 0)
        #expect(tracker.update(atEdge, at: 0.25) == .show)
        return tracker
    }

    @Test func opensAfterRestingAgainstTheEdge() {
        var tracker = DrawerTracker(dwell: 0.2, linger: 0.3)
        #expect(tracker.update(Input(pressingEdge: true), at: 10) == nil)
        #expect(tracker.update(Input(pressingEdge: true), at: 10.1) == nil)
        #expect(!tracker.isOut)
        #expect(tracker.update(Input(pressingEdge: true), at: 10.25) == .show)
        #expect(tracker.isOut)
        // Only once.
        #expect(tracker.update(atEdge, at: 10.3) == nil)
    }

    @Test func aPointerThatOnlyBrushesTheEdgeDoesNotOpenIt() {
        var tracker = DrawerTracker(dwell: 0.2, linger: 0.3)
        #expect(tracker.update(Input(pressingEdge: true), at: 0) == nil)
        #expect(tracker.update(away, at: 0.1) == nil)
        #expect(tracker.update(away, at: 5) == nil)
        // Coming back starts the wait again from zero.
        #expect(tracker.update(Input(pressingEdge: true), at: 5.0) == nil)
        #expect(tracker.update(Input(pressingEdge: true), at: 5.1) == nil)
        #expect(tracker.update(Input(pressingEdge: true), at: 5.25) == .show)
    }

    @Test func aDragThatReachesTheEdgeDoesNotOpenIt() {
        var tracker = DrawerTracker(dwell: 0.2, linger: 0.3)
        let dragging = Input(pressingEdge: true, buttonDown: true)
        #expect(tracker.update(dragging, at: 0) == nil)
        #expect(tracker.update(dragging, at: 1) == nil)
        #expect(tracker.update(dragging, at: 2) == nil)
        #expect(!tracker.isOut)
        // Pressing the button during the wait cancels it too.
        #expect(tracker.update(Input(pressingEdge: true), at: 3) == nil)
        #expect(tracker.update(dragging, at: 3.1) == nil)
        #expect(tracker.update(Input(pressingEdge: true), at: 3.25) == nil)
        #expect(!tracker.isOut)
    }

    @Test func withNoDwellItOpensAtOnce() {
        var tracker = DrawerTracker(dwell: 0, linger: 0.3)
        #expect(tracker.update(Input(pressingEdge: true), at: 0) == .show)
    }

    @Test func staysOutWhileThePointerIsOnIt() {
        var tracker = opened()
        for time in stride(from: 0.3, to: 20, by: 0.5) {
            #expect(tracker.update(inside, at: time) == nil)
        }
        #expect(tracker.isOut)
    }

    @Test func goesBackOnceThePointerHasMovedAway() {
        var tracker = opened()
        #expect(tracker.update(away, at: 1.0) == nil)
        #expect(tracker.update(away, at: 1.2) == nil)
        #expect(tracker.isOut)
        #expect(tracker.update(away, at: 1.35) == .hide)
        #expect(!tracker.isOut)
        #expect(tracker.update(away, at: 2) == nil)
    }

    @Test func comingBackInTimeKeepsItOut() {
        var tracker = opened()
        #expect(tracker.update(away, at: 1.0) == nil)
        #expect(tracker.update(inside, at: 1.2) == nil)
        #expect(tracker.update(inside, at: 5) == nil)
        #expect(tracker.isOut)
        // The next excursion gets the full wait again.
        #expect(tracker.update(away, at: 6.0) == nil)
        #expect(tracker.update(away, at: 6.29) == nil)
        #expect(tracker.update(away, at: 6.35) == .hide)
    }

    @Test func aPinnedDrawerStaysOut() {
        var tracker = opened()
        let pinnedAway = Input(pinned: true)
        #expect(tracker.update(pinnedAway, at: 1) == nil)
        #expect(tracker.update(pinnedAway, at: 100) == nil)
        #expect(tracker.isOut)
        // Unpinned with the pointer elsewhere: it goes back after the usual wait.
        #expect(tracker.update(away, at: 101) == nil)
        #expect(tracker.update(away, at: 101.35) == .hide)
    }

    @Test func aSelectionDraggedOutsideDoesNotCloseIt() {
        var tracker = opened()
        let dragging = Input(buttonDown: true)
        #expect(tracker.update(dragging, at: 1) == nil)
        #expect(tracker.update(dragging, at: 9) == nil)
        #expect(tracker.isOut)
    }

    @Test func anOpenMenuKeepsItOut() {
        var tracker = opened()
        let menu = Input(menuOpen: true)
        #expect(tracker.update(menu, at: 1) == nil)
        #expect(tracker.update(menu, at: 9) == nil)
        #expect(tracker.isOut)
    }

    @Test func openedFromTheKeyboardItWaitsForThePointer() {
        var tracker = DrawerTracker(dwell: 0.2, linger: 0.3)
        #expect(tracker.open(held: true) == .show)
        // The pointer is somewhere else: that is not "moving away".
        #expect(tracker.update(away, at: 1) == nil)
        #expect(tracker.update(away, at: 60) == nil)
        #expect(tracker.isOut)
        // Once it has come in, leaving closes the drawer as usual.
        #expect(tracker.update(inside, at: 61) == nil)
        #expect(tracker.update(away, at: 62) == nil)
        #expect(tracker.update(away, at: 62.35) == .hide)
    }

    @Test func openAndCloseAreIdempotent() {
        var tracker = DrawerTracker(dwell: 0.2, linger: 0.3)
        #expect(tracker.close() == nil)
        #expect(tracker.open(held: true) == .show)
        #expect(tracker.open(held: true) == nil)
        #expect(tracker.close() == .hide)
        #expect(tracker.close() == nil)
        #expect(!tracker.held)
    }
}
