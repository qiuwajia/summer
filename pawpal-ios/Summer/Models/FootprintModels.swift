import Foundation
import CoreLocation
import Combine

enum FootprintVisibility: String, Codable, CaseIterable, Identifiable {
    case privateOnly = "private"
    case friends = "friends"
    case publicBlur = "public"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .privateOnly: return "仅自己"
        case .friends: return "好友可见"
        case .publicBlur: return "同城公开·模糊"
        }
    }
}

enum FootprintSource: String, Codable {
    case exif
    case manual
    case sample

    var label: String {
        switch self {
        case .exif: return "EXIF"
        case .manual: return "手动"
        case .sample: return "示例"
        }
    }
}

struct Footprint: Identifiable, Codable, Equatable {
    let id: String
    var dogId: String
    var placeName: String
    var latitude: Double
    var longitude: Double
    var capturedAt: Date
    var visibility: FootprintVisibility
    var source: FootprintSource
    /// 仅保存本地压缩缩略图（重绘 JPEG 已剥离 EXIF），原图不复制、不上传。
    var thumbnailData: Data?

    /// 对外展示、地图公开标注和外部跳转统一使用的坐标：公开足迹模糊到约 1km。
    var displayCoordinate: CLLocationCoordinate2D {
        if visibility == .publicBlur {
            return CLLocationCoordinate2D(
                latitude: (latitude * 100).rounded() / 100,
                longitude: (longitude * 100).rounded() / 100
            )
        }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct FootprintStats: Equatable {
    let count: Int
    let placeGrids: Int
    let routeKm: Double
}

struct FootprintPreset: Identifiable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
}

@MainActor
final class FootprintStore: ObservableObject {
    @Published private(set) var items: [Footprint] = []

    static let presets: [FootprintPreset] = [
        FootprintPreset(id: 0, name: "徐汇滨江狗狗乐园", latitude: 31.1850, longitude: 121.4620),
        FootprintPreset(id: 1, name: "世纪公园宠物草坪", latitude: 31.2300, longitude: 121.5600),
        FootprintPreset(id: 2, name: "愚园路宠物友好咖啡", latitude: 31.2180, longitude: 121.4250),
        FootprintPreset(id: 3, name: "共青森林公园", latitude: 31.2750, longitude: 121.5200),
    ]

    private let fileURL: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.fileURL = base.appendingPathComponent("summer_footprints_v1.json")
        load()
    }

    var summaryText: String {
        items.isEmpty ? "照片足迹" : "\(items.count) 处"
    }

    var sortedDesc: [Footprint] {
        items.sorted { $0.capturedAt > $1.capturedAt }
    }

    func filtered(dogId: String?, visibility: FootprintVisibility?) -> [Footprint] {
        sortedDesc.filter {
            (dogId == nil || $0.dogId == dogId) && (visibility == nil || $0.visibility == visibility)
        }
    }

    func add(_ item: Footprint) {
        items.append(item)
        save()
    }

    func updateVisibility(id: String, visibility: FootprintVisibility) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].visibility = visibility
        save()
    }

    func rename(id: String, newName: String) {
        let trimmed = String(newName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
        guard !trimmed.isEmpty, let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].placeName = trimmed
        save()
    }

    /// 只删除本地足迹记录，不会触碰系统相册原图。
    func delete(id: String) {
        items.removeAll { $0.id == id }
        save()
    }

    func clearAll() {
        items = []
        save()
    }

    func loadSamples() {
        let now = Date()
        let samples: [(FootprintPreset, String, TimeInterval, String)] = [
            (Self.presets[0], "徐汇滨江的落日撒欢", -18, "d1"),
            (Self.presets[1], "世纪公园草坪追飞盘", -12, "d2"),
            (Self.presets[3], "共青森林公园春游", -4, "d1"),
        ]
        for (index, sample) in samples.enumerated() {
            let p = sample.0
            items.append(Footprint(
                id: "sample_\(Int(now.timeIntervalSince1970))_\(index)",
                dogId: sample.3,
                placeName: sample.1,
                latitude: p.latitude,
                longitude: p.longitude,
                capturedAt: now.addingTimeInterval(sample.2 * 86400),
                visibility: .privateOnly,
                source: .sample,
                thumbnailData: nil
            ))
        }
        save()
    }

    nonisolated static func stats(for list: [Footprint]) -> FootprintStats {
        let ordered = list.sorted { $0.capturedAt < $1.capturedAt }
        var km = 0.0
        if ordered.count > 1 {
            for i in 1..<ordered.count {
                km += haversineKm(from: ordered[i - 1], to: ordered[i])
            }
        }
        let grids = Set(ordered.map { String(format: "%.2f,%.2f", $0.latitude, $0.longitude) }).count
        return FootprintStats(count: list.count, placeGrids: grids, routeKm: km)
    }

    nonisolated static func haversineKm(from a: Footprint, to b: Footprint) -> Double {
        let r = 6371.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let h = pow(sin(dLat / 2), 2) + cos(lat1) * cos(lat2) * pow(sin(dLon / 2), 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        items = (try? decoder.decode([Footprint].self, from: data)) ?? []
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(items)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            // 本地磁盘异常时保留内存态，避免阻塞足迹浏览。
        }
    }
}
