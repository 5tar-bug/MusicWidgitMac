import AppKit
import SwiftUI

/// The widget's two shapes: controls under the record, or beside it once it is wide enough.
enum WidgetLayout {
    static let stackedSize = CGSize(width: 280, height: 372)
    static let sideHeight: CGFloat = 262
    static let defaultSideWidth: CGFloat = 500
    private static let minimumSideWidth: CGFloat = 450
    private static let maximumWidth: CGFloat = 680

    static func isSide(width: CGFloat) -> Bool { width >= minimumSideWidth }

    static func size(forWidth width: CGFloat) -> CGSize {
        let clamped = min(max(width, stackedSize.width), maximumWidth)
        return CGSize(width: clamped, height: isSide(width: clamped) ? sideHeight : stackedSize.height)
    }

    /// The width to rest at when a drag ends: in between the two shapes, it returns to the narrow one.
    static func settledWidth(_ width: CGFloat) -> CGFloat {
        isSide(width: width) ? min(width, maximumWidth) : stackedSize.width
    }

    /// `frame` changed to `width`, keeping its top edge and the edge opposite the dragged one in place.
    static func resize(_ frame: NSRect, toWidth width: CGFloat, dragging edge: HorizontalEdge) -> NSRect {
        let size = Self.size(forWidth: width)
        let x = edge == .trailing ? frame.minX : frame.maxX - size.width
        return NSRect(x: x, y: frame.maxY - size.height, width: size.width, height: size.height)
    }
}

/// A grip on the widget's left or right edge that changes its width.
struct EdgeHandle: NSViewRepresentable {
    var edge: HorizontalEdge

    func makeNSView(context: Context) -> EdgeHandleView { EdgeHandleView(edge: edge) }
    func updateNSView(_ view: EdgeHandleView, context: Context) {}
}

final class EdgeHandleView: NSView {
    private let edge: HorizontalEdge
    private var startFrame = NSRect.zero
    private var startX: CGFloat = 0

    init(edge: HorizontalEdge) {
        self.edge = edge
        super.init(frame: .zero)
        toolTip = "Drag to resize"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

    override func draw(_ dirtyRect: NSRect) {
        let grip = NSRect(x: bounds.midX - 2.5, y: bounds.midY - 20, width: 5, height: 40)
        let path = NSBezierPath(roundedRect: grip, xRadius: 2.5, yRadius: 2.5)
        NSColor.white.withAlphaComponent(0.9).setFill()
        path.fill()
        NSColor.black.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    // Uses screen coordinates, because the window itself moves under the pointer.
    override func mouseDown(with event: NSEvent) {
        startFrame = window?.frame ?? .zero
        startX = NSEvent.mouseLocation.x
    }

    override func mouseDragged(with event: NSEvent) {
        window?.setFrame(
            WidgetLayout.resize(startFrame, toWidth: draggedWidth, dragging: edge), display: true
        )
    }

    override func mouseUp(with event: NSEvent) {
        let width = WidgetLayout.settledWidth(draggedWidth)
        window?.setFrame(
            WidgetLayout.resize(startFrame, toWidth: width, dragging: edge), display: true, animate: true
        )
    }

    private var draggedWidth: CGFloat {
        let moved = NSEvent.mouseLocation.x - startX
        return startFrame.width + (edge == .trailing ? moved : -moved)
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
