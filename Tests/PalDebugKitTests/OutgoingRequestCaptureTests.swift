import Foundation
import Testing
import PalNetworking
import PalPersistence
@testable import PalDebugKit

@Suite("Request headers as sent")
struct OutgoingRequestCaptureTests {

    @Test func headersAddedInsideTheInspectorAreLoggedAsSent() async throws {
        let store = NetworkLogStore()
        let wire = Wire()
        let api = try client([DebugInspectorInterceptor(store: store), InnerHeaders(), OutgoingRequestCapture(store: store), wire])

        _ = try await api.send(Request<Data>(path: "/items"))

        let entry = try #require(await store.all.first)
        #expect(entry.requestHeaders.isEmpty)
        let sent = try #require(entry.sentHeaders)
        #expect(sent["Authorization"] == "<redacted>")
        #expect(sent["X-Api-Key"] == "<redacted>")
        #expect(sent["X-Gateway-Key"] == "gateway-key")
        #expect(await wire.requests.first?.urlRequest.value(forHTTPHeaderField: "Authorization") == "Bearer token")
        #expect(await store.notedCallCount == 0)
    }

    @Test func concurrentCallsKeepTheirOwnSentHeaders() async throws {
        let store = NetworkLogStore()
        let api = try client([DebugInspectorInterceptor(store: store), EchoCallHeader(), OutgoingRequestCapture(store: store), Wire()])

        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<50 {
                group.addTask { _ = try await api.send(Request<Data>(path: "/items/\(index)", headers: ["X-Call": "\(index)"])) }
            }
            try await group.waitForAll()
        }

