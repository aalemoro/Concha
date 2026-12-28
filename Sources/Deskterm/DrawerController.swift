//
//  DrawerController.swift
//  Deskterm
//
//  The edge drawer: a second terminal that waits in a screen edge. Rest the
//  pointer against that edge and a short seam lights up under it, then
//  swells into the terminal, with the keyboard; move the pointer away and
//  the terminal sinks back into the edge. Its shell keeps running while it
//  is hidden, so it comes back exactly as it was left.
//
//  The window never moves and never changes size while this happens: only
//  the outline that uncovers the terminal does (see DrawerBloom).
//
//  Watching the pointer costs nothing at rest: the app listens for mouse
//  movement (macOS delivers it to any app; no permission is involved, unlike
//  for keys, which Deskterm never listens to) and the rule in DesktermKit
//  decides. A timer only runs while the drawer is arming or out.
//
//  Deskterm has no Dock icon and often no window in sight (the widget is
//  under everything, or on another space): the profile of an app macOS may
//  put to sleep ("App Nap"), holding its timers back. So while the drawer
//  is arming, out or moving, the app tells the system the user is waiting.
//

import AppKit
import DesktermKit

final class DrawerController: NSObject, NSWindowDelegate {

    let panel: DrawerPanel
    let view: DrawerView
    var terminal: ShellTerminalView { view.terminal }

    /// The edge the drawer comes out of; `nil` turns it off.
    var edge: ScreenEdge? {
        didSet {
            guard edge != oldValue else { return }
            close(animated: false)
            updateListening()
        }
    }

    var size: DrawerSize {
        didSet {
            guard size != oldValue, tracker.isOut else { return }
            place(animated: false)
        }
    }

    /// Pinned: it stays out until unpinned, wherever the pointer goes.
    var pinned = false {
        didSet {
            view.setPinned(pinned)
            evaluate()
        }
    }

    /// A menu of the drawer is open: the pointer leaving it means nothing.
    var menuOpen = false {
        didSet { evaluate() }
    }

    /// Coming out, the drawer takes the keyboard: that is the point of it.
    /// The self-test checks that once and then turns it off, so a test run
    /// does not keep taking the keyboard from whoever is using the Mac.
    var takesKeyboard = true

    /// Where the pointer is and which buttons are held. The self-test
    /// replaces these to drive the drawer without touching the real pointer.
    var pointerLocation: () -> NSPoint = { NSEvent.mouseLocation }
    var pressedButtons: () -> Int = { NSEvent.pressedMouseButtons }

    private(set) var tracker = DrawerTracker()
    private let layout = DrawerLayout()
    private let bloom = DrawerBloom()

    /// The geometry of the current (or last) appearance: where the drawer
    /// rests, and the window that holds it.
    private(set) var shownFrame = NSRect.zero
    private(set) var windowFrame = NSRect.zero
    private var keepRect = NSRect.zero
    private var shownEdge = ScreenEdge.right

    /// How far out the drawer is: 0 in the edge, 1 at rest.
    private(set) var openness: CGFloat = 0
    /// How lit the seam on the edge is.
    private var seam: CGFloat = 0
    /// Where along the edge it grows from, in the view's coordinates.
    private var anchor: CGFloat = 0
    /// On screen as a lit seam only: the pointer is resting on the edge and
    /// the drawer has not opened yet.
    private var hinting = false

    private enum Motion {
        case hinting(start: TimeInterval)
        case fading(start: TimeInterval, from: CGFloat)
        case opening(start: TimeInterval, from: CGFloat)
        case closing(start: TimeInterval, from: CGFloat)
    }
    private var motion: Motion?

    /// Out, still, and exactly where it belongs.
    var isAtRest: Bool { tracker.isOut && motion == nil && openness == 1 }

    private var watchesPointer = false
    private var sawPointerMove = false
    private var globalMonitor: Any?
    private var localMonitor: Any?
    /// Runs only while the drawer is arming or out.
    private var followTimer: Timer?
    private var animationTimer: Timer?
    private var locationWork: DispatchWorkItem?
    /// Held while a timer of the drawer has to be on time.
    private var activity: NSObjectProtocol?

    var isOut: Bool { tracker.isOut }

    // MARK: - Setup

