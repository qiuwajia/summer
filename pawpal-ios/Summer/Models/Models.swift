import Foundation
import SwiftUI

/// 头像来源：本地图片资源或 emoji 符号
enum Avatar: Codable, Equatable {
    case asset(String)
    case emoji(String)

    var emojiValue: String {
        if case .emoji(let e) = self { return e }
        return "🐕"
    }

    var assetName: String? {
        if case .asset(let n) = self { return n }
        return nil
    }
}

struct Dog: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let breed: String
    let age: String
    let avatar: Avatar
    let tags: [String]
}

struct Walk: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let dog: String
    let dogAvatar: Avatar
    let host: String
    let hostAvatar: Avatar
    let hostInfo: String
    let status: String          // "live" | "soon"
    let statusText: String
    let place: String
    let time: String
    let dist: String
    var people: Int
    let max: Int
    var joined: [String]
    let tags: [String]
    let desc: String
    let placeEmoji: String
    var visibility: String      // "公开" | "仅好友" | "私密"

    init(id: String, title: String, dog: String, dogAvatar: Avatar, host: String, hostAvatar: Avatar,
         hostInfo: String, status: String, statusText: String, place: String, time: String, dist: String,
         people: Int, max: Int, joined: [String], tags: [String], desc: String, placeEmoji: String,
         visibility: String = "公开") {
        self.id = id
        self.title = title
        self.dog = dog
        self.dogAvatar = dogAvatar
        self.host = host
        self.hostAvatar = hostAvatar
        self.hostInfo = hostInfo
        self.status = status
        self.statusText = statusText
        self.place = place
        self.time = time
        self.dist = dist
        self.people = people
        self.max = max
        self.joined = joined
        self.tags = tags
        self.desc = desc
        self.placeEmoji = placeEmoji
        self.visibility = visibility
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            title: try c.decode(String.self, forKey: .title),
            dog: try c.decode(String.self, forKey: .dog),
            dogAvatar: try c.decode(Avatar.self, forKey: .dogAvatar),
            host: try c.decode(String.self, forKey: .host),
            hostAvatar: try c.decode(Avatar.self, forKey: .hostAvatar),
            hostInfo: try c.decode(String.self, forKey: .hostInfo),
            status: try c.decode(String.self, forKey: .status),
            statusText: try c.decode(String.self, forKey: .statusText),
            place: try c.decode(String.self, forKey: .place),
            time: try c.decode(String.self, forKey: .time),
            dist: try c.decode(String.self, forKey: .dist),
            people: try c.decode(Int.self, forKey: .people),
            max: try c.decode(Int.self, forKey: .max),
            joined: try c.decodeIfPresent([String].self, forKey: .joined) ?? [],
            tags: try c.decodeIfPresent([String].self, forKey: .tags) ?? [],
            desc: try c.decodeIfPresent(String.self, forKey: .desc) ?? "",
            placeEmoji: try c.decodeIfPresent(String.self, forKey: .placeEmoji) ?? "🐾",
            visibility: try c.decodeIfPresent(String.self, forKey: .visibility) ?? "公开"
        )
    }
}

struct Place: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let addr: String
    let emoji: String
    let rating: String
    let badge: String
    let feats: [String]
}

struct Friend: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let dog: String
    let breed: String
    let dist: String
    let emoji: String
    let color: [String]         // 渐变起止色十六进制
}

struct ChatMessage: Identifiable, Codable, Equatable {
    let id: String
    let from: String            // "me" | "them"
    let text: String
    let time: String
}

struct Chat: Identifiable, Codable, Equatable {
    let id: String
    let friend: String
    let emoji: String
    let color: [String]
    var time: String
    var unread: Int
    var msgs: [ChatMessage]
}

// MARK: - Color 十六进制支持（用于渐变头像）

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
