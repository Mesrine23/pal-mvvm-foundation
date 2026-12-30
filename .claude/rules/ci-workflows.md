---
paths:
  - ".github/workflows/*.yml"
  - ".github/workflows/*.yaml"
---

# Editing CI

`ci.yml` runs on every push to `main` or `develop` and on every pull request. `develop` is in that list deliberately: work merges there between releases, and without it a release candidate can reach the tag having never been built by CI.

A PR whose head is this repository's own `develop` or `main` (a release, or the merge back) skips its `pull_request` jobs: the push run already tests that commit and shows on the PR. Two consequences:

- **The push run must be green before a release PR merges.** The skipped jobs show as skipped, which GitHub doesn't count as a failure, so they prove nothing.
- **Bring `main` back into `develop` before a release PR.** The push run tests `develop` as it is, not merged with a hotfix it lacks.

A newer push cancels the older run of the same branch or PR, except on `main`, where every commit keeps its run. **A cancelled job is not a pass:** GitHub also cancels one that never gets a machine ("The job was not acquired by Runner"). Restart it with `gh run rerun <run-id> --failed`.

## Never drop the `macos-15` edge

`build-and-test` (`macos-15`, Xcode 16 / Swift 6.1) is the **consumer floor**, and it is the job that catches what local development cannot: newer SDKs concurrency-annotate system frameworks, so a wrapper that compiles on the latest Xcode can fail there. It builds the package twice, for the host Mac and for the iOS simulator, because the host build compiles out `#if canImport(UIKit)` code: never drop the iOS build, or the UIKit-only wrappers stop being compiled on the floor. `build-and-test-latest` (`macos-26`) is the forward-looking edge. Both, always. Removing the floor edge silently ships breakage to every adopter on that toolchain.

## `api-stability` semantics are deliberate

The job diffs the public API against the newest `v*` tag **twice**: for the macOS host, and against the iOS simulator SDK. The host build compiles out `#if canImport(UIKit)` code, so only the iOS run sees UIKit-only API — keep both runs.

The job runs on `macos-26`, the image that gets new Xcodes first. The iOS run needs an API digester that can read its own dump of an iOS build: Xcode 16.4 and 26.6 fail with "Unable to parse empty data", so in CI that run warns and skips until the image's default Xcode can (27.2 can, locally). Until then `/verify` and `/release` are the iOS check. Never move the job to an older image, and never turn that skip into a failure.

Each run **hard-fails only on a detected break**, recognized by the tool's `API breakage` marker. Never match a looser pattern such as `breaking change`: the tool prints "No breaking changes detected in …" for every clean product, so a run that fails for another reason would be reported as a break. When the baseline tag no longer builds on the CI toolchain, the run warns and skips rather than failing — every tag ≤ `v1.3.0` carries a portability bug that makes an API diff against them uncompilable. Do not "simplify" that branch into a plain failure.

A deliberate break is the one expected red: ship it with the new tag and the gate re-baselines on the next run.

## Docs deploy has invisible repo state

`docs.yml` runs on `v*` tags and deploys to GitHub Pages. The `github-pages` environment's deployment policy must allow **tags matching `v*`** in addition to `main` — GitHub allows only `main` by default, and the `deploy` job fails silently without it:

```bash
gh api repos/:owner/:repo/environments/github-pages/deployment-branch-policies -f name='v*' -f type=tag
```

That state lives in repo settings, not in this repository, so it survives no clone and no revert. It is recorded here and in the CONTRIBUTING deviations log because nothing in the tree reveals it.

The `PRODUCTS` list appears **twice** in `docs.yml` — the docbuild loop and the landing-index generator. Adding a product means editing both.

The landing-index step also emits `site/llms.txt`, the entry point agents fetch from the docs site. It reuses that step's `PRODUCTS` variable deliberately — keep the two generators in one step so the product list stays single-sourced.

DocC is built plugin-free (`xcodebuild docbuild`) on purpose: `swift-docc-plugin` would put an external package in `Package.swift`. Never switch to the plugin.
