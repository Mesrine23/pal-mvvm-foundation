import Foundation
import Testing
@testable import PalPersistence

private extension DefaultsKey where Value == Bool {
    static var flagWithDefault: DefaultsKey<Bool> { .init("flagWithDefault", default: false) }
    static var flagWithoutDefault: DefaultsKey<Bool> { .init("flagWithoutDefault") }
}

/// Pins the behaviors the PalPersistence guide documents — the private-suite testing
/// snippet, default-vs-unset reads, and the public raw `name`.
@Suite("UserDefaultsService")
struct UserDefaultsServiceTests {

    @Test("Guide snippet: a private suite per test compiles and isolates writes from .standard")
    func privateSuiteSnippet() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }
        let defaults = UserDefaultsService(defaults: suite)

        defaults.set(true, for: .flagWithoutDefault)

        #expect(defaults.get(.flagWithoutDefault) == true)
        #expect(suite.object(forKey: DefaultsKey<Bool>.flagWithoutDefault.name) != nil)
        #expect(UserDefaults.standard.object(forKey: DefaultsKey<Bool>.flagWithoutDefault.name) == nil)
    }

    @Test("A key with a default reads the default when unset; a key without one reads nil")
    func defaultVersusUnset() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }
        let defaults = UserDefaultsService(defaults: suite)

        #expect(defaults.get(.flagWithDefault) == false)
        #expect(defaults.get(.flagWithoutDefault) == nil)

        defaults.set(true, for: .flagWithoutDefault)
        defaults.delete(.flagWithoutDefault)

        #expect(defaults.get(.flagWithoutDefault) == nil)
    }

    @Test("name is the raw key string the value is stored under")
    func nameIsTheRawKey() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }

        UserDefaultsService(defaults: suite).set(true, for: .flagWithDefault)

        #expect(DefaultsKey<Bool>.flagWithDefault.name == "flagWithDefault")
        #expect(suite.bool(forKey: "flagWithDefault"))
    }

    @Test("A string array is stored as a property-list array that plain UserDefaults reads")
    func stringArrayIsStoredAsAPropertyList() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }
        let key = DefaultsKey<[String]>("favorites", default: [])

        UserDefaultsService(defaults: suite).set(["g1", "e2", "e1"], for: key)

        #expect(suite.stringArray(forKey: key.name) == ["g1", "e2", "e1"])
    }

    @Test("Nested arrays and String-keyed dictionaries of scalars are stored as property lists and read back")
    func nestedScalarCollectionsAreStoredAsPropertyLists() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }
        let service = UserDefaultsService(defaults: suite)
        let counts = DefaultsKey<[String: Int]>("counts")
        let grid = DefaultsKey<[[String]]>("grid")
        let visits = DefaultsKey<[String: [Date]]>("visits")
        let flags = DefaultsKey<[Bool]>("flags")
        let ratios = DefaultsKey<[Float]>("ratios")
        let day = Date(timeIntervalSince1970: 1_700_000_000)

        service.set(["a": 1, "b": 2], for: counts)
        service.set([["x", "y"], ["z"]], for: grid)
        service.set(["home": [day]], for: visits)
        service.set([true, false], for: flags)
        service.set([0.5, 0.25], for: ratios)

        for name in [counts.name, grid.name, visits.name, flags.name, ratios.name] {
            #expect(!(suite.object(forKey: name) is Data), "\(name) is stored as JSON")
        }
        #expect(service.get(counts) == ["a": 1, "b": 2])
        #expect(service.get(grid) == [["x", "y"], ["z"]])
        #expect(service.get(visits) == ["home": [day]])
        #expect(service.get(flags) == [true, false])
        #expect(service.get(ratios) == [0.5, 0.25])
    }

    @Test("A JSON blob written before property-list collections still reads")
    func earlierJSONBlobsStillRead() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }
        suite.set(Data(#"["g1","e2"]"#.utf8), forKey: "favorites")

        #expect(UserDefaultsService(defaults: suite).get(DefaultsKey<[String]>("favorites")) == ["g1", "e2"])
    }

    @Test("A collection whose leaves aren't property-list scalars stays JSON and reads back")
    func nonScalarLeavesStayJSON() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }
        let service = UserDefaultsService(defaults: suite)
        let decimals = DefaultsKey<[Decimal]>("decimals")
        let byNumber = DefaultsKey<[Int: String]>("byNumber")
        let links = DefaultsKey<[URL]>("links")
        let tags = DefaultsKey<Set<String>>("tags")
        let precise = try #require(Decimal(string: "1234567890.123456789"))
        let link = try #require(URL(string: "https://example.com/a"))

        service.set([precise, Decimal(2)], for: decimals)
        service.set([1: "one"], for: byNumber)
        service.set([link], for: links)
        service.set(["a", "b"], for: tags)

        for name in [decimals.name, byNumber.name, links.name, tags.name] {
            #expect(suite.object(forKey: name) is Data, "\(name) is stored as a property list")
        }
        #expect(service.get(decimals) == [precise, Decimal(2)])
        #expect(service.get(byNumber) == [1: "one"])
        #expect(service.get(links) == [link])
        #expect(service.get(tags) == ["a", "b"])
    }

    @Test("An empty collection is stored as an empty property list and reads back")
    func emptyCollectionsAreStoredAsPropertyLists() throws {
        let suiteName = "tests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }
        let service = UserDefaultsService(defaults: suite)
        let links = DefaultsKey<[URL]>("links")

        service.set([], for: links)

        #expect(suite.array(forKey: links.name)?.isEmpty == true)
        #expect(service.get(links) == [])
    }
}
