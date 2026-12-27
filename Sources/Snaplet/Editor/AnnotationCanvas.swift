import AppKit
import SwiftUI

struct AnnotationCanvas: NSViewRepresentable {
    let document: AnnotationDocument

    func makeNSView(context: Context) -> AnnotationCanvasView {
        AnnotationCanvasView(document: document)
    }

    func updateNSView(_ view: AnnotationCanvasView, context: Context) {
        // Register the model reads with SwiftUI's Observation tracking.
        _ = document.annotations
        _ = document.selectedID
        _ = document.tool
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
    }
}

@MainActor
final class AnnotationCanvasView: NSView {
    enum Drag { case drawing, moving, resizing(Int) }

    static let margin: CGFloat = 24
    let document: AnnotationDocument
    var drag: Drag?
    var dragStart = CGPoint.zero
    var originalAnnotation: Annotation?
    var textView: CanvasTextView?
    var editingID: UUID?
    private var backdrop: CGImage?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var scale: CGFloat {
        let size = document.pointSize
        // Show screenshots at actual size or smaller; only tiny ones are enlarged to stay workable.
        let limit = max(1, 320 / max(size.width, size.height))
        let fit = min((bounds.width - 2 * Self.margin) / size.width, (bounds.height - 2 * Self.margin) / size.height)
        return max(0.001, min(limit, fit))
    }

    var imageOrigin: CGPoint {
        CGPoint(x: (bounds.width - document.pointSize.width * scale) / 2,
                y: (bounds.height - document.pointSize.height * scale) / 2)
    }

    init(document: AnnotationDocument) {
        self.document = document
        super.init(frame: .zero)
        document.commitEditing = { [weak self] in self?.finishTextEditing() }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "Screenshot annotation canvas"))
        setAccessibilityHelp(String(localized: "Choose a drawing tool, then drag on the screenshot. Select annotations to move or resize. Arrow keys move the selection. Double-click text to edit."))
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowResigned),
                                                   name: NSWindow.didResignKeyNotification, object: window)
            window.initialFirstResponder = self
            window.makeFirstResponder(self)
        }
    }

    @objc private func windowResigned() {
        if drag != nil { cancelGesture() } else if textView == nil { document.commitTransaction() }
    }

    override func layout() {
        super.layout()
        updateTextFrame()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: document.tool == .select ? .arrow : document.tool == .text ? .iBeam : .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSColor.underPageBackgroundColor.setFill()
        bounds.fill()
        context.saveGState()
        context.translateBy(x: imageOrigin.x, y: imageOrigin.y)
        context.scaleBy(x: scale, y: scale)
        AnnotationRenderer.draw(image: document.image, backdrop: currentBackdrop(), pointSize: document.pointSize,
                                annotations: document.annotations, in: context, excluding: editingID)
        context.setStrokeColor(NSColor.separatorColor.cgColor)
        context.setLineWidth(1 / scale)
        context.stroke(CGRect(origin: .zero, size: document.pointSize).insetBy(dx: -0.5 / scale, dy: -0.5 / scale))
        if let selected = document.selectedAnnotation, editingID == nil {
            drawSelection(selected, in: context)
        }
        context.restoreGState()
    }

    /// Scales the screenshot once per canvas size instead of on every redraw.
    private func currentBackdrop() -> CGImage? {
        let pixelScale = scale * (window?.backingScaleFactor ?? 1)
        let width = Int((document.pointSize.width * pixelScale).rounded())
        let height = Int((document.pointSize.height * pixelScale).rounded())
        if let backdrop, backdrop.width == width, backdrop.height == height { return backdrop }
        // Enlarged or actual-size screenshots gain nothing from a scaled copy.
        guard width > 0, height > 0, width < document.image.width, height < document.image.height,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            backdrop = nil
            return nil
        }
        context.interpolationQuality = .high
        context.draw(document.image, in: CGRect(x: 0, y: 0, width: width, height: height))
        backdrop = context.makeImage()
        return backdrop
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        backdrop = nil
        needsDisplay = true
    }

    private func drawSelection(_ annotation: Annotation, in context: CGContext) {
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(1 / scale)
        context.setLineDash(phase: 0, lengths: [4 / scale, 3 / scale])
        context.stroke(annotation.bounds.insetBy(dx: -3 / scale, dy: -3 / scale))
        context.setLineDash(phase: 0, lengths: [])
        context.setFillColor(NSColor.white.cgColor)
        for point in annotation.handles {
            let rect = CGRect(x: point.x - 4 / scale, y: point.y - 4 / scale, width: 8 / scale, height: 8 / scale)
            context.fill(rect)
            context.stroke(rect)
        }
    }

    func imagePoint(for event: NSEvent, clamped: Bool = true) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        let imagePoint = CGPoint(x: (point.x - imageOrigin.x) / scale, y: (point.y - imageOrigin.y) / scale)
        guard clamped else { return imagePoint }
        return CGPoint(x: min(max(0, imagePoint.x), document.pointSize.width),
                       y: min(max(0, imagePoint.y), document.pointSize.height))
    }

    override func mouseDown(with event: NSEvent) { beginGesture(event) }
    override func mouseDragged(with event: NSEvent) { updateGesture(event) }
    override func mouseUp(with event: NSEvent) { endGesture(event) }

    @objc func undo(_ sender: Any?) {
        guard drag == nil else { return }
        document.undo()
        needsDisplay = true
    }

    @objc func redo(_ sender: Any?) {
        guard drag == nil else { return }
        document.redo()
        needsDisplay = true
    }

    @objc func copy(_ sender: Any?) { document.copyImage?() }
    @objc func duplicate(_ sender: Any?) {
        guard drag == nil else { return }
        document.duplicateSelection()
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        // Editing the document mid-drag would split the gesture's undo step; only Escape applies.
        if drag != nil {
            if event.keyCode == 53 { cancelGesture() }
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            if event.modifierFlags.contains(.shift) { document.redo() } else { document.undo() }
        } else if event.keyCode == 51 || event.keyCode == 117 {
            document.deleteSelection()
        } else if event.keyCode == 53 {
            document.select(nil)
        } else if let delta = nudge(for: event) {
            document.nudgeSelection(by: delta)
        } else if event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
                  let key = event.charactersIgnoringModifiers?.lowercased(),
                  let tool = AnnotationTool.allCases.first(where: { $0.shortcut == key }) {
            document.setTool(tool)
        } else {
            super.keyDown(with: event)
        }
        needsDisplay = true
    }

    override func keyUp(with event: NSEvent) {
        // Holding an arrow key moves the selection as one undo step.
        if (123...126).contains(event.keyCode), drag == nil { document.commitTransaction() }
        super.keyUp(with: event)
    }

    private func nudge(for event: NSEvent) -> CGSize? {
        guard document.selectedAnnotation != nil else { return nil }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 123: return CGSize(width: -step, height: 0)
        case 124: return CGSize(width: step, height: 0)
        case 125: return CGSize(width: 0, height: step)
        case 126: return CGSize(width: 0, height: -step)
        default: return nil
        }
    }
}
