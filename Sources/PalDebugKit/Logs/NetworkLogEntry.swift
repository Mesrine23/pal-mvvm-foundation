import Foundation

/// One captured network exchange, as shown in the Logs tab. Sensitive headers are
/// redacted at capture; bodies are kept whole, within the store's body budget.
/// `requestHeaders` are the request's as it entered the chain, `sentHeaders` its as
/// the transport received them.
struct NetworkLogEntry: Identifiable, Sendable, Equatable {

    let id: UUID
    let timestamp: Date
    let method: String
    let url: String
    let requestHeaders: [String: String]
    var requestBody: NetworkLogBody?
    let statusCode: Int?
    let duration: Duration
    let responseHeaders: [String: String]
    var responseBody: NetworkLogBody?
    let errorDescription: String?
    /// The request headers as the transport received them, when the outgoing capture
    /// saw the call: the last attempt's.
    var sentHeaders: [String: String]?
    /// Whether a mock answered the call, which then never reached the network.
    var wasMocked = false

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        method: String,
        url: String,
        requestHeaders: [String: String],
        requestBody: NetworkLogBody? = nil,
        statusCode: Int?,
        duration: Duration,
        responseHeaders: [String: String] = [:],
        responseBody: NetworkLogBody? = nil,
        errorDescription: String?
    ) {
        self.id = id
        self.timestamp = timestamp
        self.method = method
        self.url = url
        self.requestHeaders = requestHeaders
        self.requestBody = requestBody
        self.statusCode = statusCode
        self.duration = duration
        self.responseHeaders = responseHeaders
        self.responseBody = responseBody
        self.errorDescription = errorDescription
    }

    /// How many of this call's bodies the store dropped to stay within its budget.
    var droppedBodyCount: Int {
        [requestBody, responseBody].filter { $0?.content == .dropped }.count
    }
}
