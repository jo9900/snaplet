import AppKit

/// A borderless screenshot that floats above other windows for reference.
@MainActor
final class PinnedImageWindow: NSPanel {
    var onEdit: (() -> Void)?
    var onClose: (() -> Void)?
    private let image: CGImage
    private let pointSize: CGSize

    init(image: CGImage, pointSize: CGSize, near editor: NSWindow) {
        self.image = image
        self.pointSize = pointSize
        let visible = (editor.screen ?? NSScreen.main)?.visibleFrame ?? editor.frame
        let scale = min(1, visible.width * 0.6 / pointSize.width, visible.height * 0.6 / pointSize.height)
        let size = CGSize(width: pointSize.width * scale, height: pointSize.height * scale)
        super.init(contentRect: CGRect(x: editor.frame.midX - size.width / 2, y: editor.frame.midY - size.height / 2,
                                       width: size.width, height: size.height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hasShadow = true
        contentView = PinnedImageView(image: image)
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onClose?() } else { super.keyDown(with: event) }
    }

    @objc func copy(_ sender: Any?) {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            NSSound.beep()
            return
        }
        NSPasteboard.general.clearContents()
        if !NSPasteboard.general.setData(data, forType: .png) { NSSound.beep() }
    }

    @objc func edit(_ sender: Any?) { onEdit?() }
    @objc func closePin(_ sender: Any?) { onClose?() }
    override func performClose(_ sender: Any?) { onClose?() }

    /// Resizes around the center and keeps the screenshot's proportions.
    func zoom(by factor: CGFloat) {
        guard factor.isFinite, factor > 0 else { return }
        let visible = (screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let largest = min(visible.width / pointSize.width, visible.height / pointSize.height)
        // Stay large enough to grab, without enlarging screenshots that start out smaller.
        let smallest = min(largest, 1, max(80 / pointSize.width, 24 / pointSize.height))
        let scale = min(largest, max(smallest, frame.width / pointSize.width * factor))
        let size = CGSize(width: pointSize.width * scale, height: pointSize.height * scale)
        setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                        width: size.width, height: size.height), display: true)
    }
}

@MainActor
private final class PinnedImageView: NSView {
    private let image: CGImage
    private let closeButton = NSButton()

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        toolTip = String(localized: "Drag to move, scroll to resize, double-click to edit")
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "Pinned screenshot"))
        setAccessibilityHelp(String(localized: "Press Escape to close. Open the context menu to copy or edit."))

        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: String(localized: "Close pin"))?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .medium)
                .applying(.init(paletteColors: [.white, NSColor.black.withAlphaComponent(0.7)])))
        closeButton.isBordered = false
        closeButton.toolTip = String(localized: "Close (Esc)")
        closeButton.target = self
        closeButton.action = #selector(closePin)
        closeButton.isHidden = true
        addSubview(closeButton)

        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Copy"), action: #selector(PinnedImageWindow.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: String(localized: "Edit Screenshot"), action: #selector(PinnedImageWindow.edit(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Close"), action: #selector(PinnedImageWindow.closePin(_:)), keyEquivalent: "")
        self.menu = menu
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { nil }
    private var pin: PinnedImageWindow? { window as? PinnedImageWindow }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        closeButton.frame = CGRect(x: 6, y: bounds.maxY - 30, width: 24, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        context.draw(image, in: bounds)
        context.setStrokeColor(NSColor.separatorColor.cgColor)
        context.stroke(bounds.insetBy(dx: 0.5, dy: 0.5))
    }

    override func mouseEntered(with event: NSEvent) { closeButton.isHidden = false }
    override func mouseExited(with event: NSEvent) { closeButton.isHidden = true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { pin?.onEdit?() } else {
            window?.makeKey()
            window?.performDrag(with: event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let step = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.004 : 0.04)
        pin?.zoom(by: 1 + min(0.3, max(-0.3, step)))
    }

    override func magnify(with event: NSEvent) { pin?.zoom(by: 1 + event.magnification) }
    @objc private func closePin() { pin?.onClose?() }
}
