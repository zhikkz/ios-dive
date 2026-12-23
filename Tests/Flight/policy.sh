#!/bin/bash
# Changed for iOS Dive. See NOTICE.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-policy.XXXXXX")
trap 'rm -r "$work"' EXIT
cp iOS/App/KeyboardLayouts.json "$work/"
swiftc -parse-as-library iOS/App/{Words,SpeechCue,LaunchName,Channel,PilotAction,TypingLayout,FlightPolicy}.swift Tests/Flight/Policy.swift -o "$work/check"
"$work/check"
swiftc -parse-as-library iOS/App/{Words,SpeechCue,LaunchName,Channel,TypingLayout,FlightPolicy,PhoneMove,RouterSetup,RouterRequest,RouterModels}.swift Tests/Flight/Moves.swift -o "$work/moves"
"$work/moves"
swiftc -parse-as-library iOS/App/{Words,SpeechCue,LaunchName,Channel}.swift Tests/Flight/Cues.swift -o "$work/cues"
"$work/cues"
swiftc -swift-version 5 -parse-as-library iOS/App/LoopWatch.swift Tests/Flight/Loops.swift -o "$work/loops"
"$work/loops"
# Build 23 crashed on every notification tap. The async form of this callback
# finishes off the main thread, and iOS ends an app that does that.
if grep -A2 'didReceive response' iOS/App/SessionNotices.swift | grep -q async; then
    echo 'Answer notification taps with a completion handler on the main thread' >&2; exit 1
fi
