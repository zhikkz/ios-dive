#!/bin/bash
# Changed for iOS Dive. See NOTICE.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-policy.XXXXXX")
trap 'rm -r "$work"' EXIT
cp iOS/App/KeyboardLayouts.json "$work/"
# None of these needs another one, so they run side by side.
check() {
    local name=$1; shift
    swiftc -parse-as-library "$@" -o "$work/$name" && "$work/$name"
}
words=(iOS/App/{Words,SpeechCue,LaunchName,Channel}.swift)
model=(iOS/App/{TypingLayout,FlightPolicy,PhoneMove,RouterSetup,RouterRequest,RouterModels,ModelList,OwnServer,RouterReply}.swift)
running=()
check policy "${words[@]}" iOS/App/{PilotAction,TypingLayout,FlightPolicy}.swift Tests/Flight/Policy.swift & running+=($!)
check moves "${words[@]}" "${model[@]}" Tests/Flight/Moves.swift & running+=($!)
check own "${words[@]}" "${model[@]}" iOS/App/SpeechTurn.swift Tests/Flight/Own.swift & running+=($!)
check models "${words[@]}" "${model[@]}" iOS/App/{SpeechTurn,ServerEars,Brain}.swift Tests/Flight/Models.swift & running+=($!)
check cues "${words[@]}" Tests/Flight/Cues.swift & running+=($!)
check loops -swift-version 5 iOS/App/LoopWatch.swift Tests/Flight/Loops.swift & running+=($!)
failed=0
for each in "${running[@]}"; do wait "$each" || failed=1; done
[[ $failed == 0 ]] || exit 1
# Build 23 crashed on every notification tap. The async form of this callback
# finishes off the main thread, and iOS ends an app that does that.
if grep -A2 'didReceive response' iOS/App/SessionNotices.swift | grep -q async; then
    echo 'Answer notification taps with a completion handler on the main thread' >&2; exit 1
fi
# iOS writes "Automation Running" over the screen while a test runner of Xcode
# drives the phone, and shows a sign while its screen is mirrored. We do neither.
if grep -rlE 'testmanagerd|xctrunner|import XCTest' iOS/App iOS/Native iOS/Vendor --include='*.swift' --include='*.rs' --include='*.m' --include='*.h' | grep .; then
    echo 'Control the phone without the test runner of Xcode' >&2; exit 1
fi
grep -q 'rr_device_bare_inputs(device,true)' iOS/App/FlightModel.swift || { echo 'Send inputs without a screen stream' >&2; exit 1; }