    init(edge: ScreenEdge?, size: DrawerSize) {
        self.edge = edge
        self.size = size

        let startEdge = edge ?? .right
        let body = NSRect(origin: .zero, size: size.dimensions(on: startEdge))
        let window = DrawerLayout().windowFrame(shown: body, edge: startEdge)
        let frame = NSRect(origin: .zero, size: window.size)
        panel = DrawerPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        view = DrawerView(frame: frame)
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The view casts the shadow itself, following its own outline.
        panel.hasShadow = false
        // The window is larger than the drawer: it must hear the pointer
        // cross from one into the other to know which clicks are its own.
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.canHide = false
        panel.movesWithCommandDrag = false
        panel.isMovable = false
        // Above the windows of every app and every full-screen space, but
        // below the menu bar and the Dock.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.delegate = self
        panel.contentView = view
        panel.initialFirstResponder = terminal
        // Lay the terminal out before its shell starts: a shell that is
        // born at one width and resized a moment later leaves the mark of
        // an unfinished line at the top of the screen.
        view.configure(edge: startEdge, body: body.offsetBy(dx: -window.minX, dy: -window.minY))
        view.layoutSubtreeIfNeeded()

        view.onTogglePin = { [weak self] in
            guard let self else { return }
            self.pinned.toggle()
        }
        view.onClose = { [weak self] in
            guard let self else { return }
            self.pinned = false
            self.close(animated: true)
        }
        terminal.onOutput = { [weak self] in self?.scheduleLocationRefresh() }

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    deinit {
        stopListening()
        followTimer?.invalidate()
        animationTimer?.invalidate()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        NotificationCenter.default.removeObserver(self)
    }

    /// Starts watching the real pointer. Not called by the self-test, which
    /// feeds the drawer a pointer of its own.
    func startWatchingPointer() {
        watchesPointer = true
        updateListening()
    }

    // MARK: - The rule

    /// Looks at the pointer and lets the rule decide.
    func evaluate() {
        let pointer = pointerLocation()
        let pressing = edge.map {
            layout.pressedScreen(pointer: pointer, edge: $0, screens: NSScreen.screens.map(\.frame)) != nil
        } ?? false
        let input = DrawerTracker.Input(
            pressingEdge: pressing,
            insideDrawer: tracker.isOut && keepRect.contains(pointer),
            buttonDown: pressedButtons() != 0,
            pinned: pinned,
            menuOpen: menuOpen
        )
        perform(tracker.update(input, at: ProcessInfo.processInfo.systemUptime))
        updateHint(pointer: pointer)
        claimClicks(pointer: pointer)
        updatePace()
    }

    /// The window holds more than the drawer: its shadow, the room it lands
    /// in. A click there belongs to whatever is underneath, so the window
    /// only takes the mouse while the pointer is on the drawer itself.
    private func claimClicks(pointer: NSPoint) {
        guard panel.isVisible else { return }
        let onDrawer = tracker.isOut && !hinting && shownFrame.contains(pointer)
        if panel.ignoresMouseEvents == onDrawer {
            panel.ignoresMouseEvents = !onDrawer
        }
    }

    /// While the pointer rests on the edge and the drawer has yet to open,
    /// a seam lights up under it: the edge answering.
    private func updateHint(pointer: NSPoint) {
        switch tracker.phase {
        case .arming:
            if hinting, case .fading = motion {
                start(.hinting(start: ProcessInfo.processInfo.systemUptime))
            } else if hinting {
                anchor = position(of: pointer)
                if motion == nil { render() }
            } else if !panel.isVisible {
                beginHint()
            }
        case .hidden:
            if hinting, motion.map({ if case .fading = $0 { return false } else { return true } }) ?? true {
                start(.fading(start: ProcessInfo.processInfo.systemUptime, from: seam))
            }
        case .shown, .leaving:
            break
        }
    }

    /// The keyboard shortcut: out and waiting for the pointer, or back in.
    func toggle() {
        if tracker.isOut {
            close(animated: true)
        } else {
            perform(tracker.open(held: true))
            updatePace()
        }
    }

    /// Sends the drawer back now.
    func close(animated: Bool) {
        let action = tracker.close()
        if action == .hide {
            conceal(animated: animated)
        } else if hinting {
            // Only the seam was showing.
            stopMotion()
            putAway()
        }
        updatePace()
    }

    private func perform(_ action: DrawerTracker.Action?) {
        switch action {
        case .show: place(animated: true)
        case .hide: conceal(animated: true)
        case nil: break
        }
    }

    // MARK: - Watching the pointer

    /// Listens for mouse movement while there is an edge to watch.
    private func updateListening() {
        stopListening()
        guard watchesPointer, edge != nil else { return }
        // Movement over other apps arrives through the global monitor,
        // movement over Deskterm's own windows through the local one.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.pointerMoved()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.pointerMoved()
            return event
        }
    }

