#!/usr/bin/env bash
# 在 iOS 模拟器上执行 SummerUITests，自动选择/启动一台 iPhone 模拟器，卸载旧包保证干净测试数据。
# 用法：bash scripts/test-ios-ui.sh [设备 UDID]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESULT="${RESULT_BUNDLE_PATH:-/tmp/summer-uitest.xcresult}"
SHOTS_DIR="${SCREENSHOT_EXPORT_DIR:-/tmp/summer-shots}"

UDID="${1:-}"
if [ -z "$UDID" ]; then
  UDID=$(python3 - <<'PY'
import json, subprocess
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
iphones = []
for runtime, devs in data["devices"].items():
    if "iOS" not in runtime:
        continue
    for d in devs:
        if "iPhone" in d["name"]:
            iphones.append(d)
iphones.sort(key=lambda d: ("Pro" not in d["name"], d["name"]), reverse=False)
# 优先型号名较新的 Pro 机型
for d in sorted(iphones, key=lambda x: x["name"], reverse=True):
    if "Pro" in d["name"]:
        print(d["udid"])
        break
else:
    print(iphones[0]["udid"] if iphones else "")
PY
)
fi

if [ -z "$UDID" ]; then
  echo "找不到可用的 iPhone 模拟器" >&2
  exit 1
fi

echo "目标模拟器 UDID: $UDID"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b

# 卸载旧 App 确保测试从干净数据开始
xcrun simctl uninstall "$UDID" com.summer.walkdog 2>/dev/null || true

rm -rf "$RESULT"
cd "$ROOT/pawpal-ios"
set -o pipefail
xcodebuild -project Summer.xcodeproj -scheme Summer -configuration Debug \
  -sdk iphonesimulator -destination "id=$UDID" \
  -derivedDataPath "${DERIVED_DATA_PATH:-/tmp/summer-derived}" \
  -resultBundlePath "$RESULT" \
  -collect-test-diagnostics never \
  -only-testing:SummerUITests/SummerUITests \
  OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox' \
  CODE_SIGNING_ALLOWED=NO test

rm -rf "$SHOTS_DIR"
mkdir -p "$SHOTS_DIR"
xcrun xcresulttool export attachments --path "$RESULT" --output-path "$SHOTS_DIR"
echo "UI 测试全部通过。截图已导出到：$SHOTS_DIR"
