#!/bin/bash
# Builds the model with the scenario tests and runs them. Exits non-zero when a scenario fails.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -swift-version 5 Sources/Model/*.swift tests/BrainScenarios/main.swift -o build/brain-scenarios
build/brain-scenarios
