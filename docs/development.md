# Development

## Tools

| Tool | Version |
| --- | --- |
| Xcode | 26 or newer (CI uses 26.6) |
| Swift | 6 language mode |
| iOS | 26 or newer |
| Rust | stable, from rustup, with `aarch64-apple-ios` and `aarch64-apple-ios-sim` |

If `xcodebuild` says that it needs Xcode, point the command line at it for this shell:

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

## Layout

```text
App/        The app
bridge/     Rust static library with the C interface
Config/     Build settings and Info.plist
Tests/      Unit tests, and one test against the real core
UITests/    Journeys through the running app
scripts/    Build and test scripts
```

Folders are synchronized with the Xcode project: a file you add to `App/`, `Tests/` or
`UITests/` belongs to that target.

## Build and test

The **Build the Rust bridge** build phase runs `scripts/build-bridge.sh`, so Xcode and
`xcodebuild` need no extra step.

```bash
xcodebuild test -project Denote.xcodeproj -scheme Denote -destination 'platform=iOS Simulator,name=iPhone 17'
```

```bash
cargo test --manifest-path bridge/Cargo.toml
```

`scripts/pairing-test.sh` tests sync end to end. It starts a second device on your Mac,
pairs the app in the simulator with it, edits a synced note, leaves the app, and checks
that the edit arrives:

```bash
scripts/pairing-test.sh -destination 'platform=iOS Simulator,name=iPhone 17'
```

Debug builds started with the `-reset-data` argument delete the app's vaults first. The UI
tests use it, so do not run them on a device with notes you want to keep.

## Signing

The project has no team. Put yours in `Config/Local.xcconfig`, as the
[README](../README.md#build-it) shows. The background task identifier in `Config/Info.plist`
does not have to match your app ID.

`scripts/build-ipa.sh` builds `build/Denote.ipa` without a signature. It cannot be
installed until it is signed. CI attaches the same file to each run.

## Release

Raise `MARKETING_VERSION` in `Config/Shared.xcconfig` in a pull request. When it is merged,
the Release workflow runs CI and publishes the IPA that CI built as a pre-release, with a
checksum and a build attestation. A merge that leaves the version alone releases nothing.

## The shared Rust code

`bridge/Cargo.toml` pins `denote-bridge` to a commit of
[denote-io/denote-android](https://github.com/denote-io/denote-android), which in turn pins
`denote-core`. To take newer ones, change `rev`, run
`cargo update -p denote-bridge --manifest-path bridge/Cargo.toml`, and run all tests.
Devices should run cores that speak the same version of the sync format.

To add a bridge method, add it to the shared bridge first, then to `DenoteBridge`,
`JSONBridge` and the `FakeBridge` in `Tests/`.

## Logs

```bash
xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "dev.mbianchi.denote"'
```

The core writes its errors to standard error, which Xcode shows in its console.
