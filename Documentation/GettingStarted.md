# Getting Started

> From zero to a running feature on Pal. Read [Architecture](ARCHITECTURE.md) for the *why*; this is the *how*.

## Requirements

- **iOS 17+** deployment target · **Swift 6** (strict concurrency) · Xcode 16+.
- Pal has **zero external dependencies**. Swinject (if you use it) is an app-side choice, never pulled in by Pal.

## 1. Add the package

In Xcode: **File ▸ Add Package Dependencies…**, enter the repository URL, and pin to a version. Or in your own `Package.swift`:

```swift
dependencies: [
    // SemVer since 1.0.0: minors and patches never break. Track tags, never a branch.
    .package(url: "https://github.com/Mesrine23/pal-mvvm-foundation.git", from: "1.0.0"),
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "PalCore", package: "pal-mvvm-foundation"),
        .product(name: "PalNetworking", package: "pal-mvvm-foundation"),
        .product(name: "PalPresentation", package: "pal-mvvm-foundation"),
        .product(name: "PalNavigation", package: "pal-mvvm-foundation"),
        // …add only the products you need
    ]),
]
```

Import only what you use. Each product declares its own dependencies (the [DAG](ARCHITECTURE.md#package-map)); you never get more than you ask for.

> **Multi-target apps:** a Pal product linked to the *app* target is not visible to separate framework targets. Each framework that imports a Pal product must link it directly (e.g. your Data framework links `PalNetworking`). Domain links nothing — it stays pure Swift.

## 2. The app shell (the ~15% a package can't ship)

A package can't provide `@main`, the root scene, `Info.plist`, entitlements, or your composition root. You write those once:

```swift
import SwiftUI

@main
struct MyApp: App {
    @State private var container = AppContainer()
    var body: some Scene {
        WindowGroup { RootView(container: container) }
    }
}
```

## 3. The composition root

Wire dependencies in one place. Manual constructor injection needs no DI framework:

```swift
import PalNetworking

@MainActor
final class AppContainer {
    private let client: NetworkClient = HTTPClient(baseURL: AppConfig.baseURL)
    private lazy var usersRepo: UsersRepoProtocol = UsersRepository(client: client)

    func makeUsersListViewModel(delegate: UsersListNavigationDelegate?) -> UsersListViewModel {
        UsersListViewModel(fetchUsers: FetchUsersUseCase(usersRepo: usersRepo), delegate: delegate)
    }
    // one factory method per feature; grows as the app grows
}
```

Larger apps can use Swinject (native `Assembly`/`Assembler`, single root container) instead — see [Architecture](ARCHITECTURE.md). Either way: **factories resolve dependencies and constructor-inject ViewModels.**

## 4. Your first feature (the canonical vertical slice)

Every feature follows the same shape. Build it once and the pattern repeats.

**Domain — pure Swift (no networking, no UI):**

```swift
struct User: Sendable, Identifiable, Equatable { let id: Int; let name: String }

protocol UsersRepoProtocol: Sendable { func getUsers() async throws -> [User] }

protocol FetchUsersUseCaseProtocol: Sendable { func execute() async throws -> [User] }
struct FetchUsersUseCase: FetchUsersUseCaseProtocol {
    let usersRepo: UsersRepoProtocol
    func execute() async throws -> [User] { try await usersRepo.getUsers() }
}
```

**Data — DTO + request factory + repository (maps DTO → entity):**

```swift
import PalNetworking

struct UserDTO: Decodable, Sendable {
    let id: Int; let full_name: String
    var toDomain: User { User(id: id, name: full_name) }
}
extension Request { static func users() -> Request<[UserDTO]> { .init(path: "/users") } }

struct UsersRepository: UsersRepoProtocol {
    let client: NetworkClient
    func getUsers() async throws -> [User] { try await client.send(.users()).map(\.toDomain) }
}
```

**Presentation — ViewModel holds a `Loader`; View switches on its state:**

```swift
import PalPresentation

@MainActor @Observable
final class UsersListViewModel {
    let users = Loader<[User]>()
    private let fetchUsers: FetchUsersUseCaseProtocol
    private weak var delegate: UsersListNavigationDelegate?

    init(fetchUsers: FetchUsersUseCaseProtocol, delegate: UsersListNavigationDelegate?) {
        self.fetchUsers = fetchUsers; self.delegate = delegate
    }
    func load() async { await users.performLoad { try await self.fetchUsers.execute() } }
    func refresh() { users.load { try await self.fetchUsers.execute() } }   // retry button
    func userTapped(_ user: User) { delegate?.showUserDetail(user) }
}
```

```swift
import SwiftUI
import PalPresentation
import PalDesignSystem

struct UsersListView: View {
    @State var viewModel: UsersListViewModel
    var body: some View {
        Group {
            switch viewModel.users.state {
            case .idle, .loading(previous: nil):    LoadingView()
            case .loading(previous: let users?):    list(users).overlay { ProgressView() }
            case .loaded(let users):                list(users)
            case .failed(let error, previous: nil): ErrorView(error) { viewModel.refresh() }
            case .failed(_, previous: let users?):  list(users)   // + banner over stale data
            }
        }
        .task { await viewModel.load() }
    }
    func list(_ users: [User]) -> some View {
        List(users) { user in Button(user.name) { viewModel.userTapped(user) } }
    }
}
```

That's the whole loop: **View → ViewModel → UseCase → Repository → NetworkClient**, dependencies pointing inward to Domain.

> The first-load `LoadingView()` can be a **skeleton** instead — render your real rows with placeholder values and `.skeleton(when: true)` (see [PalDesignSystem](Products/PalDesignSystem.md)); the Example's Users and Posts screens do exactly that.

### Your screen's text

Every string a user reads lives in the app's String Catalog (`Localizable.xcstrings`) under a named key, and code reaches it through the symbol Xcode generates for that key. No View or ViewModel holds a text or key literal, so the app is ready for a second language from its first screen.

1. Add a String Catalog to the app target. New Xcode projects turn on `STRING_CATALOG_GENERATE_SYMBOLS`, which generates the symbols.
2. Add each key by hand (**+** in the catalog editor) with its English value and a comment for the translator; the comment becomes the symbol's documentation.
3. Use the symbol:

```swift
Text(.usersEmptyTitle)
Button(.settingsSignOut, role: .destructive) { viewModel.signOut() }
    .navigationTitle(.settingsTitle)
toast = AppToast(kind: .success, title: String(localized: .settingsNotificationSent))   // where a String is wanted
```

A key with a placeholder becomes a function (`%@` in `greeting` gives `.greeting(name)`), and a plural key takes its count (`.favoritesCount(count)`).

**Conventions:**

- **The key is the symbol's name:** lowerCamelCase, screen first, then the element, then the part when there are several (`settingsSignOut`, `settingsSignedInTitle`, `settingsSignedInMessage`). Xcode refuses two keys that would make the same symbol and names both.
- **One key per meaning.** A screen's tab and its title share `usersTitle`; the same English word with another meaning gets its own key.
- **No Swift keyword as a key** (`self`, `default`).
- **Counts** use `%lld`, with plural variations; `%d` makes the symbol take an `Int32`.
- **Numbers, money and measurements** go through `FormatStyle` and arrive as `%@`; `%f` makes the symbol take a `Float`.
- **A key without placeholders writes `%` once** ("Save 20% today"); `%%` would show as `%%`.
- **Where a view has no `LocalizedStringResource` initializer** on your deployment target (`LabeledContent` and `Tab` before iOS 26), pass `String(localized: .key)`.
- **Packages** set `defaultLocalization`, or no symbols are generated. Symbols are `internal`, so each module that shows text keeps its own catalog.
- **Before Xcode 26**, write the constants by hand in the generated shape, and the call sites stay the same:
  ```swift
  extension LocalizedStringResource {
      static var usersEmptyTitle: LocalizedStringResource { LocalizedStringResource("usersEmptyTitle", table: "Localizable") }
  }
  ```

**Guard the catalog with a test.** The compiler catches a mistyped symbol, but not a key missing a language (the screen shows the raw key), a translation that changes or drops a placeholder (`%lld` turned into `%@` crashes), `%%` in a key without placeholders, an entry Xcode extracted instead of one you added (it has no symbol), or a key written twice. Copy [`CatalogCheck.swift`](../Tests/LocalizationTests/CatalogCheck.swift) into your test target and point a test at your catalog:

```swift
@Test func theCatalogHasNoProblems() throws {
    let catalog = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "MyApp/Localizable.xcstrings")
    #expect(try CatalogCheck.problems(in: catalog) == [])
}
```

It can't see a stray literal: `Text("Oops")` compiles and shows the same English in every language.

### Multiple calls, one state

When a screen fires several calls and you only care once they're **all done**, don't track several loaders — return a **composite** from a composing use case and hold a single `Loader<Composite>`:

```swift
struct DashboardContent: Sendable { let profile: Profile; let feed: [Post]; let balance: Balance }

struct LoadDashboardUseCase: LoadDashboardUseCaseProtocol {
    let profileRepo: any ProfileRepoProtocol
    let feedRepo: any FeedRepoProtocol
    let balanceRepo: any BalanceRepoProtocol

    func execute() async throws -> DashboardContent {
        async let profile = profileRepo.getProfile()   // independent → run in parallel
        async let feed    = feedRepo.getFeed()
        async let balance = balanceRepo.getBalance()
        return try await DashboardContent(profile: profile, feed: feed, balance: balance)
    }
}
```
```swift
@MainActor @Observable
final class DashboardViewModel {
    let dashboard = Loader<DashboardContent>()
    private let load: any LoadDashboardUseCaseProtocol
    init(load: any LoadDashboardUseCaseProtocol) { self.load = load }
    func refresh() { dashboard.load { try await self.load.execute() } }
}
// View switches on one `viewModel.dashboard.state` — the same single switch as a one-call screen.
```

`async let` runs the calls concurrently; `try await DashboardContent(…)` returns only when **all** finish, and if any throws, structured concurrency cancels the rest and the one loader goes `.failed`.

- **One loader + composite** when you care "all done together" (independent calls → `async let`; data-dependent → sequential `await`, inside the use case — the VM and View don't change).
- **A loader per section** only when sections load/fail/**refresh independently**. The moment a section reloads on its own, give *that* section its own `Loader` and drop it from the composite (one source of truth); derive "all done on init" as a computed `isInitiallyLoading`, and refresh just that section with `section.refresh { … }`, which keeps the section's current state until it finishes — no `.loading` transition. Reload with `load`/`performLoad` instead when the section should show `.loading(previous:)`. One pull can refresh several sections at once, and the spinner ends after the slower one:
  ```swift
  func refreshAll() async {   // .refreshable { await viewModel.refreshAll() }
      async let usersDone: Void = users.refresh { try await self.fetchUsers.execute() }
      async let postsDone: Void = posts.refresh { try await self.fetchPosts.execute() }
      _ = await (usersDone, postsDone)
  }
  ```
- A spinner for a true **action** (submit/toggle), not a content section, belongs on a separate `Loader<Void>`/flag with errors via `.appAlert` — the ACTION channel, distinct from LOAD.

### Paginated lists

When the list arrives in pages, swap the `Loader` for a **`PagedLoader`** — the accumulated items drive the same `ViewState`, so the screen's `switch` is unchanged. The trigger is **the spinner in the trailing footer row that sits outside the `ForEach`**, firing when it appears:

```swift
@MainActor @Observable
final class PostsViewModel {
    let posts: PagedLoader<Post, Int>
    init(fetchPage: any FetchPostsPageUseCaseProtocol) {
        posts = PagedLoader { page in
            let current = page ?? 1                              // nil = first page
            let result = try await fetchPage.execute(page: current)
            return Page(items: result.posts, nextCursor: result.hasMore ? current + 1 : nil)
        }
    }
    func loadMore() { posts.loadMore() }
}
```
```swift
List {
    ForEach(posts) { post in PostRow(post) }     // the rows
    if viewModel.posts.hasMore {                 // the paging footer — OUTSIDE the ForEach
        if let error = viewModel.posts.loadMoreError {
            SectionErrorView(error) { viewModel.loadMore() }   // retry on tap only
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .id(posts.count)                     // fresh identity per page: re-fires onAppear
                .onAppear { viewModel.loadMore() }   //   when a short page keeps it visible
        }
    }
}
```

- `loadMore()` is **self-deduping** — the spinner's eager `onAppear` can fire freely; it no-ops mid-flight, before the first page, and after the last.
- A **failed load-more keeps the list**: the footer swaps the spinner for `posts.loadMoreError` (here `SectionErrorView`), whose retry calls `loadMore()` again. Only first-page failures reach `ViewState.failed`.
- **Keep `onAppear` on the spinner.** A failed load-more isn't in flight, so an `onAppear` on the whole footer would start the next one each time the error appears, and a load-more that fails at once (a mocked error, say) loops without pause.
- The Example app's Posts tab is this pattern end-to-end. (`.onReachedBottom` in DesignSystem is a generic `ScrollView` geometry utility — in `List`/lazy stacks, the appearance-based footer above is the pattern.)

## 5. Navigation

Define a typed route, render with `RouterView`, and let the ViewModel delegate intents. The full per-feature shape — route enum + coordinator + destination factory — is the **coordinator triangle** in [PalNavigation](Products/PalNavigation.md):

```swift
import PalNavigation

enum UsersRoute: Routable { case list; case detail(User) }

RouterView(router: router, root: .list) { route in   // `root` is a Route case — the stack's base screen
    switch route {
    case .list:             UsersListView(/* … */)
    case .detail(let user): UserDetailView(/* … */)
    }
}
```

## 6. Optional wiring

- **Auth refresh** — a client for login and refresh, without `AuthInterceptor`, which your `TokenRefreshService` uses; a `TokenProvider` over `KeychainTokenStore` ([PalAuth](Products/PalAuth.md)); then the API client with `AuthInterceptor`. Log in with `tokenStore.save(_:)`, log out with `tokenProvider.logOut()`, and observe `tokenProvider.events` once, from the root coordinator. See [PalNetworking](Products/PalNetworking.md#auth-refresh-single-flight).
- **Analytics / flags** — register `NoOp…` by default; swap to real providers at the composition root. See [PalAnalytics](Products/PalAnalytics.md) / [PalFeatureFlags](Products/PalFeatureFlags.md).
- **Theming** — works with `Theme.system` out of the box; brand with `.theme(myTheme)`. See [PalDesignSystem](Products/PalDesignSystem.md).
- **Notifications** — create one `NotificationService` at the composition root (claims the delegate seat for cold-start taps); schedule typed `LocalNotification`s (fire-now or scheduled), forward APNs callbacks from a 5-line `UIApplicationDelegateAdaptor`, and route taps via the `responses` stream. See [PalNotifications](Products/PalNotifications.md).
- **Web pages** — embed terms/help/docs with `WebScreen` + a navigation policy (yours decides what stays in and what opens externally); `ExternalLinkOpener` for non-View contexts. OAuth stays in `ASWebAuthenticationSession`, app-side. See [PalWeb](Products/PalWeb.md).
- **Reachability** — one `ReachabilityMonitor` at the composition root; read `status` for an offline banner or observe `statusUpdates`. UX affordances only — never a request preflight gate. See [PalNetworking](Products/PalNetworking.md).
- **Biometrics** — `BiometricAuthenticator` for Face ID / Touch ID gating; cancellation is an outcome, never an error; remember `NSFaceIDUsageDescription`. See [PalAuth](Products/PalAuth.md).
- **Debug tools** — shake to open `PalDebugKit` (network logs, env switcher, mocks); wire it behind your app's `DEBUGKIT` flag at the composition root. See [PalDebugKit](Products/PalDebugKit.md).

### Fully-local apps (no networking)

The offline path is as blessed as the API path — adopter apps have been built on it end to end. What changes is that **local reads are synchronous**: an on-device store answers at once, so there is nothing to await and no `Loader`.

- **Take what you use:** typically Core, Navigation, DesignSystem, Persistence — plus Presentation only for work that is genuinely async (a background import, an optional network call). Dropping the rest is purely a link-time choice.
- **Synchronous seams, one `@MainActor` store over SwiftData's main context, a ViewModel that holds values** — the same model `@Query` uses:

```swift
// Domain — nothing to await
protocol NotesRepoProtocol: Sendable {
    @MainActor func getNotes() throws -> [Note]
    @MainActor func addNote(title: String) throws
}

