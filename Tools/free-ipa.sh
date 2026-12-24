#!/bin/bash
# An unsigned copy for a free Apple account: bash Tools/free-ipa.sh
# SideStore and similar tools sign it with the owner's own account. Nothing here
# signs, installs or uploads anything.
set -euo pipefail
cd "$(dirname "$0")/.."
bash Tools/prepare.sh --free
derived="$PWD/build/Derived"
app="$derived/Build/Products/Release-iphoneos/iOSDive.app"
out="$PWD/build/free"
# An earlier build with our own extension would leave it in here.
rm -rf "$app" "$out"
mkdir -p "$out/Payload"
xcodebuild -project build/TestFlight/src/iOSDive.xcodeproj -scheme iOSDive -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO build > build/free.log 2>&1 \
    || { grep -E 'error:|BUILD FAILED' build/free.log | sort -u | head -40; exit 1; }
cp -R "$app" "$out/Payload/"
python3 Tests/Flight/free.py "$out/Payload/iOSDive.app"
(cd "$out" && zip -qry iOSDive-free.ipa Payload)
echo "$out/iOSDive-free.ipa"
