//! C interface for the Denote iOS app over the JSON bridge it shares with
//! Denote for Android. Swift sends a method name and a JSON object and gets a
//! JSON envelope back: `{"ok": value}` or `{"error": {"kind", "message"}}`.

mod relocate;

use std::{
    ffi::{CStr, CString, c_char},
    path::PathBuf,
};

use serde::Deserialize;
use serde_json::json;

pub use relocate::relocate_vaults;

/// The part of the `init` arguments that says where the app's files are.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Folders {
    data_dir: PathBuf,
    vaults_dir: PathBuf,
}

fn failure(kind: &str, message: &str) -> String {
    json!({ "error": { "kind": kind, "message": message } }).to_string()
}

/// Runs one bridge method and returns its JSON envelope.
pub fn call(method: &str, args: &str) -> String {
    // Arguments that do not parse are reported by the shared bridge.
    if method == "init"
        && let Ok(folders) = serde_json::from_str::<Folders>(args)
        && let Err(error) = relocate_vaults(&folders.data_dir, &folders.vaults_dir)
    {
        eprintln!("denote-ios-bridge: unable to relocate the vaults: {error}");
        return failure("database", &format!("Unable to locate the vaults: {error}"));
    }
    denote_bridge::dispatch(method, args)
}

/// Calls the bridge. The result is never null; release it with [`denote_free`].
///
/// # Safety
/// `method` and `args` must be null or valid NUL-terminated strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn denote_call(method: *const c_char, args: *const c_char) -> *mut c_char {
    let text = |pointer: *const c_char| {
        if pointer.is_null() {
            return None;
        }
        // SAFETY: The caller passes valid NUL-terminated strings.
        unsafe { CStr::from_ptr(pointer) }.to_str().ok()
    };
    let envelope = match (text(method), text(args)) {
        (Some(method), Some(args)) => call(method, args),
        _ => failure("invalid-data", "The bridge call is not valid UTF-8 text"),
    };
    // JSON escapes control characters, so an envelope holds no NUL byte.
    CString::new(envelope).unwrap_or_default().into_raw()
}

/// Releases a string returned by [`denote_call`].
///
/// # Safety
/// `text` must be null or a pointer from [`denote_call`] that was not released yet.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn denote_free(text: *mut c_char) {
    if !text.is_null() {
        // SAFETY: The pointer came from `CString::into_raw` in `denote_call`.
        drop(unsafe { CString::from_raw(text) });
    }
}
