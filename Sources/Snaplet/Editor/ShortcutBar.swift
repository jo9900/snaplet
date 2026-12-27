import SwiftUI

/// Always-visible keyboard shortcuts below the canvas.
struct ShortcutBar: View {
    static let height: CGFloat = 28
    let document: AnnotationDocument

    var body: some View {
        // Longer languages use tighter spacing instead of truncated labels.
        ViewThatFits(in: .horizontal) {
            hints(spacing: 11)
            hints(spacing: 6)
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .frame(height: Self.height)
    }

    func hints(spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(AnnotationTool.allCases) { tool in
                hint(tool.shortcut.uppercased(), tool.shortTitle, isActive: document.tool == tool)
            }
            Spacer(minLength: 0)
            hint("⌘C", "Copy")
            hint("⌘S", "Save")
            hint("⌘P", "Pin")
        }
        .padding(.horizontal, 12)
    }

    private func hint(_ key: String, _ title: LocalizedStringKey, isActive: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: key).fontWeight(.semibold)
                .padding(.horizontal, 4).frame(minWidth: 17, minHeight: 17)
                .background(isActive ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 4))
            Text(title)
        }
        .foregroundStyle(Color.primary.opacity(isActive ? 1 : 0.72))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

private extension AnnotationTool {
    var shortTitle: LocalizedStringKey {
        switch self {
        case .select: "Select"
        case .arrow: "Arrow"
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .text: "Text"
        case .step: "Step"
        case .highlighter: "Highlight"
        case .redact: "Redact"
        }
    }
}
