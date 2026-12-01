import Foundation
import PalNetworking

/// Pairs a call the inspector records with what the outgoing capture and the mock
/// interceptor see of it: a per-call tag in the request's options, which never reach
/// the wire.
enum ExchangeTag {

    static let flag = "palDebugKit.exchange"

    /// The request with a new tag in its options; its URL request is untouched.
    static func tagged(_ request: TransportRequest, with tag: UUID) -> TransportRequest {
        var options = request.options
        options.flags[flag] = tag.uuidString
        return TransportRequest(urlRequest: request.urlRequest, options: options)
    }

    /// The tag the inspector put on the request, or `nil` when no inspector records it.
    static func tag(of request: TransportRequest) -> UUID? {
        request.options.flags[flag].flatMap(UUID.init(uuidString:))
    }
}
