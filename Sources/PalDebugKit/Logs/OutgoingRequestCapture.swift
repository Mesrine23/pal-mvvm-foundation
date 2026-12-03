import Foundation
import PalNetworking

/// The innermost interceptor: notes the request headers each call reaches the transport
/// with, redacted as the inspector redacts, for the call the inspector records, and
/// changes nothing. A later attempt's replace an earlier one's, so a retried or
/// refreshed call keeps its last attempt's. Without an inspector around it, or while
/// `isActive` is false, it notes nothing.
struct OutgoingRequestCapture: Interceptor {

    private let store: NetworkLogStore
    private let isActive: @Sendable () -> Bool

    init(store: NetworkLogStore, isActive: @escaping @Sendable () -> Bool = { true }) {
        self.store = store
        self.isActive = isActive
    }

    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        if isActive(), let tag = ExchangeTag.tag(of: request) {
            await store.noteSentHeaders(DebugInspectorInterceptor.redact(request.urlRequest.allHTTPHeaderFields ?? [:]), for: tag)
        }
        return try await next(request)
    }
}
