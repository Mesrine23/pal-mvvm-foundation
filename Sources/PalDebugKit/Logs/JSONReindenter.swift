import Foundation

/// Re-indents JSON text without re-serialising it: every byte outside the whitespace
/// between tokens is copied as is, so keys keep the server's order and values their
/// spelling (`1.0`, `é`, duplicate keys), which `JSONSerialization` would change.
enum JSONReindenter {

    /// A re-indented text, and whether it covers the whole input.
    struct Reindented: Equatable {
        let text: String
        let isComplete: Bool
    }

    /// Nesting deeper than this is indented no further.
    static let maxIndentLevel = 32

    private static let indentWidth = 2

    /// Re-indents JSON text, two spaces per level.
    /// - Parameters:
    ///   - data: UTF-8 text.
    ///   - outputLimit: The output size, in bytes, at which to stop; `nil` re-indents everything.
    /// - Returns: The re-indented text, or `nil` when the text doesn't open with `{` or `[`.
    ///   Malformed or truncated JSON is re-indented as far as it goes, and loses no byte but whitespace.
    static func reindent(_ data: Data, outputLimit: Int? = nil) -> Reindented? {
        data.withUnsafeBytes { raw in
            reindent(raw.bindMemory(to: UInt8.self), outputLimit: outputLimit)
        }
    }

    static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
    }

    private static func reindent(_ bytes: UnsafeBufferPointer<UInt8>, outputLimit: Int?) -> Reindented? {
        let count = bytes.count
        var index = 0
        skipWhitespace(in: bytes, from: &index)
        if index + 2 < count, bytes[index] == 0xEF, bytes[index + 1] == 0xBB, bytes[index + 2] == 0xBF {
            index += 3
            skipWhitespace(in: bytes, from: &index)
        }
        guard index < count, bytes[index] == UInt8(ascii: "{") || bytes[index] == UInt8(ascii: "[") else {
            return nil
        }

        var out: [UInt8] = []
        out.reserveCapacity(outputLimit.map { min($0 + 4, count * 2) } ?? count + count / 2)
        var depth = 0
        var inString = false
        var escaped = false

        while index < count {
            let byte = bytes[index]
            if let outputLimit, out.count >= outputLimit, byte & 0xC0 != 0x80 {
                break
            }
            index += 1
            if inString {
                out.append(byte)
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""):
                inString = true
                out.append(byte)
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                let closer = byte == UInt8(ascii: "{") ? UInt8(ascii: "}") : UInt8(ascii: "]")
                var next = index
                skipWhitespace(in: bytes, from: &next)
                out.append(byte)
                if next < count, bytes[next] == closer {
                    out.append(closer)
                    index = next + 1
                } else {
                    depth += 1
                    appendNewline(to: &out, depth: depth)
                }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth = max(depth - 1, 0)
                appendNewline(to: &out, depth: depth)
                out.append(byte)
            case UInt8(ascii: ","):
                out.append(byte)
                appendNewline(to: &out, depth: depth)
            case UInt8(ascii: ":"):
                out.append(byte)
                out.append(UInt8(ascii: " "))
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\n"), UInt8(ascii: "\r"):
                break
            default:
                out.append(byte)
            }
        }
        var rest = index
        skipWhitespace(in: bytes, from: &rest)
        return Reindented(text: String(decoding: out, as: UTF8.self), isComplete: rest >= count)
    }

    private static func skipWhitespace(in bytes: UnsafeBufferPointer<UInt8>, from index: inout Int) {
        while index < bytes.count, isWhitespace(bytes[index]) {
            index += 1
        }
    }

    private static func appendNewline(to out: inout [UInt8], depth: Int) {
        out.append(UInt8(ascii: "\n"))
        out.append(contentsOf: repeatElement(UInt8(ascii: " "), count: min(depth, maxIndentLevel) * indentWidth))
    }
}