    private func stopListening() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
    }

    private func pointerMoved() {
        if !sawPointerMove {
            // One line on the app's standard error, the first time: the way
            // to tell "the drawer never comes out" from "the app never
            // hears the pointer".
            sawPointerMove = true
            NSLog("Deskterm: following the pointer for the edge terminal")
        }
        // While the timer runs it already looks at the pointer 30 times a second.
        guard followTimer == nil else { return }
        evaluate()
    }

    /// Starts or stops the timer that follows the pointer once the drawer
    /// is arming or out (a pointer resting on the edge sends no more events).
    private func updatePace() {
        // A pinned drawer has nothing to decide until it is unpinned (and
        // unpinning looks at the pointer again by itself).
        let settled = pinned && tracker.phase == .shown && !tracker.held
        let needed = tracker.phase != .hidden && !settled
        if needed, followTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                self?.evaluate()
            }
            timer.tolerance = 0.01
            RunLoop.main.add(timer, forMode: .common)
            followTimer = timer
        } else if !needed, let timer = followTimer {
            timer.invalidate()
            followTimer = nil
        }
        updateActivity()
    }

    /// Asks the system to keep the app's timers on time while one of them
    /// matters, and lets it nap again afterwards.
    private func updateActivity() {
        let wanted = followTimer != nil || animationTimer != nil
        if wanted, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "The edge terminal is following the pointer"
            )
        } else if !wanted, let token = activity {
            ProcessInfo.processInfo.endActivity(token)
            activity = nil
        }
    }

    // MARK: - Out and back

    /// Works out where the drawer goes for the pointer's current position
    /// and gets the window and the terminal ready there, still unseen.
    private func layOut() {
        let pointer = pointerLocation()
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        // The edge being pressed; from the keyboard, the chosen edge of the
        // display the pointer is on.
        let targetEdge = edge ?? .right
        let pressed = layout.pressedScreen(pointer: pointer, edge: targetEdge, screens: screens.map(\.frame))
        let screen = pressed.map { screens[$0] }
            ?? screens.first { NSMouseInRect(pointer, $0.frame, false) }
            ?? NSScreen.main
            ?? screens[0]

        let dimensions = layout.size(size, edge: targetEdge, visible: screen.visibleFrame)
        shownEdge = targetEdge
        shownFrame = layout.shownFrame(size: dimensions, edge: targetEdge, pointer: pointer, visible: screen.visibleFrame)
        windowFrame = layout.windowFrame(shown: shownFrame, edge: targetEdge)
        keepRect = layout.keepRect(shown: shownFrame, edge: targetEdge, screen: screen.frame)

        if panel.frame != windowFrame {
            panel.setFrame(windowFrame, display: false)
        }
        // A new size reaches the shell here, while nothing of it shows.
        view.configure(edge: targetEdge, body: restingBody)
        view.layoutSubtreeIfNeeded()
        anchor = position(of: pointer)
    }

    /// Where the drawer rests, in the view's coordinates.
    private var restingBody: NSRect {
        shownFrame.offsetBy(dx: -windowFrame.minX, dy: -windowFrame.minY)
    }

    /// A point of the screen as a position along the drawer's edge, in the
    /// view's coordinates.
    private func position(of pointer: NSPoint) -> CGFloat {
        shownEdge.isVertical ? pointer.y - windowFrame.minY : pointer.x - windowFrame.minX
    }

    /// Lights the seam under the pointer. The window is on screen from here
    /// on, but all of it except the seam is still masked away, and it lets
    /// every click through.
    private func beginHint() {
        layOut()
        hinting = true
        openness = 0
        seam = 0
        render()
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        start(.hinting(start: ProcessInfo.processInfo.systemUptime))
    }

    /// Brings the drawer out with the keyboard.
    private func place(animated: Bool) {
        // Growing out of the seam that is already lit, it stays where the
        // seam is; otherwise it finds its place now.
        if hinting {
            anchor = position(of: pointerLocation())
        } else {
            layOut()
        }
        hinting = false
        panel.orderFrontRegardless()
        claimClicks(pointer: pointerLocation())
        if takesKeyboard {
            panel.makeKey()
        }
        panel.makeFirstResponder(terminal)
        refreshLocation()

        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            stopMotion()
            openness = 1
            seam = 1
            render()
            return
        }
        start(.opening(start: ProcessInfo.processInfo.systemUptime, from: openness))
    }

    private func conceal(animated: Bool) {
        guard panel.isVisible else { return }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            stopMotion()
            putAway()
            return
        }
        start(.closing(start: ProcessInfo.processInfo.systemUptime, from: openness))
    }

    /// Takes the window off screen: that is what hands the keyboard back to
    /// the app the user was in.
    private func putAway() {
        panel.orderOut(nil)
        hinting = false
        openness = 0
        seam = 0
        render()
    }

    // MARK: - Animation

    private func start(_ motion: Motion) {
        self.motion = motion
        guard animationTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            self.step()
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
        updateActivity()
    }

    private func stopMotion() {
        motion = nil
        animationTimer?.invalidate()
        animationTimer = nil
        updateActivity()
    }

    /// One frame of whatever the drawer is doing.
    private func step() {
        guard let motion else { return stopMotion() }
        let now = ProcessInfo.processInfo.systemUptime

        switch motion {
        case .hinting(let start):
            // The seam grows for as long as the pointer has to rest.
            let t = min(1, (now - start) / max(0.05, tracker.dwell))
            seam = max(seam, CGFloat(1 - (1 - t) * (1 - t)))
            if t >= 1 { stopMotion() }

        case .fading(let start, let from):
            let t = min(1, (now - start) / 0.12)
            seam = from * CGFloat(1 - t)
            if t >= 1 {
                stopMotion()
                putAway()
                return
            }

        case .opening(let start, let from):
            let elapsed = now - start
            openness = from + (1 - from) * bloom.opening(elapsed)
            seam = 1
            if elapsed >= bloom.openDuration {
                openness = 1
                stopMotion()
            }

        case .closing(let start, let from):
            let elapsed = now - start
            openness = bloom.closing(elapsed, from: from)
            // The seam is the last thing to go, and it goes out, not off.
            let t = elapsed / bloom.closeDuration
            seam = CGFloat(min(1, max(0, (1 - t) / 0.35)))
            if elapsed >= bloom.closeDuration {
                stopMotion()
                putAway()
                return
            }
        }
        render()
    }

    /// Draws the drawer as it is at this moment.
    private func render() {
        var leaving = false
        if case .closing = motion { leaving = true }
        let shape = bloom.shape(shown: restingBody, edge: shownEdge, anchor: anchor, openness: openness)
        view.render(
            shape,
            contentOpacity: bloom.contentOpacity(openness: openness, leaving: leaving),
            // The content rides the tab's leading side out of the edge, so
            // the start of every line is the first thing to show.
            drift: (1 - openness) * (shownEdge.isVertical ? shownFrame.width : shownFrame.height),
            seam: seam
        )
    }

    /// For pictures: holds the drawer still part of the way out.
    func hold(openness value: CGFloat) {
        stopMotion()
        openness = value
        seam = 1
        render()
    }

    /// For pictures: only the lit seam, as when the pointer rests on the edge.
    func holdHint() {
        stopMotion()
        layOut()
        hinting = true
        openness = 0
        seam = 1
        render()
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
    }

    // MARK: - Header

    private func scheduleLocationRefresh() {
        guard panel.isVisible, locationWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.locationWork = nil
            self?.refreshLocation()
        }
        locationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// Reads where the shell is and what is running, for the header.
    func refreshLocation() {
        let program = terminal.foregroundProgram
        view.setLocation(
            directory: terminal.workingDirectory,
            program: program,
            isShell: program == nil || program == terminal.shellName
        )
    }

    // MARK: - Window

    func windowDidBecomeKey(_ notification: Notification) {
        view.setFocused(true)
    }

    func windowDidResignKey(_ notification: Notification) {
        view.setFocused(false)
    }

    @objc private func screensChanged() {
        // This arrives for a display that came or went, but also every time
        // the Dock grows by an icon: only the first is a reason to go.
        guard tracker.isOut, !NSScreen.screens.contains(where: { $0.frame.contains(shownFrame) }) else { return }
        NSLog("Deskterm: the display the edge terminal was on is gone, closing it")
        close(animated: false)
    }
}
