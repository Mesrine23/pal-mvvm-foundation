#if canImport(UIKit)
import ImageIO
import SwiftUI

/// One body on the request's screen: what Logs hold of it, then the body by its
/// format — a preview of JSON or text with a link to the whole body, an image, or
/// the type and size of anything else.
struct LogBodySection: View {

    let title: String
    let logBody: NetworkLogBody
    let bodyBudget: Int

    @State private var rendering: Rendering?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Section(title) {
            if let fileName = logBody.fileName {
                LabeledContent("File", value: fileName)
            }
            switch logBody.content {
            case .dropped:
                Text("Dropped to keep Logs within \(Self.size(bodyBudget)) of bodies. It was \(Self.size(logBody.size)).")
                    .foregroundStyle(.secondary)
            case .unreadable(let reason):
                Text("The file couldn't be read: \(reason)")
                    .foregroundStyle(.secondary)
            case .kept(let data):
                if logBody.isCut {
                    Text("Showing the first \(Self.size(data.count)) of \(Self.size(logBody.size)).")
                        .foregroundStyle(.secondary)
                }
                content(of: data)
            }
        }
        .task { await render() }
    }

    @ViewBuilder
    private func content(of data: Data) -> some View {
        switch rendering {
        case nil:
            ProgressView()
        case .text(let preview, let isWhole, let format):
            Text(preview)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !isWhole {
                NavigationLink("Whole body · \(Self.size(data.count))") {
                    LogBodyViewer(title: title, data: data, format: format)
                }
            }
        case .image(let image):
            Image(decorative: image, scale: displayScale)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
            typeAndSize(fallback: "Image")
        case .binary:
            typeAndSize(fallback: "Binary")
        }
    }

    private func typeAndSize(fallback: String) -> some View {
        LabeledContent(logBody.contentType ?? fallback, value: Self.size(logBody.size))
    }

    private func render() async {
        guard rendering == nil, let data = logBody.data else { return }
        let contentType = logBody.contentType
        let isCut = logBody.isCut
        let (format, preview) = await Task.detached(priority: .userInitiated) {
            let format = BodyFormat(contentType: contentType, data: data, isCut: isCut)
            let preview = format == .json || format == .text ? BodyText.preview(of: data, as: format) : nil
            return (format, preview)
        }.value
        if let preview {
            rendering = .text(preview: preview.text, isWhole: preview.isWhole, format: format)
        } else if format == .image, let image = Self.thumbnail(of: data) {
            rendering = .image(image)
        } else {
            rendering = .binary
        }
    }

    private static let thumbnailPixels = 1_200

    private static func thumbnail(of data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private enum Rendering: Equatable {
        case text(preview: String, isWhole: Bool, format: BodyFormat)
        case image(CGImage)
        case binary
    }
}
#endif
