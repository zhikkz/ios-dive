#!/bin/bash
# The MCP mode from end to end: an agent, the real server and the real session of
# the phone. The screen and the finger are made up. It needs Node for the server.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-agent.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cp iOS/App/KeyboardLayouts.json "$work/"
# Linux has no CryptoKit, so there the same is written out.
proof=iOS/App/AgentProof.swift
[[ "$(uname)" == Darwin ]] || proof=Tests/Linux/AgentProof.swift
swiftc -swift-version 5 -parse-as-library iOS/App/{Words,SpeechCue,LoopWatch,LaunchName,Channel,TypingLayout,FlightPolicy,PhoneMove,RouterSetup,RouterRequest,RouterModels,ModelList,OwnServer,RouterReply,SpeechTurn,ServerEars,PhoneSteps,RouterCall,PhoneCall,LiveVoice,OwnerAsk,ControlRecovery,FlightFault,FlightOpening,Brain,SessionNotices,AgentLink,AgentCall}.swift \
    "$proof" Tests/Flight/{CallDoubles,Agent}.swift -o "$work/agent"
"$work/agent"
if ! command -v node > /dev/null; then
    [[ -z "${CI:-}" || "$(uname)" == Darwin ]] || { echo 'FAIL: Node is missing' >&2; exit 1; }
    echo 'Passed the phone half only: there is no Node here for the server'; exit 0
fi
node Tests/MCP/phone.mjs "$work/agent"
