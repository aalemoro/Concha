//
//  SettingsWindow.swift
//  Deskterm
//
//  The one ordinary window of the app: where the edge terminal and the
//  desktop widget are turned on and off, and sized. Clicking the Dock icon
//  opens it. Everything in it is also in the right-click menus; this is the
//  place to find it without knowing where to right-click.
//

import AppKit
import DesktermKit

final class SettingsWindowController: NSObject, NSWindowDelegate {

    let window: NSWindow
    private unowned let app: AppDelegate

    let edgeSwitch = NSSwitch()
    let edgeControl: NSSegmentedControl
    let drawerSizeControl: NSSegmentedControl
    let widgetSwitch = NSSwitch()
    let widgetSizeControl: NSSegmentedControl
    let idlePopUp = NSPopUpButton()
    let loginSwitch = NSSwitch()
    let dockSwitch = NSSwitch()

    private static let edges: [ScreenEdge] = [.left, .right, .top, .bottom]
    private var edgeRows: [NSView] = []
    private var widgetRows: [NSView] = []

    init(app: AppDelegate) {
        self.app = app
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        edgeControl = NSSegmentedControl(
            labels: [L("Left", "Sinistra"), L("Right", "Destra"), L("Top", "Alto"), L("Bottom", "Basso")],
            trackingMode: .selectOne, target: nil, action: nil
        )
        drawerSizeControl = NSSegmentedControl(
            labels: [L("Small", "Piccolo"), L("Medium", "Medio"), L("Large", "Grande")],
            trackingMode: .selectOne, target: nil, action: nil
        )
        widgetSizeControl = NSSegmentedControl(
            labels: [L("Medium", "Medio"), L("Large", "Grande")],
            trackingMode: .selectOne, target: nil, action: nil
        )
        super.init()

        window.title = L("Deskterm Settings", "Impostazioni di Deskterm")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.050, green: 0.040, blue: 0.082, alpha: 1)
        window.delegate = self

