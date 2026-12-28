//
//  Support.swift
//  Deskterm
//
//  Small shared pieces: the colour theme, the stored preferences and the
//  two-language strings.
//

import AppKit
import Carbon.HIToolbox
import DesktermKit
import SwiftTerm

// MARK: - Strings

/// Deskterm speaks English and Italian; everything else falls back to English.
func L(_ english: String, _ italian: String) -> String {
    (Locale.preferredLanguages.first ?? "en").hasPrefix("it") ? italian : english
}

// MARK: - Theme

enum Theme {

    /// The desktop widget's corners: the same as a native widget's.
    static let cornerRadius: CGFloat = 22
    static let drawerCornerRadius: CGFloat = 18

    /// The card's own colours, laid over the blurred wallpaper: a deep blue
    /// that gets a little lighter towards the top.
    static let cardTop = NSColor(srgbRed: 0.050, green: 0.130, blue: 0.235, alpha: 1)
    static let cardBottom = NSColor(srgbRed: 0.015, green: 0.055, blue: 0.125, alpha: 1)
    static let card = NSColor(srgbRed: 0.025, green: 0.085, blue: 0.165, alpha: 1)
    static let cardOpacity: CGFloat = 0.78

    static let foreground = NSColor(srgbRed: 0.84, green: 0.90, blue: 0.95, alpha: 1)

    /// Cyan, the colour of a prompt on a dark screen. Used for the caret,
    /// the focus glow, the header's mark and the idle rain.
    static let accent = NSColor(srgbRed: 0.30, green: 0.82, blue: 0.96, alpha: 1)
    static let accentBright = NSColor(srgbRed: 0.88, green: 0.98, blue: 1.00, alpha: 1)

    static let selection = NSColor(srgbRed: 0.30, green: 0.82, blue: 0.96, alpha: 0.30)

    /// The 16 ANSI colours: 8 normal, 8 bright.
    static let ansi: [SwiftTerm.Color] = [
        (0x14, 0x20, 0x30), (0xFF, 0x6B, 0x7A), (0x7E, 0xDD, 0xB0), (0xF2, 0xCF, 0x85),
        (0x5E, 0xA8, 0xFF), (0xB3, 0xA1, 0xFF), (0x4D, 0xD2, 0xF5), (0xC4, 0xD2, 0xE0),
        (0x3F, 0x55, 0x6E), (0xFF, 0x92, 0x9C), (0xA0, 0xEB, 0xC8), (0xFF, 0xE0, 0xA3),
        (0x8C, 0xC4, 0xFF), (0xCC, 0xBF, 0xFF), (0x8A, 0xE6, 0xFF), (0xEE, 0xF6, 0xFC)
    ].map { SwiftTerm.Color(red8: $0.0, green8: $0.1, blue8: $0.2) }

    static func font(size: CGFloat) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

// MARK: - Preferences

final class Settings {

    static let shared = Settings()

    static let fontSizeRange: ClosedRange<CGFloat> = 9...20
    /// The widget is small, the drawer has room: each has its own text size.
    static let defaultFontSize: CGFloat = 10
    static let defaultDrawerFontSize: CGFloat = 12
    /// Choices offered in the menu, in seconds.
    static let idleChoices: [TimeInterval] = [30, 60, 120, 300, 600]

    private let defaults = UserDefaults.standard

    private init() {
        Self.adoptPreferencesFromConcha(into: defaults)
        defaults.register(defaults: [
            "widgetSize": WidgetSize.large.rawValue,
            "fontSize": Double(Settings.defaultFontSize),
            "idleSeconds": 120.0,
            "keepOnTop": false,
            "showWidget": true,
            "drawerSize": DrawerSize.medium.rawValue,
            "drawerFontSize": Double(Settings.defaultDrawerFontSize),
            // ⌃⌥T
            "hotKeyCode": kVK_ANSI_T,
            "hotKeyModifiers": controlKey | optionKey
        ])
    }

    // MARK: Desktop widget

    var widgetSize: WidgetSize {
        get { WidgetSize(rawValue: defaults.string(forKey: "widgetSize") ?? "") ?? .large }
        set { defaults.set(newValue.rawValue, forKey: "widgetSize") }
    }

    var fontSize: CGFloat {
        get { Self.clampedFontSize(defaults.double(forKey: "fontSize")) }
        set { defaults.set(Double(newValue), forKey: "fontSize") }
    }

    /// Seconds of rest before the idle animation; `nil` when it is off.
    var idleTimeout: TimeInterval? {
        get {
            let seconds = defaults.double(forKey: "idleSeconds")
            return seconds > 0 ? seconds : nil
        }
        set { defaults.set(newValue ?? 0, forKey: "idleSeconds") }
    }

    var keepOnTop: Bool {
        get { defaults.bool(forKey: "keepOnTop") }
        set { defaults.set(newValue, forKey: "keepOnTop") }
    }

    /// Whether the widget sits on the desktop at all.
    var showWidget: Bool {
        get { defaults.bool(forKey: "showWidget") }
        set { defaults.set(newValue, forKey: "showWidget") }
    }

    // MARK: Edge drawer

    /// The edge the drawer comes out of; `nil` when it is turned off.
    /// Until the user chooses, it is the side edge the Dock is not on.
    var drawerEdge: ScreenEdge? {
        get {
            guard let stored = defaults.string(forKey: "drawerEdge") else { return Self.defaultDrawerEdge() }
            return ScreenEdge(rawValue: stored)
        }
        set { defaults.set(newValue?.rawValue ?? "off", forKey: "drawerEdge") }
    }

    var drawerSize: DrawerSize {
        get { DrawerSize(rawValue: defaults.string(forKey: "drawerSize") ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: "drawerSize") }
    }

    var drawerFontSize: CGFloat {
        get { Self.clampedFontSize(defaults.double(forKey: "drawerFontSize")) }
        set { defaults.set(Double(newValue), forKey: "drawerFontSize") }
    }

    private static func defaultDrawerEdge() -> ScreenEdge {
        guard let screen = NSScreen.main else { return .right }
        // The usable area stops short of the screen where the Dock is.
        return screen.visibleFrame.maxX < screen.frame.maxX - 1 ? .left : .right
    }

    // MARK: Shared

    var hotKeyCode: UInt32 { UInt32(max(0, defaults.integer(forKey: "hotKeyCode"))) }
    var hotKeyModifiers: UInt32 { UInt32(max(0, defaults.integer(forKey: "hotKeyModifiers"))) }

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private static func clampedFontSize(_ stored: Double) -> CGFloat {
        min(max(CGFloat(stored), fontSizeRange.lowerBound), fontSizeRange.upperBound)
    }

    /// Deskterm 1.x was called Concha and kept its preferences under another
    /// name. The first time the renamed app runs, it takes them over, so the
    /// widget is the size it was and where it was.
    private static func adoptPreferencesFromConcha(into defaults: UserDefaults) {
        guard Bundle.main.bundleIdentifier != nil,
              defaults.object(forKey: "didAdoptConchaPreferences") == nil
        else { return }
        defaults.set(true, forKey: "didAdoptConchaPreferences")

        guard let old = defaults.persistentDomain(forName: "io.github.aalemoro.concha") else { return }
        for key in ["widgetSize", "fontSize", "idleSeconds", "keepOnTop", "hotKeyCode", "hotKeyModifiers"] {
            if let value = old[key], defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        if let frame = old["NSWindow Frame ConchaPanel"] {
            defaults.set(frame, forKey: "NSWindow Frame DesktermWidget")
        }
    }
}