        let entries = await store.all
        #expect(entries.count == 50)
        for entry in entries {
            let index = try #require(URL(string: entry.url)).lastPathComponent
            #expect(entry.sentHeaders?["X-Inner"] == index)
        }
        #expect(await store.notedCallCount == 0)
    }

    @Test func aRetriedCallShowsItsLastAttempt() async throws {
        let store = NetworkLogStore()
        let wire = Wire { (_: TransportRequest, count: Int) async throws(NetworkError) -> NetworkResponse in
            guard count >= 3 else { throw .unacceptableStatus(code: 503, data: Data(), headers: [:]) }
            return NetworkResponse(statusCode: 200, data: Data("{}".utf8))
        }
        let api = try client([DebugInspectorInterceptor(store: store), RetryInterceptor(maxRetries: 2, baseDelay: .milliseconds(1)), AttemptStamp(), OutgoingRequestCapture(store: store), wire])

        _ = try await api.send(Request<Data>(path: "/items"))

        let entry = try #require(await store.all.first)
        #expect(entry.statusCode == 200)
        #expect(entry.sentHeaders?["X-Attempt"] == "3")
    }

    @Test func aRefreshedCallAndItsRefreshEachShowTheirOwnHeaders() async throws {
        let store = NetworkLogStore()
        let refreshClient = try client([DebugInspectorInterceptor(store: store), OutgoingRequestCapture(store: store), Wire()])
        let provider = TokenProvider(store: StoredTokens(AuthTokens(accessToken: "old", refreshToken: "r1")), refresher: ClientRefresher(client: refreshClient))
        let api = try client([DebugInspectorInterceptor(store: store), AuthInterceptor(tokenProvider: provider), OutgoingRequestCapture(store: store), freshTokenWire()])

        _ = try await api.send(Request<Data>(path: "/items", headers: ["X-Call": "items"]))

        let entries = await store.all
        #expect(entries.count == 2)
        let refresh = try #require(entries.first { $0.url.hasSuffix("/token") })
        let call = try #require(entries.first { $0.url.hasSuffix("/items") })
        #expect(refresh.sentHeaders?["X-Refresh"] == "yes")
        #expect(call.sentHeaders?["X-Call"] == "items")
        #expect(call.sentHeaders?["Authorization"] == "<redacted>")
        #expect(call.sentHeaders?["X-Refresh"] == nil)
        #expect(await store.notedCallCount == 0)
    }

    @Test func aRefresherClientWithoutAnInspectorLeavesTheCallsHeadersAlone() async throws {
        let store = NetworkLogStore()
        let refreshClient = try client([OutgoingRequestCapture(store: store), Wire(status: 400)])
        let provider = TokenProvider(store: StoredTokens(AuthTokens(accessToken: "old", refreshToken: "r1")), refresher: ClientRefresher(client: refreshClient))
        let api = try client([DebugInspectorInterceptor(store: store), AuthInterceptor(tokenProvider: provider), OutgoingRequestCapture(store: store), freshTokenWire()])

        let error = await failure { () async throws(NetworkError) -> Data in try await api.send(Request<Data>(path: "/items", headers: ["X-Call": "items"])) }

        #expect(error?.statusCode == 401)
        let call = try #require(await store.all.first)
        #expect(await store.all.count == 1)
        #expect(call.sentHeaders?["X-Call"] == "items")
        #expect(call.sentHeaders?["X-Refresh"] == nil)
        #expect(await store.notedCallCount == 0)
    }

    @Test func anInterceptorThatReplacesTheOptionsShowsTheHeadersTheCallEnteredWith() async throws {
        let store = NetworkLogStore()
        let api = try client([DebugInspectorInterceptor(store: store), ReplacesOptions(), InnerHeaders(), OutgoingRequestCapture(store: store), Wire()])

        _ = try await api.send(Request<Data>(path: "/items", headers: ["X-Entry": "1"]))

        let entry = try #require(await store.all.first)
        #expect(entry.sentHeaders == nil)
        #expect(entry.requestHeaders == ["X-Entry": "1"])
        #expect(await store.notedCallCount == 0)
    }

    @Test func aMockedCallIsMarkedAndKeepsTheHeadersItEnteredWith() async throws {
        let store = NetworkLogStore()
        let defaults = UserDefaultsService(defaults: try #require(UserDefaults(suiteName: "pal.debug.tests.\(UUID().uuidString)")))
        let registry = MockRegistry(defaults: defaults, store: temporaryMockStore())
        await registry.setGlobalEnabled(true)
        await registry.upsert(MockRecord(method: "GET", path: "/items", isEnabled: true, statusCode: 200, body: Data("{}".utf8)))
        let wire = Wire()
        let api = try client([DebugInspectorInterceptor(store: store), MockInterceptor(registry: registry, logStore: store), InnerHeaders(), OutgoingRequestCapture(store: store), wire])

        _ = try await api.send(Request<Data>(path: "/items", headers: ["X-Entry": "1"]))

        let entry = try #require(await store.all.first)
        #expect(entry.wasMocked)
        #expect(entry.sentHeaders == nil)
        #expect(entry.requestHeaders == ["X-Entry": "1"])
        #expect(await wire.requests.isEmpty)
        #expect(await store.notedCallCount == 0)
    }

    @Test func aRealCallIsNotMarkedAsMocked() async throws {
        let store = NetworkLogStore()
        let defaults = UserDefaultsService(defaults: try #require(UserDefaults(suiteName: "pal.debug.tests.\(UUID().uuidString)")))
        let registry = MockRegistry(defaults: defaults, store: temporaryMockStore())
        await registry.setGlobalEnabled(true)
        let api = try client([DebugInspectorInterceptor(store: store), MockInterceptor(registry: registry, logStore: store), OutgoingRequestCapture(store: store), Wire()])

        _ = try await api.send(Request<Data>(path: "/items"))

        let entry = try #require(await store.all.first)
        #expect(entry.wasMocked == false)
        #expect(entry.sentHeaders != nil)
    }

    @Test func theCaptureWithoutAnInspectorPassesTheCallThrough() async throws {
        let store = NetworkLogStore()
        let wire = Wire()
        let api = try client([InnerHeaders(), OutgoingRequestCapture(store: store), wire])

        _ = try await api.send(Request<Data>(path: "/items"))

        #expect(await store.all.isEmpty)
        #expect(await store.notedCallCount == 0)
        #expect(await wire.requests.count == 1)
    }

    @Test func theCaptureOutsideTheInspectorFindsNoCall() async throws {
        let store = NetworkLogStore()
        let api = try client([OutgoingRequestCapture(store: store), DebugInspectorInterceptor(store: store), InnerHeaders(), Wire()])

        _ = try await api.send(Request<Data>(path: "/items"))

        let entry = try #require(await store.all.first)
        #expect(entry.sentHeaders == nil)
        #expect(await store.notedCallCount == 0)
    }

    @Test func anInactiveCaptureNotesNothing() async throws {
        let store = NetworkLogStore()
        let api = try client([DebugInspectorInterceptor(store: store), InnerHeaders(), OutgoingRequestCapture(store: store) { false }, Wire()])

        _ = try await api.send(Request<Data>(path: "/items"))

        let entry = try #require(await store.all.first)
        #expect(entry.sentHeaders == nil)
        #expect(await store.notedCallCount == 0)
    }

    @Test func aCallThatFailsBeforeTheCaptureKeepsTheHeadersItEnteredWith() async throws {
        let store = NetworkLogStore()
        let api = try client([DebugInspectorInterceptor(store: store), FailsEarly(), OutgoingRequestCapture(store: store), Wire()])

        let error = await failure { () async throws(NetworkError) -> Data in try await api.send(Request<Data>(path: "/items", headers: ["X-Entry": "1"])) }

        #expect(error != nil)
        let entry = try #require(await store.all.first)
        #expect(entry.sentHeaders == nil)
        #expect(entry.requestHeaders == ["X-Entry": "1"])
        #expect(await store.notedCallCount == 0)
    }

    @Test func aCancelledCallIsRecordedWithItsSentHeadersAndLeavesNoNotes() async throws {
        let store = NetworkLogStore()
        let wire = Wire { (_: TransportRequest, _: Int) async throws(NetworkError) -> NetworkResponse in
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                throw .cancelled
            }
            return NetworkResponse(statusCode: 200)
        }
        let api = try client([DebugInspectorInterceptor(store: store), InnerHeaders(), OutgoingRequestCapture(store: store), wire])

        let call = Task { try await api.send(Request<Data>(path: "/items")) }
        while await wire.requests.isEmpty {
            await Task.yield()
        }
        call.cancel()
        _ = await call.result

        let entry = try #require(await store.all.first)
        #expect(entry.errorDescription == "cancelled")
        #expect(entry.sentHeaders?["X-Gateway-Key"] == "gateway-key")
        #expect(await store.notedCallCount == 0)
    }

    @Test func theTransportGetsTheSameRequestWithOrWithoutDebugKit() async throws {
        let plainWire = Wire()
        let debugWire = Wire()
        let store = NetworkLogStore()
        let plain = try client([InnerHeaders(), plainWire])
        let debug = try client([DebugInspectorInterceptor(store: store), InnerHeaders(), OutgoingRequestCapture(store: store), debugWire])
        let request = Request<Data>(method: .post, path: "/items", headers: ["X-Entry": "1"], body: .data(Data("{}".utf8), contentType: "application/json"))

        _ = try await plain.send(request)
        _ = try await debug.send(request)

        let sentPlain = try #require(await plainWire.requests.first)
        let sentDebug = try #require(await debugWire.requests.first)
        #expect(sentPlain.urlRequest == sentDebug.urlRequest)
        #expect(sentPlain.options.flags.isEmpty)
        #expect(sentDebug.options.flags.keys.sorted() == [ExchangeTag.flag])
    }

    @Test func aURLChangedInsideLeavesTheRowsURLAsTheCallEntered() async throws {
        let store = NetworkLogStore()
        let wire = Wire()
        let api = try client([DebugInspectorInterceptor(store: store), AddsQueryItem(), OutgoingRequestCapture(store: store), wire])

        _ = try await api.send(Request<Data>(path: "/items"))

        let entry = try #require(await store.all.first)
        #expect(try #require(URL(string: entry.url)).query() == nil)
        #expect(await wire.requests.first?.urlRequest.url?.query() == "api-key=abc")
    }
}

