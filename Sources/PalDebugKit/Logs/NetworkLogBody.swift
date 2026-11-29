import Foundation

/// A request or response body as Logs keep it: its bytes (whole, or cut to the
/// store's body budget), its full size and content type, and the file it was sent
/// from, if any. Nothing in it is masked.
struct NetworkLogBody: Sendable, Equatable {

    /// What Logs hold of the body.
    enum Content: Sendable, Equatable {
        /// The bytes: the whole body, or its start when the budget cut it.
        case kept(Data)
        /// Dropped by the store to keep its bodies within the budget.
        case dropped
        /// An upload's file that couldn't be read, with the reason.
        case unreadable(String)
    }

    var content: Content

    /// The body's full size in bytes, as sent or received.
    let size: Int

    /// The `Content-Type` the body was sent or received with.
    let contentType: String?

    /// The name of the file the body was uploaded from.
    let fileName: String?

    init(content: Content, size: Int, contentType: String?, fileName: String? = nil) {
        self.content = content
        self.size = size
        self.contentType = contentType
        self.fileName = fileName
    }

    /// The bytes Logs hold, or `nil` once dropped or when the file couldn't be read.
    var data: Data? {
        guard case .kept(let data) = content else { return nil }
        return data
    }

    /// Whether Logs hold less than the whole body.
    var isCut: Bool {
        guard let data else { return false }
        return data.count < size
    }

    /// How the body is shown, or `nil` when Logs hold none of it.
    var format: BodyFormat? {
        data.map { BodyFormat(contentType: contentType, data: $0, isCut: isCut) }
    }

    /// How much of a body a mock seeded from it starts with, in bytes.
    static let seedLimit = 20_000

    /// The text a mock seeded from this body starts with: the body as received, up to
    /// its first 20,000 bytes, when it's JSON or text, and empty otherwise, since the
    /// mock editor holds text only and a whole body can be too much for it.
    var seedText: String {
        guard let data, let format, format == .json || format == .text else { return "" }
        let end = BodyText.characterBoundary(in: data, upTo: Self.seedLimit)
        return String(decoding: data.prefix(end), as: UTF8.self)
    }
}
