import AppKit
import SwiftUI

/// A row of the menu that shows something and does nothing.
protocol MenuRow: View {}

extension MenuRow {
    var hosted: NSView {
        let view = NSHostingView(rootView: self.padding(.horizontal, 14).padding(.vertical, 5).frame(width: 290, alignment: .leading))
        view.frame.size = view.fittingSize
        return view
    }
}

/// Den's icon, and whether the server runs.
struct HeaderRow: MenuRow {
    let status: String
    let color: NSColor

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Den").font(.headline)
                HStack(spacing: 6) {
                    Circle().fill(Color(nsColor: color)).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(status).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Names on the left, and what they are now.
struct DetailsRow: MenuRow {
    let rows: [(name: String, value: String)]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
            ForEach(rows, id: \.name) { row in
                GridRow {
                    Text(row.name).foregroundStyle(.secondary)
                    Text(row.value).monospacedDigit().fontWeight(.medium)
                }
            }
        }
    }
}

struct NoteRow: MenuRow {
    let words: String

    var body: some View {
        Text(words).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