// MARK: - Helpers

/// Answers at the chain's inner end and keeps what it received.
private actor Wire: Interceptor {
    private(set) var requests: [TransportRequest] = []
    private let respond: @Sendable (TransportRequest, Int) async throws(NetworkError) -> NetworkResponse

    init(respond: @escaping @Sendable (TransportRequest, Int) async throws(NetworkError) -> NetworkResponse) {
        self.respond = respond
    }

    init(status: Int = 200) {
        self.init { (_: TransportRequest, _: Int) async throws(NetworkError) -> NetworkResponse in
            guard (200...299).contains(status) else {
                throw .unacceptableStatus(code: status, data: Data(), headers: [:])
            }
            return NetworkResponse(statusCode: status, data: Data("{}".utf8))
        }
    }

    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        requests.append(request)
        return try await respond(request, requests.count)
    }
}

/// The headers an app's own interceptor and `AuthInterceptor` add inside the inspector.
private struct InnerHeaders: Interceptor {
    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        var request = request
        request.urlRequest.setValue("gateway-key", forHTTPHeaderField: "X-Gateway-Key")
        request.urlRequest.setValue("Bearer token", forHTTPHeaderField: "Authorization")
        request.urlRequest.setValue("k", forHTTPHeaderField: "X-Api-Key")
        return try await next(request)
    }
}

