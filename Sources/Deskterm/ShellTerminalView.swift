//
//  ShellTerminalView.swift
//  Deskterm
//
//  The terminal itself: SwiftTerm's emulator wired to the user's own login
//  shell through a pseudo-terminal. The shell is restarted when it exits,
//  because a terminal that is "always there" cannot end up as a dead prompt.
//

import AppKit
import Darwin
import SwiftTerm

final class ShellTerminalView: LocalProcessTerminalView {

    /// Called (on the main queue) whenever the shell prints something.
    var onOutput: (() -> Void)?

    private var clipboardGuard: ClipboardGuard?
    private var processObserver: ProcessObserver?
    private var startedAt: TimeInterval = 0
    private var quickExits = 0

    init(frame: CGRect, fontSize: CGFloat) {
        super.init(frame: frame)
        configure(fontSize: fontSize)
    }

    required init?(coder: NSCoder) {
        fatalError("ShellTerminalView is created in code")
    }

    private func configure(fontSize: CGFloat) {
        let observer = ProcessObserver { [weak self] in self?.shellExited() }
        processObserver = observer
        processDelegate = observer

        // SwiftTerm answers OSC 52 "read the clipboard" requests on its own.
        // Any program — or any file you `cat` — could then read what you last
        // copied, so that one request is refused. Copying *to* the clipboard
        // still works.
        let guardDelegate = ClipboardGuard(target: self)
        clipboardGuard = guardDelegate
        terminalDelegate = guardDelegate

        // ⌥ must keep typing characters: on Italian (and most European)
        // keyboards @ # [ ] { } ~ are all behind it.
        optionAsMetaKey = false

        // Space is tight: don't spend two columns on a scroll bar.
        // Scrolling back with the wheel or trackpad works the same.
        for case let scroller as NSScroller in subviews {
            scroller.isHidden = true
        }

        nativeForegroundColor = Theme.foreground
        // Fully transparent: the widget card behind the text is the background.
        nativeBackgroundColor = Theme.card.withAlphaComponent(0)
        caretColor = Theme.accent
        selectedTextBackgroundColor = Theme.selection
        installColors(Theme.ansi)
        font = Theme.font(size: fontSize)
    }

    // MARK: - Shell lifecycle

    /// Extra `KEY=value` entries for the shell's environment. The self-test
    /// uses it to point the shell at a throwaway configuration.
    var extraEnvironment: [String] = []

    func startShell() {
        let shell = Self.userShell()
        let host = ProcessInfo.processInfo.environment

        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        environment.removeAll { $0.hasPrefix("LANG=") }
        environment.append("LANG=\(host["LANG"] ?? Self.defaultLocale())")
        // The login shell builds its own PATH from the profile files; these
        // are the few things worth inheriting from the app's environment.
        for key in ["PATH", "TMPDIR", "SSH_AUTH_SOCK", "LC_ALL", "LC_CTYPE", "__CF_USER_TEXT_ENCODING"] {
            if let value = host[key] { environment.append("\(key)=\(value)") }
        }
        if host["HOME"] == nil { environment.append("HOME=\(NSHomeDirectory())") }
        environment.append("SHELL=\(shell)")
        environment.append("TERM_PROGRAM=Deskterm")
        environment.append("TERM_PROGRAM_VERSION=\(Settings.shared.appVersion)")
        environment.append(contentsOf: extraEnvironment)

        shellName = (shell as NSString).lastPathComponent
        startedAt = ProcessInfo.processInfo.systemUptime
        startProcess(
            executable: shell,
            args: [],
            environment: environment,
            // A leading dash in argv[0] makes it a login shell, so ~/.zprofile
            // and friends run exactly as they do in Terminal.
            execName: "-" + (shell as NSString).lastPathComponent,
            currentDirectory: NSHomeDirectory()
        )
    }

    /// Ends the current session and opens a clean one (the menu's "New Session").
    func restartShell() {
        quickExits = 0
        if process.running { terminate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.startFresh()
        }
    }

    private func startFresh() {
        guard !process.running else { return }
        getTerminal().resetToInitialState()
        startShell()
    }

    // MARK: - What is running, and where

    /// The shell program's own name ("zsh").
    private(set) var shellName = ""

