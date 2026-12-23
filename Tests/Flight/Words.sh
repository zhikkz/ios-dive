#!/bin/bash
# Every text its owner can see has a translation, and both guides agree.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 Tools/strings-check.py