protocol FetchNotesUseCaseProtocol: Sendable {
    @MainActor func execute() throws -> [Note]
}
struct FetchNotesUseCase: FetchNotesUseCaseProtocol {
    let notesRepo: any NotesRepoProtocol
    @MainActor func execute() throws -> [Note] { try notesRepo.getNotes() }
}
```
```swift
// Data — one store backs the repo protocols
import SwiftData

@MainActor
final class NotesStore: NotesRepoProtocol {
    private let container: ModelContainer
    private let changes: StoreChanges

    nonisolated init(container: ModelContainer, changes: StoreChanges) {   // buildable from a nonisolated DI closure
        self.container = container
        self.changes = changes
    }

    func getNotes() throws -> [Note] {
        try container.mainContext.fetch(FetchDescriptor<NoteModel>()).map { $0.toDomain() }   // @Model → domain struct
    }

    func addNote(title: String) throws {
        container.mainContext.insert(NoteModel(title: title))
        try container.mainContext.save()
        changes.bump()                                   // after every successful write — never on a read
    }
}
```
```swift
// Presentation — values, not a Loader: there is no loading state to get stuck in
@MainActor @Observable
final class NotesListViewModel {
    private(set) var notes: [Note] = []
    private(set) var loadFailed = false
    private let fetchNotes: any FetchNotesUseCaseProtocol

