import Foundation
import os
import PalCore

/// Keeps the mock registry's records in one JSON file of DebugKit's own, apart from the
/// app's `UserDefaults`, so a mock can hold a whole pasted body without weighing on the
/// app's settings. Each save rewrites the whole file atomically.
struct MockFileStore: Sendable {

    /// `PalDebugKit/mocks.json` in the app's Application Support folder.
    static var standard: MockFileStore {
        MockFileStore(fileURL: URL.applicationSupportDirectory.appending(path: "PalDebugKit/mocks.json", directoryHint: .notDirectory))
    }

    let fileURL: URL
    private let logger = LoggerFactory.make(category: "DebugKit")

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The saved records: `nil` when there is no file yet, and `[]`, logged, when the file
    /// can't be read, so the next save replaces it.
    func load() -> [MockRecord]? {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return nil }
        do {
            return try JSONDecoder().decode([MockRecord].self, from: Data(contentsOf: fileURL))
        } catch {
            logger.error("Saved mocks could not be read, so none are loaded: \(error.localizedDescription, privacy: .private)")
            return []
        }
    }

    /// Writes `records`, creating the folder first if needed. Returns `false`, logged, when
    /// the write fails.
    @discardableResult
    func save(_ records: [MockRecord]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: fileURL, options: .atomic)
            return true
        } catch {
            logger.error("Mocks could not be saved: \(error.localizedDescription, privacy: .private)")
            return false
        }
    }
}
