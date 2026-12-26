#!/usr/bin/env bash
# 启动独立的测试后端实例 + Bob 真实 WebSocket 编排器（独立端口与临时 SQLite），
# 在指定 iOS 模拟器上执行纯 UI 的 CloudChatUITests，并同时校验：
#   1. XCUITest 纯 UI 断言通过（** TEST SUCCEEDED **）
#   2. Bob-Bot 真实 WebSocket 端到端校验通过（verdict.json ok == true）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UDID="${1:-11DA8F44-A932-45E7-B838-051899ABC320}"
PORT="${CLOUD_TEST_PORT:-18987}"
CTRL_PORT="${CLOUD_TEST_CTRL_PORT:-$((PORT+1))}"

if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1 || lsof -nP -iTCP:"$CTRL_PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "错误：测试端口 ${PORT} 或 ${CTRL_PORT} 已被占用，请先停止残留进程或用 CLOUD_TEST_PORT 指定新端口。" >&2
  lsof -nP -iTCP:"$PORT" -sTCP:LISTEN || true
  lsof -nP -iTCP:"$CTRL_PORT" -sTCP:LISTEN || true
  exit 1
fi

TMP="$(mktemp -d)"
SERVER_PID=""

cleanup() {
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

echo "==> 启动测试编排器（后端 + Bob 真实 WS，端口 ${PORT}，控制口 ${CTRL_PORT}）"
(cd "$ROOT/server" && exec env PORT="$PORT" CTRL_PORT="$CTRL_PORT" DB_PATH="$TMP/test.sqlite" VERDICT_PATH="$TMP/verdict.json" node --disable-warning=ExperimentalWarning test/ui-test-harness.mjs > "$TMP/server.log" 2>&1) &
SERVER_PID=$!

for _ in $(seq 1 60); do
  if curl -fsS --max-time 2 "http://127.0.0.1:${CTRL_PORT}/health" >/dev/null 2>&1; then
    break
  fi
  sleep 0.25
done

if ! curl -fsS --max-time 2 "http://127.0.0.1:${CTRL_PORT}/health" >/dev/null; then
  echo "测试后端启动失败，日志：" >&2
  cat "$TMP/server.log" >&2
  exit 1
fi
cat "$TMP/server.log"

echo "==> 准备模拟器 ${UDID}（卸载旧 App 清状态）"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl uninstall "$UDID" com.summer.walkdog 2>/dev/null || true

echo "==> 运行纯 UI XCUITest CloudChatUITests"
RESULT_BUNDLE="$TMP/cloud.xcresult"
XB_LOG="$TMP/xcodebuild.log"
cd "$ROOT/pawpal-ios"

xcodebuild -project Summer.xcodeproj -scheme Summer \
  -configuration Debug -sdk iphonesimulator \
  -destination "id=$UDID" \
  -derivedDataPath /tmp/summer-derived \
  -resultBundlePath "$RESULT_BUNDLE" \
  -collect-test-diagnostics never \
  -only-testing:SummerUITests/CloudChatUITests \
  "OTHER_SWIFT_FLAGS=\$(inherited) -disable-sandbox" \
  CODE_SIGNING_ALLOWED=NO test > "$XB_LOG" 2>&1 &
XB_PID=$!

# 主动轮询日志直到 Xcode 输出最终结论（测试结束后结果写入可能有数十秒延迟），最长 200 秒兜底
FINISHED=0
for _ in $(seq 1 100); do
  if grep -qE "\*\* TEST (SUCCEEDED|FAILED) \*\*" "$XB_LOG"; then
    FINISHED=1
    break
  fi
  if ! kill -0 "$XB_PID" 2>/dev/null; then
    FINISHED=1
    break
  fi
  sleep 2
done
sleep 2
kill "$XB_PID" 2>/dev/null || true
wait "$XB_PID" 2>/dev/null || true

tail -30 "$XB_LOG"
echo "---- Bob-Bot 编排日志 ----"
cat "$TMP/server.log"

SHOT_DIR="${SUMMER_CLOUD_SHOT_DIR:-/tmp/summer-cloud-shots}"
rm -rf "$SHOT_DIR"
mkdir -p "$SHOT_DIR"
if [ -f "$RESULT_BUNDLE/Info.plist" ]; then
  xcrun xcresulttool export attachments --path "$RESULT_BUNDLE" --output-path "$SHOT_DIR" >/dev/null 2>&1 || true
fi

# 若编排器已写好 verdict，先保留再判断
if [ -f "$TMP/verdict.json" ]; then
  cp "$TMP/verdict.json" "$SHOT_DIR/verdict.json"
fi

OK=1
if ! grep -q "\*\* TEST SUCCEEDED \*\*" "$XB_LOG" || grep -q "Test Case .*CloudChatUITests.* failed" "$XB_LOG"; then
  echo "XCUITest UI 断言未通过" >&2
  OK=0
fi
if [ ! -f "$TMP/verdict.json" ] || ! grep -q '"ok": true' "$TMP/verdict.json"; then
  echo "Bob-Bot 真实 WebSocket 端到端校验未通过" >&2
  OK=0
fi

if [ "$OK" -ne 1 ]; then
  echo "---- CloudChat Store 诊断日志 ----"
  xcrun simctl spawn "$UDID" log show --last 5m --style compact --predicate 'composedMessage CONTAINS "[CloudChat]"' 2>/dev/null | tail -30 || true
  echo "云端实时聊天端到端测试失败（截图目录: ${SHOT_DIR}）" >&2
  exit 1
fi

echo "云端实时聊天端到端测试全部通过 ✅（截图目录: ${SHOT_DIR}）"
