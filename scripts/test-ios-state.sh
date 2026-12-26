#!/usr/bin/env bash
# 在 macOS 上直接编译运行 AppState / Repository / 过滤 / 通知时间解析测试（无需模拟器）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

SRC="$ROOT/pawpal-ios/Summer"
swiftc -disable-sandbox -O \
  "$SRC/Models/Models.swift" \
  "$SRC/Models/QuestModels.swift" \
  "$SRC/Models/SeedData.swift" \
  "$SRC/Models/DiscoveryFilter.swift" \
  "$SRC/Models/NotificationService.swift" \
  "$SRC/Repositories/Repository.swift" \
  "$SRC/Repositories/LocalRepository.swift" \
  "$SRC/ViewModels/QuestEngine.swift" \
  "$SRC/ViewModels/AppState.swift" \
  "$ROOT/scripts/ios-tests/StateTests.swift" \
  -o "$OUT/state_tests"

"$OUT/state_tests"
