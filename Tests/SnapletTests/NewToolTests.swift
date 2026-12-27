import AppKit
import SwiftUI
import XCTest
@testable import Snaplet

@MainActor
final class NewToolTests: XCTestCase {
    private let size = CGSize(width: 200, height: 150)

    func testRedactionDoesNotDependOnTheContentItCovers() throws {
        let area = CGRect(x: 20, y: 20, width: 60, height: 40)
        let first = try image(secret: .black, in: area)
        let second = try image(secret: .systemPink, in: area)
        XCTAssertNotEqual(bytes(first), bytes(second))
        // A fractional edge must still cover the whole source pixel.
        let redaction = annotation(.redact, from: CGPoint(x: 19.7, y: 19.7), to: CGPoint(x: 80.3, y: 60.3))
        let results = try [first, second].map {
            bytes(try XCTUnwrap(AnnotationRenderer.render(image: $0, pointSize: size, annotations: [redaction])))
        }
        XCTAssertEqual(results[0], results[1])
        XCTAssertNotEqual(results[0], bytes(try image(secret: .white, in: area)), "The mosaic should be visible")
    }

    func testRedactionCanCoverTheWholeImage() throws {
        let redaction = annotation(.redact, from: .zero, to: CGPoint(x: 200, y: 150))
        let results = try [NSColor.black, .white].map { color in
            bytes(try XCTUnwrap(AnnotationRenderer.render(
                image: try image(secret: color, in: CGRect(origin: .zero, size: size)),
                pointSize: size, annotations: [redaction])))
        }
        XCTAssertEqual(results[0], results[1])
    }

    func testStepsCountUpAndResizeAroundTheOppositeCorner() throws {
        let document = AnnotationDocument(image: try image(), pointSize: size)
        document.setTool(.step)
        for expected in ["1", "2", "3"] {
            let step = document.makeAnnotation(at: CGPoint(x: 60, y: 60))
            XCTAssertEqual(step.text, expected)
            document.beginTransaction()
            document.update(step)
            document.commitTransaction()
        }
        document.undo()
        XCTAssertEqual(document.makeAnnotation(at: .zero).text, "3")
        document.select(document.annotations.last?.id)
        document.duplicateSelection()
        XCTAssertEqual(document.selectedAnnotation?.text, "3")

        let step = document.annotations[0]
        let corner = step.handles[0]
        let resized = step.resized(handle: 2, to: CGPoint(x: corner.x + step.bounds.width * 2,
                                                          y: corner.y + step.bounds.height * 2))
        XCTAssertEqual(resized.fontSize, step.fontSize * 2, accuracy: 0.01)
        XCTAssertEqual(resized.bounds.minX, corner.x, accuracy: 0.01)
        XCTAssertEqual(resized.bounds.minY, corner.y, accuracy: 0.01)
    }

    func testHighlighterTintsWithoutHidingAndMovesWithItsPath() throws {
        var stroke = annotation(.highlighter, from: CGPoint(x: 20, y: 50), to: CGPoint(x: 100, y: 50))
        stroke.points = [stroke.start, CGPoint(x: 60, y: 50), stroke.end]
        stroke.strokeWidth = 16
        stroke.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let rendered = try XCTUnwrap(AnnotationRenderer.render(image: try image(), pointSize: size, annotations: [stroke]))
        let data = bytes(rendered)
        let offset = 50 * rendered.bytesPerRow + 60 * 4
        XCTAssertEqual(data[offset], 255)
        XCTAssertEqual(Double(data[offset + 1]), 153, accuracy: 3)
        XCTAssertTrue(stroke.contains(CGPoint(x: 60, y: 55), tolerance: 1))
        XCTAssertFalse(stroke.contains(CGPoint(x: 60, y: 70), tolerance: 1))
        XCTAssertEqual(stroke.moved(by: CGSize(width: 10, height: 5), within: size).points[1], CGPoint(x: 70, y: 55))
    }

