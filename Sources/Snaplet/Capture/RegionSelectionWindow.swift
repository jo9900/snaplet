import AppKit

@MainActor
final class RegionSelectionWindow: NSWindow {
    /// Window frames use desktop coordinates, ordered front to back.
    init(image: CGImage, frame: NSRect, windowFrames: [CGRect], onSelection: @escaping (CGRect?) -> Void) {
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        let selectionView = RegionSelectionView(
            image: image, frame: NSRect(origin: .zero, size: frame.size),
            windowFrames: WindowFrames.clipped(windowFrames, to: frame))
        selectionView.onSelection = onSelection
        // The frozen screen lives in its own layer, so dragging only redraws the dimming above it.
        let screenView = NSView(frame: selectionView.frame)
        screenView.wantsLayer = true
        screenView.layer?.contents = image
        screenView.layer?.contentsGravity = .resize
        screenView.addSubview(selectionView)
        contentView = screenView
        makeFirstResponder(selectionView)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class RegionSelectionView: NSView {
    var onSelection: ((CGRect?) -> Void)?
    private let image: CGImage
    private let windowFrames: [CGRect]
    private var anchor: NSPoint?
    private var lastPoint = NSPoint.zero
    private var selection: NSRect?
    private var hoveredWindow: CGRect?
    private var movesSelection = false

    init(image: CGImage, frame: NSRect, windowFrames: [CGRect]) {
        self.image = image
        self.windowFrames = windowFrames
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "Screenshot region selection"))
        setAccessibilityHelp(String(localized: "Click a window or drag to select a region. Press Return to capture this display, or Escape to cancel."))
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways,
                                                              .inVisibleRect], owner: self))
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if bounds.contains(point) { hover(at: point) }
    }

    private func hover(at point: NSPoint?) {
        let frame = point.flatMap { point in windowFrames.first { $0.contains(point) } }
        guard frame != hoveredWindow else { return }
        hoveredWindow = frame
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) { hover(at: clampedPoint(event)) }
    override func mouseEntered(with event: NSEvent) { hover(at: clampedPoint(event)) }
    override func mouseExited(with event: NSEvent) { if anchor == nil { hover(at: nil) } }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setFillColor(NSColor.black.withAlphaComponent(0.38).cgColor)
        let target = selection ?? hoveredWindow
        if let target {
            context.addRect(bounds)
            context.addRect(target)
            context.drawPath(using: .eoFill)
            context.setStrokeColor((selection == nil ? NSColor.controlAccentColor : .white).cgColor)
            context.setLineWidth(selection == nil ? 3 : 1)
            context.stroke(target.insetBy(dx: selection == nil ? 1.5 : 0.5, dy: selection == nil ? 1.5 : 0.5))
        } else {
            context.fill(bounds)
        }
        context.restoreGState()
        drawCaption(selection == nil ? String(localized: "Click a window or drag a region  ·  Return: full screen  ·  Esc: cancel")
                        : String(localized: "Hold Space: move selection  ·  Esc: cancel"),
                    at: CGPoint(x: bounds.midX, y: 32))
        if let target, target.width > 1, target.height > 1 {
            let scaleX = CGFloat(image.width) / bounds.width
            let scaleY = CGFloat(image.height) / bounds.height
            let dimensions = "\(Int((target.width * scaleX).rounded())) × \(Int((target.height * scaleY).rounded())) px"
            drawCaption(dimensions, at: CGPoint(x: target.midX,
                                               y: min(bounds.maxY - 28, target.maxY + 14)))
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let point = clampedPoint(event)
        hover(at: point)
        anchor = point
        lastPoint = point
        selection = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard var anchor else { return }
        let point = clampedPoint(event)
        if movesSelection {
            anchor.x = min(bounds.maxX, max(bounds.minX, anchor.x + point.x - lastPoint.x))
            anchor.y = min(bounds.maxY, max(bounds.minY, anchor.y + point.y - lastPoint.y))
            self.anchor = anchor
        }
        lastPoint = point
        selection = CGRect(x: min(anchor.x, point.x), y: min(anchor.y, point.y),
                           width: abs(point.x - anchor.x), height: abs(point.y - anchor.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        anchor = nil
        guard let selection, selection.width >= 2, selection.height >= 2 else {
            self.selection = nil
            hover(at: clampedPoint(event))
            needsDisplay = true
            if let hoveredWindow { onSelection?(hoveredWindow) }
            return
        }
        onSelection?(selection)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onSelection?(nil)
        case 49: movesSelection = true
        case 36, 76: onSelection?(bounds)
        default: super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { movesSelection = false } else { super.keyUp(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { onSelection?(nil) }

    private func clampedPoint(_ event: NSEvent) -> NSPoint {
        let point = convert(event.locationInWindow, from: nil)
        return NSPoint(x: min(bounds.maxX, max(bounds.minX, point.x)),
                       y: min(bounds.maxY, max(bounds.minY, point.y)))
    }

    private func drawCaption(_ text: String, at center: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let x = min(max(12, center.x - size.width / 2), max(12, bounds.width - size.width - 12))
        let rect = CGRect(x: x, y: center.y, width: size.width, height: size.height)
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: -9, dy: -6), xRadius: 7, yRadius: 7).fill()
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }
}
