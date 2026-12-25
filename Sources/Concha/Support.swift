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
    static let card = NSColor(srgbRed: 0.055, green: 0.063, blue: 0.086, alpha: 1)
    static let cardOpacity: CGFloat = 0.78

    static let foreground = NSColor(srgbRed: 0.86, green: 0.87, blue: 0.90, alpha: 1)

    /// Coral, like the inside of a shell. Used for the caret, the focus ring
    /// and the idle rain.
    static let accent = NSColor(srgbRed: 1.00, green: 0.56, blue: 0.48, alpha: 1)
    static let accentBright = NSColor(srgbRed: 1.00, green: 0.92, blue: 0.89, alpha: 1)

    static let selection = NSColor(srgbRed: 1.00, green: 0.56, blue: 0.48, alpha: 0.32)

    /// The 16 ANSI colours: 8 normal, 8 bright.
    static let ansi: [SwiftTerm.Color] = [
        (0x1C, 0x1F, 0x2A), (0xFF, 0x6B, 0x6B), (0x8F, 0xD6, 0x94), (0xF5, 0xC9, 0x7A),
        (0x7A, 0xA7, 0xFF), (0xD5, 0x9B, 0xF6), (0x7F, 0xD8, 0xE6), (0xC8, 0xCC, 0xD6),
        (0x4A, 0x50, 0x66), (0xFF, 0x8F, 0x8F), (0xA8, 0xE6, 0xAD), (0xFF, 0xDC, 0x9C),
        (0x9D, 0xBE, 0xFF), (0xE3, 0xB8, 0xFA), (0xA2, 0xE6, 0xF0), (0xF2, 0xF4, 0xF8)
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
