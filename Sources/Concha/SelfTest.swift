//
//  SelfTest.swift
//  Concha
//
//  A scripted run of the real app, started with `make selftest`
//  (CONCHA_SELFTEST=<folder>). It types into the shell, waits for the idle
//  animation, wakes the widget, uses the hot-key path and restarts the
//  shell, writing PNG snapshots and a report.json along the way. The app
//  draws itself, so no screen-recording permission is involved.
//
//  The shell it drives is the user's own shell program, but with a throwaway
//  configuration folder: the scripted commands must never end up in the
//  user's real history file, and the run should not depend on their dotfiles.
//
//  Nothing here runs unless that environment variable is set.
//

import AppKit
import ConchaKit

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

    func runSelfTest() {
        guard let directory = selfTestDirectory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var report: [String: Any] = [:]
        var clock: TimeInterval = 0
        func at(_ delay: TimeInterval, _ step: @escaping () -> Void) {
            clock += delay
            DispatchQueue.main.asyncAfter(deadline: .now() + clock, execute: step)
        }

        // 1. A real command, with colours, in the real shell.
        at(2.5) {
            self.terminal.send(txt: " clear; printf 'CONCHA-%s\\n' SELFTEST-OK; "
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
            report["commandOutputSeen"] = self.screenText().contains("CONCHA-SELFTEST-OK")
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
            report["sessionKeptAcrossIdle"] = text.contains("CONCHA-SELFTEST-OK") && text.contains("woke-42")
            self.snapshot("3-awake", in: directory)
        }

        // 4. The hot-key path: above everything with the keyboard, then back.
        at(0.2) { self.summon() }
        at(0.6) {
            report["keyWhenSummoned"] = self.panel.isKeyWindow
            report["levelWhenSummoned"] = self.panel.level.rawValue
            // Real key events, through the same path the keyboard takes.
            self.typeKeys(" echo typed-$((6*7))\r")
        }
        at(1.2) {
            report["keyboardReachesShell"] = self.screenText().contains("typed-42")
            report["screenAfterTyping"] = self.screenText().split(separator: "\n").suffix(3).joined(separator: " | ")
            self.dismiss()
        }
        at(0.6) {
            report["keyAfterDismiss"] = self.panel.isKeyWindow
            report["levelAfterDismiss"] = self.panel.level.rawValue
            report["visibleAfterDismiss"] = self.panel.isVisible
        }

        // 4b. A click on the rain wakes the widget; so does a key.
        at(0.2) { self.widget.rain.start() }
        at(0.6) {
            report["rainingBeforeClick"] = self.widget.rain.isRaining
            self.click(at: NSPoint(x: self.widget.bounds.midX, y: self.widget.bounds.midY))
        }
        at(0.5) {
            report["rainingAfterClick"] = self.widget.rain.isRaining
            self.widget.rain.start()
        }
        at(0.6) { self.typeKeys("\r") }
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

            if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: directory.appendingPathComponent("report.json"))
            }
            NSApp.terminate(nil)
        }
    }

    /// Sends synthetic key-down events to the panel, one per character.
    private func typeKeys(_ text: String) {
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

    private func screenText() -> String {
        String(data: terminal.getTerminal().getBufferAsData(), encoding: .utf8) ?? ""
    }

    /// Renders the widget's own view hierarchy to a PNG (retina scale).
    private func snapshot(_ name: String, in directory: URL) {
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
