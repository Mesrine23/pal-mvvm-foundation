import Foundation

/// How Logs show a body: from its content type, or from its bytes when the type
/// doesn't say.
enum BodyFormat: Sendable, Equatable {

    /// JSON, re-indented from the original text.
    case json

    /// Text, shown as is.
    case text

    /// An image, shown as one.
    case image

    /// Anything else, shown as its type and size.
    case binary

    /// Classifies a body.
    /// - Parameters:
    ///   - contentType: The body's `Content-Type`, parameters included.
    ///   - data: The bytes Logs hold.
    ///   - isCut: Whether the bytes stop where the budget cut the body.
    init(contentType: String?, data: Data, isCut: Bool) {
        let mediaType = contentType?
            .split(separator: ";", maxSplits: 1)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if let mediaType, Self.isJSON(mediaType) {
            self = .json
        } else if let mediaType, mediaType.hasPrefix("image/") {
            self = .image
        } else if let mediaType, Self.isText(mediaType) {
            self = .text
        } else if Self.isUTF8(data, isCut: isCut) {
            self = mediaType == nil && Self.opensLikeJSON(data) ? .json : .text
        } else {
            self = .binary
        }
    }

    private static func isJSON(_ mediaType: String) -> Bool {
        mediaType == "application/json" || mediaType == "text/json" || mediaType.hasSuffix("+json")
    }

    private static func isText(_ mediaType: String) -> Bool {
        mediaType.hasPrefix("text/")
            || mediaType == "application/xml"
            || mediaType.hasSuffix("+xml")
            || mediaType == "application/x-www-form-urlencoded"
            || mediaType == "application/javascript"
    }

    private static func isUTF8(_ data: Data, isCut: Bool) -> Bool {
        // A cut can split the last character, so its last three bytes don't count.
        String(data: isCut ? data.dropLast(3) : data, encoding: .utf8) != nil
    }

    private static func opensLikeJSON(_ data: Data) -> Bool {
        guard let first = data.first(where: { !JSONReindenter.isWhitespace($0) }) else { return false }
        return first == UInt8(ascii: "{") || first == UInt8(ascii: "[")
    }
}
