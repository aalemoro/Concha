//
//  DrawerController.swift
//  Deskterm
//
//  The edge drawer: a second terminal that waits past a screen edge. Push
//  the pointer against that edge and it slides out with the keyboard; move
//  the pointer away and it slides back. Its shell keeps running while it is
//  hidden, so it comes back exactly as it was left.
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

    /// The geometry of the current (or last) appearance.
    private(set) var shownFrame = NSRect.zero
    private var hiddenFrame = NSRect.zero
    private var keepRect = NSRect.zero
    private var shownEdge = ScreenEdge.right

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

        let frame = NSRect(origin: .zero, size: size.dimensions(on: edge ?? .right))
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
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.canHide = false
        panel.movesWithCommandDrag = false
        panel.isMovable = false
        // Above the windows of every app and every full-screen space, but
        // below the menu bar and the Dock: it slides out from under them.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.delegate = self
        panel.contentView = view
        panel.initialFirstResponder = terminal
        // Lay the terminal out before its shell starts: a shell that is
        // born at one width and resized a moment later leaves the mark of
        // an unfinished line at the top of the screen.
        view.layoutSubtreeIfNeeded()

        view.onTogglePin = { [weak self] in
            guard let self else { return }
            self.pinned.toggle()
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
        updatePace()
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

    /// Works out where the drawer goes for the pointer's current position,
    /// then brings it there with the keyboard.
    private func place(animated: Bool) {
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
        hiddenFrame = layout.hiddenFrame(shown: shownFrame, edge: targetEdge, screen: screen.frame)
        keepRect = layout.keepRect(shown: shownFrame, edge: targetEdge, screen: screen.frame)

        if !panel.isVisible {
            // Sized while still out of sight, so the shell redraws unseen.
            panel.setFrame(hiddenFrame, display: true)
            panel.alphaValue = 0
        } else if panel.frame.size != dimensions {
            panel.setFrame(NSRect(origin: panel.frame.origin, size: dimensions), display: true)
        }

        panel.orderFrontRegardless()
        if takesKeyboard {
            panel.makeKey()
        }
        panel.makeFirstResponder(terminal)
        refreshLocation()

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !animated || reduceMotion {
            panel.setFrameOrigin(shownFrame.origin)
        }
        if !animated {
            stopAnimation()
            panel.alphaValue = 1
            return
        }
        animate(to: shownFrame.origin, alpha: 1, duration: 0.28, curve: Self.settle, completion: nil)
    }

    private func conceal(animated: Bool) {
        guard panel.isVisible else { return }
        let finish = { [weak self] in
            guard let self else { return }
            // Taking the panel off screen is what hands the keyboard back
            // to the app the user was in.
            self.panel.orderOut(nil)
            self.panel.alphaValue = 0
        }
        guard animated else {
            stopAnimation()
            finish()
            return
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let target = reduceMotion ? panel.frame.origin : hiddenFrame.origin
        animate(to: target, alpha: 0, duration: 0.15, curve: Self.depart, completion: finish)
    }

    // MARK: - Animation

    /// Eases out past the target by a hair and settles: a soft landing.
    private static func settle(_ t: Double) -> Double {
        let overshoot = 0.55
        let u = t - 1
        return 1 + (overshoot + 1) * u * u * u + overshoot * u * u
    }

    /// Leaves at once and keeps gathering speed. A curve that starts
    /// slowly would read as the drawer hesitating before it goes.
    private static func depart(_ t: Double) -> Double {
        0.45 * t + 0.55 * t * t
    }

    /// Moves the panel itself, frame by frame. Its size never changes, so
    /// the terminal inside is not redrawn while it travels.
    private func animate(
        to origin: NSPoint, alpha: CGFloat, duration: TimeInterval,
        curve: @escaping (Double) -> Double, completion: (() -> Void)?
    ) {
        stopAnimation()
        let fromOrigin = panel.frame.origin
        let fromAlpha = panel.alphaValue
        let start = ProcessInfo.processInfo.systemUptime

        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let t = min(1, (ProcessInfo.processInfo.systemUptime - start) / duration)
            let eased = CGFloat(curve(t))
            self.panel.setFrameOrigin(NSPoint(
                x: fromOrigin.x + (origin.x - fromOrigin.x) * eased,
                y: fromOrigin.y + (origin.y - fromOrigin.y) * eased
            ))
            // The fade runs ahead of the slide both ways: the drawer is
            // readable almost at once coming in, and gone before it has
            // finished travelling on the way out.
            let fade = alpha > fromAlpha ? min(1, CGFloat(t) * 2.5) : min(1, CGFloat(t) * 1.35)
            self.panel.alphaValue = fromAlpha + (alpha - fromAlpha) * fade
            if t >= 1 {
                self.stopAnimation()
                self.panel.setFrameOrigin(origin)
                self.panel.alphaValue = alpha
                completion?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
        updateActivity()
    }

    private func stopAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
        updateActivity()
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
