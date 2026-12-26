#!/usr/bin/env bash
# 生成 3 张带有真实 EXIF 经纬度/拍摄时间的狗狗照片并导入指定模拟器相册，用于手动测试「从照片生成足迹」。
# 用法：bash scripts/seed-sim-photos.sh [设备 UDID]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/make.swift" <<'SWIFT'
import Foundation
import ImageIO
import CoreGraphics

let root = CommandLine.arguments[1]
let out = CommandLine.arguments[2]
let images: [(String, Double, Double, Int)] = [
    ("dog-golden.imageset", 31.1850, 121.4620, 10),
    ("dog-shiba.imageset", 31.2300, 121.5600, 15),
    ("hero.imageset", 31.2180, 121.4250, 17),
]
let fm = FileManager.default
for (index, item) in images.enumerated() {
    let dir = "\(root)/Summer/Resources/Assets.xcassets/\(item.0)"
    guard let files = try? fm.contentsOfDirectory(atPath: dir),
          let ext = files.first(where: { $0.hasSuffix(".png") || $0.hasSuffix(".jpg") || $0.hasSuffix(".jpeg") }) else { continue }
    let url = URL(fileURLWithPath: "\(dir)/\(ext)")
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }

    let gps: [CFString: Any] = [
        kCGImagePropertyGPSLatitude: item.1,
        kCGImagePropertyGPSLatitudeRef: "N",
        kCGImagePropertyGPSLongitude: item.2,
        kCGImagePropertyGPSLongitudeRef: "E",
    ]
    let dateStr = String(format: "2026:12:25 %02d:30:00", item.3)
    let exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: dateStr]
    let outURL = URL(fileURLWithPath: "\(out)/dog_walk_\(index + 1).jpg")
    guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, "public.jpeg" as CFString, 1, nil) else { continue }
    CGImageDestinationAddImage(dest, cg, [kCGImagePropertyGPSDictionary: gps, kCGImagePropertyExifDictionary: exif] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { continue }
    print(outURL.path)
}
SWIFT

swiftc -disable-sandbox "$TMP/make.swift" -o "$TMP/make"
mkdir -p "$TMP/photos"
"$TMP/make" "$ROOT/pawpal-ios" "$TMP/photos"

UDID="${1:-booted}"
for f in "$TMP/photos"/*.jpg; do
  xcrun simctl addmedia "$UDID" "$f"
done
echo "已向模拟器相册导入带 EXIF 位置的狗狗照片，可在「我和狗狗 · 足迹」中点击「从照片生成足迹」测试。"
