import SwiftUI

struct EditorView: View {
    @Bindable var document: AnnotationDocument
    let copy: () -> Void
    let pin: () -> Void
    let save: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            EditorToolbar(document: document, copy: copy, pin: pin, save: save)
                .padding(12)
            Divider()
            AnnotationCanvas(document: document)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            ShortcutBar(document: document)
        }
        .onChange(of: document.hasUnsavedChanges) {
            if document.hasUnsavedChanges { document.showsCopied = false }
        }
        .task(id: document.showsCopied) {
            if document.showsCopied {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { document.showsCopied = false }
            }
        }
    }
}
