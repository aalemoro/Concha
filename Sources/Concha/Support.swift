//
//  Support.swift
//  Concha
//
//  Small shared pieces: the colour theme, the stored preferences and the
//  two-language strings.
//

import AppKit
import Carbon.HIToolbox
import ConchaKit
import SwiftTerm

// MARK: - Strings

/// Concha speaks English and Italian; everything else falls back to English.
func L(_ english: String, _ italian: String) -> String {
    (Locale.preferredLanguages.first ?? "en").hasPrefix("it") ? italian : english
}

// MARK: - Theme

enum Theme {

    static let cornerRadius: CGFloat = 22

    /// The card's own colour, laid over the blurred wallpaper.
    static let card = NSColor(srgbRed: 0.025, green: 0.085, blue: 0.165, alpha: 1)
    static let cardOpacity: CGFloat = 0.78

    static let foreground = NSColor(srgbRed: 0.84, green: 0.90, blue: 0.95, alpha: 1)

    /// Cyan, like shallow water over a shell. Used for the caret, the focus
    /// ring and the idle rain.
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
    static let defaultFontSize: CGFloat = 10
    /// Choices offered in the menu, in seconds.
    static let idleChoices: [TimeInterval] = [30, 60, 120, 300, 600]

    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            "widgetSize": WidgetSize.large.rawValue,
            "fontSize": Double(Settings.defaultFontSize),
            "idleSeconds": 120.0,
            "keepOnTop": false,
            // ⌃⌥T
            "hotKeyCode": kVK_ANSI_T,
            "hotKeyModifiers": controlKey | optionKey
        ])
    }

    var widgetSize: WidgetSize {
        get { WidgetSize(rawValue: defaults.string(forKey: "widgetSize") ?? "") ?? .large }
        set { defaults.set(newValue.rawValue, forKey: "widgetSize") }
    }

    var fontSize: CGFloat {
        get {
            let stored = CGFloat(defaults.double(forKey: "fontSize"))
            return min(max(stored, Settings.fontSizeRange.lowerBound), Settings.fontSizeRange.upperBound)
        }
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

    var hotKeyCode: UInt32 { UInt32(max(0, defaults.integer(forKey: "hotKeyCode"))) }
    var hotKeyModifiers: UInt32 { UInt32(max(0, defaults.integer(forKey: "hotKeyModifiers"))) }

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