    init(fetchNotes: any FetchNotesUseCaseProtocol) {
        self.fetchNotes = fetchNotes
        reload()
    }

    func reload() {
        do {
            notes = try fetchNotes.execute()
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}
```

- **Refresh from the store, not from the writer.** A write can come from a sheet over the list or from another tab, where `.onAppear` never fires — so the store bumps a change counter after every successful write, and every screen showing stored data reloads on it. No writer has to know its readers:

```swift
@MainActor @Observable
final class StoreChanges {                 // declare it in Domain, so the store can reach it
    private(set) var version = 0
    nonisolated init() {}
    func bump() { version += 1 }
}

struct NotesListView: View {
    @State private var viewModel: NotesListViewModel
    @Environment(StoreChanges.self) private var changes    // one instance, injected with `.environment(changes)`

    init(viewModel: NotesListViewModel) { _viewModel = State(initialValue: viewModel) }

    var body: some View {
        List(viewModel.notes) { note in Text(note.title) }
            .onChange(of: changes.version) { viewModel.reload() }
    }
}
```

- **The View owns its ViewModel with `@State`**, as above. Destination and `.sheet` closures re-run on unrelated re-renders and build a fresh ViewModel each time; `@State` keeps the first, where a plain `let` would swap in the new one and drop the screen's state mid-edit.
- **Background work is the exception** — a large import or export belongs on a `@ModelActor`, awaited through a `Loader` like network work, and created off the main thread (details in [Architecture](ARCHITECTURE.md#adopting-pal-in-an-existing-app)).
- **Shared app state** (a selected week, a current filter — anything several screens steer) = a small `@MainActor @Observable` store over `UserDefaultsService` typed keys, created once and injected like any dependency. Pal deliberately ships no global-state machinery. If your app ever **rebuilds its container** (to reopen the store, say), create these stores one level up, in the app shell, so they survive the rebuild.

## Updating the foundation while building your app

You'll inevitably hit a gap in the foundation while building a real app. Here's how to change it correctly.

**The one rule:** a version-pinned dependency is checked out **read-only** into DerivedData (`…/SourcePackages/checkouts/`). Never edit there — those changes are untracked and get wiped on the next resolve. Updating the foundation always means editing the **real repo**; the only question is how the app sees your edits.

### Option A — Local override (edit live) — for tight iteration

1. Clone the foundation locally.
2. In the app's Xcode window, drag the foundation folder into the Project Navigator (or *File ▸ Add Package Dependencies… ▸ Add Local…*). The local copy **overrides the remote pin** — the app now builds against your source.
3. Edit the foundation **in the same workspace**, live — no commit or version bump needed to test. Run its `swift test` as you go.
4. When happy: **commit + push + tag** the foundation (new SemVer), **remove the override**, and **bump the app's pin** to the new tag.

### Option B — Versioned release, then bump the pin — for a discrete change

Make the change in the foundation repo on its own → `swift test` → **commit + push + tag** (e.g. `v1.1.0`) → in the app, *File ▸ Packages ▸ Update to Latest Package Versions* (or raise the version requirement) → commit the app's updated `Package.resolved`.

### Option C — Track a branch/commit — pre-release co-development only

Pin the dependency to a **branch** (e.g. `develop`) or a specific commit instead of a version, push to the foundation, and *Update Packages*. No tag per tweak. This is for the tight loop while co-developing an unreleased foundation change — **consumers on released Pal track tags, never branches** (the SemVer contract below); switch back to a version pin as soon as the change ships.

### The loop, in one line

App pins a **version** → hit a gap → add the **local override** and edit live → verify in the app + `swift test` → **commit/push/tag** the foundation → **remove the override** → **bump the pin** → commit `Package.resolved`.

### Gotchas

- **Remove the local override before you ship or push the app** — otherwise it builds against a local path that doesn't exist on CI or another machine.
- **Commit `Package.resolved`** so app builds are reproducible.
- **SemVer is the contract:** since `1.0.0`, a breaking change ships only in a *major* — deprecations first — so **`from:` is safe**; minors and patches never break you (CI enforces it with an API-stability gate). **Track tags, never a branch** (a branch pin chases a moving commit with no contract).
- **One direction only:** changes flow *into* the foundation repo and *out* to apps via versions — never edit two divergent copies.

## Where to go next

- [Architecture](ARCHITECTURE.md) — layers, the DAG, patterns, adoption notes.
- [Per-product guides](Products/) — the full API of each product.
- [Design decisions](DECISIONS.md) — why Pal is shaped the way it is (open to discussion).
