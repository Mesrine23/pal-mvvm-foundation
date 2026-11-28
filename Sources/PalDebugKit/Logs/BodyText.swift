import Foundation

/// The text Logs show for a JSON or text body: a short preview on the request's
/// screen, and the whole body in the full-screen viewer.
enum BodyText {

    /// How much of a body the request's screen shows, in bytes.
    static let previewLimit = 4_000

    /// The start of a body, re-indented when it's JSON, and whether it's the whole body.
    static func preview(of data: Data, as format: BodyFormat) -> (text: String, isWhole: Bool) {
        if format == .json, let reindented = JSONReindenter.reindent(data, outputLimit: previewLimit) {
            return (reindented.text, reindented.isComplete)
        }
        let end = characterBoundary(in: data, upTo: previewLimit)
        return (String(decoding: data.prefix(end), as: UTF8.self), end == data.count)
    }

    /// A whole body as text, re-indented when it's JSON.
    static func whole(of data: Data, as format: BodyFormat) -> String {
        if format == .json, let reindented = JSONReindenter.reindent(data) {
            return reindented.text
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// The longest line the full-screen viewer shows unbroken, in characters.
    static let viewerLineLimit = 10_000

    /// A whole body for the full-screen viewer, re-indented when it's JSON, and whether
    /// any of its lines were broken. A text view lays out a whole line at once, so a
    /// line of several MB would cost tens of times its size.
    static func forViewer(of data: Data, as format: BodyFormat) -> (text: String, brokeLongLines: Bool) {
        breakingLongLines(whole(of: data, as: format))
    }

    /// Breaks every line longer than `limit` characters into lines of `limit` characters.
    static func breakingLongLines(_ text: String, limit: Int = viewerLineLimit) -> (text: String, brokeLongLines: Bool) {
        var text = text
        let broken: String? = text.withUTF8 { bytes in
            guard hasLine(in: bytes, longerThan: limit) else { return nil }
            var out: [UInt8] = []
            out.reserveCapacity(bytes.count + bytes.count / limit + 1)
            var length = 0
            for byte in bytes {
                if byte == UInt8(ascii: "\n") {
                    length = 0
                } else if byte & 0xC0 != 0x80 {
                    if length == limit {
                        out.append(UInt8(ascii: "\n"))
                        length = 0
                    }
                    length += 1
                }
                out.append(byte)
            }
            return String(decoding: out, as: UTF8.self)
        }
        return broken.map { ($0, true) } ?? (text, false)
    }

    private static func hasLine(in bytes: UnsafeBufferPointer<UInt8>, longerThan limit: Int) -> Bool {
        var length = 0
        for byte in bytes {
            if byte == UInt8(ascii: "\n") {
                length = 0
            } else if byte & 0xC0 != 0x80 {
                length += 1
                if length > limit { return true }
            }
        }
        return false
    }

    /// The largest length up to `limit` that doesn't end inside a UTF-8 character.
    static func characterBoundary(in data: Data, upTo limit: Int) -> Int {
        guard limit < data.count else { return data.count }
        var end = limit
        while end > 0, data[data.startIndex + end] & 0xC0 == 0x80 {
            end -= 1
        }
        return end
    }
}
