#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
mkdir -p .build Tests/Results
xcrun swiftc -parse-as-library Tests/NormalLaunch.swift -o .build/NormalLaunch
.build/NormalLaunch "$@"
