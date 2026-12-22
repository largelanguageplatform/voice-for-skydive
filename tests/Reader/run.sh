#!/bin/bash
# Checks languages, the task list, streaming playback and the app's behavior. Silent and offline.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
python3 -u tests/Reader/server.py > "$work/port" &
trap 'kill %1; wait %1 2>/dev/null || true; rm -rf "$work"' EXIT
xcrun swiftc -O -warnings-as-errors -target arm64-apple-macos15.0 SkydiveTitles.swift Voice.swift Microphone.swift Reader.swift tests/Reader/main.swift -o "$work/check"
"$work/check" "$(cat "$work/port")" "$work/Tasks"
