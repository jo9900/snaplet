import AppKit
import Observation

@MainActor @Observable
final class AnnotationDocument {
    let image: CGImage
    let pointSize: CGSize
    var tool: AnnotationTool = .arrow
    private(set) var color: NSColor = AnnotationStyles.presets[0].color
    private(set) var strokeWidth: CGFloat = 3
    var fontSize: CGFloat = 24
    var showsCopied = false
    var selectedID: UUID?
    private(set) var annotations: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var exportedAnnotations: [Annotation] = []
    @ObservationIgnored private var transaction: [Annotation]?
    @ObservationIgnored private var styles: AnnotationStyles
    @ObservationIgnored var commitEditing: (() -> Void)?
    @ObservationIgnored var copyImage: (() -> Void)?

    /// Pass user defaults to remember the last used styles between screenshots.
    init(image: CGImage, pointSize: CGSize, defaults: UserDefaults? = nil) {
        styles = AnnotationStyles(defaults: defaults)
        self.image = image
        self.pointSize = CGSize(width: max(1, pointSize.width), height: max(1, pointSize.height))
        loadToolStyle()
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var hasUnsavedChanges: Bool { annotations != exportedAnnotations }
    var selectedAnnotation: Annotation? { annotations.first { $0.id == selectedID } }
    /// The tool that style controls apply to.
    var styleTool: AnnotationTool { selectedAnnotation?.tool ?? tool }
    private var nextStep: String {
        String((annotations.filter { $0.tool == .step }.compactMap { Int($0.text) }.max() ?? 0) + 1)
    }

    func markExported() { exportedAnnotations = annotations }

    func setTool(_ value: AnnotationTool) {
        commitEditing?()
        commitTransaction()
        // A new drawing tool starts fresh, so style changes don't alter the previous annotation.
        if value != tool, value != .select { selectedID = nil }
        tool = value
        if selectedID == nil { loadToolStyle() }
    }

    private func loadToolStyle() {
        color = styles.color(for: tool)
        strokeWidth = styles.strokeWidth(for: tool)
        fontSize = styles.fontSize
    }

    func select(_ id: UUID?) {
        selectedID = id
        if let annotation = selectedAnnotation {
            color = annotation.color
            strokeWidth = annotation.strokeWidth
            fontSize = annotation.fontSize
        } else {
            loadToolStyle()
        }
    }

    func setColor(_ value: NSColor) {
        changeStyle {
            color = value
            styles.setColor(value, for: styleTool)
            updateSelected { $0.color = value }
        }
    }

    func setStrokeWidth(_ value: CGFloat) {
        guard value.isFinite else { return }
        changeStyle {
            strokeWidth = min(30, max(1, value))
            styles.setStrokeWidth(strokeWidth, for: styleTool)
            updateSelected { $0.strokeWidth = strokeWidth }
        }
    }

    func setFontSize(_ value: CGFloat) {
        guard value.isFinite else { return }
        changeStyle {
            fontSize = min(200, max(8, value))
            styles.setFontSize(fontSize)
            updateSelected { $0.fontSize = fontSize }
        }
    }

    func beginStyleChange() { commitEditing?(); beginTransaction() }
    func finishStyleChange() { commitTransaction() }

    private func changeStyle(_ change: () -> Void) {
        commitEditing?()
        let isStandalone = transaction == nil
        if isStandalone { beginTransaction() }
        change()
        if isStandalone { commitTransaction() }
    }

    private func updateSelected(_ change: (inout Annotation) -> Void) {
        guard let index = annotations.firstIndex(where: { $0.id == selectedID }) else { return }
        change(&annotations[index])
    }

    func makeAnnotation(at point: CGPoint) -> Annotation {
        Annotation(tool: tool, start: point, end: point, color: color,
                   strokeWidth: strokeWidth, fontSize: fontSize,
                   text: tool == .step ? nextStep : "", points: tool == .highlighter ? [point] : [])
    }

    /// Repeated calls share one undo step until the transaction is committed.
    func nudgeSelection(by delta: CGSize) {
        guard let selected = selectedAnnotation else { return }
        beginTransaction()
        update(selected.moved(by: delta, within: pointSize))
    }

    func duplicateSelection() {
        commitEditing?()
        commitTransaction()
        guard let selected = selectedAnnotation else { return }
        var copy = selected.moved(by: CGSize(width: 12, height: 12), within: pointSize)
        copy.id = UUID()
        if copy.tool == .step { copy.text = nextStep }
        beginTransaction()
        update(copy)
        select(copy.id)
        commitTransaction()
    }

    func beginTransaction() {
        if transaction == nil { transaction = annotations }
    }

    func update(_ annotation: Annotation) {
        if let index = annotations.firstIndex(where: { $0.id == annotation.id }) {
            annotations[index] = annotation
        } else {
            annotations.append(annotation)
        }
    }

    func remove(_ id: UUID) { annotations.removeAll { $0.id == id } }

    func commitTransaction() {
        guard let before = transaction else { return }
        transaction = nil
        guard before != annotations else { return }
        undoStack.append(before)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func cancelTransaction() {
        guard let before = transaction else { return }
        annotations = before
        transaction = nil
        select(selectedAnnotation == nil ? nil : selectedID)
    }

    func undo() {
        commitEditing?()
        commitTransaction()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        select(nil)
    }

    func redo() {
        commitEditing?()
        commitTransaction()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        select(nil)
    }

    func deleteSelection() {
        commitEditing?()
        guard let selectedID else { return }
        beginTransaction()
        remove(selectedID)
        select(nil)
        commitTransaction()
    }

    func renderedImage() -> CGImage? {
        commitEditing?()
        return AnnotationRenderer.render(image: image, pointSize: pointSize, annotations: annotations)
    }
}
