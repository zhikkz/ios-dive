#!/bin/bash
# Changed for iOS Dive. See NOTICE.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/ios-dive-session.XXXXXXXX")
cp iOS/App/KeyboardLayouts.json "$work/"
trap 'rm -rf "$work"' EXIT
# Compile the actual event handler, input delivery and cursor fence with local
# stand-ins for WebRTC and the phone. No screen sharing, login or network.
{
 sed '$d' Tests/Flight/SessionChecks.swift
 sed -n '/^    func changeView(/,/^    }$/p; /^    func fence()/,/^    }$/p; /^    func say(/,/^    }$/p; /^    func answer(/,/^    }$/p; /^    private func consent(/,/^    }$/p; /^    private func parting()/,/^    }$/p; /^    private func post(/,/^    }$/p; /^    private func handle(/,/^    }$/p' iOS/App/PhoneSession.swift | sed 's/events?\.asking()/peek.asking()/'
 sed -n '/^    private func deliver(/,/^    }$/p' iOS/App/FlightLive.swift | sed 's/private func deliver/func deliver/'
 echo '}'
} > "$work/Session.swift"
swiftc -swift-version 5 -parse-as-library iOS/App/{Words,SpeechCue,LaunchName,Channel,ControlRecovery,Brain,SessionNotices,ScreenFrame,TypingLayout,FlightPolicy,FlightOpening,FlightFault,OwnerAsk,ScreenScope,PilotAction}.swift "$work/Session.swift" -o "$work/check"
"$work/check"
