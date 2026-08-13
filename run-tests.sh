#!/bin/bash
# Compiles and runs the pure-logic unit tests.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc Logic.swift Tests.swift -o build/tests
./build/tests
