#!/bin/bash
# Local performance snapshot for ResourceGuard release notes (not CI-gated).
set -euo pipefail
cd "$(dirname "$0")/.."

echo "=== ResourceGuard performance snapshot ==="
echo "Date: $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
echo "Host: $(uname -m) $(sw_vers -productVersion)"

./scripts/package-app.sh >/dev/null
BIN="build/ResourceGuard.app/Contents/MacOS/ResourceGuard"
echo ""
echo "Release binary size: $(du -h "$BIN" | awk '{print $1}')"

/usr/bin/time -p "$BIN" 2>&1 &
PID=$!
sleep 1
if ps -p "$PID" >/dev/null 2>&1; then
  echo ""
  echo "Warm process sample (after ~1s):"
  ps -o pid,%cpu,rss,vsz,comm -p "$PID" | tail -1 | awk '{printf "  CPU%%: %s  RSS KB: %s  VSZ KB: %s\n", $2, $3, $4}'
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
else
  echo "Process exited before sample (GUI app may need a session)."
fi

echo ""
echo "Quick scan benchmark (fixture tree, release Unit tests timing):"
swift test -c release --filter DirectoryFixtureTests 2>&1 | tail -5

echo ""
echo "Done. Re-run Storage Intelligence Quick/Deep Scan in the UI for real-world timings on your Mac."