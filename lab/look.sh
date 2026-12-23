#!/bin/bash
. "$(dirname "$0")/lib.sh"
mkdir -p "$T/blank"; cp lab/blank.swift "$T/blank/main.swift"
swiftc -O "$T/blank/main.swift" Sources/Notchord/Views/MarqueeText.swift -o "$T/blank/run" 2>&1 | grep error; "$T/blank/run"
finish
