#!/usr/bin/env bash
# 在 macOS 上直接编译运行 EXIF 读取与足迹本地存储测试（无需启动模拟器）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

swiftc -disable-sandbox -O \
  "$ROOT/pawpal-ios/Summer/Models/EXIFReader.swift" \
  "$ROOT/pawpal-ios/Summer/Models/FootprintModels.swift" \
  "$ROOT/scripts/ios-tests/EXIFTests.swift" \
  -o "$OUT/exif_tests"

"$OUT/exif_tests"
