#!/bin/bash
# The recognizer of iOS with a spoken Chinese sentence: microphone samples in,
# one finished sentence out. A Mac has the same recognizer, though not every
# virtual one. Without it, a voice or the language, this only compiles.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-ears.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
{ echo 'import Foundation'; sed -n '/^protocol VoiceInput/,/^}/p' iOS/App/PhoneCall.swift; } > "$work/VoiceInput.swift"
xcrun swiftc -swift-version 5 -parse-as-library iOS/App/{Words,SpeechCue,LaunchName,Channel,FlightOpening,FlightFault,SpeechTurn,PhoneEars,LiveVoice}.swift "$work/VoiceInput.swift" \
    Tests/Flight/Ears.swift -o "$work/ears"
# Names have blanks, and those with brackets are shared with other languages.
voices=$(say -v '?' | sed -nE 's/^(.*[^ ]) +zh_CN .*/\1/p')
voice=$(awk '!/\(/ {print; exit}' <<< "$voices")
voice=${voice:-$(head -1 <<< "$voices")}
[[ -n "$voice" ]] || { echo 'Passed compiling. SKIPPED listening: this Mac has no Chinese voice'; exit 0; }
say -v "$voice" -o "$work/said.wav" --data-format=LEI16@48000 '打开微信。'
"$work/ears" "$work/said.wav"
