import Foundation
import Combine

@MainActor
final class CloudChatStore: ObservableObject {
    @Published private(set) var currentUser: CloudUser?
    @Published var conversations: [CloudConversation] = []
    @Published var friends: [CloudUser] = []
    @Published var friendRequests: FriendRequestsPayload = .empty
    @Published var searchResults: [CloudUser] = []
    @Published var messagesByConversation: [String: [CloudMessage]] = [:]
    @Published var isLoading = false
    @Published var isSocketConnected = false
    @Published var errorMessage: String?
    @Published var infoMessage: String?
    @Published var activeConversationId: String?
    @Published var presentedConversationId: String?
    @Published var baseURLString: String

    private let keychain = KeychainTokenStore()
    private let api: CloudAPIClient
    private let socket = RealtimeSocketClient()
    private var token: String?
    private let defaults = UserDefaults.standard
    private let baseURLDefaultsKey = "summer_cloud_base_url_v1"
    private var didRunUITestBootstrap = false

    var isLoggedIn: Bool { currentUser != nil && token != nil }
    var totalUnreadCount: Int { conversations.reduce(0) { $0 + $1.unreadCount } }
    var incomingRequestCount: Int { friendRequests.incoming.count }

    struct OkResponse: Codable { let ok: Bool? }

    init() {
        let saved = defaults.string(forKey: baseURLDefaultsKey)
        var initialBase = saved?.isEmpty == false ? saved! : CloudEndpointResolver.defaultBaseURLString()
        var initialToken = keychain.read()

        // UI 自动化/联调专用启动参数（不影响正常启动的用户）
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-cloudServerURL"), idx + 1 < args.count,
           let normalized = CloudEndpointResolver.normalizedBaseURLString(args[idx + 1]) {
            initialBase = normalized
        }
        if args.contains("-cloudAutoLoginEmail") {
            initialToken = nil
            keychain.delete()
        }

        self.baseURLString = initialBase
        self.api = CloudAPIClient(baseURLString: initialBase)
        self.token = initialToken

        socket.onConnectionChange = { [weak self] connected in
            self?.isSocketConnected = connected
        }
        socket.onEvent = { [weak self] event in
            self?.handleRealtimeEvent(event)
        }

        if initialToken != nil {
            Task { await restoreSession() }
        }
    }

    // MARK: - 登录 / 注册 / 登出

    func updateServerURL(_ raw: String) -> Bool {
        guard let normalized = CloudEndpointResolver.normalizedBaseURLString(raw) else {
            errorMessage = "地址格式不正确，示例：http://192.168.50.91:8787"
            return false
        }
        baseURLString = normalized
        defaults.set(normalized, forKey: baseURLDefaultsKey)
        api.baseURLString = normalized
        if let token {
            socket.connect(baseURLString: normalized, token: token)
        }
        return true
    }

    func login(email: String, password: String) async {
        let body = ["email": email.trimmingCharacters(in: .whitespaces), "password": password]
        await authenticate(path: "/api/v1/auth/login", body: body)
    }

    func register(email: String, password: String, nickname: String, avatarEmoji: String) async {
        struct RegisterBody: Encodable {
            let email: String
            let password: String
            let nickname: String
            let avatarEmoji: String
        }
        let body = RegisterBody(
            email: email.trimmingCharacters(in: .whitespaces),
            password: password,
            nickname: nickname.trimmingCharacters(in: .whitespaces),
            avatarEmoji: avatarEmoji
        )
        await authenticate(path: "/api/v1/auth/register", body: body)
    }