    func testStylesAreRememberedPerToolFamily() throws {
        let suite = "NewToolTests.styles"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        let document = AnnotationDocument(image: try image(), pointSize: size, defaults: defaults)
        document.setColor(blue)
        document.setStrokeWidth(7)
        document.setTool(.highlighter)
        XCTAssertFalse(AnnotationStyles.matches(document.color, blue))
        XCTAssertEqual(document.strokeWidth, 16)
        let reopened = AnnotationDocument(image: try image(), pointSize: size, defaults: defaults)
        XCTAssertTrue(AnnotationStyles.matches(reopened.color, blue))
        XCTAssertEqual(reopened.strokeWidth, 7)
    }

    func testChoosingAnotherToolLeavesThePreviousAnnotationUnchanged() throws {
        let document = AnnotationDocument(image: try image(), pointSize: size)
        let arrow = document.makeAnnotation(at: .zero)
        document.update(arrow)
        document.select(arrow.id)
        document.setTool(.rectangle)
        document.setColor(.blue)
        XCTAssertEqual(document.annotations, [arrow])
    }

    func testKeyboardChoosesToolsAndGroupsNudgesIntoOneUndoStep() throws {
        let document = AnnotationDocument(image: try image(), pointSize: size)
        let canvas = AnnotationCanvasView(document: document)
        canvas.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        canvas.keyDown(with: key(.keyDown, "r", code: 15))
        XCTAssertEqual(document.tool, .rectangle)
        canvas.keyDown(with: key(.keyDown, "v", code: 9))
        XCTAssertEqual(document.tool, .select)
        XCTAssertEqual(Set(AnnotationTool.allCases.map(\.shortcut)).count, AnnotationTool.allCases.count)

        let shape = annotation(.rectangle, from: CGPoint(x: 10, y: 10), to: CGPoint(x: 40, y: 40))
        document.update(shape)
        document.select(shape.id)
        for _ in 0..<3 { canvas.keyDown(with: key(.keyDown, "\u{F703}", code: 124)) }
        canvas.keyUp(with: key(.keyUp, "\u{F703}", code: 124))
        XCTAssertEqual(document.annotations.first?.bounds.minX, 13)
        document.undo()
        XCTAssertEqual(document.annotations, [shape])
    }

    func testWindowFramesConvertCoordinatesAndSkipOtherLayers() {
        func window(layer: Int = 0, process: Int = 1, _ frame: CGRect) -> [String: Any] {
            [kCGWindowLayer as String: layer, kCGWindowOwnerPID as String: process,
             kCGWindowAlpha as String: 1.0, kCGWindowBounds as String: frame.dictionaryRepresentation]
        }
        let frame = CGRect(x: 100, y: 50, width: 300, height: 200)
        let frames = WindowFrames.frames(from: [window(layer: 25, frame), window(process: 9, frame), window(frame),
                                                window(CGRect(x: 0, y: 0, width: 5, height: 5))],
                                         excludingProcess: 9, primaryHeight: 1000)
        XCTAssertEqual(frames, [CGRect(x: 100, y: 750, width: 300, height: 200)])
        let screen = CGRect(x: 200, y: 0, width: 800, height: 900)
        XCTAssertEqual(WindowFrames.clipped(frames, to: screen), [CGRect(x: 0, y: 750, width: 200, height: 150)])
        XCTAssertTrue(WindowFrames.clipped(frames, to: CGRect(x: 2000, y: 0, width: 800, height: 900)).isEmpty)
    }

    func testDetachedCropKeepsItsPixels() throws {
        let source = try image(secret: .black, in: CGRect(x: 0, y: 0, width: 50, height: 50))
        let crop = try XCTUnwrap(source.cropping(to: CGRect(x: 40, y: 40, width: 20, height: 20)))
        let copy = CapturedImage.detached(crop)
        XCTAssertEqual([copy.width, copy.height], [20, 20])
        XCTAssertLessThan(copy.bytesPerRow, source.bytesPerRow)
        let data = bytes(copy)
        XCTAssertEqual(data[0], 0)
        XCTAssertEqual(data[19 * copy.bytesPerRow + 19 * 4], 255)
    }

