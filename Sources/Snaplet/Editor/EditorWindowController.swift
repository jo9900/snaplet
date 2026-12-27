import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    let annotationDocument: AnnotationDocument
    var onClose: (() -> Void)?
    var onPin: ((CGImage) -> Void)?

    init(image: CGImage, pointSize: CGSize) {
        annotationDocument = AnnotationDocument(image: image, pointSize: pointSize, defaults: .standard)
        let visibleSize = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1200, height: 900)
        let minimum = NSSize(width: 920, height: 440)
        // Fit the window to the screenshot, including the canvas margin, the toolbar and the shortcut bar.
        let controlsHeight = 57 + ShortcutBar.height
        let size = NSSize(width: min(max(minimum.width, pointSize.width + 2 * AnnotationCanvasView.margin),
                                     visibleSize.width - 80),
                          height: min(max(minimum.height, pointSize.height + 2 * AnnotationCanvasView.margin + controlsHeight),
                                      visibleSize.height - 80))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Snaplet – \(image.width) × \(image.height) px"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        let content = NSHostingView(rootView: EditorView(document: annotationDocument, copy: { [weak self] in
            self?.copyImage()
        }, pin: { [weak self] in self?.pinImage() }, save: { [weak self] in self?.saveImage() }))
        // As the content view itself, the hosting view would replace the window's minimum size after layout.
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        content.frame = container.bounds
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
        window.contentView = container
        window.minSize = minimum
        annotationDocument.copyImage = { [weak self] in self?.copyImage() }
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        annotationDocument.commitEditing?()
        guard annotationDocument.hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Discard these annotations?")
        alert.informativeText = String(localized: "Copy or save your screenshot to keep your latest changes.")
        alert.addButton(withTitle: String(localized: "Keep Editing"))
        alert.addButton(withTitle: String(localized: "Discard"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    func windowWillClose(_ notification: Notification) {
        // Defer removal so the controller survives the delegate callback.
        Task { @MainActor [weak self] in self?.onClose?() }
    }

    private func pngData() throws -> Data {
        guard let image = annotationDocument.renderedImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw ExportError.renderFailed
        }
        return data
    }

    private func copyImage() {
        do {
            let data = try pngData()
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setData(data, forType: .png) else { throw ExportError.clipboardFailed }
            annotationDocument.markExported()
            annotationDocument.showsCopied = true
        } catch { showError(error) }
    }

    func pinImage() {
        guard let image = annotationDocument.renderedImage() else {
            showError(ExportError.renderFailed)
            return
        }
        annotationDocument.markExported()
        onPin?(image)
    }

    private func saveImage() {
        guard let window else { return }
        do {
            let data = try pngData()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.canCreateDirectories = true
            let formatter = DateFormatter()
            // Keep file names Gregorian even when the system uses another calendar.
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
            panel.nameFieldStringValue = "Snaplet \(formatter.string(from: Date())).png"
            panel.beginSheetModal(for: window) { [weak self] response in
                guard response == .OK, let url = panel.url, let self else { return }
                do {
                    try data.write(to: url, options: .atomic)
                    annotationDocument.markExported()
                } catch { showError(error) }
            }
        } catch { showError(error) }
    }

    private func showError(_ error: Error) {
        guard let window else { return }
        NSAlert(error: error).beginSheetModal(for: window)
    }
}

private enum ExportError: LocalizedError {
    case renderFailed, clipboardFailed

    var errorDescription: String? {
        switch self {
        case .renderFailed: String(localized: "The screenshot couldn’t be rendered. Your annotations are still here; please try again.")
        case .clipboardFailed: String(localized: "The clipboard couldn’t be updated. Please try again or save a PNG.")
        }
    }
}
