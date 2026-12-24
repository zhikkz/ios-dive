#!/bin/bash
# Prints an iPhone and a version of iOS 27 that this Mac has: read -r device runtime < <(bash Tests/Flight/simulator.sh)
# A Mac may have several versions of iOS 27, some only for one iPhone. An iPhone
# Duo has two screens, so a still would have to name one.
set -euo pipefail
xcrun simctl list runtimes --json | python3 -c '
import json, sys
found = []
for each in json.load(sys.stdin)["runtimes"]:
    if each["isAvailable"] and ".iOS-27-" in each["identifier"]:
        for phone in (d["identifier"] for d in each["supportedDeviceTypes"]):
            if ".iPhone-" in phone and "Duo" not in phone:
                found.append((phone.endswith(".iPhone-18-Pro"), [int(n) for n in each["version"].split(".")], phone, each["identifier"]))
print(*max(found)[2:])'
