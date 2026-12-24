#!/bin/bash
# Whether iOS lets the app reach a model on its owner's own network over plain
# http, and nothing beyond it: Tests/Flight/Network.sh <simulator>
# A small program with the same entries in its Info.plist asks a server on this
# Mac by its address in the network. Without the entries iOS must refuse. The
# entries come from iOS/app.yml. free.py looks at those of the built app.
set -euo pipefail
cd "$(dirname "$0")/../.."
sim=$1
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-network.XXXXXXXX")
server=
trap 'kill $server 2>/dev/null || true; rm -rf "$work"' EXIT
address=$(ifconfig | awk '/inet / && $2 !~ /^127\./ {print $2; exit}')
ruby -ryaml -rjson -e 'puts YAML.load_file("iOS/app.yml").dig("targets", "iOSDive", "info", "properties", "NSAppTransportSecurity").to_json' > "$work/entries.json"
python3 -I - "$work/port" <<'PY' &
import http.server, sys
class Models(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(b'{"data":[{"id":"seer"}]}')
    def log_message(self, *_): pass
server = http.server.HTTPServer(("0.0.0.0", 0), Models)
open(sys.argv[1], "w").write(str(server.server_port))
server.serve_forever()
PY
server=$!
for _ in $(seq 50); do [[ -s "$work/port" ]] && break; sleep 0.1; done
cat > "$work/main.swift" <<'SWIFT'
import Foundation
setvbuf(stdout, nil, _IONBF, 0)
for address in CommandLine.arguments.dropFirst() {
    do {
        let (data, _) = try await URLSession(configuration: .ephemeral).data(for: URLRequest(url: URL(string: address)!, timeoutInterval: 10))
        print("RESULT", String(decoding: data, as: UTF8.self).contains("seer") ? "reached" : "other")
    } catch { print("RESULT", (error as? URLError)?.code == .appTransportSecurityRequiresSecureConnection ? "refused" : "failed \((error as NSError).code)") }
}
print("RESULT end")
exit(0)
SWIFT
xcrun --sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios27.0-simulator" "$work/main.swift" -o "$work/network"
ask() {
    local name=$1; shift
    mkdir "$work/$name.app"
    cp "$work/network" "$work/$name.app/network"
    python3 -I - "$name" "$work/entries.json" "$work/$name.app/Info.plist" <<'PY'
import json, plistlib, sys
name, source, target = sys.argv[1:]
info = dict(CFBundleIdentifier="local.divelab.network." + name, CFBundleName=name, CFBundleExecutable="network", CFBundlePackageType="APPL",
            CFBundleVersion="1", CFBundleShortVersionString="1", MinimumOSVersion="27.0", UIDeviceFamily=[1], CFBundleSupportedPlatforms=["iPhoneSimulator"])
if name == "entries":
    info["NSAppTransportSecurity"] = json.load(open(source))
plistlib.dump(info, open(target, "wb"))
PY
    xcrun simctl install "$sim" "$work/$name.app"
    # The program ends by itself. If it doesn't, the watch below ends it.
    ( sleep 40; xcrun simctl terminate "$sim" "local.divelab.network.$name" ) >/dev/null 2>&1 & local watch=$!
    xcrun simctl launch --console "$sim" "local.divelab.network.$name" "$@" 2>&1 | tr -d '\r' | sed -n 's/^RESULT //p' | tr '\n' ' ' || true
    kill $watch 2>/dev/null || true
}
port=$(cat "$work/port")
with=$(ask entries "http://$address:$port/v1/models" "http://example.com/v1/models")
without=$(ask plain "http://$address:$port/v1/models")
echo "$address with our entries: $with / without: $without"
[[ "$with" == "reached refused end " ]] || { echo 'FAILED: plain http should reach the own network and nothing else' >&2; exit 1; }
[[ "$without" == "refused end " ]] || { echo 'NOTE: iOS allows this address without our entries too, so this shows less than it should'; }
echo 'Passed plain http on the own network'
