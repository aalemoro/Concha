//
//  RainView.swift
//  Deskterm
//
//  The idle animation: a slow rain of terminal glyphs laid over the
//  terminal. It only draws — the session underneath is untouched — and it
//  stops its timer whenever the widget is not actually visible.
//

import AppKit
import DesktermKit
import CoreText

final class RainView: NSView {

    /// A click on the rain: the caller wakes the widget up.
    var onWake: (() -> Void)?

    private(set) var isRaining = false

    private var field: RainField?
    private var rng = SystemRandomNumberGenerator()
    private var timer: Timer?
    private var lastTick: TimeInterval = 0

    private static let framesPerSecond: TimeInterval = 20
    private static let characters = Array("0123456789$#%&*+-=<>/\\|~_;:.{}[]()@!?abcdefghklnrstxz".utf16)
    /// Brightness steps of the trail; one more colour is used for the heads.
    private static let trailLevels = 6

    private let font: CTFont
    private let glyphs: [CGGlyph]
    private let cell: CGSize
    private let ascent: CGFloat

    override init(frame frameRect: NSRect) {
        let font = Theme.font(size: 13) as CTFont
        self.font = font

        var glyphs = [CGGlyph](repeating: 0, count: Self.characters.count)
        CTFontGetGlyphsForCharacters(font, Self.characters, &glyphs, glyphs.count)
        self.glyphs = glyphs

        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advance, 1)
        ascent = CTFontGetAscent(font).rounded(.up)
        cell = CGSize(
            width: advance.width.rounded(.up) + 3,
            height: (CTFontGetAscent(font) + CTFontGetDescent(font)).rounded(.up) + 2
        )

        super.init(frame: frameRect)
        wantsLayer = true
        alphaValue = 0
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("RainView is created in code")
    }

    deinit {
        timer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    override var isFlipped: Bool { true }

    // MARK: - Start / stop

    func start() {
        guard !isRaining else { return }
        isRaining = true
        rebuildField()
        isHidden = false
        needsDisplay = true
        updateTimer()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.9
            animator().alphaValue = 1
        }
    }

    func stop() {
        guard isRaining else { return }
        isRaining = false
        updateTimer()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, !self.isRaining else { return }
            self.isHidden = true
            self.field = nil
        })
    }

    private func rebuildField() {
        let columns = Int(bounds.width / cell.width)
        let rows = Int((bounds.height / cell.height).rounded(.up))
        field = RainField(columns: columns, rows: rows, glyphCount: glyphs.count, using: &rng)
    }

    // MARK: - Timer (only while raining *and* on screen)

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(occlusionChanged),
                name: NSWindow.didChangeOcclusionStateNotification, object: window
            )
        }
        updateTimer()
    }

    @objc private func occlusionChanged() {
        updateTimer()
    }

    private func updateTimer() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        if isRaining && visible {
            guard timer == nil else { return }
            lastTick = ProcessInfo.processInfo.systemUptime
            let timer = Timer(timeInterval: 1 / Self.framesPerSecond, repeats: true) { [weak self] _ in
                self?.tick()
            }
            timer.tolerance = 0.01
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        // Clamp: after a pause (sleep, covered window) don't jump ahead.
        let dt = min(now - lastTick, 0.1)
        lastTick = now
        field?.step(dt: dt, using: &rng)
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if isRaining { rebuildField() }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        // Dim what's underneath: the terminal stays faintly readable.
        context.setFillColor(Theme.card.withAlphaComponent(0.84).cgColor)
        context.fill(bounds)

        guard let field, field.columns > 0 else { return }

        let levels = Self.trailLevels
        var bucketGlyphs = [[CGGlyph]](repeating: [], count: levels + 1)
        var bucketPoints = [[CGPoint]](repeating: [], count: levels + 1)
        let inset = ((bounds.width - CGFloat(field.columns) * cell.width) / 2).rounded()

        for column in 0..<field.columns {
            let x = inset + CGFloat(column) * cell.width
            for row in 0..<field.rows {
                let brightness = field.brightness(column: column, row: row)
                guard brightness > 0.015 else { continue }
                let bucket = brightness >= 1
                    ? levels
                    : min(levels - 1, Int(brightness / 0.85 * Double(levels)))
                bucketGlyphs[bucket].append(glyphs[field.glyph(column: column, row: row)])
                // Glyph positions live in *text* space, which is flipped below
                // (hence the minus): they come out at +y in the view.
                bucketPoints[bucket].append(CGPoint(x: x, y: -(CGFloat(row) * cell.height + ascent)))
            }
        }

        // The view is flipped; flip the text back so glyphs stand upright.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for bucket in 0...levels where !bucketGlyphs[bucket].isEmpty {
            let color: NSColor
            if bucket == levels {
                color = Theme.accentBright
            } else {
                let t = CGFloat(bucket + 1) / CGFloat(levels)
                color = Theme.accent.withAlphaComponent(0.10 + 0.78 * t)
            }
            context.setFillColor(color.cgColor)
            CTFontDrawGlyphs(font, bucketGlyphs[bucket], bucketPoints[bucket], bucketGlyphs[bucket].count, context)
        }
    }

    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The click that wakes the widget stops here: it must not start a text
    /// selection in a terminal the user cannot see yet.
    override func mouseDown(with event: NSEvent) {
        onWake?()
    }
}
