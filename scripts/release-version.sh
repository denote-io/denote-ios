#!/bin/bash
# Prints the version to release: MARKETING_VERSION in Config/Shared.xcconfig, or nothing
# when it already has a tag. Writes version= to $GITHUB_OUTPUT when set, else to stdout.
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(sed -nE 's/^MARKETING_VERSION = ([0-9]+\.[0-9]+\.[0-9]+)$/\1/p' Config/Shared.xcconfig)
if [[ -z $version ]]; then
  echo "error: no MARKETING_VERSION like 1.2.3 in Config/Shared.xcconfig" >&2
  exit 1
fi
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
  echo "v$version is already released. Raise MARKETING_VERSION to release again." >&2
  version=
fi
echo "version=$version" >>"${GITHUB_OUTPUT:-/dev/stdout}"
