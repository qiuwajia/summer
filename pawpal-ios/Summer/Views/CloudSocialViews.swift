import SwiftUI

struct CloudAuthView: View {
    @EnvironmentObject var cloud: CloudChatStore
    let openServerSettings: () -> Void

    @State private var isRegister = false
    @State private var email = ""
    @State private var password = ""
    @State private var nickname = ""
    @State private var avatarEmoji = "🐶"

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 12) {
                        ZStack {
                            LinearGradient(colors: [Theme.coral, Theme.orangeDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
                            Text("🐾").font(.system(size: 42))
                        }
                        .frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 24))
                        .padding(.top, 34)
                        Text("连接真实的养狗圈子").font(.system(size: 23, weight: .heavy)).foregroundColor(Theme.ink)
                        Text("登录或注册 Summer 账号，和其他家长互加好友、\n发起单聊或创建遛狗群，消息实时送达。")
                            .font(.system(size: 13)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
                    }

                    VStack(spacing: 14) {
                        Picker("模式", selection: $isRegister) {
                            Text("登录").tag(false)
                            Text("注册新账号").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("cloud-auth-mode")

                        VStack(spacing: 12) {
                            if isRegister {
                                TextField("你的昵称（例如：可乐麻麻）", text: $nickname)
                                    .padding(12).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 12))
                                    .accessibilityIdentifier("cloud-nickname-field")
                            }
                            TextField("邮箱地址", text: $email)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .padding(12).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 12))
                                .accessibilityIdentifier("cloud-email-field")
                            SecureField("密码（至少 6 位）", text: $password)
                                .padding(12).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 12))
                                .accessibilityIdentifier("cloud-password-field")
                        }

                        Button(action: submit) {
                            Group {
                                if cloud.isLoading {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(isRegister ? "注册并进入" : "登录 Summer")
                                        .font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                                }
                            }
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(LinearGradient(colors: [Theme.coral, Theme.orangeDeep], startPoint: .leading, endPoint: .trailing))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .disabled(cloud.isLoading)
                        .accessibilityIdentifier("cloud-auth-submit")
                    }
                    .padding(20).background(.white).clipShape(RoundedRectangle(cornerRadius: 22))
                    .padding(.horizontal, 18)

                    VStack(spacing: 8) {
                        Text("聊天服务器：\(cloud.baseURLString)")
                            .font(.system(size: 11.5)).foregroundColor(Theme.muted)
                        Button(action: openServerSettings) {
                            Text("修改服务器地址").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.orangeDeep)
                        }
                        .accessibilityIdentifier("auth-change-server-btn")
                    }
                    .padding(.bottom, 40)
                }
            }
        }
    }

    private func submit() {
        Task {
            if isRegister {
                await cloud.register(email: email, password: password, nickname: nickname.isEmpty ? String(email.prefix(6)) : nickname, avatarEmoji: avatarEmoji)
            } else {
                await cloud.login(email: email, password: password)
            }
        }
    }
}

struct CloudServerSettingsSheet: View {
    @EnvironmentObject var cloud: CloudChatStore
    @Environment(\.dismiss) var dismiss
    @State private var urlText = ""
    @State private var localHint: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("聊天服务器地址") {
                    TextField("http://192.168.x.x:8787", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .accessibilityIdentifier("server-url-input")
                    Button("保存并重新连接") {
                        if cloud.updateServerURL(urlText) {
                            localHint = "已保存，正在重新连接实时通道"
                            Task { await cloud.refreshAll() }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { dismiss() }
                        } else {
                            localHint = "地址格式无效，请输入完整的 http:// 或 https:// 地址"
                        }
                    }
                    .accessibilityIdentifier("server-save-btn")
                    if let localHint {
                        Text(localHint).font(.system(size: 12)).foregroundColor(Theme.orangeDeep)
                    }
                }
                Section("连接说明") {
                    Text("模拟器默认连接 http://127.0.0.1:8787；真机需改成运行后端电脑的局域网 IP（例如 http://192.168.50.91:8787），并保证手机与该电脑在同一 Wi-Fi 下、首次弹窗时允许「本地网络」权限。")
                        .font(.system(size: 12.5)).foregroundColor(Theme.ink2)
                    Text("当前实时状态：\(cloud.isSocketConnected ? "WebSocket 已连接" : "未连接")")
                        .font(.system(size: 12.5))
                }
                if let user = cloud.currentUser {
                    Section("当前账号") {
                        LabeledContent("昵称", value: user.nickname)
                        if let email = user.email {
                            LabeledContent("邮箱", value: email)
                        }
                        Button("退出当前账号", role: .destructive) {
                            Task {
                                await cloud.logout()
                                dismiss()
                            }
                        }
                        .accessibilityIdentifier("cloud-logout-btn")
                    }
                }
            }
            .navigationTitle("聊天服务器与账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .accessibilityIdentifier("server-close-btn")
                }
            }
            .onAppear { urlText = cloud.baseURLString }
        }
    }
}

