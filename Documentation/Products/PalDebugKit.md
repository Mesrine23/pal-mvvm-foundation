# PalDebugKit

> A shake-to-debug suite — network logs, environment switching, and response mocking — in an overlay above any app state. Dependencies: PalCore, PalNetworking, PalPersistence (not PalDesignSystem; the debug UI is self-contained). Its UIKit is contained and gated `#if canImport(UIKit)`: shake detection and the above-everything overlay aren't expressible in pure SwiftUI, and the Logs body viewer and the mock body editor are UIKit text views, so a long body stays responsive and a typed one keeps its straight quotes.

`import PalDebugKit`

## What it gives you

- **Logs** — a live, searchable network inspector: method, URL, status, real timing, request and response headers with sensitive ones redacted, and whole bodies, including those of failed calls and file uploads. A `DebugInspectorInterceptor` (outermost) feeds an observable, capped ring-buffer store (session-only, never persisted), and an optional capture (innermost) shows each call's request headers as sent.
- **API switcher** — change the active environment at runtime; the next request resolves the new base URL with no client rebuild. App-defined `APIEnvironment`s, plus user-added custom entries.
- **Mocks** — stub any captured call: tap it (body auto-seeded from the response), edit status/body, toggle it. A mock's own switch works only while the tab's **Enable mocking** switch is on, and turning that off switches every mock off; they stay off when it's turned back on. Each call (method, path and query) is its own mock. A `MockInterceptor` short-circuits the chain; mocked exchanges still appear in Logs.

## Wiring (composition root)

Everything is gated behind **your app's** `DEBUGKIT` compilation flag so release builds carry no wiring.

```swift
#if DEBUGKIT
PalDebugTools.shared.enable(environments: [
    APIEnvironment(name: "Production", baseURL: prodURL),
    APIEnvironment(name: "Staging", baseURL: stagingURL),
])
let interceptors: [any Interceptor] = [
    PalDebugTools.shared.inspectorInterceptor,   // outermost
    PalDebugTools.shared.mockInterceptor,
    LoggingInterceptor(), RetryInterceptor(), AuthInterceptor(tokenProvider: tokenProvider),
    PalDebugTools.shared.outgoingRequestInterceptor,   // innermost
]
let client = HTTPClient(
    baseURLProvider: { EnvironmentResolver.baseURL(for: .default, default: prodURL) },
    interceptors: interceptors
)
#else
let client = HTTPClient(
    baseURL: prodURL,
    interceptors: [LoggingInterceptor(), RetryInterceptor(), AuthInterceptor(tokenProvider: tokenProvider)]
)
#endif
```

Order is **inspector → mock → Logging → Retry → Auth → capture → transport**, so mocked calls are logged for free, the inspector times each exchange from its start, and the capture sees each call's request headers as sent, with the token and whatever your own interceptors add. The inspector records the exchange when it finishes, so a call still in flight isn't in Logs yet. A call that `RetryInterceptor` retried is one row, timed across every attempt, with the last attempt's headers: the attempts are in the system log, one `.debug` line per retry. A call `AuthInterceptor` retried after a refresh is one row too, next to the refresh's own row.

The capture is optional: without it, Logs show a call's request headers as it entered the chain, before the interceptors inside the inspector add theirs, and the detail says which you're seeing. It finds its call through a tag the inspector puts in the request's options, which never reach the server, so without the inspector around it, it does nothing, and a call whose `options` one of your interceptors replaces keeps its headers as it entered. A mocked call is never sent: its detail says so, with its headers as it entered.

`tokenProvider` comes from PalNetworking's [auth wiring](PalNetworking.md#auth-refresh-single-flight). Build the client your refresher uses on the same `baseURLProvider`, with the inspector, mock and capture interceptors but no `AuthInterceptor`, so an environment switch moves login and refresh too, and Logs show them.

## Presenting + reacting to switches

```swift
// On your root view — shake opens the overlay menu:
rootView
    #if DEBUGKIT
    .onShake { PalDebugTools.shared.present() }
    .task {
        for await change in PalDebugTools.shared.environmentChanges {
            // your reset: cancel in-flight work, then end the session as your logout does
            // (await tokenProvider.logOut(), clear caches, reset navigation)
        }
    }
    #endif
```

The shake is only one trigger: `present()` opens the menu from anything, so give testers a control of your own as well, behind the same flag:

```swift
#if DEBUGKIT
Button { PalDebugTools.shared.present() } label: { Image(systemName: "ladybug") }
#endif
```

