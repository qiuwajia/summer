import Foundation

// 与 server/ 后端约定的 camelCase JSON 结构。仅依赖 Foundation，便于独立单元测试。

struct CloudUser: Codable, Identifiable, Hashable {
    let id: String
    var nickname: String
    var avatarEmoji: String
    var email: String?
    var createdAt: Int64?
    var relation: String?
    var requestId: String?
    var friendshipCreatedAt: Int64?
}

struct CloudAuthResponse: Codable {
    let token: String
    let user: CloudUser
}

struct CloudMessage: Codable, Identifiable, Hashable {
    let id: String
    let conversationId: String
    let senderId: String
    let senderName: String
    let senderEmoji: String
    let body: String
    let createdAt: Int64

    func isMine(currentUserId: String?) -> Bool {
        guard let currentUserId else { return false }
        return senderId == currentUserId
    }

    var formattedTime: String {
        let date = Date(timeIntervalSince1970: TimeInterval(createdAt) / 1000.0)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

struct CloudConversation: Codable, Identifiable, Hashable {
    let id: String
    let kind: String // "dm" | "group"
    let title: String
    let emoji: String
    let ownerId: String?
    let peer: CloudUser?
    let memberCount: Int
    let members: [CloudUser]
    var unreadCount: Int
    var lastMessage: CloudMessage?
    let createdAt: Int64
    let lastMessageAt: Int64

    var isGroup: Bool { kind == "group" }

    var subtitleText: String {
        if let last = lastMessage {
            return isGroup ? "\(last.senderName)：\(last.body)" : last.body
        }
        return isGroup ? "\(memberCount) 位成员，来打个招呼吧" : "还没有消息，来打个招呼吧"
    }
}

struct FriendRequestItem: Codable, Identifiable, Hashable {
    let id: String
    let user: CloudUser
    let createdAt: Int64
}

struct FriendRequestsPayload: Codable, Hashable {
    var incoming: [FriendRequestItem]
    var outgoing: [FriendRequestItem]

    static let empty = FriendRequestsPayload(incoming: [], outgoing: [])
}

struct SearchUsersResponse: Codable {
    let users: [CloudUser]
}

struct FriendsResponse: Codable {
    let friends: [CloudUser]
}

struct ConversationsResponse: Codable {
    let conversations: [CloudConversation]
}

struct ConversationResponse: Codable {
    let conversation: CloudConversation
}

struct MessagesResponse: Codable {
    let messages: [CloudMessage]
}

struct SingleMessageResponse: Codable {
    let message: CloudMessage
}

struct CloudUserResponse: Codable {
    let user: CloudUser
}

struct AcceptFriendResponse: Codable {
    let ok: Bool?
    let autoAccepted: Bool?
    let friend: CloudUser?
    let conversationId: String?
}

struct OpenDMLResponse: Codable {
    let conversation: CloudConversation
}

enum CloudRealtimeEvent: Equatable {
    case ready(userId: String)
    case newMessage(CloudMessage)
    case friendRequest(FriendRequestItem)
    case friendRequestUpdate(FriendRequestsPayload)
    case friendAccepted(conversationId: String?)
    case conversationAdded(conversationId: String)
    case pong
    case ignored

    static func parse(from data: Data) -> CloudRealtimeEvent {
        guard
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let type = obj["type"] as? String
        else { return .ignored }

        switch type {
        case "ready":
            return .ready(userId: (obj["userId"] as? String) ?? "")
        case "new_message":
            guard
                let dict = obj["message"] as? [String: Any],
                let payload = try? JSONSerialization.data(withJSONObject: dict),
                let message = try? JSONDecoder().decode(CloudMessage.self, from: payload)
            else { return .ignored }
            return .newMessage(message)
        case "friend_request":
            guard
                let dict = obj["request"] as? [String: Any],
                let payload = try? JSONSerialization.data(withJSONObject: dict),
                let item = try? JSONDecoder().decode(FriendRequestItem.self, from: payload)
            else { return .ignored }
            return .friendRequest(item)
        case "friend_request_update":
            guard
                let dict = obj["payload"] as? [String: Any],
                let payload = try? JSONSerialization.data(withJSONObject: dict),
                let value = try? JSONDecoder().decode(FriendRequestsPayload.self, from: payload)
            else { return .ignored }
            return .friendRequestUpdate(value)
        case "friend_accepted":
            return .friendAccepted(conversationId: obj["conversationId"] as? String)
        case "conversation_added":
            guard let cid = obj["conversationId"] as? String else { return .ignored }
            return .conversationAdded(conversationId: cid)
        case "pong":
            return .pong
        default:
            return .ignored
        }
    }
}

enum CloudChatReducer {
    /// 按消息 id 去重并按 createdAt 升序合并，用于处理「HTTP 发送响应」与「WS 广播回声」同时到达的情况。
    static func merging(_ incoming: [CloudMessage], into current: [CloudMessage]) -> [CloudMessage] {
        guard !incoming.isEmpty else { return current.sorted { $0.createdAt < $1.createdAt } }
        var map: [String: CloudMessage] = [:]
        for m in current { map[m.id] = m }
        for m in incoming { map[m.id] = m }
        return map.values.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt { return lhs.id < rhs.id }
            return lhs.createdAt < rhs.createdAt
        }
    }
}
