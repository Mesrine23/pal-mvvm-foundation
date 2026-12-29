# Changelog

Consumer-facing changes per release, newest first — **the** place for users and agents to catch up on what's landed. Versions are git tags (SemVer; the compatibility policy lives in [CONTRIBUTING](CONTRIBUTING.md)); every entry also exists as a [GitHub Release](https://github.com/Mesrine23/pal-mvvm-foundation/releases). Full API docs: [hosted DocC reference](https://mesrine23.github.io/pal-mvvm-foundation/).

One tag versions all twelve products, so every entry opens with **`Affects:`** — the products that release touches. If you don't import them, you can skip the rest of the entry.

## [1.6.2] — 2026-12-29

**Affects:** PalNavigation

One fix: `RouterView` could keep showing the old screen after a new one took its place, for example when a notification was tapped over an open detail. Every version since `v1.0.0` has the bug. No API change; read **Upgrading** before you bump.

### Fixed
- **A new screen no longer shows the one it replaced.** SwiftUI keeps a screen's `@State`, and with it the ViewModel, when another screen of the same type takes its place. `RouterView` now gives each screen its route as its identity, and each modal its presentation. The old screen used to stay up after:
  - `Router.replace(with:)`, `navigate(to:strategy: .replace)`, or `popToRoot()` followed at once by `push(_:)`, at any depth and inside modals;
  - `dismiss()` followed at once by `present(_:style:)`, for full-screen covers;
  - a new `root` route whose payload differs.

### Upgrading
- **A route's whole payload counts.** Replacing `.detail(user)` with an edited copy of the same user now starts a new screen, where it used to keep the old one and its state. An equal route still keeps its screen and ViewModel.
- **A replaced screen's own open sheets close with it.** They used to stay up over the wrong screen. Use `navigate(to:strategy: .append)` where replacing would lose the user's work.
- **An `.id(route)` you added to a destination to work around this** can go.

## [1.6.1] — 2026-12-29

**Affects:** PalNotifications

One fix: tapping a notification could crash the app on a real iPhone. Every version since `v1.0.0` has the bug, so bump if you use `NotificationService`. No API change, and nothing to change in your code.

### Fixed
- **A notification tap no longer crashes the app on a device.** `NotificationService` told the system that a tap was handled from a background thread, and UIKit asserts the main thread there. It now answers on the main thread, both for taps and for notifications that arrive while the app is open. If you put your own `UNUserNotificationCenterDelegate` in front of Pal's to work around this, you can remove it.

### Changed
- **The `foregroundPresentation` closure runs on the thread the system calls Pal on,** before that call returns, instead of always on a background thread. Keep it quick: decide from the notification's values and return.

## [1.6.0] — 2026-12-03

**Affects:** PalDebugKit, PalDesignSystem, PalNetworking, PalPersistence, PalPresentation

Fixes and additive API, most of them for issues an adopter app on a real backend ran into. The app now decides what a backend's answers mean: which failures are token rejections, when a failed refresh keeps the session, and what is retried. DebugKit keeps whole bodies and stays off until it's enabled, the error views and the toast take the app's own labels, and `UserDefaultsService` stores collections as property lists. No public API is removed or changed: against `v1.5.3`, `diagnose-api-breaking-changes` lists all twelve products with no break, for macOS and for the iOS simulator. Read **Upgrading**, at the end, before you bump.

