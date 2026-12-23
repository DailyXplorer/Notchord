#!/bin/bash
cd "$(dirname "$0")"; swiftc -O -target arm64-apple-macos14.0 direction.swift -o "$RUNNER_TEMP/direction" && "$RUNNER_TEMP/direction"
