#!/bin/bash
# Prints the update checklist for a release build.
# Usage: script/release-notes.sh <version> <build-number>
set -euo pipefail
version="${1:?usage: release-notes.sh <version> <build-number>}"
build="${2:?usage: release-notes.sh <version> <build-number>}"
asset="WinMuxX-${version}-${build}.zip"
cat <<EOF
WinMuxX ${version} (${build}) — update checklist

Updates are manual; WinMuxX has no automatic updater.

1. Download ${asset} and ${asset}.sha256 into the same folder.
2. Verify:  shasum -a 256 -c ${asset}.sha256
3. Quit WinMuxX, replace /Applications/WinMuxX.app with the new build, relaunch.

Your config (~/.config/winmuxx) and state
(~/Library/Application Support/WinMux-GF) carry over untouched either way.
EOF
