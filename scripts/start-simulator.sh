#!/bin/bash
# Waits until a simulator is available, boots it and prints its xcodebuild destination.
# On GitHub Actions it also sets DESTINATION for the next steps.
#
#   scripts/start-simulator.sh "iPhone 17" "iOS 26.5"
set -euo pipefail
name=$1 os=$2

device_id() {
  xcrun simctl list devices available --json | DEVICE="$name" RUNTIME="$os" python3 -c '
import json, os, sys
runtime = "SimRuntime." + os.environ["RUNTIME"].replace(" ", "-").replace(".", "-")
for key, devices in json.load(sys.stdin)["devices"].items():
    if key.endswith(runtime):
        print(next((d["udid"] for d in devices if d["name"] == os.environ["DEVICE"]), ""))
        break
'
}

deadline=$((SECONDS + 300))
until id=$(device_id) && [[ -n $id ]]; do
  if ((SECONDS > deadline)); then
    echo "error: no $name with $os after 5 minutes. Available:" >&2
    xcrun simctl list runtimes >&2
    xcrun simctl list devices available >&2
    exit 1
  fi
  sleep 5
done

xcrun simctl bootstatus "$id" -b >&2
destination="platform=iOS Simulator,id=$id"
echo "$destination"
if [[ -n ${GITHUB_ENV:-} ]]; then echo "DESTINATION=$destination" >>"$GITHUB_ENV"; fi
