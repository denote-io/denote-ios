use std::{
    ffi::{CStr, CString},
    fs,
    path::Path,
};

use denote_bridge::host::Host;
use denote_ios_bridge::{denote_call, denote_free, relocate_vaults};
use serde_json::{Value, json};

fn call(method: &str, args: Value) -> Value {
    let method = CString::new(method).unwrap();
    let args = CString::new(args.to_string()).unwrap();
    // SAFETY: Both arguments are valid strings and the result is released once.
    unsafe {
        let result = denote_call(method.as_ptr(), args.as_ptr());
        let envelope = serde_json::from_str(CStr::from_ptr(result).to_str().unwrap()).unwrap();
        denote_free(result);
        envelope
    }
}

fn open(container: &Path) -> Host {
    Host::open(
        &container.join("data"),
        &container.join("vaults"),
        [7; 32],
        "0.0.0-test",
    )
    .unwrap()
}

#[test]
fn the_c_interface_carries_results_and_errors() {
    assert_eq!(call("vaults.list", json!({}))["error"]["kind"], "state");
    let container = tempfile::tempdir().unwrap();
    let init = json!({
        "dataDir": container.path().join("data"),
        "vaultsDir": container.path().join("vaults"),
        "secretKey": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        "appVersion": "0.0.0-test",
    });
    assert_eq!(call("init", init), json!({ "ok": null }));
    let vault = call("vaults.create", json!({ "name": "Notes" }));
    let path = vault["ok"]["path"].as_str().unwrap();
    let note = call(
        "files.create",
        json!({ "vault": path, "path": "è.md", "content": "a\u{0}b ☕" }),
    );
    assert_eq!(note["ok"]["content"], "a\u{0}b ☕");
    // SAFETY: Null is allowed.
    unsafe { denote_free(std::ptr::null_mut()) };
}

#[test]
fn vaults_follow_the_container_when_ios_moves_it() {
    let device = tempfile::tempdir().unwrap();
    let before = device.path().join("before");
    let after = device.path().join("after");
    let scope = {
        let host = open(&before);
        let vault = host.vaults.create("Notes").unwrap();
        host.vaults
            .create_note(&vault.path, "a.md", "kept")
            .unwrap();
        vault.scope_id
    };

    fs::rename(&before, &after).unwrap();
    relocate_vaults(&after.join("data"), &after.join("vaults")).unwrap();

    let host = open(&after);
    let vaults = host.vaults.list().unwrap();
    assert_eq!(vaults.len(), 1);
    assert_eq!(vaults[0].scope_id, scope, "sync finds vaults by this id");
    let note = host.vaults.read(&vaults[0].path, "a.md").unwrap();
    assert_eq!(note.content, "kept");
}

#[test]
fn vaults_that_did_not_move_keep_their_path() {
    let device = tempfile::tempdir().unwrap();
    relocate_vaults(&device.path().join("data"), &device.path().join("vaults")).unwrap();
    let path = open(device.path()).vaults.create("Notes").unwrap().path;
    relocate_vaults(&device.path().join("data"), &device.path().join("vaults")).unwrap();
    assert_eq!(open(device.path()).vaults.list().unwrap()[0].path, path);
}
