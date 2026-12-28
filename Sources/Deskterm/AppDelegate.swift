//
//  AppDelegate.swift
//  Deskterm
//
//  Owns the app lifecycle and the desktop widget; the edge drawer has its
//  own controller. The Dock icon opens the Settings window (and can be
//  turned off there); the same choices are in the right-click menus
//  (AppDelegate+Menu.swift).
//

import AppKit
import DesktermKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    /// The desktop widget.
    private(set) var panel: TerminalPanel!
    private(set) var widget: WidgetView!
    var terminal: ShellTerminalView { widget.terminal }
    private var stripRefreshPending = false

    /// The terminal that grows out of a screen edge.
    private(set) var drawer: DrawerController!

    let settings = Settings.shared
    private let grid = WidgetGrid.native

    /// Set by the hot key: the widget is temporarily above every window.
    private(set) var summoned = false
    private var hotKey: HotKey?

    var idle = IdleTracker(timeout: nil, now: 0)
    private var idleTimer: Timer?

    private var snapWork: DispatchWorkItem?
    private var suppressSnap = false

    private(set) lazy var settingsWindow = SettingsWindowController(app: self)

    let widgetMenu = NSMenu()
    let drawerMenu = NSMenu()
    /// The terminal the open menu belongs to.
    var menuTerminal: ShellTerminalView?

    /// Set when the app runs its scripted self-test (see SelfTest.swift).
    var selfTestDirectory: URL?
    /// Set when the app is only posing for screenshots (see SelfTest.swift).
    var pose: [String]?
    /// A scripted run leaves the user's shortcut, pointer and saved
    /// position alone.
    var isScriptedRun: Bool { selfTestDirectory != nil || pose != nil }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let path = ProcessInfo.processInfo.environment["DESKTERM_SELFTEST"], !path.isEmpty {
            selfTestDirectory = URL(fileURLWithPath: path, isDirectory: true)
        }
        pose = ProcessInfo.processInfo.environment["DESKTERM_DEMO"]?
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }

        // A scripted run stays out of the Dock: it is not the user's app.
        NSApp.setActivationPolicy(settings.showInDock && !isScriptedRun ? .regular : .accessory)
        NSApp.mainMenu = makeMainMenu()

        setUpPanel()
        setUpDrawer()
        if let directory = selfTestDirectory {
            let environment = selfTestShellEnvironment(in: directory)
            terminal.extraEnvironment = environment
            drawer.terminal.extraEnvironment = environment
        }
        terminal.startShell()
        drawer.terminal.startShell()
        startIdleTimer()
        registerHotKey()
        if !isScriptedRun {
            drawer.startWatchingPointer()
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )

        // First run: register as a login item, so the widget is simply
        // *there* after every reboot, like a native desktop widget.
        if isBundledApp, UserDefaults.standard.object(forKey: "didSetupLoginItem") == nil {
            UserDefaults.standard.set(true, forKey: "didSetupLoginItem")
            try? SMAppService.mainApp.register()
        }

        if selfTestDirectory != nil {
            runSelfTest()
        } else if let pose {
            strikePose(pose)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// A click on the Dock icon, or launching Deskterm again while it is
    /// running (Spotlight, Launchpad): the Settings window, where both
    /// terminals can be turned on and off.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func showSettings() {
        settingsWindow.show()
    }

    /// With or without the Dock icon. Without it the app is still there:
    /// launching it again opens the Settings window.
    func setShowsInDock(_ visible: Bool) {
        settings.showInDock = visible
        NSApp.setActivationPolicy(visible ? .regular : .accessory)
        // Leaving the Dock takes the app out of the foreground, and the
        // window the switch is in along with it: bring it back.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.settingsWindow.window.isVisible else { return }
            self.settingsWindow.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        terminal.terminate()
        drawer.terminal.terminate()
    }

    /// True when running from Deskterm.app (not the bare binary used in tests).
    var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil && !isScriptedRun
    }

    // MARK: - Panel

    private func setUpPanel() {
        let size = settings.widgetSize.dimensions
        panel = TerminalPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // ⌘H hides the Settings window, not the desktop widget.
        panel.canHide = false
        panel.delegate = self
        panel.onUserActivity = { [weak self] in self?.noteActivity() }
        panel.onCommandKey = { [weak self] key in
            guard let self else { return false }
            return self.handleCommandKey(key, in: self.terminal)
        }
        applyPlacement()

        widget = WidgetView(frame: NSRect(origin: .zero, size: size))
        panel.contentView = widget
        panel.initialFirstResponder = terminal

        terminal.onOutput = { [weak self] in
            self?.noteActivity()
            self?.scheduleStripRefresh()
        }
        widget.rain.onWake = { [weak self] in
            guard let self else { return }
            self.panel.makeFirstResponder(self.terminal)
        }

        widgetMenu.delegate = self
        terminal.menu = widgetMenu
        widget.rain.menu = widgetMenu

        // Remember where the user put it (not during the self-test).
        let hadSavedFrame: Bool
        if !isScriptedRun {
            hadSavedFrame = UserDefaults.standard.string(forKey: "NSWindow Frame DesktermWidget") != nil
            panel.setFrameAutosaveName("DesktermWidget")
        } else {
            hadSavedFrame = false
        }
        if !hadSavedFrame || !isOnSomeScreen(panel.frame) {
            placeDefault()
        }

        // Enforce the chosen fixed size and settle into the native grid.
        applyWidgetSize(settings.widgetSize, animate: false)

        // Snap into the grid whenever a drag ends, like real widgets do.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            self?.scheduleSnap()
        }

        if settings.showWidget {
            panel.orderFrontRegardless()
        }
        panel.makeFirstResponder(terminal)
    }

    /// Puts the widget on the desktop or takes it away. Its shell keeps
    /// running either way.
    func setWidgetVisible(_ visible: Bool) {
        settings.showWidget = visible
        if visible {
            applyPlacement()
            panel.orderFrontRegardless()
        } else {
            summoned = false
            panel.orderOut(nil)
        }
        settingsWindow.refresh()
    }

    // MARK: - Edge drawer

    private func setUpDrawer() {
        drawer = DrawerController(edge: settings.drawerEdge, size: settings.drawerSize)
        drawer.panel.onCommandKey = { [weak self] key in
            guard let self else { return false }
            return self.handleCommandKey(key, in: self.drawer.terminal)
        }
        drawerMenu.delegate = self
        drawer.terminal.menu = drawerMenu
    }

    func setDrawerEdge(_ edge: ScreenEdge?) {
        settings.drawerEdge = edge
        drawer.edge = edge
        settingsWindow.refresh()
    }

    /// On: back on the edge it was on. Off: the pointer at the edge of the
    /// screen means nothing to Deskterm any more.
    func setDrawerEnabled(_ enabled: Bool) {
        setDrawerEdge(enabled ? settings.lastDrawerEdge : nil)
    }

    func setDrawerSize(_ size: DrawerSize) {
        settings.drawerSize = size
        drawer.size = size
        settingsWindow.refresh()
    }

    /// Desktop-widget placement: above macOS's own desktop widgets (+3; they
    /// sit at +2) yet far below every normal window. While summoned, or with
    /// "Keep on Top", the widget rides above all windows instead.
    func applyPlacement() {
        guard let panel else { return }
        if summoned || settings.keepOnTop {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        }
    }

    private func isOnSomeScreen(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
    }

    /// Default home: the grid slot nearest the bottom-right corner.
    private func placeDefault() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = grid.defaultFrame(
            size: settings.widgetSize.dimensions, visible: screen.visibleFrame, in: screen.frame
        )
        setFrameQuietly(frame, animate: false)
    }

    @objc private func screensChanged() {
        // A display went away: don't leave the widget stranded off screen.
        if !isOnSomeScreen(panel.frame) {
            placeDefault()
        } else {
            snapNow()
        }
    }

    // MARK: - Fixed sizes

    func setWidgetSize(_ size: WidgetSize) {
        settings.widgetSize = size
        // No animation: every intermediate width would make the shell
        // redraw its prompt, leaving a trail of half-wrapped copies.
        applyWidgetSize(size, animate: false)
        settingsWindow.refresh()
    }

    /// A size for this run only, without touching the stored choice.
    func applyPosedWidgetSize(_ size: WidgetSize) {
        applyWidgetSize(size, animate: false)
    }

    private func applyWidgetSize(_ size: WidgetSize, animate: Bool) {
        let dims = size.dimensions
        var frame = panel.frame
        let topY = frame.maxY
        frame.size = dims
        frame.origin.y = topY - dims.height
        setFrameQuietly(snappedToGrid(frame), animate: animate)
    }

    // MARK: - Native grid snapping

    private func snappedToGrid(_ frame: NSRect) -> NSRect {
        // The screen the widget is mostly on, not just the one it started on.
        let screen = NSScreen.screens.max { a, b in
            a.frame.intersection(frame).area < b.frame.intersection(frame).area
        } ?? NSScreen.main
        guard let screen else { return frame }
        return grid.snapped(frame, in: screen.frame)
    }

    private func scheduleSnap() {
        guard !suppressSnap else { return }
        snapWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.snapNow() }
        snapWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func snapNow() {
        // Wait for the mouse button: don't yank the widget mid-drag.
        guard NSEvent.pressedMouseButtons == 0 else { return scheduleSnap() }
        let target = snappedToGrid(panel.frame)
        guard target != panel.frame else { return }
        setFrameQuietly(target, animate: true)
    }

    private func setFrameQuietly(_ frame: NSRect, animate: Bool) {
        suppressSnap = true
        panel.setFrame(frame, display: true, animate: animate)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.suppressSnap = false
        }
    }

    // MARK: - Focus

    func windowDidBecomeKey(_ notification: Notification) {
        widget.setFocused(true)
    }

    func windowDidResignKey(_ notification: Notification) {
        widget.setFocused(false)
        // Summoned with the hot key, then the user clicked elsewhere:
        // sink back onto the desktop.
        if summoned {
            summoned = false
            applyPlacement()
        }
    }

    // MARK: - Hot key: bring the widget up, send it back

    private func registerHotKey() {
        guard !isScriptedRun else { return }
        hotKey = HotKey(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers) { [weak self] in
            self?.bringUpTerminal()
        }
        if hotKey == nil {
            NSLog("Deskterm: the shortcut %@ is taken by another app", hotKeyDescription)
        }
    }

    var hotKeyDescription: String {
        HotKey.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
    }

    /// The shortcut gives you a terminal now: the widget when it is on the
    /// desktop, otherwise the drawer. Pressed again, it sends it back.
    func bringUpTerminal() {
        if settings.showWidget {
            toggleSummon()
        } else {
            drawer.toggle()
        }
    }

    func toggleSummon() {
        if panel.isKeyWindow {
            dismiss()
        } else {
            summon()
        }
    }

    /// Above every window, with the keyboard.
    func summon() {
        summoned = true
        applyPlacement()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(terminal)
        noteActivity()
    }

    /// Back onto the desktop, keyboard returned to the app in front.
    func dismiss() {
        summoned = false
        applyPlacement()
        // A non-activating panel only lets go of the keyboard when it is
        // taken off screen; put it straight back, without the key status.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    // MARK: - Idle animation

    private func startIdleTimer() {
        idle = IdleTracker(timeout: settings.idleTimeout, now: ProcessInfo.processInfo.systemUptime)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkIdle()
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func checkIdle() {
        guard panel.isVisible,
              !widget.rain.isRaining,
              idle.isIdle(at: ProcessInfo.processInfo.systemUptime),
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return }
        widget.rain.start()
    }

    /// Reads where the widget's shell is and what is running, for its strip.
    /// New output is the cue, and a burst of it asks only once.
    private func scheduleStripRefresh() {
        guard !stripRefreshPending else { return }
        stripRefreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.stripRefreshPending = false
            let program = self.terminal.foregroundProgram
            self.widget.setLocation(
                directory: self.terminal.workingDirectory,
                program: program,
                isShell: program == nil || program == self.terminal.shellName
            )
        }
    }

    /// A key, a click, or new output: the widget is in use.
    func noteActivity() {
        idle.noteActivity(at: ProcessInfo.processInfo.systemUptime)
        if widget.rain.isRaining {
            widget.rain.stop()
        }
    }

    func setIdleTimeout(_ timeout: TimeInterval?) {
        settings.idleTimeout = timeout
        idle.timeout = timeout
        noteActivity()
        settingsWindow.refresh()
    }

    // MARK: - ⌘ shortcuts (a terminal has the keyboard, not the app's menu bar)

    private func handleCommandKey(_ key: String, in terminal: ShellTerminalView) -> Bool {
        switch key {
        case "c":
            guard terminal.selection.active else { return false }
            terminal.copy(self)
        case "v":
            terminal.paste(self)
        case "a":
            terminal.selectAll(self)
        case "k":
            clearScreen(of: terminal)
        case "+", "=":
            changeFontSize(of: terminal, by: 1)
        case "-":
            changeFontSize(of: terminal, by: -1)
        case "0":
            resetFontSize(of: terminal)
        case ",":
            showSettings()
        default:
            return false
        }
        return true
    }

    func clearScreen(of terminal: ShellTerminalView) {
        // ⌃L: the shell clears the screen and redraws its prompt.
        terminal.send(txt: "\u{0C}")
    }

    /// The widget and the drawer each remember their own text size.
    func changeFontSize(of terminal: ShellTerminalView, by delta: CGFloat) {
        let current = terminal === drawer.terminal ? settings.drawerFontSize : settings.fontSize
        setFontSize(current + delta, of: terminal)
    }

    func resetFontSize(of terminal: ShellTerminalView) {
        let size = terminal === drawer.terminal ? Settings.defaultDrawerFontSize : Settings.defaultFontSize
        setFontSize(size, of: terminal)
    }

    private func setFontSize(_ size: CGFloat, of terminal: ShellTerminalView) {
        let clamped = min(max(size, Settings.fontSizeRange.lowerBound), Settings.fontSizeRange.upperBound)
        if terminal === drawer.terminal {
            settings.drawerFontSize = clamped
        } else {
            settings.fontSize = clamped
        }
        terminal.setFontSize(clamped)
    }

    // MARK: - Launch at login

    var launchesAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Deskterm: launch-at-login toggle failed: \(error)")
        }
        settingsWindow.refresh()
    }
}

private extension NSRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
