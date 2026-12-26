import Foundation
import ImageIO
import CoreGraphics
import CoreLocation

func makeJPEG(gps: [CFString: Any]?, exif: [CFString: Any]?) -> Data? {
    guard let ctx = CGContext(
        data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32 * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.setFillColor(red: 0.98, green: 0.48, blue: 0.28, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    guard let image = ctx.makeImage() else { return nil }

    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
    var props: [CFString: Any] = [:]
    if let gps { props[kCGImagePropertyGPSDictionary] = gps }
    if let exif { props[kCGImagePropertyExifDictionary] = exif }
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return out as Data
}

func check(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(("✘ " + message + "\n").data(using: .utf8)!)
        exit(1)
    }
    print("✔ " + message)
}

@main
@MainActor
struct EXIFTests {
    static func main() async throws {
        let gps: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 31.185,
            kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 121.462,
            kCGImagePropertyGPSLongitudeRef: "E",
        ]
        let exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: "2026:05:06 17:30:00"]
        guard let jpeg = makeJPEG(gps: gps, exif: exif) else {
            fatalError("无法合成测试 JPEG")
        }
        let meta = EXIFReader.read(from: jpeg)
        check(meta.latitude != nil && abs(meta.latitude! - 31.185) < 1e-6, "ImageIO 读取 JPEG 纬度正确")
        check(meta.longitude != nil && abs(meta.longitude! - 121.462) < 1e-6, "ImageIO 读取 JPEG 经度正确")
        let comps = meta.timestamp.map { Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0) }
        check(comps?.year == 2026 && comps?.month == 5 && comps?.day == 6 && comps?.hour == 17 && comps?.minute == 30, "EXIF 拍摄时间解析正确")

        let southWestGPS: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 33.86,
            kCGImagePropertyGPSLatitudeRef: "S",
            kCGImagePropertyGPSLongitude: 151.21,
            kCGImagePropertyGPSLongitudeRef: "W",
        ]
        if let swData = makeJPEG(gps: southWestGPS, exif: nil) {
            let sw = EXIFReader.read(from: swData)
            check(sw.latitude.map { $0 < 0 } == true && sw.longitude.map { $0 < 0 } == true, "南纬 S / 西经 W 负号处理正确")
        }

        check(!EXIFReader.isValidCoordinate(latitude: 0, longitude: 0), "拒绝 (0,0) 占位坐标")
        check(!EXIFReader.isValidCoordinate(latitude: 91, longitude: 120), "拒绝超范围纬度")
        check(!EXIFReader.isValidCoordinate(latitude: 31.2, longitude: nil), "拒绝缺失经度")
        check(EXIFReader.parseExifDate("2026:02:31 10:00:00") == nil, "拒绝非法日期 2026:02:31")
        let plain = EXIFReader.read(from: Data([0x89, 0x50, 0x4E, 0x47]))
        check(plain.latitude == nil && plain.longitude == nil && plain.timestamp == nil, "非图片数据安全返回空元数据")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("summer-fp-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = FootprintStore(directory: tmp)
        store.add(Footprint(id: "1", dogId: "d1", placeName: "徐汇滨江", latitude: 31.1823, longitude: 121.4619,
                            capturedAt: Date(timeIntervalSince1970: 1000), visibility: .publicBlur, source: .exif, thumbnailData: nil))
        store.add(Footprint(id: "2", dogId: "d2", placeName: "世纪公园", latitude: 31.23, longitude: 121.56,
                            capturedAt: Date(timeIntervalSince1970: 5000), visibility: .privateOnly, source: .manual, thumbnailData: nil))

        let reloaded = FootprintStore(directory: tmp)
        check(reloaded.items.count == 2, "足迹本地 JSON 持久化与重新加载成功")
        let pub = reloaded.items.first(where: { $0.id == "1" })!
        check(abs(pub.displayCoordinate.latitude - 31.18) < 1e-9 && abs(pub.displayCoordinate.longitude - 121.46) < 1e-9, "公开足迹坐标模糊到约 1km 精度")
        let priv = reloaded.items.first(where: { $0.id == "2" })!
        check(abs(priv.displayCoordinate.latitude - 31.23) < 1e-9, "私密足迹保留精确坐标")

        reloaded.updateVisibility(id: "1", visibility: .friends)
        reloaded.rename(id: "1", newName: "  徐汇滨江落日  ")
        check(reloaded.items.first(where: { $0.id == "1" })?.placeName == "徐汇滨江落日" &&
              reloaded.items.first(where: { $0.id == "1" })?.visibility == .friends, "重命名与可见范围修改生效")

        let st = FootprintStore.stats(for: reloaded.items)
        check(st.count == 2 && st.placeGrids == 2 && st.routeKm > 0.5 && st.routeKm < 20, "足迹统计与连线距离计算合理: \(st.routeKm) km")

        reloaded.delete(id: "1")
        check(reloaded.items.count == 1 && reloaded.filtered(dogId: "d1", visibility: nil).isEmpty, "删除与筛选逻辑正确")

        print("全部原生 EXIF 与足迹存储测试通过 ✅")
    }
}
