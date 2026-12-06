#!/bin/sh
# L1 coverage gate. Runs Swift Testing with coverage and fails below MIN_COVERAGE.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/packages/TimelineCore"
MIN="${MIN_COVERAGE:-90}"

cd "$PKG"
"$ROOT/tools/bin/swift" test --enable-code-coverage

PROFDATA="$(find .build -name '*.profdata' -path '*codecov*' | head -1)"
XCTEST="$(find .build -name '*PackageTests.xctest' -type d | head -1)"

if [ -z "$PROFDATA" ] || [ -z "$XCTEST" ]; then
  echo "coverage: could not locate .profdata or .xctest" >&2
  exit 1
fi

BIN="$XCTEST/Contents/MacOS/$(basename "$XCTEST" .xctest)"
if [ ! -x "$BIN" ]; then
  echo "coverage: test binary not found at $BIN" >&2
  exit 1
fi

COVERAGE="$(xcrun llvm-cov export -summary-only -instr-profile "$PROFDATA" "$BIN" \
  --ignore-filename-regex='Tests/|\.build/|Package\.swift' \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"][0]["totals"]["lines"]["percent"])')"

printf 'L1 line coverage: %s%% (minimum %s%%)\n' "$COVERAGE" "$MIN"
python3 -c "import sys; sys.exit(0 if $COVERAGE >= $MIN else 1)"
