import Foundation
import PalNetworking

/// The outermost interceptor: records every exchange (request start → response/error)
/// with real timing into a ``NetworkLogStore``: request and response headers, with
/// sensitive ones redacted at capture, and whole bodies, a failed call's and a file
/// upload's included. It tags each call in the request's options, so an innermost
/// ``OutgoingRequestCapture`` can note the headers the call is sent with, and
/// ``MockInterceptor`` that a mock answered it. While `isActive` is false, calls pass
/// through unrecorded and untagged.
struct DebugInspectorInterceptor: Interceptor {

    private let store: NetworkLogStore
    private let isActive: @Sendable () -> Bool

    init(store: NetworkLogStore, isActive: @escaping @Sendable () -> Bool = { true }) {
        self.store = store
        self.isActive = isActive
    }

    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        guard isActive() else {
            return try await next(request)
        }
        let clock = ContinuousClock()
        let start = clock.now
        let method = request.urlRequest.httpMethod ?? "GET"
        let url = request.urlRequest.url?.absoluteString ?? "<no url>"
        let requestHeaders = Self.redact(request.urlRequest.allHTTPHeaderFields ?? [:])
        let tag = UUID()

        do {
            let response = try await next(ExchangeTag.tagged(request, with: tag))
            let duration = clock.now - start
            await store.record(NetworkLogEntry(
                method: method,
                url: url,
                requestHeaders: requestHeaders,
                requestBody: Self.requestBody(of: request, readingUpTo: store.bodyBudget),
                statusCode: response.statusCode,
                duration: duration,
                responseHeaders: Self.redact(response.headers),
                responseBody: Self.body(response.data, headers: response.headers),
                errorDescription: nil
            ), tag: tag)
            return response
        } catch {
            let duration = clock.now - start
            await store.record(NetworkLogEntry(
                method: method,
                url: url,
                requestHeaders: requestHeaders,
                requestBody: Self.requestBody(of: request, readingUpTo: store.bodyBudget),
                statusCode: error.statusCode,
                duration: duration,
                responseHeaders: Self.redact(error.responseHeaders ?? [:]),
                responseBody: Self.responseBody(of: error),
                errorDescription: String(describing: error)
            ), tag: tag)
            throw error
        }
    }

    private static let sensitiveKeys: Set<String> = [
        "authorization", "cookie", "set-cookie", "x-api-key", "api-key", "proxy-authorization",
    ]

    static func redact(_ headers: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for (key, value) in headers {
            out[key] = sensitiveKeys.contains(key.lowercased()) ? "<redacted>" : value
        }
        return out
    }

    /// The request's body as it entered the chain, or its upload file, read now that the call has ended.
    private static func requestBody(of request: TransportRequest, readingUpTo limit: Int) -> NetworkLogBody? {
        let contentType = request.urlRequest.value(forHTTPHeaderField: "Content-Type")
        if let data = request.urlRequest.httpBody {
            return body(data, contentType: contentType)
        }
        guard let fileURL = request.options.uploadFileURL else { return nil }
        return fileBody(at: fileURL, contentType: contentType, readingUpTo: limit)
    }

    private static func fileBody(at fileURL: URL, contentType: String?, readingUpTo limit: Int) -> NetworkLogBody {
        do {
            let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let handle = try FileHandle(forReadingFrom: fileURL)
            let data = try handle.read(upToCount: min(size, limit)) ?? Data()
            try handle.close()
            return NetworkLogBody(content: .kept(data), size: size, contentType: contentType, fileName: fileURL.lastPathComponent)
        } catch {
            return NetworkLogBody(content: .unreadable(error.localizedDescription), size: 0, contentType: contentType, fileName: fileURL.lastPathComponent)
        }
    }

    private static func responseBody(of error: NetworkError) -> NetworkLogBody? {
        guard case .unacceptableStatus(_, let data, let headers) = error else { return nil }
        return body(data, headers: headers)
    }

    private static func body(_ data: Data, headers: [String: String]) -> NetworkLogBody? {
        let contentType = headers.first { $0.key.caseInsensitiveCompare("Content-Type") == .orderedSame }?.value
        return body(data, contentType: contentType)
    }

    private static func body(_ data: Data, contentType: String?) -> NetworkLogBody? {
        data.isEmpty ? nil : NetworkLogBody(content: .kept(data), size: data.count, contentType: contentType)
    }
}
