//
//  SelfTest.swift
//  Deskterm
//
//  A scripted run of the real app, started with `make selftest`
//  (DESKTERM_SELFTEST=<folder>). It types into the shell, waits for the idle
//  animation, wakes the widget, uses the hot-key path, restarts the shell
//  and then works the edge drawer with a pointer of its own (the real one
//  is never moved), writing PNG snapshots and a report.json along the way.
//  The app draws itself, so no screen-recording permission is involved.
//
//  The shell it drives is the user's own shell program, but with a throwaway
//  configuration folder: the scripted commands must never end up in the
//  user's real history file, and the run should not depend on their dotfiles.
//
//  There is also a pose for screenshots: DESKTERM_DEMO=<words>, a comma
//  separated list. An edge (left, right, top, bottom) holds the drawer open
//  there ("seam" shows only its lit seam, "bloom-40" holds it 40% of the
//  way out); "medium" or "large" sets the widget's size ("nowidget" keeps
//  it out of the picture); "idle" starts the
//  idle animation. The pose never watches the pointer, never takes the
//  keyboard or its shortcut, and saves nothing.
//
//  Nothing here runs unless one of those environment variables is set.
//

import AppKit
import DesktermKit

extension AppDelegate {

    /// Environment that keeps the self-test's shell away from the user's
    /// dotfiles and history: zsh reads its configuration (and, on macOS,
    /// places its history) in `ZDOTDIR`; `HISTFILE` covers bash and friends.
    func selfTestShellEnvironment(in directory: URL) -> [String] {
        let home = directory.appendingPathComponent("shell", isDirectory: true)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let history = home.appendingPathComponent("history").path
        let zshrc = "HISTFILE=\"$ZDOTDIR/history\"\nPROMPT='%1~ %# '\n"
        try? zshrc.write(to: home.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        return ["ZDOTDIR=\(home.path)", "HISTFILE=\(history)"]
    }

    /// The screenshot pose described at the top of this file.
    func strikePose(_ words: [String]) {
        // Nothing has the keyboard in a pose; draw the carets as if it did.
        terminal.caretViewTracksFocus = false
        drawer.terminal.caretViewTracksFocus = false
        // A blinking caret is in a different state in every picture.
        terminal.getTerminal().setCursorStyle(.steadyBlock)
        drawer.terminal.getTerminal().setCursorStyle(.steadyBlock)
        if let size = words.compactMap(WidgetSize.init(rawValue:)).first {
            applyPosedWidgetSize(size)
        }
        if words.contains("nowidget") {
            panel.orderOut(nil)
        }
        if words.contains("idle") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.widget.rain.start() }
        }
        if words.contains("settings") {
            // The bare binary has no icon of its own: borrow the app's.
            if let path = ProcessInfo.processInfo.environment["DESKTERM_ICON"],
               let icon = NSImage(contentsOfFile: path) {
                NSApp.applicationIconImage = icon
            }
            settingsWindow.refresh()
            settingsWindow.window.orderFrontRegardless()
        }
        guard let edge = words.compactMap(ScreenEdge.init(rawValue:)).first else { return }

