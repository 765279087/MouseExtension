#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p build/module-cache
xcrun swiftc -swift-version 5 -module-cache-path "$ROOT/build/module-cache" Sources/Shared/Actions.swift Tests/CoreTests.swift -o build/CoreTests
build/CoreTests
