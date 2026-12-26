#!/bin/bash
# Builds an unsigned build/Denote.ipa for a real device. It installs only after it is
# signed, for example with your own Apple Account by a sideloading tool.
set -euo pipefail
cd "$(dirname "$0")/.."

rm -rf build/Denote.xcarchive build/ipa build/Denote.ipa
xcodebuild archive -quiet -project Denote.xcodeproj -scheme Denote \
  -destination 'generic/platform=iOS' -archivePath build/Denote.xcarchive \
  CODE_SIGNING_ALLOWED=NO "$@"

mkdir -p build/ipa/Payload
cp -R build/Denote.xcarchive/Products/Applications/Denote.app build/ipa/Payload/
(cd build/ipa && zip -qry ../Denote.ipa Payload)
rm -rf build/ipa
echo "build/Denote.ipa"
