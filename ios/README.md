# Capital Tracker for iOS

A native SwiftUI client for the Capital Tracker server. The app has no database of its own: it signs in to your server and uses the same HTTP API as the web app ([docs/API.md](../docs/API.md)). The specification and the stage plan are in [docs/IOS_SPEC.md](../docs/IOS_SPEC.md).

Requires iOS 26 and Xcode 26 or later. There are no third-party dependencies.

| Path | Role |
| --- | --- |
| `CapitalKit/` | Swift package without UI: API client, cookies, offline response cache, exact money arithmetic, months, dashboard, balance and entry drafts, chart series, CSV/Excel export, backup and update models |
| `CapitalTracker/` | The SwiftUI app target: `App/` (state, sign-in session, Keychain, messages), `Screens/`, `Components/` (charts, forms, Face ID lock), `Theme/`, `Resources/` (app icon). Files are picked up automatically by the Xcode project |
| `CapitalTrackerUITests/` | XCUITest scenarios (connect, add and save income, unsaved-changes guard, save a month) that run against a `--demo` server |
| `CapitalTracker.xcodeproj` | Xcode project that links the local `CapitalKit` package |

## Build

```sh
open ios/CapitalTracker.xcodeproj          # run on a simulator or a device from Xcode

cd ios/CapitalKit && swift test            # unit tests (integration tests are skipped)
```

The integration tests run against a real server when `CT_TEST_SERVER` is set. Use isolated data:

```sh
go build -o CapitalTracker ./cmd/capital-tracker
./CapitalTracker --demo --no-browser &
cd ios/CapitalKit && CT_TEST_SERVER=http://127.0.0.1:8765 swift test
```

The UI tests use the same server (`TEST_RUNNER_CT_TEST_SERVER`, default `http://127.0.0.1:8765`) and run from Xcode or with `xcodebuild test` on a simulator. Debug builds accept `-debug.tab`, `-debug.more`, `-debug.month` and `-debug.showAmounts` launch arguments to open a screen directly.

The money tests read `tests/fixtures/money-vectors.json`, which the Go finance package and the web app check too. Change all three implementations together.

## Install and update with AltStore

Install AltStore Classic with [AltServer](https://altstore.io) on a Mac. In AltStore open **Sources**, tap **+** and add

```
https://github.com/perevozchiko/capital-tracker/releases/download/ios-latest/apps.json
```

Then install Capital Tracker from that source. New builds appear under **My Apps** as updates; tap **Update**. AltStore refreshes the 7-day signature of the installed app while the phone can reach AltServer on the same network. SideStore accepts the same source, but needs a local VPN on the phone.

The [iOS workflow](../.github/workflows/ios.yml) publishes the source: after a successful run on `master` it uploads the unsigned IPA and `apps.json` to the `ios-latest` pre-release (the last three IPAs are kept). The IPA is also a workflow artifact.

The app version is `major.minor` from `internal/buildinfo/buildinfo.go` followed by the workflow run number, because AltStore and SideStore offer an update only when that three-part version grows.
