import PalPersistence

/// DebugKit's own persistence keys (debug state is a mechanism DebugKit owns —
/// distinct from app values). All keyed by ``ClientID/rawValue`` where relevant.
extension DefaultsKey where Value == [String: APIEnvironment] {
    static var palDebugSelectedEnvironments: DefaultsKey<[String: APIEnvironment]> {
        DefaultsKey("pal.debug.selectedEnvironments", default: [:])
    }
}

extension DefaultsKey where Value == [String: [APIEnvironment]] {
    static var palDebugCustomEnvironments: DefaultsKey<[String: [APIEnvironment]]> {
        DefaultsKey("pal.debug.customEnvironments", default: [:])
    }
}

extension DefaultsKey where Value == [MockRecord] {
    /// Where mocks were saved before they had a file of their own (`MockFileStore`). The
    /// registry moves what it finds here into the file on first use, then deletes the key.
    /// It has no default, so a read returns `nil` when nothing is left to move.
    static var palDebugMocks: DefaultsKey<[MockRecord]> {
        DefaultsKey("pal.debug.mocks")
    }
}

extension DefaultsKey where Value == Bool {
    static var palDebugMocksEnabled: DefaultsKey<Bool> {
        DefaultsKey("pal.debug.mocksEnabled", default: false)
    }
}
