#!/bin/bash
# Real WebRTC over the networks a Skydive call can take. Run after
# Tools/prepare-media.sh. Everything stays on this Mac.
# With --vpn it also adds a VPN interface that leads nowhere, for a minute at
# most, and needs sudo: bash Tests/Flight/Link.sh --vpn
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-link.XXXXXXXX")
running=()
trap 'for each in ${running[@]+"${running[@]}"}; do kill "$each" 2>/dev/null || true; done; rm -rf "$work"' EXIT
framework="$PWD/build/SDK/WebRTC.xcframework/ios-x86_64_arm64-maccatalyst"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-ios18.0-macabi" -sdk "$sdk" \
    -Fsystem "$sdk/System/iOSSupport/System/Library/Frameworks" -F "$framework" -framework WebRTC -Xlinker -rpath -Xlinker "$framework" \
    iOS/App/{CallWay,CallRelay,CallLink,FlightPort}.swift Tests/Flight/Link.swift -o "$work/link"
mkfifo "$work/hold"
python3 -I Tests/Flight/Ways.py --proxy < "$work/hold" > "$work/proxy" & running+=($!)
exec 9> "$work/hold"
vpn=
if [[ "${1:-}" == --vpn ]]; then
    vpn=198.18.0.1
    cat > "$work/vpn.py" <<'PY'
# Like a VPN app: an interface of its own, and the route to the internet. Only
# the address that is asked about goes there, so this Mac stays online.
import os, socket, subprocess, sys, time
link = socket.socket(socket.PF_SYSTEM, socket.SOCK_DGRAM, socket.SYSPROTO_CONTROL)
link.connect("com.apple.net.utun_control")
name = link.getsockopt(socket.SYSPROTO_CONTROL, 2, 64).rstrip(b"\0").decode()
subprocess.run(["ifconfig", name, sys.argv[1], sys.argv[1], "netmask", "255.255.255.255", "up"], check=True)
subprocess.run(["route", "-n", "add", "-host", "1.1.1.1", "-interface", name], check=True, stdout=subprocess.DEVNULL)
print(name, flush=True)
time.sleep(60)
PY
    sudo -n python3 -I "$work/vpn.py" "$vpn" > "$work/vpn" & running+=($!)
fi
for _ in $(seq 100); do [[ -s "$work/proxy" && ( -z "$vpn" || -s "$work/vpn" ) ]] && break; sleep 0.1; done
[[ -z "$vpn" || -s "$work/vpn" ]] || { echo 'No VPN interface' >&2; exit 1; }
"$work/link" "$(cat "$work/proxy")" $vpn
