#!/bin/bash
# A whole call with the owner's own models: voice in, steps out. The network, the phone and
# the picture are made up, the rest is the code of the app.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-call.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cp iOS/App/KeyboardLayouts.json "$work/"
swiftc -swift-version 5 -parse-as-library iOS/App/{Words,SpeechCue,LoopWatch,LaunchName,Channel,TypingLayout,FlightPolicy,PhoneMove,RouterSetup,RouterRequest,RouterModels,ModelList,OwnServer,RouterReply,SpeechTurn,ServerEars,PhoneSteps,RouterCall,PhoneCall,ControlRecovery,LiveVoice,OwnerAsk,FlightFault,FlightOpening,Brain,SessionNotices}.swift \
    Tests/Flight/{CallDoubles,Call}.swift -o "$work/call"
"$work/call"
