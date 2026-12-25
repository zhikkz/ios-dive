#!/bin/bash
# Which network a Skydive call takes, and the relay to a proxy. Everything stays
# on this computer.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-ways.XXXXXXXX")
trap 'rm -r "$work"' EXIT
swiftc -swift-version 5 -parse-as-library iOS/App/{CallWay,CallRelay}.swift Tests/Flight/Ways.swift -o "$work/ways"
"$work/ways"
python3 -I Tests/Flight/Ways.py "$work/ways"
