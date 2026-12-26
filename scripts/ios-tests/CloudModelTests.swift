import Foundation

func expectCloud(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(("✘ " + message + "\n").data(using: .utf8)!)
        exit(1)
    }
    print("✔ " + message)
}

@main
struct CloudModelTests {
    static func main() throws {
        // 1. 会话 DTO 解码（含 lastMessage 嵌套与 group/dm 两种 kind）
        let convJSON = """
        {
          "id": "c1", "kind": "group", "title": "周末滨江遛狗群", "emoji": "🐾",
          "ownerId": "u1", "peer": null, "memberCount": 3,
          "members": [{"id":"u1","nickname":"小明","avatarEmoji":"🐕"}],
          "unreadCount": 2,
          "lastMessage": {"id":"m9","conversationId":"c1","senderId":"u2","senderName":"小红","senderEmoji":"🦮","body":"北门见！","createdAt":1798248000123},
          "createdAt": 1798247000000, "lastMessageAt": 1798248000123
        }
        """.data(using: .utf8)!
        let conv = try JSONDecoder().decode(CloudConversation.self, from: convJSON)
        expectCloud(conv.isGroup && conv.unreadCount == 2 && conv.subtitleText.contains("小红：北门见！"), "群会话 JSON 解码与副标题生成正确")

        // 2. 消息归属判断与时间格式化
        expectCloud(conv.lastMessage!.isMine(currentUserId: "u2") && !conv.lastMessage!.isMine(currentUserId: "u1"), "消息 isMine 判断正确")

        // 3. WebSocket 事件解析
        let msgEvent = Data("""
        {"type":"new_message","message":{"id":"m1","conversationId":"c1","senderId":"u2","senderName":"小红","senderEmoji":"🐕","body":"实时消息","createdAt":1798248001000}}
        """.utf8)
        if case .newMessage(let m) = CloudRealtimeEvent.parse(from: msgEvent) {
            expectCloud(m.body == "实时消息" && m.conversationId == "c1", "WS new_message 事件解析正确")
        } else {
            expectCloud(false, "WS new_message 事件解析失败")
        }

        let friendEvent = Data("""
        {"type":"friend_request","request":{"id":"fr1","user":{"id":"u9","nickname":"新狗友","avatarEmoji":"🐶"},"createdAt":1798248002000}}
        """.utf8)
        if case .friendRequest(let item) = CloudRealtimeEvent.parse(from: friendEvent) {
            expectCloud(item.user.nickname == "新狗友" && item.id == "fr1", "WS friend_request 事件解析正确")
        } else {
            expectCloud(false, "WS friend_request 事件解析失败")
        }

        let updateEvent = Data("""
        {"type":"friend_request_update","payload":{"incoming":[],"outgoing":[{"id":"fr2","user":{"id":"u8","nickname":"等待中","avatarEmoji":"🐶"},"createdAt":123}]}}
        """.utf8)
        if case .friendRequestUpdate(let payload) = CloudRealtimeEvent.parse(from: updateEvent) {
            expectCloud(payload.incoming.isEmpty && payload.outgoing.count == 1, "WS friend_request_update 事件解析正确")
        } else {
            expectCloud(false, "WS friend_request_update 事件解析失败")
        }

        expectCloud(CloudRealtimeEvent.parse(from: Data("{\"type\":\"pong\"}".utf8)) == .pong, "WS pong 事件解析正确")
        expectCloud(CloudRealtimeEvent.parse(from: Data("not json".utf8)) == .ignored, "非法 WS 帧安全忽略")

        // 4. 消息合并去重与乱序排序（HTTP 响应 + WS 广播回声不会重复上屏）
        let base = try JSONDecoder().decode(CloudMessage.self, from: conv.lastMessage!.jsonData())
        let dup = CloudMessage(id: base.id, conversationId: base.conversationId, senderId: base.senderId, senderName: base.senderName, senderEmoji: base.senderEmoji, body: base.body, createdAt: base.createdAt)
        let older = CloudMessage(id: "m0", conversationId: base.conversationId, senderId: base.senderId, senderName: base.senderName, senderEmoji: base.senderEmoji, body: "更早一条", createdAt: base.createdAt - 1000)
        let merged = CloudChatReducer.merging([dup, older], into: [base])
        expectCloud(merged.count == 2 && merged.first?.id == "m0", "HTTP 与 WS 同 id 消息合并去重并按时间升序排列正确")

        // 5. 服务器地址与 WebSocket URL 解析
        expectCloud(CloudEndpointResolver.normalizedBaseURLString("192.168.50.91:8787/") == "http://192.168.50.91:8787", "无协议头局域网地址自动补 http:// 并去掉末尾斜杠")
        expectCloud(CloudEndpointResolver.normalizedBaseURLString("ftp://example.com") == nil, "非法协议地址被拒绝")
        let wsURL = CloudEndpointResolver.webSocketURL(baseURLString: "https://chat.example.com/api-root", token: "tok abc")?.absoluteString
        expectCloud(wsURL == "wss://chat.example.com/api-root/ws?token=tok%20abc", "https 自动映射 wss 且 token 查询参数编码正确: \(wsURL ?? "nil")")

        print("全部云端聊天模型与 URL 解析测试通过 ✅")
    }
}

private extension Encodable {
    func jsonData() throws -> Data {
        try JSONEncoder().encode(self)
    }
}
