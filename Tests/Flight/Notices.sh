#!/bin/bash
# Answers, warnings and the repair of a lost connection, without a phone.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-notices.XXXXXXXX")
cp iOS/App/KeyboardLayouts.json "$work/"
trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 -parse-as-library iOS/App/{Words,Brain,SessionNotices}.swift Tests/Flight/Notices.swift -o "$work/notices"
"$work/notices"
{
 sed '$d' Tests/Flight/Recovery.swift
 sed -n '/^    private func ready(_ id:UUID)/,/^    private func tick(_ id:UUID)/p' iOS/App/FlightLive.swift | sed '$d'
 echo '}'
} > "$work/Recovery.swift"
swiftc -swift-version 5 -parse-as-library iOS/App/{Words,LaunchName,Channel,ControlRecovery,TypingLayout,FlightPolicy,FlightOpening,Brain,SessionNotices,ScreenPose}.swift "$work/Recovery.swift" -o "$work/recovery"
"$work/recovery"
