import Foundation

// MARK: - 隐私与通知偏好（持久化到 AppData）

struct PrivacySettings: Codable, Equatable {
    var blurDistance: Bool = false
    var allowStrangerGreet: Bool = true
    var familyCircleDefault: Bool = false

    static let standard = PrivacySettings()

    init(blurDistance: Bool = false, allowStrangerGreet: Bool = true, familyCircleDefault: Bool = false) {
        self.blurDistance = blurDistance
        self.allowStrangerGreet = allowStrangerGreet
        self.familyCircleDefault = familyCircleDefault
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            blurDistance: try c.decodeIfPresent(Bool.self, forKey: .blurDistance) ?? false,
            allowStrangerGreet: try c.decodeIfPresent(Bool.self, forKey: .allowStrangerGreet) ?? true,
            familyCircleDefault: try c.decodeIfPresent(Bool.self, forKey: .familyCircleDefault) ?? false
        )
    }
}

struct NotificationSettings: Codable, Equatable {
    var walkReminder: Bool = true
    var dailyQuest: Bool = false

    static let standard = NotificationSettings()

    init(walkReminder: Bool = true, dailyQuest: Bool = false) {
        self.walkReminder = walkReminder
        self.dailyQuest = dailyQuest
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            walkReminder: try c.decodeIfPresent(Bool.self, forKey: .walkReminder) ?? true,
            dailyQuest: try c.decodeIfPresent(Bool.self, forKey: .dailyQuest) ?? false
        )
    }
}

struct WalkFilter: Codable, Equatable {
    var maxDistanceKm: Double = 10
    var timeFilter: String = "all"   // all | today | weekend
    var sizeFilter: String = "all"   // all | large | smallMedium

    static let standard = WalkFilter()

    var isActive: Bool {
        maxDistanceKm < 10 || timeFilter != "all" || sizeFilter != "all"
    }
}

struct ActivityNotice: Identifiable, Codable, Equatable {
    let id: String
    let icon: String
    let title: String
    let body: String
    let createdAt: Date
    var isRead: Bool
}

// MARK: - 发现页纯过滤 / 搜索 / 距离模糊逻辑（可在无 UI 环境下单测）

enum DiscoveryLogic {
    static let areas = ["全部区域", "徐汇滨江", "世纪公园", "愚园路", "共青森林"]

    static func distanceValue(from text: String) -> Double {
        let cleaned = text.replacingOccurrences(of: "km", with: "").trimmingCharacters(in: .whitespaces)
        return Double(cleaned) ?? 999
    }

    static func blurredDistance(_ text: String, enabled: Bool) -> String {
        guard enabled, let _ = Double(text.replacingOccurrences(of: "km", with: "")) else { return text }
        let value = distanceValue(from: text)
        let rounded = max(1, Int(value.rounded(.up)))
        return "约 \(rounded)km 内"
    }

    /// 公开发现流：私密遛狗局只出现在发起者自己的列表中；再叠加区域与筛选条件。
    static func visibleWalks(_ walks: [Walk], hostedMine: [String], filter: WalkFilter, area: String) -> [Walk] {
        walks.filter { walk in
            if walk.visibility == "私密" && !hostedMine.contains(walk.id) { return false }
            if area != "全部区域" && !walk.place.contains(area) { return false }
            if filter.maxDistanceKm < 10 && distanceValue(from: walk.dist) > filter.maxDistanceKm { return false }
            switch filter.timeFilter {
            case "today": if !walk.time.contains("今天") { return false }
            case "weekend":
                if !(walk.time.contains("周六") || walk.time.contains("周日") || walk.time.contains("周末")) { return false }
            default: break
            }
            switch filter.sizeFilter {
            case "large": if !walk.tags.contains("大型犬友好") { return false }
            case "smallMedium": if walk.tags.contains("大型犬友好") { return false }
            default: break
            }
            return true
        }
    }

    static func searchWalks(_ walks: [Walk], query: String) -> [Walk] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return walks }
        return walks.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.place.localizedCaseInsensitiveContains(q) ||
            $0.host.localizedCaseInsensitiveContains(q) || $0.dog.localizedCaseInsensitiveContains(q) ||
            $0.tags.contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    static func searchPlaces(_ places: [Place], query: String) -> [Place] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return places }
        return places.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.addr.localizedCaseInsensitiveContains(q) ||
            $0.feats.contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    static func searchFriends(_ friends: [Friend], query: String) -> [Friend] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return friends }
        return friends.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.dog.localizedCaseInsensitiveContains(q) ||
            $0.breed.localizedCaseInsensitiveContains(q)
        }
    }
}
