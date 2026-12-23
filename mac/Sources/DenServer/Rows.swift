import AppKit
import SwiftUI

/// A row of the menu that shows something, rather than a command to choose.
protocol MenuRow: View {}

extension MenuRow {
    var hosted: NSView {
        let view = RowView(rootView: self.padding(.horizontal, 14).padding(.vertical, 5).frame(width: 330, alignment: .leading))
        view.frame.size = view.fittingSize
        return view
    }
}

/// Takes a click at once, though a menu is never the window in use.
private final class RowView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Den's icon, and whether the server runs.
struct HeaderRow: MenuRow {
    let status: String
    let color: NSColor

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Den Server").font(.headline)
                HStack(spacing: 6) {
                    Circle().fill(Color(nsColor: color)).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(status).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Names on the left, and what they are now. The pairing code has a button that copies it.
struct DetailsRow: MenuRow {
    let code: String
    let spacedCode: String
    let rows: [(name: String, value: String)]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
            GridRow {
                Text("Pairing code").foregroundStyle(.secondary)
                HStack {
                    Text(spacedCode).monospacedDigit().fontWeight(.medium)
                    Spacer()
                    CopyButton(name: "Copy pairing code", text: code)
                }
            }
            ForEach(rows, id: \.name) { row in
                GridRow {
                    Text(row.name).foregroundStyle(.secondary)
                    Text(row.value).monospacedDigit().fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                }
            }
        }
    }
}

/// Copies, and shows a tick for a moment. The menu stays open.
private struct CopyButton: View {
    let name: String
    let text: String
    @State private var copied = 0
    @State private var over = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied += 1
            let this = copied
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if copied == this { copied = 0 } }
        } label: {
            Image(systemName: copied > 0 ? "checkmark" : "doc.on.doc")
                .foregroundStyle(over || copied > 0 ? .primary : .secondary)
                .frame(width: 24, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .help(name)
        .accessibilityLabel(copied > 0 ? "Copied" : name)
    }
}

struct NoteRow: MenuRow {
    let words: String

    var body: some View {
        Text(words).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
