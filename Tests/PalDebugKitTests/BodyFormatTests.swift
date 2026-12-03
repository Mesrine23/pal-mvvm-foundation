import Foundation
import Testing
@testable import PalDebugKit

@Test(arguments: ["application/json", "application/json; charset=utf-8", "application/problem+json", "text/json", "Application/JSON"])
func jsonTypesAreJSON(contentType: String) {
    #expect(BodyFormat(contentType: contentType, data: Data("{}".utf8), isCut: false) == .json)
}

@Test(arguments: ["text/plain", "text/html; charset=utf-8", "application/xml", "application/atom+xml", "application/x-www-form-urlencoded", "application/javascript"])
func textTypesAreText(contentType: String) {
    #expect(BodyFormat(contentType: contentType, data: Data([0xFF, 0x00]), isCut: false) == .text)
}

@Test func imageTypesAreImages() {
    #expect(BodyFormat(contentType: "image/png", data: Data([0x89, 0x50]), isCut: false) == .image)
    #expect(BodyFormat(contentType: "image/jpeg", data: Data([0xFF, 0xD8]), isCut: false) == .image)
}

@Test func withoutATypeTheBytesDecide() {
    #expect(BodyFormat(contentType: nil, data: Data(#"{"a":1}"#.utf8), isCut: false) == .json)
    #expect(BodyFormat(contentType: nil, data: Data(" \n[1]".utf8), isCut: false) == .json)
    #expect(BodyFormat(contentType: nil, data: Data("hello".utf8), isCut: false) == .text)
    #expect(BodyFormat(contentType: nil, data: Data([0xFF, 0xFE, 0x00]), isCut: false) == .binary)
}

@Test func anyOtherTypeIsTextOnlyWhenAllOfItIsText() {
    let textParts = Data("--b\r\nContent-Disposition: form-data; name=\"a\"\r\n\r\n{\"x\":1}\r\n--b--\r\n".utf8)
    var binaryPart = Data("--b\r\nContent-Type: image/png\r\n\r\n".utf8)
    binaryPart.append(contentsOf: [0x89, 0x50, 0x4E, 0x47, 0xFF, 0x00])
    #expect(BodyFormat(contentType: "multipart/form-data; boundary=b", data: textParts, isCut: false) == .text)
    #expect(BodyFormat(contentType: "multipart/form-data; boundary=b", data: binaryPart, isCut: false) == .binary)
    #expect(BodyFormat(contentType: "application/octet-stream", data: Data(#"{"a":1}"#.utf8), isCut: false) == .text)
}

@Test func aBodyCutInsideACharacterIsStillText() {
    let cut = Data(String(repeating: "é", count: 10).utf8).prefix(9)
    #expect(BodyFormat(contentType: nil, data: cut, isCut: true) == .text)
    #expect(BodyFormat(contentType: nil, data: cut, isCut: false) == .binary)
}

@Test func aJSONPreviewIsReindentedAndSaysWhetherItIsWhole() throws {
    let small = BodyText.preview(of: Data(#"{"a":1}"#.utf8), as: .json)
    #expect(small.text == "{\n  \"a\": 1\n}")
    #expect(small.isWhole)

    let large = Data(("[" + Array(repeating: #"{"id":1,"name":"x"}"#, count: 1_000).joined(separator: ",") + "]").utf8)
    let preview = BodyText.preview(of: large, as: .json)
    #expect(!preview.isWhole)
    #expect(preview.text.hasPrefix("[\n  {\n    \"id\": 1,"))
    #expect((BodyText.previewLimit...(BodyText.previewLimit + 8)).contains(preview.text.utf8.count))
}

@Test func aTextPreviewStopsBeforeACharacterItWouldSplit() {
    let data = Data((String(repeating: "a", count: BodyText.previewLimit - 1) + "éé").utf8)
    let preview = BodyText.preview(of: data, as: .text)
    #expect(preview.text == String(repeating: "a", count: BodyText.previewLimit - 1))
    #expect(!preview.isWhole)
}

@Test func theWholeBodyIsReindentedJSONOrTheTextAsIs() {
    #expect(BodyText.whole(of: Data(#"{"a":[]}"#.utf8), as: .json) == "{\n  \"a\": []\n}")
    #expect(BodyText.whole(of: Data(#"{"a":[]}"#.utf8), as: .text) == #"{"a":[]}"#)
    #expect(BodyText.whole(of: Data(#""just a string""#.utf8), as: .json) == #""just a string""#)
}

@Test func aMockSeedsFromJSONOrTextAsReceivedAndFromNothingElse() {
    let json = #"{"b":1.0,"a":2}"#
    #expect(keptBody(Data(json.utf8), contentType: "application/json").seedText == json)
    #expect(keptBody(Data("plain".utf8), contentType: "text/plain").seedText == "plain")
    #expect(keptBody(Data([0x89, 0x50, 0x4E, 0x47]), contentType: "image/png").seedText.isEmpty)
    #expect(keptBody(Data([0xFF, 0xFE, 0x00]), contentType: "application/pdf").seedText.isEmpty)
    #expect(NetworkLogBody(content: .dropped, size: 10, contentType: "application/json").seedText.isEmpty)
}

@Test func theViewerBreaksLinesLongerThanItsLimit() {
    let text = String(repeating: "a", count: 25_000) + "\nshort"
    let shown = BodyText.breakingLongLines(text)
    #expect(shown.brokeLongLines)
    #expect(shown.text.components(separatedBy: "\n").map(\.count) == [10_000, 10_000, 5_000, 5])
}

@Test func theViewerLeavesShortLinesAlone() {
    let text = String(repeating: "a", count: 10_000) + "\nb"
    let shown = BodyText.breakingLongLines(text)
    #expect(!shown.brokeLongLines)
    #expect(shown.text == text)
}

@Test func aViewerBreakNeverSplitsACharacter() {
    let shown = BodyText.breakingLongLines(String(repeating: "é", count: 10_001))
    #expect(shown.text.components(separatedBy: "\n").map(\.count) == [10_000, 1])
    #expect(!shown.text.contains("\u{FFFD}"))
}

@Test func aMockSeedStopsAtTwentyKBOnACharacterBoundary() {
    let long = keptBody(Data(repeating: UInt8(ascii: "a"), count: 30_000), contentType: "text/plain")
    #expect(long.seedText.utf8.count == NetworkLogBody.seedLimit)
    let straddling = keptBody(Data((String(repeating: "a", count: NetworkLogBody.seedLimit - 1) + "é").utf8), contentType: "text/plain")
    #expect(straddling.seedText == String(repeating: "a", count: NetworkLogBody.seedLimit - 1))
}
