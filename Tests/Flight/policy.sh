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
model=(iOS/App/{TypingLayout,FlightPolicy,PhoneMove,RouterSetup,RouterRequest,RouterModels,OwnServer,RouterReply}.swift)
running=()
check policy "${words[@]}" iOS/App/{PilotAction,TypingLayout,FlightPolicy}.swift Tests/Flight/Policy.swift & running+=($!)
check moves "${words[@]}" "${model[@]}" Tests/Flight/Moves.swift & running+=($!)
check own "${words[@]}" "${model[@]}" iOS/App/SpeechTurn.swift Tests/Flight/Own.swift & running+=($!)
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
