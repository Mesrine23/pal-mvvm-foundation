import Foundation

/// One call as the Mocks tab and the mock interceptor see it: method, path and query.
/// Scheme, host and port play no part, so a mock follows an environment switch to
/// another host.
struct MockKey: Hashable, Sendable {

    let method: String
    let path: String
    /// The call's query items, percent-encoded as sent and sorted, so their order doesn't
    /// matter; `""` for a call without a query.
    let query: String

    /// A key from a path and an already sorted query, as `init(method:url:)` makes them.
    init(method: String, path: String, query: String) {
        self.method = method.uppercased()
        self.path = path
        self.query = query
    }

    /// The key of a call to `url`.
    init(method: String, url: URL) {
        self.init(method: method, path: url.path(), query: Self.sortedItems(of: url.query()))
    }

    private static func sortedItems(of query: String?) -> String {
        (query ?? "").split(separator: "&").sorted().joined(separator: "&")
    }
}
