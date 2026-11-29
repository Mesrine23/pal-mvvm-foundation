#if canImport(UIKit)
import SwiftUI

/// The Mocks tab: an always-visible search, a global enable toggle, then every
/// executed call (each once, same row as Logs). Tapping a call opens its stub —
/// mocked toggle, status code, body. Each distinct call (method, path and query) is
/// its own row with its own mock; a mock saved before mocks were per call opens from
/// every row of its path.
struct MocksView: View {

    let registry: MockRegistry
    let logStore: NetworkLogStore

    @State private var globalEnabled = false
    @State private var calls: [NetworkLogEntry] = []
    @State private var mockedKeys: Set<MockKey> = []
    @State private var query = ""

    var body: some View {
        List {
            Section {
                Toggle("Enable mocking", isOn: Binding(
                    get: { globalEnabled },
                    set: { newValue in
                        globalEnabled = newValue
                        Task { await registry.setGlobalEnabled(newValue); await refreshMocked() }
                    }
                ))
            }

            Section("Calls") {
                ForEach(displayed) { entry in
                    NavigationLink {
                        MockEditorView(
                            registry: registry,
                            globalEnabled: globalEnabled,
                            key: key(entry),
                            title: title(of: entry),
                            seedStatus: entry.statusCode ?? 200,
                            seed: entry.responseBody
                        ) {
                            Task { await refreshMocked() }
                        }
                    } label: {
                        HStack {
                            NetworkCallRow(entry: entry)
                            if mockedKeys.contains(key(entry)) {
                                Spacer(minLength: 4)
                                Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
        .overlay {
            if calls.isEmpty {
                ContentUnavailableView("No requests yet", systemImage: "circle.dashed", description: Text("Executed calls you can mock appear here."))
            }
        }
        .task {
            await refreshMocked()
            for await snapshot in await logStore.stream() {
                calls = dedup(snapshot)
                await refreshMocked()
            }
        }
    }

    private var filtered: [NetworkLogEntry] {
        guard !query.isEmpty else { return calls }
        return calls.filter { $0.url.localizedCaseInsensitiveContains(query) }
    }

    /// Mocked calls float to the top; everything else keeps its recency order, so
    /// an un-mocked call drops back to its previous spot.
    private var displayed: [NetworkLogEntry] {
        let base = filtered
        return base.filter { mockedKeys.contains(key($0)) } + base.filter { !mockedKeys.contains(key($0)) }
    }

    private func dedup(_ snapshot: [NetworkLogEntry]) -> [NetworkLogEntry] {
        var seen = Set<MockKey>()
        var result: [NetworkLogEntry] = []
        for entry in snapshot.reversed() where seen.insert(key(entry)).inserted {
            result.append(entry)
        }
        return result
    }

    private func refreshMocked() async {
        globalEnabled = await registry.isGlobalEnabled
        mockedKeys = await registry.mockedKeys(among: calls.map(key))
    }

    private func key(_ entry: NetworkLogEntry) -> MockKey {
        guard let url = URL(string: entry.url) else {
            return MockKey(method: entry.method, path: entry.url, query: "")
        }
        return MockKey(method: entry.method, url: url)
    }

    private func title(of entry: NetworkLogEntry) -> String {
        guard let url = URL(string: entry.url) else { return entry.url }
        guard let query = url.query(), !query.isEmpty else { return url.path() }
        return "\(url.path())?\(query)"
    }
}

private struct MockEditorView: View {
    let registry: MockRegistry
    let globalEnabled: Bool
    let key: MockKey
    let title: String
    let seed: NetworkLogBody?
    let onChange: () -> Void

    @State private var isMocked = false
    @State private var statusCode: Int
    @State private var bodyText: String
    @State private var existingID: UUID?
    @State private var answersEveryQuery = false
    @State private var didLoad = false
    @Environment(\.dismiss) private var dismiss

    init(registry: MockRegistry, globalEnabled: Bool, key: MockKey, title: String, seedStatus: Int, seed: NetworkLogBody?, onChange: @escaping () -> Void) {
        self.registry = registry
        self.globalEnabled = globalEnabled
        self.key = key
        self.title = title
        self.seed = seed
        self.onChange = onChange
        self._statusCode = State(initialValue: seedStatus)
        self._bodyText = State(initialValue: "")
    }

    var body: some View {
        Form {
            Section {
                Toggle("Mocked", isOn: $isMocked)
                    .disabled(!globalEnabled)
            } footer: {
                if !globalEnabled || answersEveryQuery {
                    VStack(alignment: .leading) {
                        if !globalEnabled {
                            Text("Turn on Enable mocking in the Mocks tab to switch this mock on. Its status and body save either way.")
                        }
                        if answersEveryQuery {
                            Text("Saved by an earlier version, this mock answers every call of this path that has no mock of its own. Saving makes it answer only this call.")
                        }
                    }
                }
            }
            Section("Status code") {
                TextField("Status code", value: $statusCode, format: .number)
                    .keyboardType(.numberPad)
            }
            Section("Body") {
                PlainTextEditor(text: $bodyText)
                    .frame(minHeight: 240)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save(); onChange(); dismiss() } }
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            if let existing = await registry.mock(for: key) {
                existingID = existing.id
                isMocked = existing.isEnabled
                statusCode = existing.statusCode
                bodyText = String(decoding: existing.body, as: UTF8.self)
                answersEveryQuery = existing.query == nil
            } else {
                bodyText = seed?.seedText ?? ""
            }
        }
    }

    private func save() async {
        await registry.upsert(MockRecord(
            id: existingID ?? UUID(),
            method: key.method,
            path: key.path,
            query: key.query,
            isEnabled: isMocked,
            statusCode: statusCode,
            body: Data(bodyText.utf8)
        ))
    }
}
#endif
