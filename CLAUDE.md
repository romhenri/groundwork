# Groundwork

Native macOS control panel for the CLIs on a dev Mac. Product spec: GitHub issue #1.

## Stack

Same stack as `../repo-commons`:

- Swift 6 + SwiftUI, macOS 14+, **SwiftPM only**: the dev machine has no Xcode. Build with `swift build`, test with `swift test`, package with `./bundle.sh`.
- No third-party dependencies.
- Package layout: a `GroundworkCore` library target (CLI runner, adapters, action pipeline, history, parsing; no SwiftUI), a `Groundwork` executable target (SwiftUI app, menu bar), and a `GroundworkCoreTests` test target using Swift Testing.
- `bundle.sh` builds a universal (arm64 + x86_64 via `lipo`) unsigned `dist/Groundwork.app` with an ad-hoc `codesign`, writes `Info.plist` inline and renders the `.icns` from an icon drawn in code (`--render-icon`). No asset catalogs: colors and icon live in Swift code.
- Tests target the `GroundworkCore` public API. New core behaviour gets its test there first.

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues for romhenri/groundwork, via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `CONTEXT.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