### Added
- **`AuthInterceptor(tokenProvider:isTokenRejection:)`** (PalNetworking): the app says which failures mean a rejected token. The predicate sees the whole `NetworkError`, so an API gateway's own 401, for a rejected API key say, needn't end the user's session. `init(tokenProvider:)` still takes any 401.
- **`TransientRefreshFailure(_:retryAfter:)`** (PalNetworking): a refresher that throws it keeps the session. `TokenProvider` keeps the tokens and emits nothing; the calls waiting on the refresh fail with its `NetworkError`, and a direct `refresh()` throws `.refreshFailed`. The optional `retryAfter` starts a quiet period, in which later rejections with the same refresh token get that error without a new attempt. Any other error from the refresher still ends the session.
- **`RetryInterceptor(maxRetries:baseDelay:shouldRetry:)`** (PalNetworking): the app decides what is retried, leaving out, say, a validation error a backend sends as a 500. The predicate is asked only while retries remain, and a `.cancelled` failure never reaches it. `init(maxRetries:baseDelay:)` still retries what `NetworkError.isRetriable` accepts.
- **`TokenProvider.logOut()`** (PalNetworking): clears the store, and a refresh still running drops its result instead of saving it. It waits for a store write a refresh already started, then clears again, so a login saved after it returns survives. It emits no event.
- **`ErrorView(_:retryTitle:retry:)`, `SectionErrorView(_:retryTitle:retry:)` and `.appToast(_:dismissActionTitle:)`** (PalDesignSystem): the app's own label on the Retry button, and the app's words for the toast's accessibility Dismiss action. The existing calls resolve as before.
- **`AppAlertStyle` and `.appAlert(_:style:)`** (PalDesignSystem): `.appAlert($alert, style: .system)` shows the same `AppAlert` as SwiftUI's own alert, with `.destructive` and `.cancel` mapped to SwiftUI's button roles and no icon or tint for the kind. `.appAlert($alert)` stays the themed card, and there's no app-wide setting. The guide lists where the two styles differ.
- **`PalDebugTools.outgoingRequestInterceptor`** (PalDebugKit): an optional capture that goes innermost, after `AuthInterceptor`, so Logs show each call's request headers as sent, with the token and whatever the app's own interceptors add, redacted as the inspector redacts. A call's detail says whether its headers are as sent or as the call entered the chain, and a retried or refreshed call shows its last attempt's. Without `inspectorInterceptor` around it, it does nothing.
- **`DebugTab`** (PalDebugKit): an app's own debug-menu tab gets the built-in tabs' chrome, a navigation stack with an inline title, a Done button that closes the menu, and a tab-bar item. Wrap each tab you pass to `present(extraTabs:)` in one.

### Changed
- **PalDebugKit does nothing before `enable(environments:for:)`.** Until it runs in the launch, the inspector records nothing, the mock interceptor answers nothing, `EnvironmentResolver` returns the app's default URL, and saved mocks and environments stay unread. Before, only `present()` waited for it.
- **Logs keep whole bodies,** failed calls' bodies, response headers and file uploads included, under a 50 MB budget for the whole log. Past it, the oldest calls keep their rows and lose their bodies, marked in the list. JSON is re-indented from the original text, so keys keep their order and numbers their spelling; images show as images, and anything else as its type and size. A long body opens whole in a full-screen viewer with search. Nothing in a body is masked.
- **Mocks are per call:** method, path and query, with query items in any order, so two calls that differ only by their query get their own rows and mocks. Mocks now live in `PalDebugKit/mocks.json` in Application Support instead of the app's `UserDefaults`.
- **A mocked call is marked** in its detail, with the headers it entered with.
- **The built-in Logs, API and Mocks tabs** show their titles and Done in English, as written, since DebugKit's UI is English-only. Before, they were looked up as keys in the app's bundle.
- **`UserDefaultsService` stores collections as property lists:** arrays and `String`-keyed dictionaries of `String`, `Int`, `Double`, `Float`, `Bool`, `Date` and `Data`, nested to any depth, so other readers of the key, such as `UserDefaults.stringArray(forKey:)` or an app extension, see them. Values that earlier versions stored as JSON still read, and `1.5.3` reads the new form.
- **`RetryInterceptor` logs one `.debug` line per retry** through `LoggerFactory`: its number, the delay and the failure. `LoggingInterceptor` and DebugKit's inspector still record one exchange per call, timed across every attempt.