    func testPinningHidesTheEditorAndEditingBringsItBack() throws {
        let delegate = AppDelegate()
        let editor = delegate.openEditor(image: try image(), pointSize: size)
        defer { editor.window?.orderOut(nil) }
        let shape = annotation(.rectangle, from: CGPoint(x: 10, y: 10), to: CGPoint(x: 40, y: 40))
        editor.annotationDocument.update(shape)
        editor.pinImage()
        XCTAssertEqual(delegate.pins.count, 1)
        XCTAssertEqual(editor.window?.isVisible, false)
        delegate.pins.values.first?.edit(nil)
        XCTAssertTrue(delegate.pins.isEmpty)
        XCTAssertEqual(editor.window?.isVisible, true)
        XCTAssertEqual(editor.annotationDocument.annotations, [shape])
        editor.pinImage()
        delegate.pins.values.first?.closePin(nil)
        XCTAssertTrue(delegate.pins.isEmpty)
        XCTAssertTrue(delegate.editors.isEmpty)
    }

    func testShortcutBarFitsTheSmallestEditorWindow() throws {
        let document = AnnotationDocument(image: try image(), pointSize: size)
        let editor = EditorWindowController(image: try image(), pointSize: size)
        let window = try XCTUnwrap(editor.window)
        // SwiftUI updates sizing constraints after the first layout, not during it.
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(window.minSize, NSSize(width: 920, height: 440))
        let minimum = window.minSize.width
        for language in ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es"] {
            let bar = ShortcutBar(document: document).hints(spacing: 6).font(.system(size: 11)).lineLimit(1)
                .environment(\.locale, Locale(identifier: language))
            XCTAssertLessThanOrEqual(NSHostingView(rootView: bar).fittingSize.width, minimum, language)
        }
    }

    func testEveryLanguageIsBundledWithTheSameStrings() throws {
        let app = Bundle(for: AppDelegate.self)
        for language in ["zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es"] {
            let path = try XCTUnwrap(app.path(forResource: language, ofType: "lproj"), language)
            let bundle = try XCTUnwrap(Bundle(path: path))
            for key in ["Redact", "New Screenshot", "Copied", "Discard these annotations?"] {
                XCTAssertNotEqual(bundle.localizedString(forKey: key, value: key, table: nil), key, "\(language): \(key)")
            }
        }
    }

    func testPinnedImagesStayWithinTheScreenAndLargeEnoughToGrab() throws {
        let editor = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 400, height: 300),
                              styleMask: .borderless, backing: .buffered, defer: false)
        editor.isReleasedWhenClosed = false
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame.size
        for pointSize in [CGSize(width: 200, height: 900), CGSize(width: 1200, height: 8)] {
            let pin = PinnedImageWindow(image: try image(), pointSize: pointSize, near: editor)
            for _ in 0..<40 { pin.zoom(by: 1.3) }
            XCTAssertLessThanOrEqual(pin.frame.width, screen.width + 1)
            XCTAssertLessThanOrEqual(pin.frame.height, screen.height + 1)
            for _ in 0..<40 { pin.zoom(by: 0.7) }
            XCTAssertGreaterThanOrEqual(pin.frame.height, 7)
            XCTAssertGreaterThanOrEqual(pin.frame.width, 24)
        }
    }

    private func annotation(_ tool: AnnotationTool, from start: CGPoint, to end: CGPoint) -> Annotation {
        Annotation(tool: tool, start: start, end: end, color: .red, strokeWidth: 2, fontSize: 24)
    }

    private func key(_ type: NSEvent.EventType, _ characters: String, code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    /// A white image with one colored area, measured from the top left.
    private func image(secret: NSColor = .white, in area: CGRect = .zero) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(secret.cgColor)
        context.fill(area)
        return try XCTUnwrap(context.makeImage())
    }

    private func bytes(_ image: CGImage) -> [UInt8] {
        let data = image.dataProvider!.data!
        return Array(UnsafeBufferPointer(start: CFDataGetBytePtr(data)!, count: CFDataGetLength(data)))
    }
}
