import Foundation

/// A stubbed response for one call: `method` + `path` + `query` (see `MockKey`), or, for
/// a record saved before mocks were per call, for its whole path. Persisted in the mock
/// registry's JSON file.
struct MockRecord: Codable, Sendable, Identifiable, Equatable {

    var id: UUID
    var method: String
    var path: String
    /// The call's sorted query items, as in `MockKey.query`. `nil` for a record saved
    /// before mocks were per call: it answers every call of its path that has no record
    /// of its own, until it is saved again from a call.
    var query: String?
    var isEnabled: Bool
    var statusCode: Int
    var headers: [String: String]
    var body: Data

    init(
        id: UUID = UUID(),
        method: String,
        path: String,
        query: String? = nil,
        isEnabled: Bool = false,
        statusCode: Int = 200,
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.id = id
        self.method = method
        self.path = path
        self.query = query
        self.isEnabled = isEnabled
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}
