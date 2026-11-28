import Foundation
import PalNetworking
@testable import PalDebugKit

func keptBody(_ data: Data, contentType: String? = nil) -> NetworkLogBody {
    NetworkLogBody(content: .kept(data), size: data.count, contentType: contentType)
}

func keptBody(bytes count: Int) -> NetworkLogBody {
    keptBody(Data(repeating: UInt8(ascii: "a"), count: count))
}

func logEntry(_ url: String, request: NetworkLogBody? = nil, response: NetworkLogBody? = nil) -> NetworkLogEntry {
    NetworkLogEntry(
        method: "GET",
        url: url,
        requestHeaders: [:],
        requestBody: request,
        statusCode: 200,
        duration: .zero,
        responseBody: response,
        errorDescription: nil
    )
}

func logRequest(_ url: String, method: String = "POST", body: Data? = nil, contentType: String? = nil, options: RequestOptions = RequestOptions()) throws -> TransportRequest {
    guard let target = URL(string: url) else { throw URLError(.badURL) }
    var request = URLRequest(url: target)
    request.httpMethod = method
    request.httpBody = body
    if let contentType {
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
    }
    return TransportRequest(urlRequest: request, options: options)
}

/// A seeded generator, so a test over generated inputs runs the same every time.
struct SeededGenerator: RandomNumberGenerator {

    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
