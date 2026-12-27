import SwiftUI

/// Always-visible keyboard shortcuts below the canvas.
struct ShortcutBar: View {
    let document: AnnotationDocument

    var body: some View {
        HStack(spacing: 11) {
            ForEach(AnnotationTool.allCases) { tool in
                hint(tool.shortcut.uppercased(), tool.shortTitle, isActive: document.tool == tool)
            }
            Spacer(minLength: 0)
            hint("⌘C", "Copy")
            hint("⌘S", "Save")
            hint("⌘P", "Pin")
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: Self.height)
    }

    static let height: CGFloat = 28

    private func hint(_ key: String, _ title: String, isActive: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(key).fontWeight(.semibold)
                .padding(.horizontal, 4).frame(minWidth: 17, minHeight: 17)
                .background(isActive ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 4))
            Text(title)
        }
        .foregroundStyle(isActive ? Color.primary : Color.secondary)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(key)")
    }
}
