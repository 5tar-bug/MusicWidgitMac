import AppKit
import SwiftUI

/// The widget's two shapes: controls under the record, or beside it once it is wide enough.
/// Either can be drawn at any scale, and the window's size alone says which shape and scale it is.
enum WidgetLayout {
    /// Sizes at a scale of 1.
    private static let stackedSize = CGSize(width: 280, height: 372)
    private static let sideHeight: CGFloat = 262
    private static let minimumSideWidth: CGFloat = 450
    private static let defaultSideWidth: CGFloat = 500
    private static let minimumScale: CGFloat = 0.5

    static let defaultSize = stackedSize

    /// Stacked is at most 1.21 times as wide as it is tall, and side by side at least 1.71 times.
    static func isSide(_ size: CGSize) -> Bool { size.width > size.height * 1.4 }

    static func scale(of size: CGSize) -> CGFloat {
        max(size.height, 1) / (isSide(size) ? sideHeight : stackedSize.height)
    }

    /// `size` changed to `width` without changing its scale, switching shape if needed.
    static func size(_ size: CGSize, withWidth width: CGFloat) -> CGSize {
        let scale = Self.scale(of: size)
        let height = width >= minimumSideWidth * scale ? sideHeight : stackedSize.height
        return CGSize(width: max(width, stackedSize.width * scale), height: height * scale)
    }

    /// `size` multiplied by `factor`. There is a smallest size but no largest.
    static func size(_ size: CGSize, scaledBy factor: CGFloat) -> CGSize {
        let factor = max(factor, minimumScale / Self.scale(of: size))
        return CGSize(width: size.width * factor, height: size.height * factor)
    }

    /// The size to rest at when a drag ends: in between the two shapes, it returns to the narrow one.
    static func settled(_ size: CGSize) -> CGSize {
        isSide(size) ? size : Self.size(size, withWidth: stackedSize.width * scale(of: size))
    }

    /// The other shape at the same scale.
    static func switched(_ size: CGSize) -> CGSize {
        let width = isSide(size) ? stackedSize.width : defaultSideWidth
        return Self.size(size, withWidth: width * scale(of: size))
    }
}

/// A grip on the widget's edge. The sides change its width; the corners make everything larger or smaller.
struct ResizeHandle: NSViewRepresentable {
    enum Position {
        case leading, trailing, topLeading, topTrailing, bottomLeading, bottomTrailing

        var isCorner: Bool { self != .leading && self != .trailing }
        var isLeft: Bool { self == .leading || self == .topLeading || self == .bottomLeading }
        var isTop: Bool { self == .topLeading || self == .topTrailing }
    }

    var position: Position

    func makeNSView(context: Context) -> ResizeHandleView { ResizeHandleView(position: position) }
    func updateNSView(_ view: ResizeHandleView, context: Context) {}
}

final class ResizeHandleView: NSView {
    private let position: ResizeHandle.Position
    private var startFrame = NSRect.zero
    private var startPoint = NSPoint.zero

    init(position: ResizeHandle.Position) {
        self.position = position
        super.init(frame: .zero)
        toolTip = position.isCorner ? "Drag to change the size" : "Drag to change the width"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: position.isCorner ? .crosshair : .resizeLeftRight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path: NSBezierPath
        if position.isCorner {
            path = NSBezierPath(ovalIn: NSRect(x: bounds.midX - 5, y: bounds.midY - 5, width: 10, height: 10))
        } else {
            let grip = NSRect(x: bounds.midX - 2.5, y: bounds.midY - 20, width: 5, height: 40)
            path = NSBezierPath(roundedRect: grip, xRadius: 2.5, yRadius: 2.5)
        }
        NSColor.white.withAlphaComponent(0.9).setFill()
        path.fill()
        NSColor.black.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        startFrame = window?.frame ?? .zero
        startPoint = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        window?.setFrame(frame(for: draggedSize), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        window?.setFrame(frame(for: WidgetLayout.settled(draggedSize)), display: true, animate: true)
    }

    private var draggedSize: CGSize {
        // Uses screen coordinates, because the window itself moves under the pointer.
        let pointer = NSEvent.mouseLocation
        let width = startFrame.width
        let height = startFrame.height
        guard width > 0, height > 0 else { return WidgetLayout.defaultSize }
        let dx = (pointer.x - startPoint.x) * (position.isLeft ? -1 : 1)
        guard position.isCorner else {
            return WidgetLayout.size(startFrame.size, withWidth: width + dx)
        }
        // Screen y grows upward. Only movement along the diagonal counts, so the shape stays the same.
        let dy = (pointer.y - startPoint.y) * (position.isTop ? 1 : -1)
        let factor = 1 + (dx * width + dy * height) / (width * width + height * height)
        return WidgetLayout.size(startFrame.size, scaledBy: factor)
    }

    /// Keeps the edge or corner opposite the dragged one in place. The sides also keep the top edge.
    private func frame(for size: CGSize) -> NSRect {
        NSRect(
            x: position.isLeft ? startFrame.maxX - size.width : startFrame.minX,
            y: position.isTop ? startFrame.minY : startFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}

/// Reports whether the pointer is over the widget, even while another app is active.
struct HoverTracker: NSViewRepresentable {
    var onChange: (Bool) -> Void

    func makeNSView(context: Context) -> HoverTrackerView { HoverTrackerView() }
    func updateNSView(_ view: HoverTrackerView, context: Context) { view.onChange = onChange }
}

final class HoverTrackerView: NSView {
    var onChange: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self
        ))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func mouseEntered(with event: NSEvent) { onChange?(true) }
    override func mouseExited(with event: NSEvent) { onChange?(false) }
}
