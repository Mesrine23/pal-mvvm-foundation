import Foundation
import Testing
import PalPersistence
@testable import PalDebugKit

// MARK: - Every distinct call is its own mock

@Test func eachQueryOfAPathIsItsOwnMock() async throws {
    let registry = try await perCallRegistry()
    await registry.upsert(MockRecord(method: "GET", path: "/items", query: "kind=2", isEnabled: true, statusCode: 500))

    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?kind=2")) != nil)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?kind=1")) == nil)
}

@Test func aChangedQueryValueIsANewCall() async throws {
    let registry = try await perCallRegistry()
    let today = try #require(URL(string: "https://api.example.com/reports?from=2026-11-27&to=2026-11-28"))
    let tomorrow = try #require(URL(string: "https://api.example.com/reports?from=2026-11-28&to=2026-11-29"))
    await registry.upsert(MockRecord(method: "GET", path: "/reports", query: MockKey(method: "GET", url: today).query, isEnabled: true, statusCode: 404))

    #expect(await registry.match(method: "GET", url: today) != nil)
    #expect(await registry.match(method: "GET", url: tomorrow) == nil)
}

@Test func aCallWithoutAQueryHasItsOwnMock() async throws {
    let registry = try await perCallRegistry()
    await registry.upsert(MockRecord(method: "GET", path: "/items", query: "", isEnabled: true))

    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items")) != nil)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?page=2")) == nil)
}

@Test func queryItemsMatchInAnyOrderAndEachExactlyAsSent() async throws {
    let key = MockKey(method: "get", url: try #require(URL(string: "https://api.example.com/items?b=2&a=1")))
    #expect(key == MockKey(method: "GET", path: "/items", query: "a=1&b=2"))

    let registry = try await perCallRegistry()
    await registry.upsert(MockRecord(method: key.method, path: key.path, query: key.query, isEnabled: true))

    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?a=1&b=2")) != nil)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?a=1")) == nil)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?a=1&b=3")) == nil)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?a=1&b=%32")) == nil)
}

@Test func theHostIsIgnoredSoAMockFollowsAnEnvironmentSwitch() async throws {
    let registry = try await perCallRegistry()
    await registry.upsert(MockRecord(method: "GET", path: "/items", query: "page=1", isEnabled: true))

    #expect(await registry.match(method: "GET", url: URL(string: "https://staging.example.com/items?page=1")) != nil)
    #expect(await registry.match(method: "GET", url: URL(string: "http://localhost:8080/items?page=1")) != nil)
}

// MARK: - Mocks saved before per-call matching

@Test func aMockSavedBeforePerCallMatchingAnswersEveryQueryOfItsPath() async throws {
    let blob = try JSONEncoder().encode([OlderMockRecord(method: "GET", path: "/items", isEnabled: true, statusCode: 500)])
    let record = try #require(try JSONDecoder().decode([MockRecord].self, from: blob).first)
    #expect(record.query == nil)

    let registry = try await perCallRegistry()
    await registry.upsert(record)

    for url in ["https://api.example.com/items", "https://api.example.com/items?kind=1", "https://api.example.com/items?kind=2"] {
        #expect(await registry.match(method: "GET", url: URL(string: url))?.statusCode == 500)
    }
}

@Test func anOlderMockSavedFromACallAnswersOnlyThatCall() async throws {
    let registry = try await perCallRegistry()
    let older = MockRecord(method: "GET", path: "/items", isEnabled: true, statusCode: 500)
    await registry.upsert(older)
    let call = MockKey(method: "GET", path: "/items", query: "kind=1")

    var shown = try #require(await registry.mock(for: call))
    #expect(shown.id == older.id)
    shown.query = call.query
    await registry.upsert(shown)

    #expect(await registry.all.count == 1)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?kind=1")) != nil)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?kind=2")) == nil)
}

@Test func aCallsOwnMockDecidesEvenWhenItIsOff() async throws {
    let registry = try await perCallRegistry()
    await registry.upsert(MockRecord(method: "GET", path: "/items", isEnabled: true, statusCode: 500))
    await registry.upsert(MockRecord(method: "GET", path: "/items", query: "kind=1", isEnabled: false))
    let own = MockKey(method: "GET", path: "/items", query: "kind=1")
    let other = MockKey(method: "GET", path: "/items", query: "kind=2")

    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?kind=1")) == nil)
    #expect(await registry.match(method: "GET", url: URL(string: "https://api.example.com/items?kind=2"))?.statusCode == 500)
    #expect(await registry.mockedKeys(among: [own, other]) == [other])
}

// MARK: - The mocks' own file

