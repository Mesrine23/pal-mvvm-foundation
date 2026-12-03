import Foundation
import Testing
import PalPersistence
@testable import PalNetworking
@testable import PalDebugKit

@Test func bodiesPastTwentyKBAreKeptWhole() async throws {
    let store = NetworkLogStore()
    let interceptor = DebugInspectorInterceptor(store: store)
    let sent = Data(repeating: UInt8(ascii: "s"), count: 100_000)
    let received = Data(repeating: UInt8(ascii: "r"), count: 100_000)
    let request = try logRequest("https://example.com/upload", body: sent, contentType: "text/plain")
    _ = try await interceptor.intercept(request) { _ in
        NetworkResponse(statusCode: 200, headers: ["Content-Type": "text/plain"], data: received)
    }
    let entry = try #require(await store.all.first)
    #expect(entry.requestBody?.data == sent)
    #expect(entry.requestBody?.contentType == "text/plain")
    #expect(entry.responseBody?.data == received)
    #expect(entry.responseBody?.contentType == "text/plain")
}

@Test func aFailedCallKeepsItsBodyAndHeaders() async throws {
    let store = NetworkLogStore()
    let interceptor = DebugInspectorInterceptor(store: store)
    let errorBody = Data(#"{"error":"invalid_grant"}"#.utf8)
    let headers = ["Content-Type": "application/json", "Set-Cookie": "session=1"]
    let request = try logRequest("https://example.com/login")
    await #expect(throws: NetworkError.self) {
        try await interceptor.intercept(request) { _ throws(NetworkError) in
            throw .unacceptableStatus(code: 400, data: errorBody, headers: headers)
        }
    }
    let entry = try #require(await store.all.first)
    #expect(entry.statusCode == 400)
    #expect(entry.responseBody?.data == errorBody)
    #expect(entry.responseBody?.contentType == "application/json")
    #expect(entry.responseHeaders == ["Content-Type": "application/json", "Set-Cookie": "<redacted>"])
    #expect(entry.errorDescription == "unacceptableStatus(400, 25 body bytes, 2 headers)")
}

@Test func aMockedErrorKeepsItsBody() async throws {
    let store = NetworkLogStore()
    let defaults = UserDefaultsService(defaults: try #require(UserDefaults(suiteName: "pal.debug.tests.\(UUID().uuidString)")))
    let registry = MockRegistry(defaults: defaults, store: temporaryMockStore())
    await registry.setGlobalEnabled(true)
    let mockedBody = Data(#"{"error":"mocked"}"#.utf8)
    await registry.upsert(MockRecord(method: "GET", path: "/users", isEnabled: true, statusCode: 422, body: mockedBody))
    let inspector = DebugInspectorInterceptor(store: store)
    let mock = MockInterceptor(registry: registry)
    let request = try logRequest("https://example.com/users", method: "GET")
    await #expect(throws: NetworkError.self) {
        try await inspector.intercept(request) { inner throws(NetworkError) in
            try await mock.intercept(inner) { _ throws(NetworkError) in
                throw .transport(URLError(.cannotConnectToHost))
            }
        }
    }
    let entry = try #require(await store.all.first)
    #expect(entry.statusCode == 422)
    #expect(entry.responseBody?.data == mockedBody)
}

@Test func responseHeadersAreKeptWithSensitiveOnesRedacted() async throws {
    let store = NetworkLogStore()
    let interceptor = DebugInspectorInterceptor(store: store)
    let request = try logRequest("https://example.com/users", method: "GET")
    _ = try await interceptor.intercept(request) { _ in
        NetworkResponse(statusCode: 200, headers: ["Content-Type": "application/json", "Set-Cookie": "a=b", "X-Request-ID": "42"], data: Data("[]".utf8))
    }
    let entry = try #require(await store.all.first)
    #expect(entry.responseHeaders == ["Content-Type": "application/json", "Set-Cookie": "<redacted>", "X-Request-ID": "42"])
}

@Test func aTransportFailureHasNoResponseBody() async throws {
    let store = NetworkLogStore()
    let interceptor = DebugInspectorInterceptor(store: store)
    let request = try logRequest("https://example.com/users", method: "GET")
    await #expect(throws: NetworkError.self) {
        try await interceptor.intercept(request) { _ throws(NetworkError) in
            throw .transport(URLError(.timedOut))
        }
    }
    let entry = try #require(await store.all.first)
    #expect(entry.statusCode == nil)
    #expect(entry.responseBody == nil)
    #expect(entry.responseHeaders.isEmpty)
}

@Test func anUploadedFileIsReadWhenTheCallEnds() async throws {
    let directory = try makeUploadDirectory()
    let file = directory.appending(path: "photo.bin")
    try Data("before".utf8).write(to: file)
    var options = RequestOptions()
    options.uploadFileURL = file
    let request = try logRequest("https://example.com/upload", contentType: "application/octet-stream", options: options)
    let store = NetworkLogStore()
    let interceptor = DebugInspectorInterceptor(store: store)

    _ = try await interceptor.intercept(request) { _ throws(NetworkError) in
        do {
            try Data("after!".utf8).write(to: file)
        } catch {
            throw .transport(URLError(.cannotWriteToFile))
        }
        return NetworkResponse(statusCode: 201)
    }

    let body = try #require(await store.all.first?.requestBody)
    #expect(body.data == Data("after!".utf8))
    #expect(body.size == 6)
    #expect(body.fileName == "photo.bin")
    #expect(body.contentType == "application/octet-stream")
    try FileManager.default.removeItem(at: directory)
}

@Test func anUploadedFileIsReadUpToTheBudget() async throws {
    let directory = try makeUploadDirectory()
    let file = directory.appending(path: "large.bin")
    try Data(repeating: 9, count: 150).write(to: file)
    var options = RequestOptions()
    options.uploadFileURL = file
    let store = NetworkLogStore(bodyBudget: 100)
    let interceptor = DebugInspectorInterceptor(store: store)

    _ = try await interceptor.intercept(try logRequest("https://example.com/upload", options: options)) { _ in
        NetworkResponse(statusCode: 201)
    }

    let body = try #require(await store.all.first?.requestBody)
    #expect(body.data?.count == 100)
    #expect(body.size == 150)
    #expect(body.isCut)
    try FileManager.default.removeItem(at: directory)
}

@Test func anUploadedFileThatCannotBeReadIsNamed() async throws {
    var options = RequestOptions()
    options.uploadFileURL = FileManager.default.temporaryDirectory.appending(path: "missing-\(UUID().uuidString).bin")
    let store = NetworkLogStore()
    let interceptor = DebugInspectorInterceptor(store: store)

    _ = try await interceptor.intercept(try logRequest("https://example.com/upload", options: options)) { _ in
        NetworkResponse(statusCode: 201)
    }

    let body = try #require(await store.all.first?.requestBody)
    guard case .unreadable(let reason) = body.content else {
        Issue.record("expected an unreadable body, got \(body.content)")
        return
    }
    #expect(!reason.isEmpty)
    #expect(body.fileName?.hasPrefix("missing-") == true)
}

private func makeUploadDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: "pal-debugkit-upload-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}
