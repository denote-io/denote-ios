//! The computer's side of `scripts/pairing-test.sh`: shares a vault with
//! synthetic notes, prints a pairing code, and syncs until it is stopped.
//!
//! `desktop_peer <dir>`

use std::{env, error::Error, io::Write, path::PathBuf, thread, time::Duration};

use denote_bridge::host::Host;
use serde_json::{from_value, json};

fn main() -> Result<(), Box<dyn Error>> {
    let directory = PathBuf::from(env::args().nth(1).ok_or("usage: desktop_peer <dir>")?);
    let host = Host::open(
        &directory.join("data"),
        &directory.join("vaults"),
        [9; 32],
        "0.0.0-test",
    )?;
    let vault = host.vaults.create("Notes")?;
    host.vaults
        .create_note(&vault.path, "inbox.md", "from the desktop\n")?;
    host.sync_configure(from_value(json!({
        "mode": "create",
        "deviceName": "Studio Mac",
        "passphrase": "",
        "rememberPassphrase": true,
        "backend": { "kind": "this-device" },
    }))?)?;
    host.sync_map_vault(from_value(
        json!({ "action": "enroll", "scopeId": vault.scope_id }),
    )?)?;
    host.sync_run()?;
    host.start_scheduler()?;
    println!("{}", host.sync_start_pairing()?.code);
    std::io::stdout().flush()?;
    loop {
        thread::sleep(Duration::from_secs(1));
        host.sync_run()?;
    }
}