private struct EchoCallHeader: Interceptor {
    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        var request = request
        request.urlRequest.setValue(request.urlRequest.value(forHTTPHeaderField: "X-Call"), forHTTPHeaderField: "X-Inner")
        return try await next(request)
    }
}

private actor AttemptStamp: Interceptor {
    private var attempts = 0

    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        attempts += 1
        var request = request
        request.urlRequest.setValue("\(attempts)", forHTTPHeaderField: "X-Attempt")
        return try await next(request)
    }
}

private struct ReplacesOptions: Interceptor {
    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        try await next(TransportRequest(urlRequest: request.urlRequest, options: RequestOptions(requiresAuth: request.options.requiresAuth)))
    }
}

private struct FailsEarly: Interceptor {
    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        throw NetworkError.invalidRequest
    }
}

private struct AddsQueryItem: Interceptor {
    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        var request = request
        if let url = request.urlRequest.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "api-key", value: "abc")]
            request.urlRequest.url = components.url
        }
        return try await next(request)
    }
}

private actor StoredTokens: TokenStore {
    private var stored: AuthTokens?

    init(_ tokens: AuthTokens?) {
        stored = tokens
    }

    func tokens() async -> AuthTokens? { stored }
    func save(_ tokens: AuthTokens) async { stored = tokens }
    func clear() async { stored = nil }
}

/// Refreshes through a client of its own, as the guide wires one: no `AuthInterceptor`.
private struct ClientRefresher: TokenRefreshService {
    let client: HTTPClient

    func refresh(using refreshToken: String) async throws -> AuthTokens {
        _ = try await client.send(Request<Data>(method: .post, path: "/token", headers: ["X-Refresh": "yes"], options: RequestOptions(requiresAuth: false)))
        return AuthTokens(accessToken: "new", refreshToken: "r2")
    }
}

/// Answers 401 unless the call carries the refreshed token.
private func freshTokenWire() -> Wire {
    Wire { (request: TransportRequest, _: Int) async throws(NetworkError) -> NetworkResponse in
        guard request.urlRequest.value(forHTTPHeaderField: "Authorization") == "Bearer new" else {
            throw .unacceptableStatus(code: 401, data: Data(), headers: [:])
        }
        return NetworkResponse(statusCode: 200, data: Data("{}".utf8))
    }
}

private func client(_ interceptors: [any Interceptor]) throws -> HTTPClient {
    HTTPClient(baseURL: try #require(URL(string: "https://api.example.com")), interceptors: interceptors)
}

private func failure(_ call: () async throws(NetworkError) -> Data) async -> NetworkError? {
    do {
        _ = try await call()
        return nil
    } catch {
        return error
    }
}
