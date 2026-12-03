import Foundation

/// A capped, in-memory ring buffer of captured exchanges — **session-only**, never
/// persisted — whose bodies share one byte budget. Past the budget, the oldest calls
/// lose their bodies and keep their rows. Observable via ``stream()`` (the UI
/// subscribes; the store never pokes UI).
actor NetworkLogStore {

    /// The bytes of bodies the store keeps across all its calls: 50 MB.
    static let defaultBodyBudget = 50_000_000

    /// The bytes of bodies this store keeps across all its calls.
    nonisolated let bodyBudget: Int

    private let cap: Int
    private var entries: [NetworkLogEntry] = []
    private var keptBodyBytes = 0
    private var observers: [UUID: AsyncStream<[NetworkLogEntry]>.Continuation] = [:]
    private var notes: [UUID: ExchangeNotes] = [:]

    init(cap: Int = 500, bodyBudget: Int = NetworkLogStore.defaultBodyBudget) {
        self.cap = cap
        self.bodyBudget = bodyBudget
    }

    /// Appends an entry and notifies observers. A call's bodies are cut to fit the
    /// budget, its response first; then the oldest entries beyond the cap leave, and
    /// the oldest calls lose their bodies until the rest fit.
    func record(_ entry: NetworkLogEntry) {
        entries.append(fitted(entry))
        keptBodyBytes += Self.keptBytes(of: entries[entries.count - 1])
        if entries.count > cap {
            let evicted = entries.count - cap
            keptBodyBytes -= entries.prefix(evicted).reduce(0) { $0 + Self.keptBytes(of: $1) }
            entries.removeFirst(evicted)
        }
        var index = 0
        while keptBodyBytes > bodyBudget, index < entries.count - 1 {
            keptBodyBytes -= dropBodies(at: index)
            index += 1
        }
        broadcast()
    }

    /// Notes the request headers a tagged call reached the transport with, replacing an
    /// earlier attempt's.
    func noteSentHeaders(_ headers: [String: String], for tag: UUID) {
        notes[tag, default: ExchangeNotes()].sentHeaders = headers
    }

    /// Notes that a mock answered a tagged call.
    func noteMocked(for tag: UUID) {
        notes[tag, default: ExchangeNotes()].wasMocked = true
    }

    /// Appends the inspector's entry for a tagged call, with what was noted for it.
    func record(_ entry: NetworkLogEntry, tag: UUID) {
        var entry = entry
        if let noted = notes.removeValue(forKey: tag) {
            entry.sentHeaders = noted.sentHeaders
            entry.wasMocked = noted.wasMocked
        }
        record(entry)
    }

    /// The tagged calls with notes not yet recorded.
    var notedCallCount: Int { notes.count }

    /// All buffered entries, oldest first.
    var all: [NetworkLogEntry] { entries }

    /// Empties the buffer and notifies observers.
    func clear() {
        entries.removeAll()
        keptBodyBytes = 0
        broadcast()
    }

    /// A live stream that yields the full buffer on subscribe and on every change.
    func stream() -> AsyncStream<[NetworkLogEntry]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [NetworkLogEntry].self)
        let id = UUID()
        observers[id] = continuation
        continuation.yield(entries)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        return stream
    }

    private func fitted(_ entry: NetworkLogEntry) -> NetworkLogEntry {
        var entry = entry
        entry.responseBody = entry.responseBody.map { Self.cut($0, to: bodyBudget) }
        let room = bodyBudget - (entry.responseBody?.data?.count ?? 0)
        entry.requestBody = entry.requestBody.map { Self.cut($0, to: room) }
        return entry
    }

    private func dropBodies(at index: Int) -> Int {
        let freed = Self.keptBytes(of: entries[index])
        if entries[index].requestBody?.data != nil {
            entries[index].requestBody?.content = .dropped
        }
        if entries[index].responseBody?.data != nil {
            entries[index].responseBody?.content = .dropped
        }
        return freed
    }

    private static func cut(_ body: NetworkLogBody, to limit: Int) -> NetworkLogBody {
        guard let data = body.data, data.count > limit else { return body }
        var cut = body
        // A slice keeps the whole original alive, so the kept start is copied.
        cut.content = limit > 0 ? .kept(data.prefix(limit).withUnsafeBytes { Data($0) }) : .dropped
        return cut
    }

    private static func keptBytes(of entry: NetworkLogEntry) -> Int {
        (entry.requestBody?.data?.count ?? 0) + (entry.responseBody?.data?.count ?? 0)
    }

    private struct ExchangeNotes {
        var sentHeaders: [String: String]?
        var wasMocked = false
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    private func broadcast() {
        for observer in observers.values {
            observer.yield(entries)
        }
    }
}
