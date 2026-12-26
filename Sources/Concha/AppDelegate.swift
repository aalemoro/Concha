//
//  AppDelegate.swift
//  Concha
//
//  Owns the widget panel and the app lifecycle. No Dock icon, no menu bar
//  item: everything lives in the widget's right-click menu, and launching
//  the app again (Spotlight, Launchpad) brings the widget to the front.
//

import AppKit
import ConchaKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {

    private(set) var panel: ConchaPanel!
    private(set) var widget: WidgetView!
    var terminal: ShellTerminalView { widget.terminal }

    let settings = Settings.shared
    private let grid = WidgetGrid.native

    /// Set by the hot key: the widget is temporarily above every window.
    private(set) var summoned = false
    private var hotKey: HotKey?

    var idle = IdleTracker(timeout: nil, now: 0)
    private var idleTimer: Timer?

    private var snapWork: DispatchWorkItem?
    private var suppressSnap = false

    private let contextMenu = NSMenu()

    /// Set when the app runs its scripted self-test (see SelfTest.swift).
    var selfTestDirectory: URL?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if let path = ProcessInfo.processInfo.environment["CONCHA_SELFTEST"], !path.isEmpty {
            selfTestDirectory = URL(fileURLWithPath: path, isDirectory: true)
        }

        setUpPanel()
        if let directory = selfTestDirectory {
            terminal.extraEnvironment = selfTestShellEnvironment(in: directory)
        }
        terminal.startShell()
        startIdleTimer()
        registerHotKey()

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

        if selfTestDirectory != nil { runSelfTest() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Launching Concha again while it's running brings the widget forward —
    /// the way to find it when it is buried under windows.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        summon()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        terminal.terminate()
    }

    /// True when running from Concha.app (not the bare binary used in tests).
    private var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil && selfTestDirectory == nil
    }

    // MARK: - Panel

    private func setUpPanel() {
        let size = settings.widgetSize.dimensions
        panel = ConchaPanel(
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
        panel.delegate = self
        panel.onUserActivity = { [weak self] in self?.noteActivity() }
        panel.onCommandKey = { [weak self] key in self?.handleCommandKey(key) ?? false }
        applyPlacement()

        widget = WidgetView(frame: NSRect(origin: .zero, size: size))
        panel.contentView = widget
        panel.initialFirstResponder = terminal

        terminal.onOutput = { [weak self] in self?.noteActivity() }
        widget.rain.onWake = { [weak self] in
            guard let self else { return }
            self.panel.makeFirstResponder(self.terminal)
        }

        contextMenu.delegate = self
        terminal.menu = contextMenu
        widget.rain.menu = contextMenu

        // Remember where the user put it (not during the self-test).
        let hadSavedFrame: Bool
        if selfTestDirectory == nil {
            hadSavedFrame = UserDefaults.standard.string(forKey: "NSWindow Frame ConchaPanel") != nil
            panel.setFrameAutosaveName("ConchaPanel")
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

        panel.orderFrontRegardless()
        panel.makeFirstResponder(terminal)
    }

    /// Desktop-widget placement: above macOS's own desktop widgets (+3; they
    /// sit at +2) yet far below every normal window. While summoned, or with
    /// "Keep on Top", the widget rides above all windows instead.
    private func applyPlacement() {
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
        guard selfTestDirectory == nil else { return }
        hotKey = HotKey(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers) { [weak self] in
            self?.toggleSummon()
        }
        if hotKey == nil {
            NSLog("Concha: the shortcut %@ is taken by another app", hotKeyDescription)
        }
    }

    var hotKeyDescription: String {
        HotKey.describe(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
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
        guard !widget.rain.isRaining,
              idle.isIdle(at: ProcessInfo.processInfo.systemUptime),
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return }
        widget.rain.start()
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
    }

    // MARK: - ⌘ shortcuts (the widget has no menu bar)

    private func handleCommandKey(_ key: String) -> Bool {
        switch key {
        case "c":
            guard terminal.selection.active else { return false }
            terminal.copy(self)
        case "v":
            terminal.paste(self)
        case "a":
            terminal.selectAll(self)
        case "k":
            clearScreen()
        case "+", "=":
            changeFontSize(by: 1)
        case "-":
            changeFontSize(by: -1)
        case "0":
            setFontSize(Settings.defaultFontSize)
        default:
            return false
        }
        return true
    }

    private func clearScreen() {
        // ⌃L: the shell clears the screen and redraws its prompt.
        terminal.send(txt: "\u{0C}")
    }

    private func changeFontSize(by delta: CGFloat) {
        setFontSize(settings.fontSize + delta)
    }

    private func setFontSize(_ size: CGFloat) {
        let clamped = min(max(size, Settings.fontSizeRange.lowerBound), Settings.fontSizeRange.upperBound)
        settings.fontSize = clamped
        terminal.setFontSize(clamped)
    }

    // MARK: - Right-click menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        let copy = add(L("Copy", "Copia"), #selector(menuCopy), to: menu, key: "c")
        copy.isEnabled = terminal.selection.active
        add(L("Paste", "Incolla"), #selector(menuPaste), to: menu, key: "v")
        add(L("Select All", "Seleziona tutto"), #selector(menuSelectAll), to: menu, key: "a")
        add(L("Clear", "Pulisci"), #selector(menuClear), to: menu, key: "k")
        menu.addItem(.separator())

        add(L("New Session", "Nuova sessione"), #selector(menuNewSession), to: menu)
        menu.addItem(.separator())

        let sizeMenu = NSMenu()
        for size in WidgetSize.allCases {
            let title = size == .medium ? L("Medium", "Medio") : L("Large", "Grande")
            let item = add(title, #selector(menuSize(_:)), to: sizeMenu)
            item.representedObject = size.rawValue
            item.state = settings.widgetSize == size ? .on : .off
        }
        addSubmenu(L("Size", "Dimensione"), sizeMenu, to: menu)

        let textMenu = NSMenu()
        add(L("Bigger", "Più grande"), #selector(menuTextBigger), to: textMenu, key: "+")
        add(L("Smaller", "Più piccolo"), #selector(menuTextSmaller), to: textMenu, key: "-")
        add(L("Default", "Predefinito"), #selector(menuTextReset), to: textMenu, key: "0")
        addSubmenu(L("Text Size", "Dimensione testo"), textMenu, to: menu)

        let idleMenu = NSMenu()
        let off = add(L("Off", "Disattivata"), #selector(menuIdle(_:)), to: idleMenu)
        off.representedObject = 0.0
        off.state = settings.idleTimeout == nil ? .on : .off
        for seconds in Settings.idleChoices {
            let item = add(Self.durationLabel(seconds), #selector(menuIdle(_:)), to: idleMenu)
            item.representedObject = seconds
            item.state = settings.idleTimeout == seconds ? .on : .off
        }
        idleMenu.addItem(.separator())
        add(L("Show Now", "Mostra ora"), #selector(menuIdleNow), to: idleMenu)
        addSubmenu(L("Idle Animation", "Animazione a riposo"), idleMenu, to: menu)
        menu.addItem(.separator())

        let onTop = add(L("Keep on Top", "Sempre in primo piano"), #selector(menuKeepOnTop), to: menu)
        onTop.state = settings.keepOnTop ? .on : .off
        let login = add(L("Launch at Login", "Avvia al login"), #selector(menuLaunchAtLogin), to: menu)
        login.state = launchesAtLogin ? .on : .off
        login.isEnabled = isBundledApp

        let hint = NSMenuItem(
            title: L("Bring to front: \(hotKeyDescription)", "Porta in primo piano: \(hotKeyDescription)"),
            action: nil, keyEquivalent: ""
        )
        hint.isEnabled = false
        menu.addItem(hint)
        let move = NSMenuItem(title: L("Move: ⌘-drag", "Sposta: ⌘-trascina"), action: nil, keyEquivalent: "")
        move.isEnabled = false
        menu.addItem(move)
        menu.addItem(.separator())

        add(L("Quit Concha", "Esci da Concha"), #selector(menuQuit), to: menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private func addSubmenu(_ title: String, _ submenu: NSMenu, to menu: NSMenu) {
        submenu.autoenablesItems = false
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }

    private static func durationLabel(_ seconds: TimeInterval) -> String {
        seconds < 60
            ? L("After \(Int(seconds)) seconds", "Dopo \(Int(seconds)) secondi")
            : (seconds == 60
                ? L("After 1 minute", "Dopo 1 minuto")
                : L("After \(Int(seconds / 60)) minutes", "Dopo \(Int(seconds / 60)) minuti"))
    }

    @objc private func menuCopy() { terminal.copy(self) }
    @objc private func menuPaste() { terminal.paste(self) }
    @objc private func menuSelectAll() { terminal.selectAll(self) }
    @objc private func menuClear() { clearScreen() }
    @objc private func menuNewSession() { terminal.restartShell() }
    @objc private func menuTextBigger() { changeFontSize(by: 1) }
    @objc private func menuTextSmaller() { changeFontSize(by: -1) }
    @objc private func menuTextReset() { setFontSize(Settings.defaultFontSize) }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    @objc private func menuSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = WidgetSize(rawValue: raw) else { return }
        setWidgetSize(size)
    }

    @objc private func menuIdle(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        setIdleTimeout(seconds > 0 ? seconds : nil)
    }

    @objc private func menuIdleNow() {
        // After the menu's own click has been counted as activity.
        DispatchQueue.main.async { [weak self] in self?.widget.rain.start() }
    }

    @objc private func menuKeepOnTop() {
        settings.keepOnTop.toggle()
        applyPlacement()
        panel.orderFrontRegardless()
    }

    // MARK: - Launch at login

    var launchesAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @objc private func menuLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Concha: launch-at-login toggle failed: \(error)")
        }
    }
}

private extension NSRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