    /// The folder the shell is in right now. Asked to the system, so it
    /// works with any shell and needs nothing added to the user's dotfiles.
    var workingDirectory: String? {
        let pid = process.shellPid
        guard process.running, pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafePointer(to: &info.pvi_cdir.vip_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty ? nil : path
    }

    /// The program in the foreground of the terminal: the shell itself at a
    /// prompt, otherwise whatever it is running ("vim", "npm", "ssh").
    var foregroundProgram: String? {
        let descriptor = process.childfd
        guard process.running, descriptor >= 0 else { return nil }
        let group = tcgetpgrp(descriptor)
        guard group > 0 else { return nil }
        var name = [CChar](repeating: 0, count: 256)
        guard proc_name(group, &name, UInt32(name.count)) > 0 else { return nil }
        let program = String(cString: name)
        return program.isEmpty ? nil : program
    }

    // MARK: - Font

    func setFontSize(_ size: CGFloat) {
        font = Theme.font(size: size)
    }

    // MARK: - Process callbacks

    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        onOutput?()
    }

    private func shellExited() {
        // `exit`, ⌃D, or the shell crashed: bring a new one up. If it keeps
        // dying straight away (a broken profile, a missing shell) stop
        // trying, so it doesn't spin.
        let lifetime = ProcessInfo.processInfo.systemUptime - startedAt
        quickExits = lifetime < 2 ? quickExits + 1 : 0
        guard quickExits < 3 else {
            let message = L(
                "The shell keeps exiting. Right-click → New Session to try again.",
                "La shell continua a chiudersi. Tasto destro → Nuova sessione per riprovare."
            )
            feed(text: "\r\n\u{1B}[2m[\(message)]\u{1B}[0m\r\n")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.startFresh()
        }
    }

    // MARK: - Environment helpers

    /// The user's login shell: $SHELL, else the account database, else zsh.
    private static func userShell() -> String {
        let manager = FileManager.default
        if let shell = ProcessInfo.processInfo.environment["SHELL"], manager.isExecutableFile(atPath: shell) {
            return shell
        }
        if let entry = getpwuid(getuid()), let raw = entry.pointee.pw_shell {
            let shell = String(cString: raw)
            if manager.isExecutableFile(atPath: shell) { return shell }
        }
        return "/bin/zsh"
    }

    /// A UTF-8 locale that actually exists on this Mac ("it_IT.UTF-8").
    /// System language and region can combine into ones that don't
    /// ("en_IT"), and those make half the command-line tools complain.
    private static func defaultLocale() -> String {
        let locale = Locale.current
        if let language = locale.language.languageCode?.identifier,
           let region = locale.region?.identifier {
            let candidate = "\(language)_\(region).UTF-8"
            if FileManager.default.fileExists(atPath: "/usr/share/locale/\(candidate)") {
                return candidate
            }
        }
        return "en_US.UTF-8"
    }
}

// MARK: - Process observer

/// Tells the view when the shell has exited. (The view can't be its own
/// process delegate: the method names collide with ones it inherits.)
private final class ProcessObserver: LocalProcessTerminalViewDelegate {

    private let onExit: () -> Void

    init(onExit: @escaping () -> Void) {
        self.onExit = onExit
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        onExit()
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}

// MARK: - Clipboard guard

/// Stands between the emulator and `LocalProcessTerminalView`, passing every
/// delegate call through unchanged except the clipboard read.
private final class ClipboardGuard: TerminalViewDelegate {

    private weak var target: LocalProcessTerminalView?

    init(target: LocalProcessTerminalView) {
        self.target = target
    }

    func clipboardRead(source: TerminalView) -> Data? {
        nil
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        target?.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }

    func setTerminalTitle(source: TerminalView, title: String) {
        target?.setTerminalTitle(source: source, title: title)
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        target?.hostCurrentDirectoryUpdate(source: source, directory: directory)
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        target?.send(source: source, data: data)
    }

    func scrolled(source: TerminalView, position: Double) {
        target?.scrolled(source: source, position: position)
    }

    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        target?.requestOpenLink(source: source, link: link, params: params)
    }

    func bell(source: TerminalView) {
        (target as TerminalViewDelegate?)?.bell(source: source)
    }

    func clipboardCopy(source: TerminalView, content: Data) {
        target?.clipboardCopy(source: source, content: content)
    }

    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {
        (target as TerminalViewDelegate?)?.iTermContent(source: source, content: content)
    }

    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        target?.rangeChanged(source: source, startY: startY, endY: endY)
    }
}