In the simulator, Xcode 27's Device Hub sends a shake from **Controls → Shake**, and a terminal sends one with `xcrun simctl spawn booted notifyutil -p com.apple.UIKit.SimulatorShake`.

The base URL resolves per request through `EnvironmentResolver` (synchronous, off the main actor); selecting a new environment persists it and broadcasts `environmentChanges`. **In-flight cancellation is app-owned** — your reset on the event tears down the work; the client stays immutable.

## Custom tabs

`present`'s `@ViewBuilder` slot appends your own tabs after Logs, API and Mocks (no type-erased registry, no `AnyView`). Wrap each in a `DebugTab`, which gives it the built-in tabs' title, Done button and tab-bar item:

```swift
#if DEBUGKIT
@MainActor func presentDebugMenu(session: SessionDebugModel) {
    PalDebugTools.shared.present {
        DebugTab("Session", systemImage: "key") {
            SessionDebugView(model: session)
        }
    }
}
#endif
```

- **Pass what a tab needs through its initializer.** The menu runs in a window of its own, so environment values your root view sets don't reach its tabs.
- **Call one function from every trigger.** Tabs go with each `present` call, and `enable(…)` takes none, so the shake and your debug button both call `presentDebugMenu(session:)`; a trigger that calls `present()` opens the menu without your tabs.
- A tab without `DebugTab` gets no title, Done button or tab-bar item. `PalDebugTools.shared.dismiss()` closes the menu from anywhere.

## Gating (default-OFF, triple fenced)

1. **Runtime switch** — nothing in DebugKit acts until `enable(…)` runs in the launch: the inspector records nothing, mocks answer nothing, `EnvironmentResolver` returns your default URL, saved mocks and environments stay unread, and `present()` is inert. Call it before the client's first request. A build that wires DebugKit but never calls `enable(…)` gets none of it, even on a device where a debug build saved mocks or an environment.
2. **App compilation flag `DEBUGKIT`** — wrap the wiring in `#if DEBUGKIT`, defined only in the app configurations that should carry tools (e.g. Debug + a Beta config). App Store config never defines it.
3. **Data fence** — you pass a per-configuration environment list, so release has nothing to switch to.

Full opt-out is absolute: an app that never links PalDebugKit has zero footprint.

## Notes

- **Logs are session-only** (in-memory ring buffer). **Custom environments, the selected environment and the "Enable mocking" switch persist** via typed `DefaultsKey`, and **mocks persist in a file of their own**, `PalDebugKit/mocks.json` in Application Support, apart from your app's `UserDefaults`, so a mock can hold a whole pasted body without weighing on your app's settings. Mocks that an earlier version saved in `UserDefaults` move to the file on first use; an earlier version doesn't read the file.
- **Each call is its own mock:** method, path and query. Query items match in any order, each exactly as sent, percent-encoding included, so a query value that changes by itself (today's date) makes a new row, which the earlier row's mock doesn't answer. Scheme, host and port play no part, so a mock follows an environment switch to another host. A mock saved by an earlier version answers every call of its path that has no mock of its own, and its editor says so; saving it from a call makes it answer only that call.
- `environmentChanges` hands out an **independent subscription per access** — observe from several tasks or resubscribe freely.
- **Bodies are shown as sent and received**, with nothing masked: a login's password and its tokens are readable. JSON is re-indented from the original text, so keys keep their order and numbers their spelling; other text shows as is, images as images, and anything else as its type and size. A long body opens whole in a full-screen viewer with search, which breaks lines longer than 10,000 characters.
- Logs keep the last 500 calls and up to 50 MB of bodies. Past 50 MB, the oldest calls keep their rows but lose their bodies, marked in the list. A call whose own bodies pass 50 MB keeps their first 50 MB, the response's first. A mock seeds from its call's response body as received, up to the first 20 KB (paste the rest if you need it); a dropped body, an image or any other binary body seeds an empty stub.
- Shake rides the UIKit responder chain: while a text field or text view is being edited, the shake goes to it (iOS's shake to undo) instead of the menu, and once editing ends, the detector takes the shake back.
- The debug menu UI is developer-facing and intentionally **not localized** (unlike PalDesignSystem/PalPresentation).
- **Fully-local apps: skip this product** — it is deliberately network-centric (the Logs/API/Mocks triad is its value). A small app-side `#if DEBUG` settings section covers local debug needs (seeding, state resets).
- **Not in v1** (additive later): Flags viewer/overrides, Saved Logs export, language override, version spoofing.

See also: [Architecture](../ARCHITECTURE.md) · [PalNetworking](PalNetworking.md) · [Getting Started](../GettingStarted.md)
