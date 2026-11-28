#if canImport(UIKit)
import SwiftUI

/// A whole JSON or text body, full screen, with select, copy and find. JSON is
/// re-indented off the main actor, which takes seconds for a body of tens of MB, and
/// lines longer than ``BodyText/viewerLineLimit`` characters are broken, with a note.
struct LogBodyViewer: View {

    let title: String
    let data: Data
    let format: BodyFormat

    @State private var text: String?
    @State private var brokeLongLines = false
    @State private var textView = BodyTextView.Controller()

    var body: some View {
        Group {
            if let text {
                VStack(alignment: .leading, spacing: 0) {
                    if brokeLongLines {
                        Text("Lines longer than \(BodyText.viewerLineLimit.formatted()) characters are broken here; a copy keeps the breaks.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                    }
                    BodyTextView(text: text, controller: textView)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Find", systemImage: "magnifyingglass") { textView.presentFind() }
                    .disabled(text == nil)
            }
        }
        .task {
            guard text == nil else { return }
            let data = data
            let format = format
            let shown = await Task.detached(priority: .userInitiated) {
                BodyText.forViewer(of: data, as: format)
            }.value
            brokeLongLines = shown.brokeLongLines
            text = shown.text
        }
    }
}
#endif
