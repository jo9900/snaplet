import SwiftUI

struct EditorToolbar: View {
    @Bindable var document: AnnotationDocument
    let copy: () -> Void
    let pin: () -> Void
    let save: () -> Void

    private var editsText: Bool { document.styleTool.usesFontSize }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 3) {
                ForEach(AnnotationTool.allCases, id: \.self) { tool in
                    Button { document.setTool(tool) } label: {
                        Image(systemName: tool.systemImage)
                            // Some symbols have localized glyphs; the Chinese text icon reads "format".
                            .environment(\.locale, Locale(identifier: "en"))
                            .font(.system(size: 15, weight: .medium)).frame(width: 28, height: 28)
                            .background(document.tool == tool ? Color.accentColor.opacity(0.14) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(document.tool == tool ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .help(Text(verbatim: "\(tool.title) (\(tool.shortcut.uppercased()))")).accessibilityLabel(tool.title)
                    .accessibilityAddTraits(document.tool == tool ? [.isSelected] : [])
                }
            }
            Divider().frame(height: 22)
            Group {
                ColorControls(document: document)
                HStack(spacing: 5) {
                    Text("\(Int(editsText ? document.fontSize : document.strokeWidth))")
                        .font(.caption).monospacedDigit().frame(width: 22)
                    Slider(value: Binding(get: { editsText ? document.fontSize : document.strokeWidth }, set: {
                        if editsText { document.setFontSize($0) } else { document.setStrokeWidth($0) }
                    }), in: editsText ? 8...200 : 1...30, step: 1, onEditingChanged: styleEditingChanged)
                        .frame(width: 80)
                        .accessibilityLabel(editsText ? "Text size" : "Stroke width")
                        .help(editsText ? "Text size" : "Stroke width")
                }
            }
            // Redactions have a fixed appearance.
            .disabled(document.styleTool == .redact)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button { document.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!document.canUndo).help("Undo (⌘Z)").accessibilityLabel("Undo")
                Button { document.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!document.canRedo).help("Redo (⇧⌘Z)").accessibilityLabel("Redo")
            }.buttonStyle(.borderless)
            Button(action: pin) { Image(systemName: "pin") }
                .keyboardShortcut("p", modifiers: .command)
                .help("Pin to screen (⌘P)").accessibilityLabel("Pin to screen")
            Button(action: copy) {
                Label(document.showsCopied ? "Copied" : "Copy",
                      systemImage: document.showsCopied ? "checkmark" : "doc.on.doc").fixedSize()
            }
            .keyboardShortcut("c", modifiers: [.command, .shift]).help("Copy image (⌘C)")
            Button(action: save) { Image(systemName: "square.and.arrow.down") }
                .keyboardShortcut("s", modifiers: .command)
                .help("Save PNG… (⌘S)").accessibilityLabel("Save PNG")
        }
    }

    private func styleEditingChanged(_ editing: Bool) {
        if editing { document.beginStyleChange() }
        else { document.finishStyleChange() }
    }
}

private struct ColorControls: View {
    @Bindable var document: AnnotationDocument

    var body: some View {
        HStack(spacing: 6) {
            ForEach(AnnotationStyles.presets, id: \.name) { preset in
                let selected = AnnotationStyles.matches(preset.color, document.color)
                Button { document.setColor(preset.color) } label: {
                    Circle().fill(Color(nsColor: preset.color)).frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.45)))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain).help(preset.name).accessibilityLabel(preset.name)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            ColorPicker("Color", selection: Binding(get: { Color(nsColor: document.color) }, set: {
                document.setColor(NSColor($0))
            }), supportsOpacity: false)
            .labelsHidden().help("More colors").accessibilityLabel("More colors")
        }
    }
}
