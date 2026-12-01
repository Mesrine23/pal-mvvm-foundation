import Foundation
import PalNetworking

/// Short-circuits the chain with a stubbed response when an enabled mock matches.
/// Placed inside the inspector, so mocked exchanges still appear in the Logs tab,
/// marked as mocked when it reports to the inspector's store. While `isActive` is
/// false, calls pass through unanswered.
///
/// It validates the mock's status **itself** — non-2xx throws `.unacceptableStatus`
/// (it sits above the transport's validation) — so a custom status works uniformly
/// and the app's real decoder still runs on the stubbed body.
struct MockInterceptor: Interceptor {

    private let registry: MockRegistry
    private let logStore: NetworkLogStore?
    private let isActive: @Sendable () -> Bool

    init(registry: MockRegistry, logStore: NetworkLogStore? = nil, isActive: @escaping @Sendable () -> Bool = { true }) {
        self.registry = registry
        self.logStore = logStore
        self.isActive = isActive
    }

    func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        guard isActive() else {
            return try await next(request)
        }
        let method = request.urlRequest.httpMethod ?? "GET"
        guard let mock = await registry.match(method: method, url: request.urlRequest.url) else {
            return try await next(request)
        }
        if let logStore, let tag = ExchangeTag.tag(of: request) {
            await logStore.noteMocked(for: tag)
        }
        guard (200...299).contains(mock.statusCode) else {
            throw NetworkError.unacceptableStatus(code: mock.statusCode, data: mock.body, headers: mock.headers)
        }
        return NetworkResponse(statusCode: mock.statusCode, headers: mock.headers, data: mock.body)
    }
}
