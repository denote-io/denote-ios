#!/bin/bash
# Tests sync end to end: a second device on this Mac shares a vault, the app in the
# simulator pairs with it, downloads the vault and edits a note, and the edit must arrive.
#
#   scripts/pairing-test.sh [xcodebuild arguments, such as -destination ...]
set -euo pipefail
cd "$(dirname "$0")/.."

folder=$(mktemp -d)
peer=
cleanup() {
  if [[ -n $peer ]]; then
    kill "$peer" 2>/dev/null || true
    wait "$peer" 2>/dev/null || true
  fi
  rm -rf "${folder:?}"
}
trap cleanup EXIT

wait_for() { # description, seconds, command...
  local what=$1 seconds=$2
  shift 2
  for ((i = 0; i < seconds * 2; i++)); do
    if "$@"; then return; fi
    sleep 0.5
  done
  echo "error: timed out waiting for $what" >&2
  cat "$folder/peer.log" >&2
  exit 1
}

cargo build --locked --manifest-path bridge/Cargo.toml --example desktop_peer
bridge/target/debug/examples/desktop_peer "$folder" >"$folder/code" 2>"$folder/peer.log" &
peer=$!
wait_for "the pairing code" 30 grep -q '^denote-pair:' "$folder/code"

# The simulator shares this Mac's network, so loopback works without touching the firewall.
code=$(sed -E 's/h=[^&]*/h=127.0.0.1/' "$folder/code")

TEST_RUNNER_DENOTE_PAIRING_CODE="$code" xcodebuild test \
  -project Denote.xcodeproj -scheme Denote -only-testing:DenoteUITests/PairingUITests "$@"

wait_for "the edit from the app" 30 grep -q "from the phone" "$folder/vaults/Notes/inbox.md"
echo "The edit reached the other device:"
cat "$folder/vaults/Notes/inbox.md"
