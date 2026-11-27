import Foundation
import PalPersistence

/// In-memory mock store, persisted as a single JSON blob via `DefaultsKey` and
/// loaded on first use, not at creation. Matching = method + path
/// (query-normalized). Two-level enable: a global flag AND the per-record toggle.
actor MockRegistry {

    private var records: [MockRecord] = []
    private var globalEnabled = false
    private var hasLoaded = false
    private let defaults: UserDefaultsService

    init(defaults: UserDefaultsService = UserDefaultsService()) {
        self.defaults = defaults
    }

    /// The matching enabled mock, or `nil` when mocking is off / nothing matches.
    func match(method: String, url: URL?) -> MockRecord? {
        loadIfNeeded()
        guard globalEnabled, let url else { return nil }
        let path = url.path()
        let method = method.uppercased()
        return records.first {
            $0.isEnabled && $0.method.uppercased() == method && Self.normalize($0.path) == path
        }
    }

    var all: [MockRecord] {
        loadIfNeeded()
        return records
    }

    var isGlobalEnabled: Bool {
        loadIfNeeded()
        return globalEnabled
    }

    /// The record for a (method, path), regardless of its enabled state — for editing.
    func mock(method: String, path: String) -> MockRecord? {
        loadIfNeeded()
        let method = method.uppercased()
        let path = Self.normalize(path)
        return records.first { $0.method.uppercased() == method && Self.normalize($0.path) == path }
    }

    /// `"METHOD /path"` keys of the currently-enabled mocks — for list indicators.
    func enabledKeys() -> Set<String> {
        loadIfNeeded()
        return Set(records.filter(\.isEnabled).map { "\($0.method.uppercased()) \(Self.normalize($0.path))" })
    }

    func setGlobalEnabled(_ enabled: Bool) {
        loadIfNeeded()
        globalEnabled = enabled
        if !enabled {
            // Turning mocking off un-mocks every call (clears each record's toggle).
            records = records.map { var record = $0; record.isEnabled = false; return record }
            persist()
        }
        defaults.set(enabled, for: .palDebugMocksEnabled)
    }

    /// Inserts or replaces a record (matched by `id`).
    func upsert(_ record: MockRecord) {
        loadIfNeeded()
        if let index = records.firstIndex(where: { $0.id == record.id }) {
            records[index] = record
        } else {
            records.append(record)
        }
        persist()
    }

    func remove(_ id: UUID) {
        loadIfNeeded()
        records.removeAll { $0.id == id }
        persist()
    }

    private func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        records = defaults.get(.palDebugMocks) ?? []
        globalEnabled = defaults.get(.palDebugMocksEnabled) ?? false
    }

    private func persist() {
        defaults.set(records, for: .palDebugMocks)
    }

    private static func normalize(_ path: String) -> String {
        String(path.prefix { $0 != "?" })
    }
}