    private func authenticate<B: Encodable>(path: String, body: B) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let res: CloudAuthResponse = try await api.post(path, body: body, token: nil)
            token = res.token
            keychain.save(res.token)
            currentUser = res.user
            socket.connect(baseURLString: baseURLString, token: res.token)
            await refreshAll()
        } catch {
            handleError(error, fallback: "操作失败，请稍后重试")
        }
    }

    func logout() async {
        if let token {
            let _: OkResponse? = try? await api.postEmpty("/api/v1/auth/logout", token: token)
        }
        clearLocalSession()
    }

    private func clearLocalSession() {
        token = nil
        keychain.delete()
        socket.disconnect()
        currentUser = nil
        conversations = []
        friends = []
        friendRequests = .empty
        messagesByConversation = [:]
        searchResults = []
        activeConversationId = nil
        isSocketConnected = false
    }

    private func restoreSession() async {
        guard let token else { return }
        do {
            let res: CloudUserResponse = try await api.get("/api/v1/me", token: token)
            currentUser = res.user
            socket.connect(baseURLString: baseURLString, token: token)
            await refreshAll()
        } catch let err as CloudAPIError where err.statusCode == 401 {
            clearLocalSession()
        } catch {
            // 服务器暂时连不上时保留登录界面外的重试入口，但不清掉钥匙串
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "无法连接服务器"
        }
    }

    // MARK: - 数据拉取

    func refreshAll() async {
        guard token != nil else { return }
        async let c: () = refreshConversations()
        async let f: () = refreshFriends()
        async let r: () = refreshFriendRequests()
        _ = await (c, f, r)
    }

    func refreshConversations() async {
        guard let token else { return }
        do {
            let res: ConversationsResponse = try await api.get("/api/v1/conversations", token: token)
            conversations = res.conversations
            NSLog("[CloudChat] refreshConversations OK count=\(res.conversations.count)")
        } catch {
            NSLog("[CloudChat] refreshConversations FAILED: \(error.localizedDescription)")
            handleErrorSilentlyForAuth(error)
        }
    }

    func refreshFriends() async {
        guard let token else { return }
        do {
            let res: FriendsResponse = try await api.get("/api/v1/friends", token: token)
            friends = res.friends
        } catch {
            handleErrorSilentlyForAuth(error)
        }
    }

    func refreshFriendRequests() async {
        guard let token else { return }
        do {
            friendRequests = try await api.get("/api/v1/friend-requests", token: token)
        } catch {
            handleErrorSilentlyForAuth(error)
        }
    }

    func searchUsers(query: String) async {
        guard let token else { return }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        do {
            let res: SearchUsersResponse = try await api.get("/api/v1/users/search?q=\(encoded)", token: token)
            searchResults = res.users
        } catch {
            handleError(error, fallback: "搜索失败")
        }
    }

    // MARK: - 好友关系

    func sendFriendRequest(to userId: String) async {
        struct Body: Encodable { let userId: String }
        guard let token else { return }
        do {
            struct SendReqResponse: Codable {
                let autoAccepted: Bool?
                let conversationId: String?
            }
            let res: SendReqResponse = try await api.post("/api/v1/friend-requests", body: Body(userId: userId), token: token)
            if res.autoAccepted == true {
                infoMessage = "已和对方互加为好友 🎉"
                await refreshFriends()
                await refreshConversations()
            } else {
                infoMessage = "好友申请已发出"
            }
            await searchUsers(query: "")
            await refreshFriendRequests()
        } catch {
            handleError(error, fallback: "发送好友申请失败")
        }
    }

    func acceptFriendRequest(id: String) async -> String? {
        guard let token else { return nil }
        do {
            let res: AcceptFriendResponse = try await api.postEmpty("/api/v1/friend-requests/\(id)/accept", token: token)
            await refreshFriendRequests()
            await refreshFriends()
            await refreshConversations()
            return res.conversationId
        } catch {
            handleError(error, fallback: "处理好友申请失败")
            return nil
        }
    }

    func rejectFriendRequest(id: String) async {
        guard let token else { return }
        do {
            let _: OkResponse = try await api.postEmpty("/api/v1/friend-requests/\(id)/reject", token: token)
            await refreshFriendRequests()
        } catch {
            handleError(error, fallback: "操作失败")
        }
    }

    // MARK: - 会话与消息

    func openDM(with userId: String) async -> String? {
        struct Body: Encodable { let userId: String }
        guard let token else { return nil }
        do {
            let res: OpenDMLResponse = try await api.post("/api/v1/conversations/dm", body: Body(userId: userId), token: token)
            upsertConversationLocally(res.conversation)
            await refreshConversations()
            return res.conversation.id
        } catch {
            handleError(error, fallback: "无法打开私聊")
            return nil
        }
    }

    func createGroup(title: String, memberIds: [String]) async -> String? {
        struct Body: Encodable {
            let title: String
            let memberIds: [String]
        }
        guard let token else { return nil }
        do {
            let res: ConversationResponse = try await api.post(
                "/api/v1/conversations/group",
                body: Body(title: title, memberIds: memberIds),
                token: token
            )
            upsertConversationLocally(res.conversation)
            await refreshConversations()
            return res.conversation.id
        } catch {
            handleError(error, fallback: "建群失败")
            return nil
        }
    }

    func loadMessages(conversationId: String) async {
        guard let token else { return }
        do {
            let res: MessagesResponse = try await api.get("/api/v1/conversations/\(conversationId)/messages?limit=100", token: token)
            let merged = CloudChatReducer.merging(res.messages, into: messagesByConversation[conversationId] ?? [])
            messagesByConversation[conversationId] = merged
        } catch {
            handleError(error, fallback: "加载消息失败")
        }
    }

    func markRead(conversationId: String) async {
        guard let token else { return }
        if let idx = conversations.firstIndex(where: { $0.id == conversationId }) {
            conversations[idx].unreadCount = 0
        }
        do {
            let _: OkResponse = try await api.postEmpty("/api/v1/conversations/\(conversationId)/read", token: token)
        } catch {
            // 已读上报失败不影响聊天主流程
        }
    }

    func sendMessage(conversationId: String, body: String) async -> Bool {
        struct Body: Encodable { let body: String }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let token else { return false }
        do {
            let res: SingleMessageResponse = try await api.post(
                "/api/v1/conversations/\(conversationId)/messages",
                body: Body(body: trimmed),
                token: token
            )
            let existing = messagesByConversation[conversationId] ?? []
            messagesByConversation[conversationId] = CloudChatReducer.merging([res.message], into: existing)
            updateLocalConversationLastMessage(conversationId: conversationId, message: res.message)
            return true
        } catch {
            handleError(error, fallback: "发送失败，请重试")
            return false
        }
    }

    private func updateLocalConversationLastMessage(conversationId: String, message: CloudMessage) {
        guard let idx = conversations.firstIndex(where: { $0.id == conversationId }) else {
            Task { await refreshConversations() }
            return
        }
        conversations[idx].lastMessage = message
        sortConversationsLocally()
    }

    private func sortConversationsLocally() {
        conversations.sort { a, b in
            let ta = a.lastMessageAt > 0 ? a.lastMessageAt : a.createdAt
            let tb = b.lastMessageAt > 0 ? b.lastMessageAt : b.createdAt
            return ta > tb
        }
    }

    // MARK: - 实时事件处理

    private func handleRealtimeEvent(_ event: CloudRealtimeEvent) {
        switch event {
        case .ready, .pong, .ignored:
            isSocketConnected = true
        case .newMessage(let message):
            let existing = messagesByConversation[message.conversationId] ?? []
            messagesByConversation[message.conversationId] = CloudChatReducer.merging([message], into: existing)
            updateLocalConversationLastMessage(conversationId: message.conversationId, message: message)

            let isMine = message.isMine(currentUserId: currentUser?.id)
            if activeConversationId == message.conversationId {
                Task { await self.markRead(conversationId: message.conversationId) }
            } else if !isMine, let idx = conversations.firstIndex(where: { $0.id == message.conversationId }) {
                conversations[idx].unreadCount += 1
            }
        case .friendRequest(let item):
            infoMessage = "🐾 收到 \(item.user.nickname) 的好友申请"
            Task { await self.refreshFriendRequests() }
        case .friendRequestUpdate(let payload):
            friendRequests = payload
        case .friendAccepted:
            Task {
                await self.refreshFriends()
                await self.refreshConversations()
                await self.refreshFriendRequests()
            }
        case .conversationAdded:
            Task { await self.refreshConversations() }
        }
    }

    // MARK: - 错误处理

    private func upsertConversationLocally(_ conv: CloudConversation) {
        if let idx = conversations.firstIndex(where: { $0.id == conv.id }) {
            conversations[idx] = conv
        } else {
            conversations.append(conv)
        }
        sortConversationsLocally()
    }

    private func handleErrorSilentlyForAuth(_ error: Error) {
        if let e = error as? CloudAPIError, e.statusCode == 401 {
            clearLocalSession()
        }
    }

    private func handleError(_ error: Error, fallback: String) {
        if let e = error as? CloudAPIError {
            if e.statusCode == 401 {
                clearLocalSession()
            }
            errorMessage = e.message
        } else {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? fallback
        }
    }

    // MARK: - 自动化联调入口（仅在传入特定启动参数时触发）

    func runUITestBootstrapIfNeeded() async {
        guard !didRunUITestBootstrap else { return }
        didRunUITestBootstrap = true
        let args = ProcessInfo.processInfo.arguments

        func argValue(_ flag: String) -> String? {
            guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }

        guard let email = argValue("-cloudAutoLoginEmail"),
              let password = argValue("-cloudAutoLoginPassword") else {
            return
        }

        // 若同时指定昵称且自动注册模式开启，先尝试注册；邮箱已存在则回退登录
        if let nickname = argValue("-cloudAutoRegisterNickname") {
            await register(email: email, password: password, nickname: nickname, avatarEmoji: argValue("-cloudAutoAvatarEmoji") ?? "🐶")
        }
        if !isLoggedIn {
            await login(email: email, password: password)
        }
        if !isLoggedIn {
            await register(email: email, password: password, nickname: nicknameFromEmail(email), avatarEmoji: "🐶")
        }

        // 可选：自动进入某个会话并发送一条真实测试消息（双模拟器互发验证用）
        if let openTitle = argValue("-cloudAutoOpenTitle") {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let target = conversations.first(where: { $0.title.contains(openTitle) }) {
                activeConversationId = target.id
                presentedConversationId = target.id
            }
        }
        if let sendText = argValue("-cloudAutoSendText"), let cid = activeConversationId {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            _ = await sendMessage(conversationId: cid, body: sendText)
        }
    }

    private func nicknameFromEmail(_ email: String) -> String {
        let name = email.components(separatedBy: "@").first ?? "狗友"
        return String(name.prefix(12))
    }
}
