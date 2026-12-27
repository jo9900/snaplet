import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let capture = CaptureCoordinator()
    private let loginItem = LoginItemModel()
    private var statusItem: NSStatusItem?
    private var hotKey: GlobalHotKey?
    private var settingsWindow: NSWindow?
    private(set) var editors: [UUID: EditorWindowController] = [:]
    private(set) var pins: [UUID: PinnedImageWindow] = [:]
    private var captureTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hosted unit tests must not register shortcuts or open UI.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        installMainMenu()
        installStatusMenu()
        hotKey = GlobalHotKey { [weak self] in self?.startCapture() }
        if !UserDefaults.standard.bool(forKey: "hasOpenedSnaplet") {
            UserDefaults.standard.set(true, forKey: "hasOpenedSnaplet")
            showSettings()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        loginItem.refresh()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showSettings() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        captureTask?.cancel()
        capture.cancel()
        hotKey?.unregister()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        editors.values.forEach { $0.annotationDocument.commitEditing?() }
        guard editors.values.contains(where: { $0.annotationDocument.hasUnsavedChanges }) else {
            return .terminateNow
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Quit without saving your annotations?")
        alert.informativeText = String(localized: "One or more screenshots have changes that haven’t been copied or saved.")
        alert.addButton(withTitle: String(localized: "Keep Editing"))
        alert.addButton(withTitle: String(localized: "Discard and Quit"))
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    @objc func newScreenshot() {
        // Let the status menu or settings button settle before freezing the screen.
        startCapture(after: .milliseconds(180))
    }

    private func startCapture(after delay: Duration = .zero) {
        guard captureTask == nil, NSApp.modalWindow == nil else { return }
        captureTask = Task { [weak self] in
            guard let self else { return }
            defer { captureTask = nil }
            do {
                if delay > .zero { try await Task.sleep(for: delay) }
                let pinned = Set(pins.values.map { CGWindowID($0.windowNumber) })
                if let captured = try await capture.captureRegion(including: pinned) {
                    openEditor(image: captured.image, pointSize: captured.pointSize)
                }
            } catch is CancellationError {
                return
            } catch {
                presentError(error)
            }
        }
    }

    @discardableResult
    func openEditor(image: CGImage, pointSize: CGSize) -> EditorWindowController {
        let id = UUID()
        let controller = EditorWindowController(image: image, pointSize: pointSize)
        controller.onClose = { [weak self] in self?.editors.removeValue(forKey: id) }
        controller.onPin = { [weak self] image in self?.pin(image, editorID: id) }
        editors[id] = controller
        show(controller)
        return controller
    }

    private func show(_ controller: EditorWindowController) {
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    /// The editor stays alive behind its pin, so annotations remain editable.
    private func pin(_ image: CGImage, editorID id: UUID) {
        guard let controller = editors[id], let editorWindow = controller.window else { return }
        let pin = PinnedImageWindow(image: image, pointSize: controller.annotationDocument.pointSize,
                                    near: editorWindow)
        pin.onEdit = { [weak self] in
            self?.removePin(id)
            self?.show(controller)
        }
        pin.onClose = { [weak self] in
            self?.removePin(id)
            self?.editors.removeValue(forKey: id)
        }
        pins[id] = pin
        editorWindow.orderOut(nil)
        pin.makeKeyAndOrderFront(nil)
    }

    private func removePin(_ id: UUID) {
        pins.removeValue(forKey: id)?.orderOut(nil)
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(loginItem: loginItem, shortcutAvailable: hotKey?.isRegistered ?? false) {
                [weak self] in self?.newScreenshot()
            }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 230),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Snaplet"
            window.contentView = NSHostingView(rootView: view)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        loginItem.refresh()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func presentError(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert(error: error)
        guard case CaptureError.permissionDenied = error else {
            alert.runModal()
            return
        }
        alert.addButton(withTitle: String(localized: "Open System Settings"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { SettingsView.openCapturePermission() }
    }

    private func installStatusMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Snaplet")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = String(localized: "Snaplet — Capture & annotate")
        let menu = NSMenu()
        let captureItem = menu.addItem(withTitle: String(localized: "New Screenshot"), action: #selector(newScreenshot), keyEquivalent: "2")
        captureItem.keyEquivalentModifierMask = [.command, .shift]
        captureItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Snaplet"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    private func installMainMenu() {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Quit Snaplet"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "Snaplet", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Undo"), action: #selector(AnnotationCanvasView.undo(_:)), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: String(localized: "Redo"), action: #selector(AnnotationCanvasView.redo(_:)), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        for (title, selector, key) in [(String(localized: "Cut"), "cut:", "x"), (String(localized: "Copy"), "copy:", "c"),
                                       (String(localized: "Paste"), "paste:", "v"), (String(localized: "Select All"), "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        edit.addItem(withTitle: String(localized: "Duplicate"), action: #selector(AnnotationCanvasView.duplicate(_:)), keyEquivalent: "d")
        main.addItem(withTitle: String(localized: "Edit"), action: nil, keyEquivalent: "").submenu = edit
        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowMenu.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(withTitle: String(localized: "Window"), action: nil, keyEquivalent: "").submenu = windowMenu
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = main
    }
}
