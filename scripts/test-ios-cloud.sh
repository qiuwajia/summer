#!/usr/bin/env bash
# 编译并运行云端聊天模型、实时事件解析与消息去重合并测试（macOS 直接执行，无需模拟器）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

SRC="$ROOT/pawpal-ios/Summer"
swiftc -disable-sandbox -O \
  "$SRC/Models/CloudModels.swift" \
  "$SRC/Services/CloudAPIClient.swift" \
  "$ROOT/scripts/ios-tests/CloudModelTests.swift" \
  -o "$OUT/cloud_model_tests"

"$OUT/cloud_model_tests"
