import Foundation
import PalCore
import os

/// Retries the failures it's told are worth another attempt — by default the
/// transient ones (see ``NetworkError/isRetriable``) — with exponential backoff,
/// respecting task cancellation: a `.cancelled` failure is never retried. Place it
/// outside ``AuthInterceptor`` so auth handling runs fresh on every attempt.
///
/// The HTTP method plays no part: a POST is retried like a GET. Per request,
/// ``RequestOptions/maxRetries`` overrides the cap; `0` means never retry, for a
/// request that mustn't be sent twice. When an error carries a `Retry-After` hint
/// (429/503), the server's delay is honored instead of the backoff, capped at 30
/// seconds.
///
/// Each retry logs one `.debug` line through `LoggerFactory` (category
/// `Networking`): the retry's number, the delay and the failure's redaction-safe
/// description. An interceptor placed outside this one, such as
/// ``LoggingInterceptor`` or DebugKit's inspector, records one exchange per call,
/// timed across every attempt.
///
/// The transport itself may transparently retry dropped connections before this
/// interceptor sees anything, so servers can observe more physical attempts
/// than the cap — the cap governs *logical* attempts.
public struct RetryInterceptor: Interceptor {

    private static let maxServerAdvisedDelay: Duration = .seconds(30)
    private static let logger = LoggerFactory.make(category: "Networking")

    private let maxRetries: Int
    private let baseDelay: Duration
    private let shouldRetry: @Sendable (NetworkError) -> Bool
    private let onRetry: @Sendable (_ retry: Int, _ cap: Int, _ delay: Duration, _ request: TransportRequest, _ failure: NetworkError) -> Void

    /// Creates a retry interceptor that retries the failures
    /// ``NetworkError/isRetriable`` accepts.
    /// - Parameters:
    ///   - maxRetries: Additional attempts after the first failure. Defaults to 2.
    ///   - baseDelay: The first backoff delay; doubles per attempt. Defaults to 300 ms.
    public init(maxRetries: Int = 2, baseDelay: Duration = .milliseconds(300)) {
        self.init(maxRetries: maxRetries, baseDelay: baseDelay) { $0.isRetriable }
    }

    /// Creates a retry interceptor that retries the failures the app says are
    /// worth another attempt — leaving out, say, a backend's validation error sent
    /// as a 500, which would fail the same way again.
    /// - Parameters:
    ///   - maxRetries: Additional attempts after the first failure. Defaults to 2.
    ///   - baseDelay: The first backoff delay; doubles per attempt. Defaults to 300 ms.
    ///   - shouldRetry: Whether a failure is worth another attempt. It sees the
    ///     whole ``NetworkError`` and is asked only while retries remain. A
    ///     `.cancelled` failure never reaches it and is never retried.
    public init(
        maxRetries: Int = 2,
        baseDelay: Duration = .milliseconds(300),
        shouldRetry: @escaping @Sendable (NetworkError) -> Bool
    ) {
        self.init(maxRetries: maxRetries, baseDelay: baseDelay, shouldRetry: shouldRetry) { retry, cap, delay, request, failure in
            Self.logRetry(retry, of: cap, after: delay, for: request, failure: failure)
        }
    }

    init(
        maxRetries: Int,
        baseDelay: Duration,
        shouldRetry: @escaping @Sendable (NetworkError) -> Bool,
        onRetry: @escaping @Sendable (_ retry: Int, _ cap: Int, _ delay: Duration, _ request: TransportRequest, _ failure: NetworkError) -> Void
    ) {
        self.maxRetries = maxRetries
        self.baseDelay = baseDelay
        self.shouldRetry = shouldRetry
        self.onRetry = onRetry
    }

    public func intercept(_ request: TransportRequest, next: Next) async throws(NetworkError) -> NetworkResponse {
        let cap = request.options.maxRetries ?? maxRetries
        var attempt = 0
        while true {
            do {
                return try await next(request)
            } catch {
                attempt += 1
                if case .cancelled = error {
                    throw error
                }
                guard attempt <= cap, shouldRetry(error) else {
                    throw error
                }
                let backoff = baseDelay * (1 << (attempt - 1))
                let delay = error.retryAfter.map { min($0, Self.maxServerAdvisedDelay) } ?? backoff
                onRetry(attempt, cap, delay, request, error)
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    throw NetworkError.cancelled
                }
            }
        }
    }

    private static func logRetry(_ retry: Int, of cap: Int, after delay: Duration, for request: TransportRequest, failure: NetworkError) {
        let method = request.urlRequest.httpMethod ?? "GET"
        let url = request.urlRequest.url?.absoluteString ?? "<no url>"
        logger.debug("↻ \(method, privacy: .public) \(url, privacy: .private) — retry \(retry, privacy: .public) of \(cap, privacy: .public) in \(String(describing: delay), privacy: .public) after \(String(describing: failure), privacy: .public)")
    }
}
