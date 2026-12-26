import SwiftUI

enum CloudHubSheet: Identifiable {
    case searchFriends
    case createGroup
    case serverSettings
    var id: Int { hashValue }
}

struct MessagesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cloud: CloudChatStore

    @State private var selectedTab = 0
    @State private var activeSheet: CloudHubSheet?
    @State private var pendingConversationAfterSheet: String?

    var body: some View {
        NavigationStack {
            Group {
                if cloud.isLoggedIn {
                    hubContent
                        .toolbar(.hidden, for: .navigationBar)
                } else {
                    CloudAuthView(openServerSettings: { activeSheet = .serverSettings })
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
            .navigationDestination(item: Binding(
                get: { cloud.presentedConversationId },
                set: { cloud.presentedConversationId = $0 }
            )) { convId in
                CloudChatView(conversationId: convId)
                    .environmentObject(cloud)
                    .environmentObject(app)
            }
        }
        .sheet(item: $activeSheet) { item in
            Group {
                switch item {
                case .searchFriends:
                    CloudFriendSearchSheet()
                case .createGroup:
                    CloudCreateGroupSheet { cid in
                        activeSheet = nil
                        pendingConversationAfterSheet = cid
                    }
                case .serverSettings:
                    CloudServerSettingsSheet()
                }
            }
            .environmentObject(cloud)
        }
        .overlay(alignment: .top) {
            if let info = cloud.infoMessage {
                Text(info)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.ink.opacity(0.92))
                    .clipShape(Capsule())
                    .padding(.top, 8)
                    .transition(.opacity)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            if cloud.infoMessage == info { cloud.infoMessage = nil }
                        }
                    }
            }
        }
        .onChange(of: activeSheet) { _, newValue in
            guard newValue == nil, let pending = pendingConversationAfterSheet else { return }
            pendingConversationAfterSheet = nil
            Task { @MainActor in
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                try? await Task.sleep(nanoseconds: 500_000_000)
                cloud.presentedConversationId = pending
            }
        }
        .alert("提示", isPresented: Binding(
            get: { cloud.errorMessage != nil },
            set: { if !$0 { cloud.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { cloud.errorMessage = nil }
        } message: {
            Text(cloud.errorMessage ?? "")
        }
    }

    private var hubContent: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("消息").font(.system(size: 26, weight: .heavy)).foregroundColor(Theme.ink)
                        HStack(spacing: 5) {
                            Circle().fill(cloud.isSocketConnected ? Theme.green : Theme.muted).frame(width: 7, height: 7)
                            Text(cloud.isSocketConnected ? "实时已连接 · \(cloud.currentUser?.nickname ?? "")" : "实时通道连接中...")
                                .font(.system(size: 11.5)).foregroundColor(Theme.muted)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button(action: { activeSheet = .serverSettings }) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Theme.ink2)
                            .frame(width: 36, height: 36).background(.white).clipShape(Circle())
                    }
                    .accessibilityIdentifier("cloud-hub-settings-btn")
                    Menu {
                        Button(action: { activeSheet = .searchFriends }) {
                            Label("搜索 / 添加狗友", systemImage: "person.badge.plus")
                        }
                        Button(action: { activeSheet = .createGroup }) {
                            Label("新建群聊", systemImage: "person.3")
                        }
                        Button(action: { activeSheet = .serverSettings }) {
                            Label("聊天服务器设置", systemImage: "server.rack")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36).background(Theme.orange).clipShape(Circle())
                    }
                    .accessibilityIdentifier("cloud-hub-plus-btn")
                }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 12)

                Picker("消息分类", selection: $selectedTab) {
                    Text("会话").tag(0)
                    Text("好友").tag(1)
                    Text(cloud.incomingRequestCount > 0 ? "申请(\(cloud.incomingRequestCount))" : "申请").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20).padding(.bottom, 12)
                .accessibilityIdentifier("cloud-hub-tabs")

                Group {
                    switch selectedTab {
                    case 0: conversationList
                    case 1: friendList
                    default: requestList
                    }
                }
            }
        }
    }

    private var conversationList: some View {
        ScrollView {
            if cloud.conversations.isEmpty {
                emptyView(icon: "bubble.left.and.bubble.right", title: "还没有会话", detail: "点上方「好友」找狗友发起私聊，或右上角 + 新建群聊")
                    .padding(.top, 60)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(cloud.conversations) { conv in
                        Button(action: { cloud.presentedConversationId = conv.id }) {
                            HStack(spacing: 12) {
                                ZStack(alignment: .topTrailing) {
                                    GradientAvatar(emoji: conv.emoji, colors: conv.isGroup ? ["FFD08A", "FF7A45"] : ["BFE9FF", "7CC4F5"], size: 50)
                                    if conv.unreadCount > 0 {
                                        Text("\(min(conv.unreadCount, 99))")
                                            .font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                                            .background(Color.red).clipShape(Capsule())
                                            .overlay(Capsule().stroke(Theme.bg, lineWidth: 2))
                                            .offset(x: 6, y: -6)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(conv.title).font(.system(size: 15, weight: .bold)).foregroundColor(Theme.ink).lineLimit(1)
                                        if conv.isGroup {
                                            Text("群").font(.system(size: 9, weight: .bold)).foregroundColor(Theme.orangeDeep)
                                                .padding(.horizontal, 5).padding(.vertical, 1).background(Theme.orangeSoft).clipShape(Capsule())
                                        }
                                        Spacer()
                                        if let last = conv.lastMessage {
                                            Text(last.formattedTime).font(.system(size: 11)).foregroundColor(Theme.muted)
                                        }
                                    }
                                    Text(conv.subtitleText).font(.system(size: 12.5)).foregroundColor(Theme.muted).lineLimit(1)
                                }
                            }
                            .padding(14)
                            .background(Theme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("cloud-conv-row-\(conv.id)")
                    }
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 90)
            }
        }
        .refreshable { await cloud.refreshAll() }
    }

    private var friendList: some View {
        ScrollView {
            if cloud.friends.isEmpty {
                VStack(spacing: 14) {
                    emptyView(icon: "person.2", title: "还没有云端好友", detail: "搜索已注册的狗友账号，发送好友申请，对方同意后就能聊天")
                    Button(action: { activeSheet = .searchFriends }) {
                        Text("搜索 / 添加狗友").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 22).padding(.vertical, 11).background(Theme.orange).clipShape(Capsule())
                    }
                    .accessibilityIdentifier("friends-add-empty-btn")
                }
                .padding(.top, 50)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(cloud.friends) { friend in
                        HStack(spacing: 12) {
                            GradientAvatar(emoji: friend.avatarEmoji, colors: ["FFD08A", "FF9A5B"], size: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(friend.nickname).font(.system(size: 15, weight: .bold)).foregroundColor(Theme.ink)
                                Text("已通过好友验证").font(.system(size: 11)).foregroundColor(Theme.muted)
                            }
                            Spacer()
                            Button(action: {
                                Task {
                                    if let cid = await cloud.openDM(with: friend.id) {
                                        cloud.presentedConversationId = cid
                                    }
                                }
                            }) {
                                Text("发消息").font(.system(size: 12.5, weight: .bold)).foregroundColor(Theme.orangeDeep)
                                    .padding(.horizontal, 13).padding(.vertical, 7).background(Theme.orangeSoft).clipShape(Capsule())
                            }
                            .accessibilityIdentifier("friend-dm-btn-\(friend.nickname)")
                        }
                        .padding(13).background(.white).clipShape(RoundedRectangle(cornerRadius: 15))
                    }
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 90)
            }
        }
        .refreshable { await cloud.refreshFriends() }
    }

    private var requestList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("收到的申请（\(cloud.friendRequests.incoming.count)）")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(Theme.ink2)
                    .padding(.horizontal, 18).padding(.top, 8)
                if cloud.friendRequests.incoming.isEmpty {
                    Text("暂无待处理的好友申请").font(.system(size: 12)).foregroundColor(Theme.muted).padding(.horizontal, 18)
                } else {
                    ForEach(cloud.friendRequests.incoming) { item in
                        HStack(spacing: 10) {
                            GradientAvatar(emoji: item.user.avatarEmoji, colors: ["D9C6FF", "A98BF0"], size: 42)
                            Text(item.user.nickname).font(.system(size: 14, weight: .bold)).foregroundColor(Theme.ink)
                            Spacer()
                            Button("拒绝") { Task { await cloud.rejectFriendRequest(id: item.id) } }
                                .font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.muted)
                                .padding(.horizontal, 10).padding(.vertical, 6).background(Color(hex: "F2EFE9")).clipShape(Capsule())
                            Button("同意") {
                                Task {
                                    if let cid = await cloud.acceptFriendRequest(id: item.id) {
                                        cloud.presentedConversationId = cid
                                    }
                                }
                            }
                            .font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.orange).clipShape(Capsule())
                            .accessibilityIdentifier("accept-request-btn-\(item.user.nickname)")
                        }
                        .padding(12).background(.white).clipShape(RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 16)
                    }
                }

                Text("我发出的申请（\(cloud.friendRequests.outgoing.count)）")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(Theme.ink2)
                    .padding(.horizontal, 18).padding(.top, 8)
                if cloud.friendRequests.outgoing.isEmpty {
                    Text("暂无发出的申请").font(.system(size: 12)).foregroundColor(Theme.muted).padding(.horizontal, 18)
                } else {
                    ForEach(cloud.friendRequests.outgoing) { item in
                        HStack(spacing: 12) {
                            GradientAvatar(emoji: item.user.avatarEmoji, colors: ["BFE9FF", "7CC4F5"], size: 40)
                            Text(item.user.nickname).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                            Spacer()
                            Text("等待对方同意").font(.system(size: 12)).foregroundColor(Theme.muted)
                        }
                        .padding(12).background(.white).clipShape(RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 100)
        }
        .refreshable { await cloud.refreshFriendRequests() }
    }

    private func emptyView(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 38)).foregroundColor(Theme.coral)
            Text(title).font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
            Text(detail).font(.system(size: 12.5)).foregroundColor(Theme.muted)
                .multilineTextAlignment(.center).padding(.horizontal, 32)
        }
    }
}
