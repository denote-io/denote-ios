# Architecture

Denote for iOS is a native Swift app. Everything that must behave the same as on the
desktop (sync, encryption, the database, safe file writes) is the desktop's own Rust
code, linked into the app as a static library.

## Layers

| Layer | Where | Job |
| --- | --- | --- |
| Views | `App/Features/**/*View.swift` | SwiftUI, with Denote's graphite and moss colors |
| Models | `App/Features/**/*Model.swift` | `@Observable` screen state. They take a `BridgeProvider`, so tests use a fake core |
| Core services | `App/Core/` | Opens the core, keeps the device key, decides when to sync |
| Bridge (Swift) | `App/Bridge/` | `DenoteBridge` protocol; `JSONBridge` speaks the JSON protocol |
| Bridge (Rust) | `bridge/` | C interface, and vault paths that follow the app's folder |
| Shared bridge | [`denote-bridge`](https://github.com/denote-io/denote-android/tree/main/bridge) | Method dispatch, vault files, sealed secrets. Shared with Android |
| Core | [`denote-core`](https://github.com/denote-io/denote/tree/main/src-tauri/core) | Sync engine and backends, crypto, SQLite database |

The app code runs on the main actor by default. Parsing notes and calls into the core
run elsewhere.

## The bridge protocol

Everything goes through one C function, declared in `bridge/include/denote_bridge.h`:

```c
char *denote_call(const char *method, const char *args);
```

`args` is a JSON object. The reply is `{"ok": value}` or
`{"error": {"kind": "...", "message": "..."}}`. `kind` is stable (`conflict`,
`not-found`, `io`, ...); `message` is written for the user. Calls block, so
`JSONBridge` makes them on a dispatch queue and never on Swift's cooperative threads.

There are no callbacks from Rust into Swift. The core raises two counters (`status`,
`applied`) and visible screens poll `events`.

## Storage on the device

Everything is in the app's `Application Support/Denote` folder:

| Path | Content |
| --- | --- |
| `vaults/<name>/` | Vault files, plain Markdown, same layout as on the desktop |
| `data/` | The core's SQLite database and sync staging |
| `data/sync-secrets.bin` | Sync key and storage credentials, sealed |

The folder is excluded from iCloud and computer backups: notes should leave the device
only through sync. Without sync, deleting the app deletes its vaults.

iOS gives an app a new container folder when it is updated or restored, but the core
remembers vaults by absolute path. `bridge/src/relocate.rs` points moved vaults at their
new folder before the core opens.

## Secrets

The core seals sync secrets in a file with XChaCha20-Poly1305. The 32-byte sealing key is
created on first launch and kept in the Keychain
(`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), so it never moves to another device
and background sync can read it once the device was unlocked after a restart.

## Notes

`MarkdownSource` finds structure in the raw text. The editor (`MarkdownTextView`, a
`UITextView`) uses it to style Markdown while you type. For the preview it hides front
matter and turns `[[wiki links]]` into links; Apple's
[swift-markdown](https://github.com/swiftlang/swift-markdown) then parses the note and
`MarkdownView` draws it.

`NoteLinks` decides where a tap goes. Wiki links and relative links open notes in the
vault. Links with a scheme (`https:`, `mailto:` and so on) ask first, unless you chose
**Don't ask again**.

## Editing and conflicts

Every read returns a revision (a hash of the content). A write sends the revision it
started from, and the core refuses it with `conflict` when the file changed in between,
usually because sync applied a newer version. The editor then asks whether to keep this
device's text or load the synced one. If the note is closed before you can answer, the
text is saved beside it as `<name> (unsaved <time>).md`. A note without unsaved edits
simply reloads.
