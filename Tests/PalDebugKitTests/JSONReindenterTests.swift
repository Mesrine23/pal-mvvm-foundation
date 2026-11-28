import Foundation
import Testing
@testable import PalDebugKit

@Test func reindentingGivesTwoSpacesPerLevel() throws {
    let out = try #require(JSONReindenter.reindent(Data(#"{"a":[1,2],"b":{"c":null}}"#.utf8)))
    #expect(out.text == """
    {
      "a": [
        1,
        2
      ],
      "b": {
        "c": null
      }
    }
    """)
    #expect(out.isComplete)
}

@Test func reindentingKeepsKeyOrderNumberSpellingEscapesAndDuplicateKeys() throws {
    let input = #"{"b":1.0,"a":1e3,"c":12345678901234567890,"d":"é\/x","a":2}"#
    let out = try #require(JSONReindenter.reindent(Data(input.utf8)))
    let lines = out.text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    #expect(lines == ["{", #""b": 1.0,"#, #""a": 1e3,"#, #""c": 12345678901234567890,"#, #""d": "é\/x","#, #""a": 2"#, "}"])
}

@Test func reindentingLeavesStringsAlone() throws {
    let input = #"{"k":"a,b:{c}[d]\"e\\","n":"line\nbreak"}"#
    let out = try #require(JSONReindenter.reindent(Data(input.utf8)))
    #expect(out.text.contains(#""k": "a,b:{c}[d]\"e\\","#))
    #expect(out.text.contains(#""n": "line\nbreak""#))
}

@Test func emptyContainersStayOnOneLine() throws {
    let out = try #require(JSONReindenter.reindent(Data(#"{"a":{},"b":[ ],"c":[{}]}"#.utf8)))
    #expect(out.text == """
    {
      "a": {},
      "b": [],
      "c": [
        {}
      ]
    }
    """)
}

@Test func prettyAndMinifiedInputGiveTheSameText() throws {
    let minified = try #require(JSONReindenter.reindent(Data(#"{"a":[1,{"b":true}]}"#.utf8)))
    let pretty = try #require(JSONReindenter.reindent(Data("\u{FEFF}{\r\n\t\"a\" : [ 1 ,\n {\"b\":true} ]\n}\n".utf8)))
    #expect(minified == pretty)
}

@Test func textThatDoesNotOpenLikeJSONIsNotReindented() {
    #expect(JSONReindenter.reindent(Data(#""hello""#.utf8)) == nil)
    #expect(JSONReindenter.reindent(Data("42".utf8)) == nil)
    #expect(JSONReindenter.reindent(Data("<html></html>".utf8)) == nil)
    #expect(JSONReindenter.reindent(Data()) == nil)
}

@Test func truncatedJSONIsReindentedAsFarAsItGoes() throws {
    let out = try #require(JSONReindenter.reindent(Data(#"{"a":[1,2"#.utf8)))
    #expect(out.text == "{\n  \"a\": [\n    1,\n    2")
    #expect(out.isComplete)
}

@Test func indentationStopsGrowingPastTheMaximumLevel() throws {
    let input = String(repeating: "[", count: 1_000) + "1" + String(repeating: "]", count: 1_000)
    let out = try #require(JSONReindenter.reindent(Data(input.utf8)))
    let widest = out.text.components(separatedBy: "\n").map { line in line.count - line.drop(while: { $0 == " " }).count }.max()
    #expect(widest == JSONReindenter.maxIndentLevel * 2)
}

@Test func anOutputLimitStopsOnACharacterBoundary() throws {
    let input = "[" + String(repeating: #""ééééé","#, count: 2_000) + #""é"]"#
    let out = try #require(JSONReindenter.reindent(Data(input.utf8), outputLimit: 3_990))
    #expect(!out.isComplete)
    #expect((3_990...3_993).contains(out.text.utf8.count))
    #expect(!out.text.contains("\u{FFFD}"))
}

@Test func onlyWhitespaceBetweenTokensChanges() throws {
    var generator = SeededGenerator(seed: 0x5EED)
    for _ in 0..<300 {
        let object: Any = Bool.random(using: &generator)
            ? [randomJSONValue(depth: 1, using: &generator)]
            : ["k": randomJSONValue(depth: 1, using: &generator)]
        let options: JSONSerialization.WritingOptions = Bool.random(using: &generator) ? [.prettyPrinted] : []
        let data = try JSONSerialization.data(withJSONObject: object, options: options)
        let out = try #require(JSONReindenter.reindent(data))
        #expect(withoutWhitespaceBetweenTokens(Array(data)) == withoutWhitespaceBetweenTokens(Array(out.text.utf8)))
        let original = try JSONSerialization.jsonObject(with: data)
        let reparsed = try JSONSerialization.jsonObject(with: Data(out.text.utf8))
        #expect(NSDictionary(dictionary: ["v": reparsed]) == NSDictionary(dictionary: ["v": original]))
    }
}

private func withoutWhitespaceBetweenTokens(_ bytes: [UInt8]) -> [UInt8] {
    var out: [UInt8] = []
    var inString = false
    var escaped = false
    for byte in bytes {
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
        if byte == UInt8(ascii: "\"") {
            inString = true
        }
        if !JSONReindenter.isWhitespace(byte) {
            out.append(byte)
        }
    }
    return out
}

private func randomJSONValue(depth: Int, using generator: inout SeededGenerator) -> Any {
    switch Int.random(in: 0...(depth > 4 ? 3 : 5), using: &generator) {
    case 0:
        return Int.random(in: -1_000_000...1_000_000, using: &generator)
    case 1:
        return Double.random(in: -1_000...1_000, using: &generator)
    case 2:
        return randomString(using: &generator)
    case 3:
        return Bool.random(using: &generator) ? NSNull() : Bool.random(using: &generator)
    case 4:
        return (0..<Int.random(in: 0...4, using: &generator)).map { _ in randomJSONValue(depth: depth + 1, using: &generator) }
    default:
        var dictionary: [String: Any] = [:]
        for _ in 0..<Int.random(in: 0...4, using: &generator) {
            dictionary[randomString(using: &generator)] = randomJSONValue(depth: depth + 1, using: &generator)
        }
        return dictionary
    }
}

private func randomString(using generator: inout SeededGenerator) -> String {
    let alphabet = Array("ab ,:{}[]\"\\/é😀\n\t")
    return String((0..<Int.random(in: 0...8, using: &generator)).map { _ in alphabet.randomElement(using: &generator) ?? "a" })
}
