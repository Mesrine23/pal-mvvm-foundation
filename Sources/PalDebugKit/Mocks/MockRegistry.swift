import Foundation
import PalPersistence

/// In-memory mock store, loaded on first use, not at creation: the records persist as
/// one JSON file (`MockFileStore`), the global flag in `UserDefaults`. A call (`MockKey`:
/// method, path and query) is answered by its own record, else by its path's record
/// from before mocks were per call. Two-level enable: a global flag AND the per-record
/// toggle.
actor MockRegistry {

    private var records: [MockRecord] = []
    private var globalEnabled = false
    private var hasLoaded = false
    private let defaults: UserDefaultsService
    private let store: MockFileStore

    init(defaults: UserDefaultsService = UserDefaultsService(), store: MockFileStore) {
        self.defaults = defaults
        self.store = store
    }

    /// The mock that answers this call, or `nil` when mocking is off, the call's mock is
    /// off, or it has none.
    func match(method: String, url: URL?) -> MockRecord? {
        loadIfNeeded()
        guard globalEnabled, let url, let record = record(for: MockKey(method: method, url: url)), record.isEnabled else {
            return nil
        }
        return record
    }

    var all: [MockRecord] {
        loadIfNeeded()
        return records
    }

    var isGlobalEnabled: Bool {
        loadIfNeeded()
        return globalEnabled
    }

    /// The call's mock, enabled or not, for editing: the record `match` answers with
    /// when it and mocking are on.
    func mock(for key: MockKey) -> MockRecord? {
        loadIfNeeded()
        return record(for: key)
    }

    /// The calls among `keys` whose mock is on, for list indicators.
    func mockedKeys(among keys: [MockKey]) -> Set<MockKey> {
        loadIfNeeded()
        return Set(keys.filter { record(for: $0)?.isEnabled == true })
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

    /// The call's own record if it has one, else its path's record from before mocks
    /// were per call.
    private func record(for key: MockKey) -> MockRecord? {
        let samePath = records.filter { $0.method.uppercased() == key.method && Self.normalize($0.path) == key.path }
        return samePath.first { $0.query == key.query } ?? samePath.first { $0.query == nil }
    }

    private func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        records = store.load() ?? []
        if let older = defaults.get(.palDebugMocks) {
            let moving = older.filter { record in !records.contains { $0.id == record.id } }
            records += moving
            // The file is written before the older copy goes, so a failed write or a crash
            // in between loses nothing: the next launch moves whatever is still left.
            if moving.isEmpty || store.save(records) {
                defaults.delete(.palDebugMocks)
            }
        }
        globalEnabled = defaults.get(.palDebugMocksEnabled) ?? false
    }

    private func persist() {
        store.save(records)
    }

    private static func normalize(_ path: String) -> String {
        String(path.prefix { $0 != "?" })
    }
}