struct CloudFriendSearchSheet: View {
    @EnvironmentObject var cloud: CloudChatStore
    @Environment(\.dismiss) var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    TextField("搜索昵称或邮箱", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(Color(hex: "F3F0EA")).clipShape(Capsule())
                        .onChange(of: query) { _, newValue in
                            Task { await cloud.searchUsers(query: newValue) }
                        }
                        .accessibilityIdentifier("user-search-field")
                    if query.isEmpty {
                        ProgressView().opacity(0)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8)

                List {
                    ForEach(cloud.searchResults) { user in
                        HStack(spacing: 12) {
                            GradientAvatar(emoji: user.avatarEmoji, colors: ["BFE9FF", "7CC4F5"], size: 42)
                            Text(user.nickname).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                            Spacer()
                            actionButton(for: user)
                        }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("添加狗友")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .accessibilityIdentifier("user-search-close")
                }
            }
            .task { await cloud.searchUsers(query: "") }
        }
    }

    @ViewBuilder
    private func actionButton(for user: CloudUser) -> some View {
        switch user.relation {
        case "friend":
            Text("已是好友").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.green)
        case "outgoing":
            Text("已申请").font(.system(size: 12)).foregroundColor(Theme.muted)
        case "incoming":
            Button("同意申请") {
                if let rid = user.requestId {
                    Task { await cloud.acceptFriendRequest(id: rid) }
                }
            }
            .font(.system(size: 12, weight: .bold)).foregroundColor(.white)
            .padding(.horizontal, 10).padding(.vertical, 6).background(Theme.orange).clipShape(Capsule())
        default:
            Button("加好友") {
                Task { await cloud.sendFriendRequest(to: user.id) }
            }
            .font(.system(size: 12, weight: .bold)).foregroundColor(Theme.orangeDeep)
            .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.orangeSoft).clipShape(Capsule())
            .accessibilityIdentifier("send-friend-req-\(user.nickname)")
        }
    }
}

struct CloudCreateGroupSheet: View {
    @EnvironmentObject var cloud: CloudChatStore
    @Environment(\.dismiss) var dismiss
    /// 创建成功回调：由外层消息主页负责关闭弹窗与导航，避免弹窗关闭动画与导航栈 push 竞态
    var onCreated: (String) -> Void = { _ in }

    @State private var groupTitle = ""
    @State private var selectedIds: Set<String> = []
    @State private var creating = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("给群起个名字，例如：周末滨江遛狗局", text: $groupTitle)
                    .padding(12).background(Color(hex: "F3F0EA")).clipShape(RoundedRectangle(cornerRadius: 12))
                    .submitLabel(.done)
                    .onSubmit { dismissKeyboard() }
                    .padding(16)
                    .accessibilityIdentifier("group-name-field")

                if cloud.friends.isEmpty {
                    VStack(spacing: 10) {
                        Text("建群需要先添加好友").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                        Text("请先在「添加狗友」中与其他家长互加好友").font(.system(size: 12)).foregroundColor(Theme.muted)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    List(cloud.friends) { friend in
                        Button(action: { toggle(friend.id) }) {
                            HStack(spacing: 12) {
                                GradientAvatar(emoji: friend.avatarEmoji, colors: ["FFD08A", "FF9A5B"], size: 40)
                                Text(friend.nickname).font(.system(size: 15)).foregroundColor(Theme.ink)
                                Spacer()
                                Image(systemName: selectedIds.contains(friend.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(selectedIds.contains(friend.id) ? Theme.orange : Theme.muted)
                            }
                        }
                    }
                    .listStyle(.plain)
                }

                Button(action: create) {
                    Text(creating ? "正在创建..." : "创建群聊（已选 \(selectedIds.count) 人）")
                        .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(canCreate ? Theme.orange : Theme.muted.opacity(0.4))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(!canCreate || creating)
                .padding(.horizontal, 16).padding(.bottom, 14)
                .accessibilityIdentifier("group-create-btn")
            }
            .navigationTitle("新建群聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .task { await cloud.refreshFriends() }
        }
    }

    private var canCreate: Bool {
        !groupTitle.trimmingCharacters(in: .whitespaces).isEmpty && !selectedIds.isEmpty
    }

    private func toggle(_ id: String) {
        if selectedIds.contains(id) { selectedIds.remove(id) } else { selectedIds.insert(id) }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func create() {
        guard canCreate else { return }
        creating = true
        let members = Array(selectedIds)
        dismissKeyboard()
        Task { @MainActor in
            if let cid = await cloud.createGroup(title: groupTitle, memberIds: members) {
                onCreated(cid)
            }
            creating = false
        }
    }
}