        // As if the pointer were resting against the middle of that edge.
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pointer: NSPoint
        switch edge {
        case .left: pointer = NSPoint(x: screen.minX, y: screen.midY)
        case .right: pointer = NSPoint(x: screen.maxX - 1, y: screen.midY)
        case .top: pointer = NSPoint(x: screen.midX, y: screen.maxY)
        case .bottom: pointer = NSPoint(x: screen.midX, y: screen.minY)
        }
        drawer.pointerLocation = { pointer }
        drawer.pressedButtons = { 0 }
        drawer.takesKeyboard = false
        drawer.edge = edge
        if let size = words.compactMap({ $0.hasPrefix("drawer-") ? DrawerSize(rawValue: String($0.dropFirst(7))) : nil }).first {
            drawer.size = size
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if words.contains("seam") {
                self.drawer.holdHint()
                return
            }
            self.drawer.toggle()
            // Drawn the way it looks in use, with the keyboard.
            self.drawer.view.setFocused(true)
            self.drawer.pinned = words.contains("pinned")
            // "bloom-40": held still 40% of the way out.
            if let part = words.compactMap({ $0.hasPrefix("bloom-") ? Double($0.dropFirst(6)) : nil }).first {
                self.drawer.hold(openness: CGFloat(part) / 100)
            }
        }
    }

    func runSelfTest() {
        guard let directory = selfTestDirectory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var report: [String: Any] = [:]
        // Each step waits `delay` after the one before it. They are chained,
        // not all scheduled up front: a deadline set far ahead is allowed to
        // slip by a share of its distance, which would blur the short waits.
        var steps: [(delay: TimeInterval, run: () -> Void)] = []
        func at(_ delay: TimeInterval, _ step: @escaping () -> Void) {
            steps.append((delay, step))
        }
        defer { runSteps(steps[...]) }

        // 1. A real command, with colours, in the real shell.
        at(2.5) {
            self.terminal.send(txt: " clear; printf 'DESKTERM-%s\\n' SELFTEST-OK; "
                + "printf '\\033[31mred \\033[32mgreen \\033[33myellow \\033[34mblue \\033[35mmagenta \\033[36mcyan\\033[0m\\n'; "
                + "echo \"term=$TERM program=$TERM_PROGRAM shell=$0\"\n")
        }
        at(2.0) {
            let terminal = self.terminal.getTerminal()
            report["columns"] = terminal.cols
            report["rows"] = terminal.rows
            report["frame"] = NSStringFromRect(self.panel.frame)
            report["onGrid"] = WidgetGrid.native.snapped(self.panel.frame, in: self.panel.screen?.frame ?? .zero) == self.panel.frame
            report["levelAtRest"] = self.panel.level.rawValue
            report["desktopIconLevel"] = Int(CGWindowLevelForKey(.desktopIconWindow))
            report["shellRunning"] = self.terminal.process.running
            report["commandOutputSeen"] = self.screenText().contains("DESKTERM-SELFTEST-OK")
            report["environmentLine"] = self.screenText()
                .split(separator: "\n").first { $0.hasPrefix("term=") }.map(String.init) ?? ""
            self.snapshot("1-terminal", in: directory)
        }

        // 2. Leave it alone: the idle rule must start the rain by itself.
        at(0.2) {
            report["rainingBeforeIdle"] = self.widget.rain.isRaining
            self.idle.timeout = 1.5
        }
        at(4.0) {
            report["rainingWhenIdle"] = self.widget.rain.isRaining
            self.snapshot("2-idle", in: directory)
        }

        // 3. New output wakes it, and the session is exactly where it was.
        at(0.2) {
            self.idle.timeout = 600
            self.terminal.send(txt: " echo woke-$((6*7))\n")
        }
        at(1.5) {
            report["rainingAfterOutput"] = self.widget.rain.isRaining
            let text = self.screenText()
            report["sessionKeptAcrossIdle"] = text.contains("DESKTERM-SELFTEST-OK") && text.contains("woke-42")
            self.snapshot("3-awake", in: directory)
        }

        // 4. The hot-key path: above everything with the keyboard, then back.
        // Whoever is at the Mac keeps typing while this runs, so the widget
        // holds the keyboard only for the instant it takes to check that it
        // got it; the keys the test types afterwards are handed straight to
        // the panel and need no keyboard focus.
        at(0.2) { self.summon() }
        at(0.3) {
            report["keyWhenSummoned"] = self.panel.isKeyWindow
            report["levelWhenSummoned"] = self.panel.level.rawValue
            self.dismiss()
        }
        at(0.3) {
            report["keyAfterDismiss"] = self.panel.isKeyWindow
            report["levelAfterDismiss"] = self.panel.level.rawValue
            report["visibleAfterDismiss"] = self.panel.isVisible
            // Key events, through the same path the keyboard takes.
            self.typeKeys(" echo typed-$((6*7))\r", to: self.panel)
        }
        at(1.0) {
            report["keyboardReachesShell"] = self.screenText().contains("typed-42")
            report["screenAfterTyping"] = self.screenText().split(separator: "\n").suffix(3).joined(separator: " | ")
        }

        // 4b. A click on the rain wakes the widget; so does a key.
        at(0.2) { self.widget.rain.start() }
        at(0.6) {
            report["rainingBeforeClick"] = self.widget.rain.isRaining
            self.click(at: NSPoint(x: self.widget.bounds.midX, y: self.widget.bounds.midY))
            // The click gave the widget the keyboard: give it back.
            self.dismiss()
        }
        at(0.5) {
            report["rainingAfterClick"] = self.widget.rain.isRaining
            self.widget.rain.start()
        }
        at(0.6) { self.typeKeys("\r", to: self.panel) }
        at(0.5) { report["rainingAfterKey"] = self.widget.rain.isRaining }

        // 5. `exit` must not leave a dead widget.
        at(0.2) { self.terminal.send(txt: " exit\n") }
        at(1.5) {
            report["shellRunningAfterExit"] = self.terminal.process.running
            self.terminal.send(txt: " echo again-$((6*7))\n")
        }
        at(1.5) {
            report["newShellAnswers"] = self.screenText().contains("again-42")
            self.snapshot("4-after-exit", in: directory)

            // 6. Changing size keeps it on the grid.
            self.setWidgetSize(.medium)
        }
        at(1.0) {
            report["mediumFrame"] = NSStringFromRect(self.panel.frame)
            report["mediumOnGrid"] = WidgetGrid.native.snapped(self.panel.frame, in: self.panel.screen?.frame ?? .zero) == self.panel.frame
            report["mediumColumns"] = self.terminal.getTerminal().cols
            report["mediumRows"] = self.terminal.getTerminal().rows
            self.snapshot("5-medium", in: directory)
            self.settings.widgetSize = .large
        }

        // 7. The edge drawer, driven by a pointer the test controls.
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let rightEdge = NSPoint(x: screen.maxX - 1, y: screen.midY)
        let away = NSPoint(x: screen.midX, y: screen.midY)
        var pointer = away
        var buttons = 0
        func movePointer(to point: NSPoint) {
            pointer = point
            self.drawer.evaluate()
        }
        at(0.2) {
            self.drawer.pointerLocation = { pointer }
            self.drawer.pressedButtons = { buttons }
            self.drawer.edge = .right
            // A corner belongs to macOS, not to the drawer.
            movePointer(to: NSPoint(x: screen.maxX - 1, y: screen.maxY - 6))
        }
        at(0.6) {
            report["drawerOpensFromCorner"] = self.drawer.isOut
            // A drag that ends up against the edge is not a request either.
            buttons = 1
            movePointer(to: rightEdge)
        }
        at(0.6) {
            report["drawerOpensDuringDrag"] = self.drawer.isOut
            buttons = 0
            movePointer(to: away)
        }
        // The real thing: the pointer rests against the edge.
        at(0.3) { movePointer(to: rightEdge) }
        at(0.1) {
            report["drawerOpensInstantly"] = self.drawer.isOut
            // Not open yet, but the edge already answers: the seam is lit.
            report["drawerSeamLightsFirst"] = self.drawer.panel.isVisible && self.drawer.openness == 0
            report["drawerSeamLetsClicksThrough"] = self.drawer.panel.ignoresMouseEvents
        }
        at(0.7) {
            let panel = self.drawer.panel
            report["drawerOpens"] = self.drawer.isOut
            report["drawerTakesClicks"] = !panel.ignoresMouseEvents
            report["drawerVisible"] = panel.isVisible && panel.alphaValue == 1
            report["drawerHasKeyboard"] = panel.isKeyWindow
            report["drawerFrame"] = NSStringFromRect(panel.frame)
            report["drawerAtRest"] = self.drawer.isAtRest && panel.frame == self.drawer.windowFrame
            report["drawerTouchesItsEdge"] = self.drawer.shownFrame.maxX == (NSScreen.main?.visibleFrame ?? screen).maxX
            report["drawerOnScreen"] = (NSScreen.main?.visibleFrame ?? screen).contains(self.drawer.shownFrame)
            report["drawerColumns"] = self.drawer.terminal.getTerminal().cols
            report["drawerRows"] = self.drawer.terminal.getTerminal().rows
            // Moving away sends it back, and the keyboard with it.
            movePointer(to: away)
        }
        at(0.45) {
            // "As soon as the pointer moves away": gone well within half a second.
            report["drawerGoesBackQuickly"] = !self.drawer.panel.isVisible
        }
        at(0.55) {
            report["drawerGoesBackWhenPointerLeaves"] = !self.drawer.isOut && !self.drawer.panel.isVisible
            report["drawerKeyboardAfterLeaving"] = self.drawer.panel.isKeyWindow
            // It took the keyboard once, which is what had to be checked:
            // from here on it leaves it with whoever is using the Mac.
            self.drawer.takesKeyboard = false
            movePointer(to: rightEdge)
        }
        at(0.9) {
            report["drawerComesBack"] = self.drawer.isOut && self.drawer.panel.isVisible
            self.typeKeys(" cd /usr/share && echo drawer-$((6*7))\r", to: self.drawer.panel)
        }
        at(1.2) {
            let text = self.screenText(of: self.drawer.terminal)
            report["drawerKeyboardReachesShell"] = text.contains("drawer-42")
            // If someone was typing while the drawer had the keyboard, their
            // letters are here: the first thing to look at when this fails.
            report["drawerScreenAfterTyping"] = text.split(separator: "\n").suffix(3).joined(separator: " | ")
            report["drawerKeysStayOutOfWidget"] = !self.screenText().contains("drawer-42")
            report["drawerHeader"] = self.drawer.view.headerText
            self.snapshot("6-drawer", of: self.drawer.panel, in: directory)
            // Working inside it keeps it out.
            movePointer(to: NSPoint(x: self.drawer.panel.frame.midX, y: self.drawer.panel.frame.midY))
        }
        at(1.0) {
            report["drawerStaysWhilePointerInside"] = self.drawer.isOut && self.drawer.panel.isVisible
            movePointer(to: away)
        }
        at(1.0) {
            report["drawerGoesBackAgain"] = !self.drawer.isOut && !self.drawer.panel.isVisible
            movePointer(to: rightEdge)
        }
        at(0.9) {
            // Same shell, same screen as before it went away.
            report["drawerSessionKept"] = self.screenText(of: self.drawer.terminal).contains("drawer-42")
            self.drawer.pinned = true
            movePointer(to: away)
        }
        at(1.0) {
            report["drawerStaysWhenPinned"] = self.drawer.isOut && self.drawer.panel.isVisible
            self.drawer.pinned = false
        }
        at(1.0) {
            report["drawerGoesBackWhenUnpinned"] = !self.drawer.isOut && !self.drawer.panel.isVisible
            // From the keyboard shortcut, with the pointer elsewhere: it
            // waits for the pointer instead of leaving at once.
            self.drawer.toggle()
        }
        at(1.0) {
            report["drawerOpensFromShortcut"] = self.drawer.isOut && self.drawer.panel.isVisible
            self.drawer.toggle()
        }
        at(0.6) {
            report["drawerClosesFromShortcut"] = !self.drawer.isOut && !self.drawer.panel.isVisible
            // Another edge: a wide drawer under the menu bar.
            self.drawer.edge = .top
            movePointer(to: NSPoint(x: screen.midX, y: screen.maxY))
        }
        at(0.9) {
            let frame = self.drawer.shownFrame
            report["topDrawerOpens"] = self.drawer.isOut
            report["topDrawerFrame"] = NSStringFromRect(frame)
            report["topDrawerIsWide"] = frame.width > frame.height
            report["topDrawerOnScreen"] = (NSScreen.main?.visibleFrame ?? screen).contains(self.drawer.shownFrame)
            self.snapshot("7-drawer-top", of: self.drawer.panel, in: directory)
            // Turning the drawer off sends it away at once.
            self.drawer.edge = nil
            movePointer(to: NSPoint(x: screen.midX, y: screen.maxY))
        }
        at(0.6) {
            report["drawerOffStaysHidden"] = !self.drawer.isOut && !self.drawer.panel.isVisible

            // The Settings window, built but never shown: its switches
            // drive the same code as the menus.
            let controls = self.settingsWindow
            func flip(_ control: NSControl) {
                if let action = control.action { NSApp.sendAction(action, to: control.target, from: control) }
            }
            controls.edgeSwitch.state = .on
            flip(controls.edgeSwitch)
            report["settingsTurnsDrawerOn"] = self.drawer.edge != nil
            controls.edgeControl.selectedSegment = 0
            flip(controls.edgeControl)
            report["settingsChoosesEdge"] = self.drawer.edge == .left
            controls.drawerSizeControl.selectedSegment = 0
            flip(controls.drawerSizeControl)
            report["settingsChoosesSize"] = self.drawer.size == .small
            controls.edgeSwitch.state = .off
            flip(controls.edgeSwitch)
            report["settingsTurnsDrawerOff"] = self.drawer.edge == nil && !controls.edgeControl.isEnabled
            controls.edgeSwitch.state = .on
            flip(controls.edgeSwitch)
            report["settingsRemembersEdge"] = self.drawer.edge == .left && controls.edgeControl.isEnabled
            controls.widgetSwitch.state = .off
            flip(controls.widgetSwitch)
            report["settingsHidesWidget"] = !self.panel.isVisible
            controls.widgetSwitch.state = .on
            flip(controls.widgetSwitch)
            report["settingsShowsWidget"] = self.panel.isVisible
            report["settingsWindowNeverShown"] = !controls.window.isVisible
            report["settingsWindowSize"] = NSStringFromSize(controls.window.frame.size)
            if let content = controls.window.contentView,
               let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                content.cacheDisplay(in: content.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: directory.appendingPathComponent("8-settings.png"))
            }
            self.setDrawerEdge(nil)

            if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: directory.appendingPathComponent("report.json"))
            }
            NSApp.terminate(nil)
        }
    }

    private func runSteps(_ steps: ArraySlice<(delay: TimeInterval, run: () -> Void)>) {
        guard let step = steps.first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + step.delay) {
            step.run()
            self.runSteps(steps.dropFirst())
        }
    }

    /// Sends synthetic key-down events to a panel, one per character.
    private func typeKeys(_ text: String, to panel: NSPanel) {
        for character in text {
            let string = String(character)
            guard let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, characters: string, charactersIgnoringModifiers: string,
                isARepeat: false, keyCode: character == "\r" ? 36 : 0
            ) else { continue }
            panel.sendEvent(event)
        }
    }

    /// Sends a synthetic left click to the panel (window coordinates).
    private func click(at point: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ) else { continue }
            panel.sendEvent(event)
        }
    }

    private func screenText(of terminal: ShellTerminalView? = nil) -> String {
        let terminal = terminal ?? self.terminal
        return String(data: terminal.getTerminal().getBufferAsData(), encoding: .utf8) ?? ""
    }

    private func snapshot(_ name: String, in directory: URL) {
        snapshot(name, of: panel, in: directory)
    }

    /// Draws a panel's card to a PNG (retina scale), one layer of the card
    /// at a time. The terminal clears whatever is behind it when it draws
    /// into a bitmap, so each piece gets its own bitmap and the pieces are
    /// stacked afterwards, the way the screen stacks them. The blurred
    /// wallpaper is the window server's work and is not in the picture: a
    /// plain dark backdrop stands in for it.
    private func snapshot(_ name: String, of panel: NSPanel, in directory: URL) {
        guard let card = panel.contentView else { return }
        let scale = panel.backingScaleFactor
        let size = card.bounds.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return }
        rep.size = size
        guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let radius = card.layer?.cornerRadius ?? 0
        NSBezierPath(roundedRect: card.bounds, xRadius: radius, yRadius: radius).addClip()
        NSColor(srgbRed: 0.10, green: 0.12, blue: 0.16, alpha: 1).setFill()
        card.bounds.fill()
        for piece in card.subviews where !piece.isHidden && piece.alphaValue > 0 && !(piece is NSVisualEffectView) {
            guard let layer = piece.bitmapImageRepForCachingDisplay(in: piece.bounds) else { continue }
            piece.cacheDisplay(in: piece.bounds, to: layer)
            layer.draw(
                in: piece.frame, from: .zero, operation: .sourceOver,
                fraction: piece.alphaValue, respectFlipped: false, hints: nil
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
