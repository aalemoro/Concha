//
//  WidgetGrid.swift
//  DesktermKit
//
//  The native desktop-widget grid, and the footprints Deskterm can take on it.
//  Pure geometry: every rect is in AppKit screen coordinates (origin at the
//  bottom-left, y growing upwards).
//

import CoreGraphics

/// The fixed footprints of the widget: the same two a native desktop widget
/// can have at this width, so Deskterm lines up with macOS's own widgets (and
/// with Desktune).
public enum WidgetSize: String, CaseIterable, Sendable {
    /// 2 × 1 grid slots — a medium native widget. A few lines of terminal.
    case medium
    /// 2 × 2 grid slots — a large native widget.
    case large

    public var dimensions: CGSize {
        switch self {
        case .medium: return CGSize(width: 360, height: 180)
        case .large: return CGSize(width: 360, height: 360)
        }
    }
}

public struct WidgetGrid: Sendable, Equatable {

    /// Offset of the first slot from the screen's top-left corner.
    public var origin: CGPoint
    /// Distance between two neighbouring slots.
    public var pitch: CGFloat

    public init(origin: CGPoint, pitch: CGFloat) {
        self.origin = origin
        self.pitch = pitch
    }

    /// Measured from macOS's own desktop widgets: slots start 8 pt from the
    /// left and 41 pt from the top, on a 180 pt pitch.
    public static let native = WidgetGrid(origin: CGPoint(x: 8, y: 41), pitch: 180)

    /// The frame moved to the nearest grid slot, kept fully on `screen`.
    /// The size is never changed.
    public func snapped(_ frame: CGRect, in screen: CGRect) -> CGRect {
        guard pitch > 0 else { return frame }

        let lastColumn = max(0, ((screen.width - 2 * origin.x - frame.width) / pitch).rounded(.down))
        let lastRow = max(0, ((screen.height - origin.y - frame.height) / pitch).rounded(.down))

        let fromLeft = frame.minX - screen.minX - origin.x
        let fromTop = screen.maxY - frame.maxY - origin.y

        let column = min(lastColumn, max(0, (fromLeft / pitch).rounded()))
        let row = min(lastRow, max(0, (fromTop / pitch).rounded()))

        var snapped = frame
        snapped.origin.x = screen.minX + origin.x + column * pitch
        snapped.origin.y = screen.maxY - (origin.y + row * pitch) - frame.height
        return snapped
    }

    /// Where the widget goes the first time: the grid slot nearest to the
    /// bottom-right corner of the usable area (`visible` excludes the Dock
    /// and the menu bar), away from where desktop icons and widgets pile up.
    public func defaultFrame(size: CGSize, visible: CGRect, in screen: CGRect) -> CGRect {
        let corner = CGRect(
            x: visible.maxX - size.width,
            y: visible.minY,
            width: size.width,
            height: size.height
        )
        var frame = snapped(corner, in: screen)
        // Rounding to the nearest slot may land behind the Dock: step back up.
        while frame.minY < visible.minY, frame.maxY + pitch <= screen.maxY - origin.y {
            frame.origin.y += pitch
        }
        return frame
    }
}
