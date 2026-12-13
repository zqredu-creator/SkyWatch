#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -f "$out/check"; rmdir "$out"' EXIT
swiftc -module-cache-path "${TMPDIR:-/tmp}/swsky-cache" Shared/Core.swift Shared/Feed.swift Tests/CoreTests.swift -o "$out/check"
"$out/check"
swiftc -frontend -parse App/*.swift Shared/*.swift
swiftc -frontend -parse Widget/*.swift Shared/*.swift
plutil -lint SkyWatch.xcodeproj/project.pbxproj App/*.plist Widget/*.plist App/*.entitlements Widget/*.entitlements
python3 Tests/verify.py