### Fixed
- **A late rejection no longer starts a second refresh.** A rejection of the token the last refresh replaced is retried with its replacement.
- **Rejections after a session ends start nothing.** A rejection that carried no token, or whose session already ended, starts no refresh and emits nothing, so a stray call after a session end no longer emits `.loggedOut` again.
- **A logout during a refresh stays a logout** when the app logs out with `logOut()`: the refresh's save no longer brings the session back. `store.clear()` alone still can't stop a running refresh.
- **The mock body editor keeps typed text as typed:** smart quotes, smart dashes, autocorrection and auto-capitalization are off, so a typed JSON body stays valid JSON.
- **The mock editor says why its switch is off** while Enable mocking is off.
- **The shake comes back after text input:** once editing ends in its window, DebugKit's shake detector takes the shake back.
- **The documented paging footer no longer loops.** With `onAppear` on the whole footer, a load-more that failed at once retried without pause. The footer now loads the next page only from its spinner's `onAppear`, and a failed load-more's error retries on tap (`PagedLoader`'s DocC, the PalPresentation guide, GettingStarted and the Example).

### Documentation
- **Auth and backends** (the PalNetworking guide): the auth section is rewritten, covering the two clients around the refresher, keeping the session through temporary failures, what a failed call gets, login and logout, and one end-of-session function for `logOut()` and `.loggedOut`. A new section, "Backends with their own conventions", covers which failures mean a rejected token, errors inside a 200, a 404 for an empty collection, and a retry rule. DECISIONS §10 records that PalNetworking ships defaults and names the seam that replaces each one.
- **Your app's text:** app copy lives in its String Catalog under flat lowerCamelCase keys, each key its generated symbol's name, and reaches code through that symbol (`Text(.settingsSignOut)`), with no text or key literal in Views or ViewModels (DECISIONS rule 1 and §17; GettingStarted, "Your screen's text"). Copy `Tests/LocalizationTests/CatalogCheck.swift` into your test target to catch a key missing a language, a changed or dropped placeholder, a stray `%%`, an entry Xcode extracted, or a key written twice.
- **PalPresentation:** a `PresentableErrorConvertible` conformance in a Domain that links nothing (`@retroactive` only across packages, a `public` witness, no `@MainActor`); the state a cancelled load leaves, with `reset()` as the way out; which errors to rethrow as cancellation; reading `state` after `performLoad(_:)`; and a section's `refresh`, which keeps its state.
- **PalNetworking:** what `LoggingInterceptor` logs (method, URL, status, duration and a failure's redaction-safe description, never headers or bodies), how a path joins the base URL and is encoded, and a short-circuiting interceptor as a repository test seam.
- **PalDebugKit:** a Custom tabs section with a complete snippet, `present()` from a control of the app's own, and the simulator's shakes.
- **Elsewhere:** `import os` in files that log, under member-import visibility (PalCore); `AnalyticsTracker.reset()` at every session end, the app's own logout as well as `.loggedOut` (PalAnalytics, DECISIONS §15).
- **The adopter brief** (`Documentation/ADOPTERS.md`, and the `pal-adopter` plugin at `1.6.0`): a "Your app's text" section; gotchas for member-import visibility, logging out, 401s that aren't token rejections, Xcode 16's typed catch, and retries that ignore the HTTP method; alerts that ask and toasts that tell; and the system alert style for apps limited to system components.

### For contributors
- The API gate also runs against the iOS simulator SDK, the only run that sees UIKit-only API. `/verify` and `/release` run both; in CI the iOS run warns and skips until GitHub's image carries an Xcode that can diff an iOS build.
- CI's Swift 6.1 job also builds the package for the iOS simulator, so iOS-only code is compiled on the consumer floor.
- The Example builds in Swift 6 language mode, and its 43 strings live in its first String Catalog. `LocalizationTests` checks that catalog and Pal's own two.
- The compatibility rules name two traps: a defaulted parameter added to an existing init or method removes the old signature, and an overload that differs only in its return type passes the gate but makes existing calls ambiguous.
- `import os` in `UserDefaultsService`: without it, newer toolchains' API check evaluated only 9 of the 12 products.
- **The adopter-kit check no longer fails mid-release.** A release bumps the kit before its tag exists, and `Scripts/check-adopter-kit.sh` checks against the newest tag, so the check `/verify` gave failed between a release's kit bump and its tag. `/verify`, the adopter-kit rule and the definition of done now pass the version being prepared, as `/release` does; the definition of done also names the release prep's exception to the branch rule, as `/verify` already did.

### Upgrading
Check these when you bump:
- **Log out with `await tokenProvider.logOut()`, not `store.clear()`.** A refresh still running when the store is cleared saves its tokens back and logs the user in again. Await `logOut()` before saving another user's session too. It emits no event, so run the same cleanup you run for `.loggedOut`.
- **On Xcode 16 (Swift 6.1), catch a typed `NetworkError` in one plain `catch`** that branches and rethrows. Guarded clauses on it, such as `catch where error.statusCode == 503`, crashed the Swift 6.1.2 compiler.
- **Call `PalDebugTools.shared.enable(environments:for:)` before the client's first request.** Calls made before it aren't logged or mocked.
- **If you copied the paging footer, move its `onAppear` onto the spinner,** and let a failed load-more's error retry on tap.
- **Don't mark a `PresentableErrorConvertible` conformance `@MainActor`.** Mapping also runs off the main actor, where an isolated conformance is missed and the error maps to `.generic`.
- **Mocks saved by an earlier version** answer every call of their path that has no mock of its own, until saved again from a call. They move to the new file on first use, and an earlier version doesn't read that file.

## [1.5.3] — 2026-09-28

**Affects:** PalPresentation

Two loader fixes, and a documentation batch from adoption feedback on fully-local apps. No public API changed — `diagnose-api-breaking-changes` is clean against `v1.5.2`.

### Fixed
- **The newest load always wins.** `Loader` cancelled only the tasks its own `load(_:)` started, so an awaited `performLoad(_:)` or `refresh(_:)` that finished *after* a newer call overwrote the newer result — a slow `.task` load could replace what a retry had just loaded. Now whichever of `load`, `performLoad`, or `refresh` started last owns the state, and older results are discarded. `PagedLoader` gets the same guarantee, and a `performLoadMore()` started before a reload no longer appends to the reloaded list.
- `cancel()` and `reset()` on both loaders now also discard an awaited load still in flight — previously one landing late could undo a `reset()`.
- **`PagedLoader` no longer gets stuck after a cancelled call.** When the task awaiting `performLoadMore()` or `refresh()` was cancelled, the loader kept believing a fetch was in flight, and every later `loadMore()` silently did nothing until the next reload. A cancelled call now releases what it held.

### Documentation
- **Fully-local apps read synchronously.** An on-device store's reads are now documented as synchronous — a `@MainActor` store over SwiftData's `mainContext`, `execute() throws -> T` use cases, and ViewModels that hold values, with no `Loader` (Getting Started, Architecture, DECISIONS, the adopter brief and plugin skills). `Loader` remains the runner for async work.
- `@ModelActor` is documented for background work only, **created off the main thread**: on iOS 17 one initialized on the main thread runs all of its work there.
- Refreshing a screen that stays visible while something else writes (under a sheet, on another tab): a store-owned change counter, beside the existing `.onAppear` idiom.
- Views own their ViewModel with `@State` — sheet and `RouterView` destination closures re-run and would otherwise swap in a fresh one.
- PalPersistence: `UserDefaultsService(defaults:)` for per-test suites, the public `DefaultsKey.name`, and that a key declared with a default never reads as `nil`.
- `withTimeout(_:operation:)` waits for work that ignores cancellation before throwing, so it cannot rescue a blocking call.

## [1.5.2] — 2026-08-23

**Affects:** documentation only

Two defects in the agent tooling shipped by `v1.5.1`, both found by using it to cut that release. No product source changed.

### Fixed
- **CI now runs on `develop`.** It triggered only on pushes to `main` and on pull requests, so work merged into `develop` stayed unbuilt until a PR opened — the `v1.5.1` candidate reached the release gate with no CI run on its own tip. Integration work is now built on both toolchain edges as it lands.
- **`/verify` no longer contradicts `/release`.** Condition 8 called being on `develop` a failure while `/release` requires it, so mid-release neither could be satisfied without ignoring the other. A committed release prep is now an explicit exception; feature work committed straight to `develop` still fails.

## [1.5.1] — 2026-08-23

**Affects:** documentation only

No product source changed in this release — every Swift file is byte-identical to `v1.5.0`, and `diagnose-api-breaking-changes` reports all twelve products clean. It ships the agent-facing documentation layer and one Example-project fix.

### Added
- **An adopter brief for coding agents** — [`Documentation/ADOPTERS.md`](Documentation/ADOPTERS.md): the law, the product-selection table, the `Loader`/`ViewState` screen shape, app-layer naming, and the gotchas that cost adopters the most time, in one page you paste into your app's `AGENTS.md`.
- **The `pal-adopter` plugin** — this repository is now a Claude Code plugin marketplace. Two skills (the conventions, and the canonical screen slice) plus the brief itself. Install with `/plugin marketplace add Mesrine23/pal-mvvm-foundation`, or commit it to your app's settings so the whole team gets it. See [`plugins/pal-adopter/`](plugins/pal-adopter/).
- **`llms.txt`** on the documentation site, indexing the guides and the DocC roots for agents that fetch it.
- **Contributor agent tooling** — `AGENTS.md` is now canonical with `CLAUDE.md` importing it, per-area instruction files, path-scoped rules, `verify`/`release` skills, and hooks that guard branch policy and the clean-code rules.

### Fixed
- **The Example app now builds from any clone.** Its local package reference was `../../mvvm-foundation`, which walked out of the repository and back in by a folder name that only matched one machine — a clone from GitHub is named `pal-mvvm-foundation`, so package resolution failed before anything compiled. It is now `..`. Contributor-facing only; apps consume the package through SPM and never build the Example.

### Documentation
- Redundancy pass over all 52 markdown documents: duplicated sections removed from `ARCHITECTURE.md` and `DECISIONS.md`, and three stale claims corrected in `DECISIONS` — including one stating that apps may pin a branch or commit, which contradicted the tags-only policy the `api-stability` gate enforces.

## [1.5.0] — 2026-07-18

**Affects:** PalNetworking, PalPresentation

A networking-hardening batch, driven by an end-to-end validation of PalNetworking against a purpose-built local mock backend (every capability exercised through real HTTP, assertions journal-verified server-side).

### Fixed
- **Query values containing a literal `+` now reach servers intact.** `URLComponents` leaves `+` unencoded (legal per RFC 3986), but real-world servers decode queries as form-urlencoded where `+` means space — so `q=a+b` silently arrived as `a b`. `HTTPClient` now emits `%2B`.
- A scheduling-order flake in the `PagedLoader` re-trigger test (the test assumed spawned tasks start in FIFO order).

### Added
- **`NetworkClient.sendWithResponse(_:)`** — the decoded value *plus* the `NetworkResponse` (status, headers) for call sites that need `ETag`, `Location`, or rate-limit headers; ships with a default implementation so existing conformances keep compiling.
- **Per-request options** on `RequestOptions`: `timeout` (applied to `URLRequest.timeoutInterval`), `maxRetries` (overrides `RetryInterceptor`'s cap; `0` = never retry — non-idempotent POSTs), and `redirectPolicy`.
- **`RedirectPolicy`** — `.follow` (default) or `.deny`, which surfaces the 3xx as `unacceptableStatus` with its `Location` header readable instead of following it.
- **429 handling** — `isRetriable` now includes 429, and `RetryInterceptor` honors a `Retry-After` hint (integer-seconds form) in place of the exponential backoff, capped at 30 s.
- **`NetworkError` accessors** — `statusCode`, `urlError`, `responseHeaders`, `retryAfter` — plus a redaction-safe `CustomStringConvertible` (header values never appear in `String(describing:)`, keeping error logs leak-free).
- **`Request` dictionary-literal query initializer** (`KeyValuePairs` — order-preserving): `Request(path: "/search", query: ["q": text, "limit": "20"])`.
- **`MultipartPart.text(name:value:)` / `.file(name:filename:contentType:data:)`** factories.
- **`PagedLoader.performLoadMore()`** — the awaitable sibling of `loadMore()` for tests, tools, and prefetching.
- **`Loader.reset()`** — cancel *and* return to `.idle`; the affordance behind a user-facing Cancel button (`cancel()` alone keeps the state, stranding a visible spinner).

### Breaking (pre-adoption)
- `NetworkError.unacceptableStatus(code:data:)` gained a third associated value: `headers: [String: String]`. Pattern matches need one more `_`. Shipped in a minor **deliberately**: PalNetworking has zero adopters today, so a major bump would version-tax an unused surface — recorded in the deviations log. The `api-stability` gate is expected red on this branch and re-baselines at the release tag.
- `RequestOptions.init` was extended in place (new defaulted parameters) rather than duplicated — call sites are source-compatible; only the exact old signature is gone.

## [1.4.1] — 2026-07-07

**Affects:** documentation only

### Documentation
- Editorial pass on the release notes and deviations log. No API or behavior change.

## [1.4.0] — 2026-07-07

**Affects:** PalDesignSystem

An adoption-feedback batch.

### Added
- `ThemeColors.surfaceElevated` — the tone for floating chrome (sheets, alerts, toasts) one level above `surface`; **defaults to `surface`** so existing themes render identically. The alert and toast cards now draw from it.
- `Color(hex:)` — compile-checked `Color(hex: 0xF3F1EC)` and failable `Color(hex: "#RRGGBB")` / `"#RRGGBBAA"` for design-token layers.
- `FlowLayout` — wrapping chip/tag rows (PalDesignSystem).

### Documentation
- `PresentableError(from:)` surfaced for ACTION paths (it always existed — the guide now shows it).
- New patterns: **editor screens** (Loader fetch + synchronous draft + ordered snapshot saves) · **optional content** (model absence as a domain case, not `Loader<Value?>`) · **reload-on-return** · a **fully-local app recipe**.
- `EmptyStateView`'s full signature; the `.textStyle`-requires-`import PalDesignSystem` note; editable-route-payload "seed" pattern; `@ModelActor` granularity guidance.

### Evolution note
- The pre-1.4 `ThemeColors.init` is kept verbatim beside the new one — inserting a defaulted parameter is source-compatible but removes the old signature (the `api-stability` gate's first real catch).

## [1.3.1] — 2026-07-03

**Affects:** PalNotifications

### Fixed
- `PalNotifications` now builds on Xcode 16 / Swift 6.1 as well as Xcode 26 (`@preconcurrency import UserNotifications` — the framework isn't concurrency-audited on older SDKs). No API change.

## [1.3.0] — 2026-07-03

**Affects:** PalAuth, PalNetworking

### Added
- `ReachabilityMonitor` + `NetworkStatus` (PalNetworking) — network condition for UX affordances (offline banners); observable `status` + broadcast `statusUpdates`; deliberately **not** a request preflight gate.
- `BiometricAuthenticator` (PalAuth) — Face ID / Touch ID / Optic ID behind one typed call; cancellation and the fallback button are **outcomes**, never errors; fresh `LAContext` per evaluation.

## [1.2.0] — 2026-07-03

**Affects:** PalWeb

### Added
- **PalWeb** — the 12th product: `WebScreen` (a `WKWebView` driving `WebPageModel`'s `ViewState`, live title/progress/history), the app-supplied navigation policy (`allow` / `cancel` / `openExternally`), and `ExternalLinkOpener` for non-View contexts. OAuth guidance: `ASWebAuthenticationSession` app-side, never an embedded web view.

## [1.1.0] — 2026-07-03

**Affects:** PalDesignSystem, PalPresentation

### Added
- Skeleton loading: `.skeleton(when:)` / `.shimmering(active:)`.
- Scroll observation: `.scrollObservationTarget()` + `.onScrollOffsetChange` / `.onReachedBottom(threshold:)`.
- `PagedLoader<Item, Cursor>` + `Page` — pagination machinery; the documented trigger is the trailing footer row **outside the `ForEach`**, firing on appearance.
- `AppToast` + `.appToast($toast)` — the non-blocking confirmation half of the ACTION channel.

## [1.0.0] — 2026-07-02

**Affects:** all products

The public API contract begins: all 11 products of the 1.0 line (Core, Persistence, Networking, Auth, Presentation, Navigation, DesignSystem, Analytics, FeatureFlags, DebugKit, Notifications) on Swift 6 strict concurrency, iOS 17+, zero external dependencies. From here: additive → minor, fix → patch, breaking → major with deprecation-first — enforced in CI.

## Pre-1.0

The `v0.1.0 … v0.13.0` build-out is chronicled in [CONTRIBUTING](CONTRIBUTING.md)'s phase log and deviations log.
