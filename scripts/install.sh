#!/bin/bash
cd /Users/bencaunt/.openclaw/workspace/wasm-security-scanner
make build
echo \"WASM Security Scanner installed. Usage: ./wasm-sandbox scan skill.py or ./wasm-sandbox run skill.wasm --allow-fs-read=/tmp\""
