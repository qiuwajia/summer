import Foundation
import ImageIO
import CoreGraphics

/// 照片 EXIF 中的地理与时间元数据。仅在本地内存中读取，不上传原图或原始 EXIF。
struct PhotoLocationMetadata: Equatable {
    let latitude: Double?
    let longitude: Double?
    let timestamp: Date?
}

enum EXIFReader {
    static func read(from data: Data) -> PhotoLocationMetadata {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return PhotoLocationMetadata(latitude: nil, longitude: nil, timestamp: nil)
        }

        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        var lat = gps.flatMap { numberValue($0[kCGImagePropertyGPSLatitude]) }
        var lon = gps.flatMap { numberValue($0[kCGImagePropertyGPSLongitude]) }

        if let latValue = lat, let latRef = gps?[kCGImagePropertyGPSLatitudeRef] as? String,
           latRef.uppercased().hasPrefix("S") {
            lat = -abs(latValue)
        }
        if let lonValue = lon, let lonRef = gps?[kCGImagePropertyGPSLongitudeRef] as? String,
           lonRef.uppercased().hasPrefix("W") {
            lon = -abs(lonValue)
        }

        let valid = isValidCoordinate(latitude: lat, longitude: lon)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let dateString = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif?[kCGImagePropertyExifDateTimeDigitized] as? String)
            ?? (tiff?[kCGImagePropertyTIFFDateTime] as? String)
        let timestamp = dateString.flatMap(parseExifDate)

        return PhotoLocationMetadata(
            latitude: valid ? lat : nil,
            longitude: valid ? lon : nil,
            timestamp: timestamp
        )
    }

    static func numberValue(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let d = value as? Double { return d }
        if let s = value as? String { return Double(s) }
        return nil
    }

    /// 校验经纬度范围，并排除 (0,0) 这类无意义的占位坐标。
    static func isValidCoordinate(latitude: Double?, longitude: Double?) -> Bool {
        guard let lat = latitude, let lon = longitude,
              lat.isFinite, lon.isFinite,
              abs(lat) <= 90, abs(lon) <= 180 else { return false }
        return !(lat == 0 && lon == 0)
    }

    static func parseExifDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.isLenient = false
        guard let date = formatter.date(from: value) else { return nil }
        // 再次核对年月日，避免 DateFormatter 对闰日等边界做隐式归一化。
        let cal = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let parts = value.prefix(10).split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3, cal.year == parts[0], cal.month == parts[1], cal.day == parts[2] else {
            return nil
        }
        return date
    }
}
