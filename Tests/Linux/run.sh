#!/bin/bash
# The checks that need no Mac: bash Tests/Linux/run.sh [Flight/policy ...]
# Views, capture, audio and the device link still need Xcode. See Docs/Checks.md.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ "$(uname)" == Linux ]] || { echo 'On a Mac, use make test.' >&2; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/dive-linux.XXXXXXXX")
trap 'rm -r "$work"' EXIT
mkdir "$work/modules"
for name in Security CoreGraphics; do
    echo '@_exported import Foundation' > "$work/$name.swift"
    [[ $name != Security ]] || echo 'public typealias OSStatus = Int32' >> "$work/$name.swift"
    swiftc -emit-module -parse-as-library -module-name "$name" "$work/$name.swift" -o "$work/modules/$name.swiftmodule" &
done
wait
export DIVE_LINUX_MODULES="$work/modules" PATH="$PWD/Tests/Linux:$PATH"
if [[ $# == 0 ]]; then set -- Flight/policy Flight/Call Flight/Words Flight/Notices Flight/receipts Flight/Startup Flight/Agent Flight/Ways Flight/Ending MCP/server Route/run; fi
for part in "$@"; do
    ( if bash "Tests/$part.sh" > "$work/$(basename "$part").log" 2>&1; then echo ok; else echo failed; fi > "$work/$(basename "$part").end" ) &
done
wait
failed=0
for part in "$@"; do
    name=$(basename "$part")
    if [[ "$(cat "$work/$name.end")" == ok ]]; then echo "PASS $part: $(tail -1 "$work/$name.log" | cut -c1-150)"
    else failed=1; echo "FAIL $part"; grep -E 'error:|Fatal|FAIL|Precondition' "$work/$name.log" | sort -u | head -12 || true; tail -3 "$work/$name.log"; fi
done
exit $failed
