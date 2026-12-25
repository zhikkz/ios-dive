#!/bin/bash
# The real comparison of two screens, on chats drawn here. No phone or network.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-patch.XXXXXXXX")
trap 'rm -r "$work"' EXIT
swiftc -swift-version 5 -parse-as-library iOS/App/{ScreenPatch,LoopWatch}.swift Tests/Flight/Patch.swift -o "$work/check"
"$work/check"
