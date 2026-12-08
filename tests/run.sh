#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
src="$root/PhoenixFrame.swiftpm/Sources/AppModule"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc "$src/MotionMath.swift" "$src/BrightnessPolicy.swift" "$src/PhotoLayout.swift" "$root/tests/main.swift" -o "$tmp/checks"
"$tmp/checks"
