#if canImport(UIKit)
import SwiftUI

/// The Logs tab: an always-visible search over a live list of captured exchanges.
struct LogsView: View {

    let store: NetworkLogStore
    @State private var entries: [NetworkLogEntry] = []
    @State private var query = ""

    var body: some View {
        List {
            ForEach(filtered) { entry in
                NavigationLink { LogDetailView(entry: entry, bodyBudget: store.bodyBudget) } label: { NetworkCallRow(entry: entry) }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView("No requests yet", systemImage: "wifi", description: Text("Captured network calls appear here."))
            }
        }
        .task {
            for await snapshot in await store.stream() {
                entries = snapshot.reversed()
            }
        }
    }

    private var filtered: [NetworkLogEntry] {
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.url.localizedCaseInsensitiveContains(query) }
    }
}

private struct LogDetailView: View {
    let entry: NetworkLogEntry
    let bodyBudget: Int

    var body: some View {
        List {
            Section("Request") {
                LabeledContent("Method", value: entry.method)
                LabeledContent("URL", value: entry.url)
            }

            if !queryItems.isEmpty {
                Section("Query parameters") {
                    ForEach(queryItems, id: \.name) { item in
                        LabeledContent(item.name, value: item.value ?? "")
                    }
                }
            }

            headerSection("Request headers", entry.sentHeaders ?? entry.requestHeaders, footer: entry.sentHeaders == nil ? "As the call entered the chain." : "As sent.")

            if let requestBody = entry.requestBody {
                LogBodySection(title: "Request body", logBody: requestBody, bodyBudget: bodyBudget)
            }

            Section("Response") {
                LabeledContent("Status", value: entry.statusCode.map(String.init) ?? "—")
                if entry.wasMocked {
                    LabeledContent("Answered by", value: "A mock, never sent")
                }
                if let error = entry.errorDescription {
                    LabeledContent("Error", value: error)
                }
            }

            headerSection("Response headers", entry.responseHeaders)

            if let responseBody = entry.responseBody {
                LogBodySection(title: "Response body", logBody: responseBody, bodyBudget: bodyBudget)
            }
        }
        .navigationTitle("Request")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var queryItems: [URLQueryItem] {
        URLComponents(string: entry.url)?.queryItems ?? []
    }

    @ViewBuilder
    private func headerSection(_ title: String, _ headers: [String: String], footer: String? = nil) -> some View {
        if !headers.isEmpty {
            Section {
                ForEach(headers.sorted { $0.key < $1.key }, id: \.key) { key, value in
                    LabeledContent(key, value: value)
                }
            } header: {
                Text(title)
            } footer: {
                if let footer {
                    Text(footer)
                }
            }
        }
    }
}
#endif
