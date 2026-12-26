# Sync

The app uses Denote's whole-app sync, the same engine as the desktop app. Read the
desktop's [sync documentation](https://github.com/denote-io/denote/blob/main/docs/sync.md)
for the format, the threat model and the conflict rules. This page covers what is
specific to iOS.

## Set it up with a QR code

1. On your computer, enable the **Whole-app sync** plugin, open the **Sync** panel, and
   create sync storage. **This computer (no external storage)** needs no account, server
   or passphrase.
2. Connect the iPhone or iPad to the same network as the computer.
3. Under **Add a phone** on the computer, choose **Show QR code**.
4. In the app, open **Sync**, tap **Scan QR code**, and point the camera at the screen.
   You can also type or paste the code.
5. iOS asks whether Denote may find devices on your local network. Allow it. If pairing
   failed while iOS was asking, pair again.
6. The vaults your computer shares appear under **Vaults**. Tap **Download to this
   device** for the ones you want.

A code adds one device and expires after 5 minutes. It carries the fingerprint of the
computer's certificate, so the app talks only to the computer that showed it. The computer
can end the device's access with **Remove** in its device list.

With computer or folder storage the device syncs through the computer, over the local
network or an overlay network such as Tailscale, while Denote is open there.

## Set it up by hand

Tap **Set up WebDAV or S3 storage instead** to join a store with its address and
passphrase, or to start a new one that your computer can join. Storage must use HTTPS.

## When it syncs

- About a second after a local change, also when you leave the app right away.
- When you open the app, and on the core's own timer while it is open.
- When the connection returns while the app is running.
- In the background, when iOS allows it. iOS picks the moment from how you use the app;
  it never happens with Background App Refresh turned off or after you swipe the app away.
- When you tap **Sync now**.

## When the computer's address changes

The desktop and Android apps find a paired computer again by asking the whole network with
a broadcast. iOS lets an app send broadcasts only with an entitlement that Apple grants on
request, which this app does not have. If the computer gets a new address, sync fails
until it has the old one again or you disconnect and pair again. A fixed address for the
computer in your router, or a Tailscale address, avoids this.

## Conflicts

If the same note changed on two devices, nothing is lost: the engine keeps one version in
place and writes the other beside it as a `<name>.sync-conflict-...` copy. Conflicts that
need a decision are listed on the Sync screen.