        for (control, action) in [
            (edgeSwitch as NSControl, #selector(edgeSwitched)),
            (edgeControl, #selector(edgeChosen)),
            (drawerSizeControl, #selector(drawerSizeChosen)),
            (widgetSwitch, #selector(widgetSwitched)),
            (widgetSizeControl, #selector(widgetSizeChosen)),
            (idlePopUp, #selector(idleChosen)),
            (loginSwitch, #selector(loginSwitched)),
            (dockSwitch, #selector(dockSwitched))
        ] {
            control.target = self
            control.action = action
        }
        for control in [edgeControl, drawerSizeControl, widgetSizeControl] {
            control.selectedSegmentBezelColor = Theme.accent.blended(withFraction: 0.35, of: .black)
            control.segmentDistribution = .fillEqually
        }

        buildContent()
        refresh()
        window.center()
    }

    func show() {
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Layout

    private func buildContent() {
        let edgeLabel = row(L("Edge", "Bordo"), edgeControl)
        let drawerSize = row(L("Size", "Dimensione"), drawerSizeControl)
        edgeRows = [edgeLabel, drawerSize]

        let widgetSize = row(L("Size", "Dimensione"), widgetSizeControl)
        let idle = row(L("Idle animation", "Animazione a riposo"), idlePopUp)
        widgetRows = [widgetSize, idle]

        idlePopUp.addItem(withTitle: L("Off", "Disattivata"))
        idlePopUp.lastItem?.representedObject = 0.0
        for seconds in Settings.idleChoices {
            idlePopUp.addItem(withTitle: AppDelegate.durationLabel(seconds))
            idlePopUp.lastItem?.representedObject = seconds
        }

        let shortcut = NSTextField(labelWithString: app.hotKeyDescription)
        shortcut.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        shortcut.textColor = Theme.accent

        let sections = NSStackView(views: [
            header(),
            section(
                title: L("Edge terminal", "Terminale dal bordo"),
                detail: L(
                    "Rest the pointer against the edge of the screen and a terminal grows out of it. Move away and it goes back.",
                    "Appoggia il puntatore contro il bordo dello schermo ed esce un terminale. Sposta via il puntatore e rientra."
                ),
                toggle: edgeSwitch,
                rows: edgeRows
            ),
            section(
                title: L("Desktop widget", "Widget sulla scrivania"),
                detail: L(
                    "A terminal that stays on the desktop, like a widget. Move it with ⌘-drag.",
                    "Un terminale fisso sulla scrivania, come un widget. Si sposta con ⌘-trascina."
                ),
                toggle: widgetSwitch,
                rows: widgetRows
            ),
            section(
                title: L("General", "Generale"),
                detail: nil,
                toggle: nil,
                rows: [
                    row(L("Launch at login", "Avvia al login"), loginSwitch),
                    row(L("Show in the Dock", "Mostra nel Dock"), dockSwitch),
                    row(L("Terminal from the keyboard", "Terminale dalla tastiera"), shortcut)
                ]
            )
        ])
        sections.orientation = .vertical
        sections.alignment = .leading
        sections.spacing = 14
        sections.edgeInsets = NSEdgeInsets(top: 44, left: 24, bottom: 24, right: 24)
        sections.translatesAutoresizingMaskIntoConstraints = false
        for view in sections.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: sections.widthAnchor, constant: -48).isActive = true
        }

        let content = NSView()
        content.addSubview(sections)
        NSLayoutConstraint.activate([
            sections.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sections.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            sections.topAnchor.constraint(equalTo: content.topAnchor),
            sections.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: 460)
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
    }

    private func header() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 44).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let name = NSTextField(labelWithString: "Deskterm")
        name.font = .systemFont(ofSize: 20, weight: .semibold)
        name.textColor = Theme.foreground
        let version = NSTextField(labelWithString: L("Version", "Versione") + " " + app.settings.appVersion)
        version.font = .systemFont(ofSize: 11)
        version.textColor = Theme.foreground.withAlphaComponent(0.50)

        let titles = NSStackView(views: [name, version])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 1

        let stack = NSStackView(views: [icon, titles])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 12
        return stack
    }

    /// A rounded box: a title (with the switch that turns the whole thing
    /// on and off), a line of explanation, then its rows.
    private func section(title: String, detail: String?, toggle: NSSwitch?, rows: [NSView]) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = Theme.foreground

        var lines: [NSView] = []
        if let toggle {
            lines.append(row(titleLabel, toggle))
        } else {
            lines.append(titleLabel)
        }
        if let detail {
            let detailLabel = NSTextField(wrappingLabelWithString: detail)
            detailLabel.font = .systemFont(ofSize: 11)
            detailLabel.textColor = Theme.foreground.withAlphaComponent(0.55)
            detailLabel.preferredMaxLayoutWidth = 380
            lines.append(detailLabel)
        }
        if !rows.isEmpty, detail != nil || toggle != nil {
            let line = NSBox()
            line.boxType = .custom
            line.borderWidth = 0
            line.fillColor = NSColor.white.withAlphaComponent(0.07)
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            lines.append(line)
        }
        lines.append(contentsOf: rows)

        let stack = NSStackView(views: lines)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.wantsLayer = true
        stack.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.045).cgColor
        stack.layer?.borderColor = NSColor.white.withAlphaComponent(0.08).cgColor
        stack.layer?.borderWidth = 1
        stack.layer?.cornerRadius = 12
        stack.layer?.cornerCurve = .continuous
        for view in lines {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        }
        return stack
    }

    private func row(_ title: String, _ control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12)
        label.textColor = Theme.foreground.withAlphaComponent(0.85)
        return row(label, control)
    }

    /// A label on the left, its control on the right.
    private func row(_ label: NSView, _ control: NSView) -> NSView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        control.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let stack = NSStackView(views: [label, spacer, control])
        stack.orientation = .horizontal
        stack.distribution = .fill
        stack.alignment = .centerY
        stack.spacing = 8
        return stack
    }

    // MARK: - State

    /// Brings every control in line with the stored choices: they can also
    /// change from the right-click menus and the Dock menu.
    func refresh() {
        let settings = app.settings
        let edge = settings.drawerEdge
        edgeSwitch.state = edge == nil ? .off : .on
        edgeControl.selectedSegment = Self.edges.firstIndex(of: edge ?? settings.lastDrawerEdge) ?? 1
        drawerSizeControl.selectedSegment = DrawerSize.allCases.firstIndex(of: settings.drawerSize) ?? 1
        setEnabled(edge != nil, rows: edgeRows)

        widgetSwitch.state = settings.showWidget ? .on : .off
        widgetSizeControl.selectedSegment = WidgetSize.allCases.firstIndex(of: settings.widgetSize) ?? 0
        let idle = settings.idleTimeout ?? 0
        idlePopUp.selectItem(at: idlePopUp.itemArray.firstIndex { $0.representedObject as? TimeInterval == idle } ?? 0)
        setEnabled(settings.showWidget, rows: widgetRows)

        loginSwitch.state = app.launchesAtLogin ? .on : .off
        loginSwitch.isEnabled = app.isBundledApp
        dockSwitch.state = settings.showInDock ? .on : .off
    }

    private func setEnabled(_ enabled: Bool, rows: [NSView]) {
        for row in rows {
            row.alphaValue = enabled ? 1 : 0.4
            for case let control as NSControl in row.subviews where !(control is NSTextField) {
                control.isEnabled = enabled
            }
        }
    }

    // MARK: - Actions

    @objc private func edgeSwitched() {
        app.setDrawerEnabled(edgeSwitch.state == .on)
    }

    @objc private func edgeChosen() {
        guard Self.edges.indices.contains(edgeControl.selectedSegment) else { return }
        app.setDrawerEdge(Self.edges[edgeControl.selectedSegment])
    }

    @objc private func drawerSizeChosen() {
        guard DrawerSize.allCases.indices.contains(drawerSizeControl.selectedSegment) else { return }
        app.setDrawerSize(DrawerSize.allCases[drawerSizeControl.selectedSegment])
    }

    @objc private func widgetSwitched() {
        app.setWidgetVisible(widgetSwitch.state == .on)
    }

    @objc private func widgetSizeChosen() {
        guard WidgetSize.allCases.indices.contains(widgetSizeControl.selectedSegment) else { return }
        app.setWidgetSize(WidgetSize.allCases[widgetSizeControl.selectedSegment])
    }

    @objc private func idleChosen() {
        let seconds = idlePopUp.selectedItem?.representedObject as? TimeInterval ?? 0
        app.setIdleTimeout(seconds > 0 ? seconds : nil)
    }

    @objc private func loginSwitched() {
        app.toggleLaunchAtLogin()
    }

    @objc private func dockSwitched() {
        app.setShowsInDock(dockSwitch.state == .on)
    }
}
