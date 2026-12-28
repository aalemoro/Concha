//
//  AppDelegate+Menu.swift
//  Deskterm
//
//  The menus. The widget and the drawer each have a right-click menu: the
//  same editing commands on top, then what is specific to each, then the
//  choices that belong to the whole app. The Dock icon has a short menu of
//  its own, and the menu bar (seen with the Settings window) the usual one.
//

import AppKit
import DesktermKit

extension AppDelegate: NSMenuDelegate {

    func menuNeedsUpdate(_ menu: NSMenu) {
        let forDrawer = menu === drawerMenu
        let terminal = forDrawer ? drawer.terminal : self.terminal
        menuTerminal = terminal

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

        if forDrawer {
            let pin = add(L("Keep Open", "Tieni aperto"), #selector(menuPin), to: menu)
            pin.state = drawer.pinned ? .on : .off
            addSubmenu(L("Size", "Dimensione"), drawerSizeMenu(), to: menu)
        } else {
            addSubmenu(L("Size", "Dimensione"), widgetSizeMenu(), to: menu)
        }
        addSubmenu(L("Text Size", "Dimensione testo"), textSizeMenu(), to: menu)

        if !forDrawer {
            addSubmenu(L("Idle Animation", "Animazione a riposo"), idleMenu(), to: menu)
            let onTop = add(L("Keep on Top", "Sempre in primo piano"), #selector(menuKeepOnTop), to: menu)
            onTop.state = settings.keepOnTop ? .on : .off
        }
        menu.addItem(.separator())

        // The whole app: where a terminal can be found.
        let widgetItem = add(L("Desktop Widget", "Widget sulla scrivania"), #selector(menuToggleWidget), to: menu)
        widgetItem.state = settings.showWidget ? .on : .off
        addSubmenu(L("Edge Terminal", "Terminale dal bordo"), edgeMenu(), to: menu)
        let login = add(L("Launch at Login", "Avvia al login"), #selector(menuLaunchAtLogin), to: menu)
        login.state = launchesAtLogin ? .on : .off
        login.isEnabled = isBundledApp
        add(L("Settings…", "Impostazioni…"), #selector(menuSettings), to: menu, key: ",")
        menu.addItem(.separator())

        for line in hints(forDrawer: forDrawer) {
            let hint = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }
        menu.addItem(.separator())

        add(L("Quit Deskterm", "Esci da Deskterm"), #selector(menuQuit), to: menu)
    }

    /// While the drawer's menu is open the pointer is on the menu, not on
    /// the drawer: that must not send it back.
    func menuWillOpen(_ menu: NSMenu) {
        if menu === drawerMenu { drawer.menuOpen = true }
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === drawerMenu { drawer.menuOpen = false }
    }

    // MARK: - Dock and menu bar

    /// Right-click on the Dock icon: the two switches, without opening anything.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let edge = add(L("Edge Terminal", "Terminale dal bordo"), #selector(menuToggleEdge), to: menu)
        edge.state = settings.drawerEdge == nil ? .off : .on
        let widgetItem = add(L("Desktop Widget", "Widget sulla scrivania"), #selector(menuToggleWidget), to: menu)
        widgetItem.state = settings.showWidget ? .on : .off
        menu.addItem(.separator())
        add(L("Settings…", "Impostazioni…"), #selector(menuSettings), to: menu)
        return menu
    }

    /// The menu bar shown while the Settings window is in front.
    func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: L("About Deskterm", "Informazioni su Deskterm"),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        add(L("Settings…", "Impostazioni…"), #selector(menuSettings), to: appMenu, key: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: L("Hide Deskterm Settings", "Nascondi le impostazioni di Deskterm"),
            action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: L("Quit Deskterm", "Esci da Deskterm"),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        )
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowMenu = NSMenu(title: L("Window", "Finestra"))
        windowMenu.addItem(
            withTitle: L("Minimize", "Contrai"),
            action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"
        )
        windowMenu.addItem(
            withTitle: L("Close", "Chiudi"),
            action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"
        )
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        return main
    }

    // MARK: - Submenus

    private func widgetSizeMenu() -> NSMenu {
        let menu = NSMenu()
        for size in WidgetSize.allCases {
            let title = size == .medium ? L("Medium", "Medio") : L("Large", "Grande")
            let item = add(title, #selector(menuWidgetSize(_:)), to: menu)
            item.representedObject = size.rawValue
            item.state = settings.widgetSize == size ? .on : .off
        }
        return menu
    }

    private func drawerSizeMenu() -> NSMenu {
        let menu = NSMenu()
        for size in DrawerSize.allCases {
            let title: String
            switch size {
            case .small: title = L("Small", "Piccolo")
            case .medium: title = L("Medium", "Medio")
            case .large: title = L("Large", "Grande")
            }
            let item = add(title, #selector(menuDrawerSize(_:)), to: menu)
            item.representedObject = size.rawValue
            item.state = settings.drawerSize == size ? .on : .off
        }
        return menu
    }

    private func textSizeMenu() -> NSMenu {
        let menu = NSMenu()
        add(L("Bigger", "Più grande"), #selector(menuTextBigger), to: menu, key: "+")
        add(L("Smaller", "Più piccolo"), #selector(menuTextSmaller), to: menu, key: "-")
        add(L("Default", "Predefinito"), #selector(menuTextReset), to: menu, key: "0")
        return menu
    }

    private func idleMenu() -> NSMenu {
        let menu = NSMenu()
        let off = add(L("Off", "Disattivata"), #selector(menuIdle(_:)), to: menu)
        off.representedObject = 0.0
        off.state = settings.idleTimeout == nil ? .on : .off
        for seconds in Settings.idleChoices {
            let item = add(Self.durationLabel(seconds), #selector(menuIdle(_:)), to: menu)
            item.representedObject = seconds
            item.state = settings.idleTimeout == seconds ? .on : .off
        }
        menu.addItem(.separator())
        add(L("Show Now", "Mostra ora"), #selector(menuIdleNow), to: menu)
        return menu
    }

    private func edgeMenu() -> NSMenu {
        let menu = NSMenu()
        let off = add(L("Off", "Disattivato"), #selector(menuEdge(_:)), to: menu)
        off.representedObject = "off"
        off.state = settings.drawerEdge == nil ? .on : .off
        menu.addItem(.separator())
        for edge in [ScreenEdge.left, .right, .top, .bottom] {
            let item = add(Self.edgeLabel(edge), #selector(menuEdge(_:)), to: menu)
            item.representedObject = edge.rawValue
            item.state = settings.drawerEdge == edge ? .on : .off
        }
        return menu
    }

    static func edgeLabel(_ edge: ScreenEdge) -> String {
        switch edge {
        case .left: return L("Left Edge", "Bordo sinistro")
        case .right: return L("Right Edge", "Bordo destro")
        case .top: return L("Top Edge", "Bordo superiore")
        case .bottom: return L("Bottom Edge", "Bordo inferiore")
        }
    }

    /// The greyed-out lines at the bottom: how to reach what the menu is about.
    private func hints(forDrawer: Bool) -> [String] {
        var lines: [String] = []
        if let edge = settings.drawerEdge {
            let name = Self.edgeLabel(edge).lowercased()
            lines.append(L(
                "Edge terminal: push the pointer against the \(name)",
                "Terminale dal bordo: spingi il puntatore contro il \(name)"
            ))
        }
        if settings.showWidget {
            lines.append(L("Widget to the front: \(hotKeyDescription)", "Widget in primo piano: \(hotKeyDescription)"))
            if !forDrawer {
                lines.append(L("Move the widget: ⌘-drag", "Sposta il widget: ⌘-trascina"))
            }
        } else {
            lines.append(L("Open from the keyboard: \(hotKeyDescription)", "Apri dalla tastiera: \(hotKeyDescription)"))
        }
        return lines
    }

    static func durationLabel(_ seconds: TimeInterval) -> String {
        seconds < 60
            ? L("After \(Int(seconds)) seconds", "Dopo \(Int(seconds)) secondi")
            : (seconds == 60
                ? L("After 1 minute", "Dopo 1 minuto")
                : L("After \(Int(seconds / 60)) minutes", "Dopo \(Int(seconds / 60)) minuti"))
    }

    // MARK: - Building blocks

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

    // MARK: - Actions

    /// The terminal whose menu was opened last.
    private var target: ShellTerminalView { menuTerminal ?? terminal }

    @objc private func menuCopy() { target.copy(self) }
    @objc private func menuPaste() { target.paste(self) }
    @objc private func menuSelectAll() { target.selectAll(self) }
    @objc private func menuClear() { clearScreen(of: target) }
    @objc private func menuNewSession() { target.restartShell() }
    @objc private func menuTextBigger() { changeFontSize(of: target, by: 1) }
    @objc private func menuTextSmaller() { changeFontSize(of: target, by: -1) }
    @objc private func menuTextReset() { resetFontSize(of: target) }
    @objc private func menuQuit() { NSApp.terminate(nil) }
    @objc private func menuPin() { drawer.pinned.toggle() }
    @objc private func menuLaunchAtLogin() { toggleLaunchAtLogin() }

    @objc private func menuWidgetSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = WidgetSize(rawValue: raw) else { return }
        setWidgetSize(size)
    }

    @objc private func menuDrawerSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = DrawerSize(rawValue: raw) else { return }
        setDrawerSize(size)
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

    @objc private func menuToggleWidget() {
        setWidgetVisible(!settings.showWidget)
    }

    @objc private func menuToggleEdge() {
        setDrawerEnabled(settings.drawerEdge == nil)
    }

    @objc private func menuSettings() {
        showSettings()
    }

    @objc private func menuEdge(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        setDrawerEdge(ScreenEdge(rawValue: raw))
    }
}
