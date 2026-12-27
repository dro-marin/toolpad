#!/bin/zsh
# Core test suite, app build, and the CGEvent pipeline self test.
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p build

echo "Core tests..."
swiftc -O Sources/ToolpadCore/*.swift Tests/main.swift -o build/toolpad-tests
./build/toolpad-tests

echo "Hex tests..."
swiftc -O Sources/ToolpadCore/*.swift Sources/ToolpadApp/HexRunner.swift Sources/ToolpadApp/BloodHexClient.swift Tests/Hex/main.swift -o build/toolpad-hex-tests
./build/toolpad-hex-tests

echo "Build..."
./scripts/build.sh

echo "Self test..."
./build/Toolpad.app/Contents/MacOS/Toolpad --selftest
