#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-cache-path "${MODULE_CACHE:-$PWD/.cache}" -parse-as-library Sources/{Library,Google}.swift Tests/Check.swift -o build/Tests
./build/Tests
