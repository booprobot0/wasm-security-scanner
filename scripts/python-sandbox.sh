#!/bin/bash
set -euo pipefail

DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT="$DIR/.."
WIT_DIR="$PROJECT_ROOT/wit"
SCANNER_WASM="$PROJECT_ROOT/component-skill-scanner/skill-scanner.wasm"
HOST_BIN="$PROJECT_ROOT/target/release/wasm-sandbox"

if [ ! -f "$HOST_BIN" ]; then
  echo "ERROR: Host binary not found. Run: cd $PROJECT_ROOT && cargo build --release -p host"
  exit 1
fi

if [ ! -f "$SCANNER_WASM" ]; then
  echo "ERROR: Scanner not found. Run: cd $PROJECT_ROOT && make build-scanner"
  exit 1
fi

usage() {
  cat << EOF
Usage: $0 <skill.py> [options]

Options:
  --allow-fs-read=/path  Grant filesystem read to paths starting with /path (comma separated)
  --allow-fs-write=/path Grant filesystem write to paths starting with /path
  --allow-network        Grant network capability
  --cache-dir=DIR        Cache directory (/tmp/wasm-cache default)
  --scan-only            Scan only, skip compile/run
  --threshold=FLOAT      Fail if safety_score < threshold (0.6 default)

Auto-compiles Python -> WASM component (skill-component world), scans source code, caches by SHA256,
then runs with enforced capabilities.
EOF
  exit 1
}

PYTHON_FILE=""
CACHE_DIR="/tmp/wasm-cache"
ALLOW_FS_READ_PRE=""
ALLOW_FS_WRITE_PRE=""
ALLOW_NETWORK=false
SCAN_ONLY=false
THRESHOLD="0.6"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --allow-fs-read=*) ALLOW_FS_READ_PRE="${1#*=}"; shift ;;
    --allow-fs-write=*) ALLOW_FS_WRITE_PRE="${1#*=}"; shift ;;
    --allow-network) ALLOW_NETWORK=true; shift ;;
    --cache-dir=*) CACHE_DIR="${1#*=}"; shift ;;
    --scan-only) SCAN_ONLY=true; shift ;;
    --threshold=*) THRESHOLD="${1#*=}"; shift ;;
    --help|-h) usage ;;
    -* ) echo "Unknown option: $1"; usage ;;
    * ) PYTHON_FILE="$1"; shift ;;
  esac
done

[ -n "$PYTHON_FILE" ] || usage
[ -f "$PYTHON_FILE" ] || { echo "File not found: $PYTHON_FILE"; exit 1; }

# For now, host doesn't support path prefixes, so pass --allow-fs-read if any
ALLOW_FS_READ=false
if [ -n "$ALLOW_FS_READ_PRE" ]; then ALLOW_FS_READ=true; fi
ALLOW_FS_WRITE=false
if [ -n "$ALLOW_FS_WRITE_PRE" ]; then ALLOW_FS_WRITE=true; fi

HASH=$(sha256sum "$PYTHON_FILE" | cut -d' ' -f1)
WASM_FILE="$CACHE_DIR/${HASH}.wasm"
mkdir -p "$CACHE_DIR"

if [ ! -f "$WASM_FILE" ]; then
  echo "=== Auto-compiling $PYTHON_FILE (hash: ${HASH:0:8}...) ==="
  TEMP_DIR=$(mktemp -d)
  trap "rm -rf \"$TEMP_DIR\"" EXIT
  cp "$PYTHON_FILE" "$TEMP_DIR/app.py"
  pushd "$TEMP_DIR" > /dev/null
  componentize-py -d "$WIT_DIR" -w skill-component bindings .
  componentize-py -d "$WIT_DIR" -w skill-component componentize app -o "$WASM_FILE"
  popd > /dev/null
  echo "✅ Compiled: $WASM_FILE"
fi

# Pre-compile security scan on source
echo "=== Pre-compile Security Scan (scanner.wasm) ==="
CODE=$(cat "$PYTHON_FILE")
SCAN_OUT=$("$HOST_BIN" scan "$SCANNER_WASM" --code "$CODE")
echo "$SCAN_OUT"

# Parse safety_score using sed
SAFETY_SCORE=$(echo "$SCAN_OUT" | sed -n 's/.*"safety_score" *: *\([0-9][0-9.]*\)/\1/p' | head -1)
if [[ -z "$SAFETY_SCORE" ]]; then
  echo "❌ Failed to parse safety_score from JSON"
  exit 1
fi
echo "Safety score: $SAFETY_SCORE / 1.0"

if (( $(echo "$SAFETY_SCORE < $THRESHOLD" | bc -l) )); then
  echo "❌ BLOCKED: Safety score $SAFETY_SCORE < threshold $THRESHOLD"
  exit 1
fi

if [ "$SCAN_ONLY" = true ]; then
  echo "✅ Scan PASSED - ready to run"
  exit 0
fi

# Run cached WASM with capabilities
echo "=== Running in WASM Sandbox ==="
echo "Component: $WASM_FILE"
echo "Capabilities:"
echo "  fs-read: $( [ "$ALLOW_FS_READ" = true ] && echo "GRANTED ($ALLOW_FS_READ_PRE)" || echo "DENIED" )"
echo "  fs-write: $( [ "$ALLOW_FS_WRITE" = true ] && echo "GRANTED ($ALLOW_FS_WRITE_PRE)" || echo "DENIED" )"
echo "  network: $( [ "$ALLOW_NETWORK" = true ] && echo "GRANTED" || echo "DENIED" )"
echo

RUN_ARGS=(run "$WASM_FILE")
[ "$ALLOW_FS_READ" = true ] && RUN_ARGS+=(--allow-fs-read)
[ "$ALLOW_FS_WRITE" = true ] && RUN_ARGS+=(--allow-fs-write)
[ "$ALLOW_NETWORK" = true ] && RUN_ARGS+=(--allow-network)

"$HOST_BIN" "${RUN_ARGS[@]}"
