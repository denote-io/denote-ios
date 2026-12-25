# Denote for iOS

[Denote](https://github.com/denote-io/denote) on iPhone and iPad: read, write and
search your Markdown vaults, and keep them in step with your computer through
Denote's end-to-end encrypted sync. Native Swift and SwiftUI.

> [!WARNING]
> **Work in progress, alpha quality.** Expect bugs and missing features, and keep a copy
> of notes you care about. The app is not signed or notarized by Apple, and it is not on
> the App Store or TestFlight. You sign it yourself to install it. So far it is tested in
> the iOS Simulator only, not on a physical device.

<p>
  <img src="docs/images/browser.png" width="24%" alt="A vault with folders and notes">
  <img src="docs/images/note.png" width="24%" alt="A rendered note with a list, a table and tasks">
  <img src="docs/images/editor.png" width="24%" alt="The same note as styled Markdown in the editor">
  <img src="docs/images/sync.png" width="24%" alt="Sync with a paired computer, in dark mode">
</p>

## What it does

- **Vaults on the device.** Create a vault here, or download the ones your other
  devices sync.
- **Notes.** Browse folders, create, rename and trash notes, search a vault, and add
  lines to today's daily note. Notes open rendered, with front matter hidden. Tap Edit
  to change the Markdown, which stays styled while you type and saves by itself.
- **Links.** Tap a `[[wiki link]]` or a relative link such as `[plan](../Plan.md)` to
  open that note. Links to websites and other apps ask first.
- **Sync by scanning a QR code.** Show the code in Denote's Sync panel on your computer,
  scan it, and the device syncs with the computer over your local network. No account,
  server or passphrase. WebDAV and S3-compatible storage that you control work too.
  Everything is encrypted on the device before it is sent.
- **Offline first.** Notes live on the device. Edits made offline are sent when the
  connection returns.

## What it does not do yet

- No plugins, and no Git or Google Drive sync storage. Those stay on the desktop.
- Encrypted vaults (vault-level encryption, separate from sync encryption) are listed
  but cannot be opened.
- Images and other files that are not text sync, but there is no viewer for them.
- A paired computer is found at the address in the QR code. If its address changes, pair
  again ([why](docs/sync.md#when-the-computers-address-changes)).
- iOS decides when an app may sync in the background, so open Denote to be sure.

## Install it

Each [release](https://github.com/denote-io/denote-ios/releases) has an unsigned `.ipa` for
iOS and iPadOS 26 or newer. Opening it on an iPhone does nothing useful: iOS runs only
signed apps. Two ways to sign it with your own free Apple Account:

- **With a sideloading tool** on a computer, such as [AltStore](https://altstore.io) or
  [Sideloadly](https://sideloadly.io). Give it the `.ipa` and your device. These tools are
  not part of Denote, and installing Denote with them is not tested yet.
- **With Xcode** on a Mac: [build it yourself](#build-it).

iOS then asks you to turn on Developer Mode and to trust your account, both in Settings.
Apps signed with a free account stop opening after 7 days, until you sign them again.
Install the new copy over the old one: deleting the app deletes its vaults.

## Build it

You need a Mac with Xcode 26 or newer, [Rust](https://rustup.rs), and an iPhone or iPad
with iOS 26 or newer, or a simulator.

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
```

```bash
git clone https://github.com/denote-io/denote-ios.git
```

Open `Denote.xcodeproj`, choose a simulator, and press Run. Xcode builds the Rust part
for you.

For your own iPhone or iPad, a free Apple Account is enough. Create
`Config/Local.xcconfig`, which Git ignores, with your team and an app ID of your own:

```text
DEVELOPMENT_TEAM = ABCDE12345
DENOTE_BUNDLE_ID = com.example.denote
```

Then choose the device in Xcode and press Run. Run it again to renew it after 7 days.

## How it is built

```text
SwiftUI views -> observable models -> DenoteBridge (Swift)
                                          |  one C call, JSON in and out
                                      bridge/ (Rust)
                                          |
                                      denote-bridge (shared with Android)
                                          |
                                      denote-core (shared with the desktop app)
```

The interface and the app logic are Swift. The sync engine, encryption, database and
vault file code are the same Rust code the desktop and
[Android](https://github.com/denote-io/denote-android) apps run, so all of them agree on
the sync format. See [docs/architecture.md](docs/architecture.md),
[docs/sync.md](docs/sync.md) and [docs/development.md](docs/development.md).

## License

[MIT](LICENSE)
