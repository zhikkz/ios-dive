#!/bin/bash
# The MCP server with real requests and a made-up phone. Tests/Flight/Agent.sh
# plays it with the phone's real session.
set -euo pipefail
cd "$(dirname "$0")/../.."
if ! command -v node > /dev/null; then
    [[ -z "${CI:-}" || "$(uname)" == Darwin ]] || { echo 'FAIL: Node is missing' >&2; exit 1; }
    echo 'Skipped the MCP server: there is no Node here'; exit 0
fi
log=$(mktemp "${TMPDIR:-/tmp}/mcp-server.XXXXXXXX")
trap 'rm "$log"' EXIT
node --test --test-reporter=spec Tests/MCP/server.test.mjs > "$log" 2>&1 || { grep -vE '^✔' "$log" | sed 's/^/FAIL /' | head -60; exit 1; }
echo "Passed $(grep -c '^✔' "$log") groups of requests to the MCP server"
