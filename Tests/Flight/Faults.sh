#!/bin/bash
# Failure catalogue, port choice and the real connection plan.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-faults.XXXXXXXX")
trap 'rm -r "$work"' EXIT
sed 's/DeveloperMode.enabled()/Optional(true)/' iOS/App/FlightConnector.swift > "$work/Connector.swift"
swiftc -swift-version 5 -parse-as-library iOS/App/{Words,FlightOpening,FlightFault,FlightPort}.swift "$work/Connector.swift" Tests/Flight/Faults.swift -o "$work/test-faults"
"$work/test-faults"