@Test func mocksAreSavedInTheirOwnFileAndNotInUserDefaults() async throws {
    let defaults = try perCallDefaults()
    let store = temporaryMockStore()
    let registry = MockRegistry(defaults: defaults, store: store)

    #expect(await registry.all.isEmpty)
    #expect(store.load() == nil)
    await registry.upsert(MockRecord(method: "GET", path: "/items", query: ""))

    #expect(store.load()?.map(\.path) == ["/items"])
    #expect(defaults.get(.palDebugMocks) == nil)
}

@Test func mocksSavedInUserDefaultsMoveToTheFileOnFirstUse() async throws {
    let defaults = try perCallDefaults()
    let store = temporaryMockStore()
    defaults.set([MockRecord(method: "GET", path: "/items", isEnabled: true)], for: .palDebugMocks)

    let registry = MockRegistry(defaults: defaults, store: store)

    #expect(await registry.all.map(\.path) == ["/items"])
    #expect(store.load()?.map(\.path) == ["/items"])
    #expect(defaults.get(.palDebugMocks) == nil)
}

@Test func aMoveCutShortAfterTheFileWasWrittenFinishesOnTheNextLaunch() async throws {
    let defaults = try perCallDefaults()
    let store = temporaryMockStore()
    let moved = MockRecord(method: "GET", path: "/items", isEnabled: true)
    store.save([moved])
    defaults.set([moved], for: .palDebugMocks)

    let registry = MockRegistry(defaults: defaults, store: store)

    #expect(await registry.all == [moved])
    #expect(store.load() == [moved])
    #expect(defaults.get(.palDebugMocks) == nil)
}

@Test func mocksAnEarlierVersionSavedAfterADowngradeJoinTheFile() async throws {
    let defaults = try perCallDefaults()
    let store = temporaryMockStore()
    store.save([MockRecord(method: "GET", path: "/kept", query: "")])
    defaults.set([MockRecord(method: "GET", path: "/older")], for: .palDebugMocks)

    let registry = MockRegistry(defaults: defaults, store: store)

    #expect(await registry.all.map(\.path) == ["/kept", "/older"])
    #expect(store.load()?.map(\.path) == ["/kept", "/older"])
    #expect(defaults.get(.palDebugMocks) == nil)
}

@Test func aFailedMoveKeepsTheMocksInUserDefaultsForTheNextLaunch() async throws {
    let defaults = try perCallDefaults()
    let blocker = FileManager.default.temporaryDirectory.appending(path: "pal.debug.tests.\(UUID().uuidString)")
    try Data().write(to: blocker)
    let store = MockFileStore(fileURL: blocker.appending(path: "mocks.json"))
    defaults.set([MockRecord(method: "GET", path: "/items")], for: .palDebugMocks)

    let registry = MockRegistry(defaults: defaults, store: store)

    #expect(await registry.all.map(\.path) == ["/items"])
    #expect(defaults.get(.palDebugMocks)?.map(\.path) == ["/items"])
}

@Test func anUnreadableFileLoadsNoMocksAndTheNextSaveReplacesIt() async throws {
    let store = temporaryMockStore()
    try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: store.fileURL)
    let registry = MockRegistry(defaults: try perCallDefaults(), store: store)

    #expect(await registry.all.isEmpty)
    await registry.upsert(MockRecord(method: "GET", path: "/items", query: ""))

    #expect(store.load()?.map(\.path) == ["/items"])
}

@Test func anUnreadableFileIsReplacedByMocksStillInUserDefaults() async throws {
    let defaults = try perCallDefaults()
    let store = temporaryMockStore()
    try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: store.fileURL)
    defaults.set([MockRecord(method: "GET", path: "/items")], for: .palDebugMocks)

    let registry = MockRegistry(defaults: defaults, store: store)

    #expect(await registry.all.map(\.path) == ["/items"])
    #expect(store.load()?.map(\.path) == ["/items"])
    #expect(defaults.get(.palDebugMocks) == nil)
}

// MARK: - Helpers

/// A store in a fresh temporary folder, so no test touches the Mac's Application Support.
/// Its path has a space, as the real one does.
func temporaryMockStore() -> MockFileStore {
    MockFileStore(fileURL: FileManager.default.temporaryDirectory.appending(path: "pal.debug.tests.\(UUID().uuidString)/Application Support/mocks.json"))
}

/// `MockRecord` as `v1.5.3` saved it, before mocks were per call.
private struct OlderMockRecord: Codable {
    var id = UUID()
    var method: String
    var path: String
    var isEnabled: Bool
    var statusCode: Int
    var headers: [String: String] = [:]
    var body = Data()
}

private func perCallDefaults() throws -> UserDefaultsService {
    UserDefaultsService(defaults: try #require(UserDefaults(suiteName: "pal.debug.tests.\(UUID().uuidString)")))
}

private func perCallRegistry() async throws -> MockRegistry {
    let registry = MockRegistry(defaults: try perCallDefaults(), store: temporaryMockStore())
    await registry.setGlobalEnabled(true)
    return registry
}
