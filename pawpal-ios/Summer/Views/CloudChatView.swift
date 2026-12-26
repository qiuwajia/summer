import SwiftUI

struct CloudChatView: View {
    @EnvironmentObject var cloud: CloudChatStore
    @EnvironmentObject var app: AppState
    let conversationId: String

    @State private var draft = ""
    @State private var sending = false
    @State private var showGroupInfo = false

    private var messages: [CloudMessage] {
        cloud.messagesByConversation[conversationId] ?? []
    }

    private var conversation: CloudConversation? {
        cloud.conversations.first { $0.id == conversationId }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if messages.isEmpty {
                            Text("还没有聊天记录\n说一句「周末一起遛狗吗？」开启对话吧 🐾")
                                .font(.system(size: 12.5)).foregroundColor(Theme.muted)
                                .multilineTextAlignment(.center).padding(.top, 50)
                        }
                        ForEach(messages) { msg in
                            bubbleRow(msg)
                                .id(msg.id)
                        }
                    }
                    .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 12)
                }
                .background(Theme.bg)
                .onChange(of: messages.last?.id) { _, _ in
                    if let last = messages.last {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
                .onAppear {
                    if let last = messages.last {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            composer
        }
        .background(Theme.bg)
        .navigationTitle(conversation?.title ?? "聊天")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if let conv = conversation, conv.isGroup {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { showGroupInfo = true }) {
                        Image(systemName: "person.3")
                            .foregroundColor(Theme.ink)
                    }
                    .accessibilityIdentifier("group-info-btn")
                }
            }
        }
        .task {
            cloud.activeConversationId = conversationId
            await cloud.loadMessages(conversationId: conversationId)
            await cloud.markRead(conversationId: conversationId)
            await cloud.refreshConversations()
        }
        .onDisappear {
            if cloud.activeConversationId == conversationId {
                cloud.activeConversationId = nil
            }
        }
        .sheet(isPresented: $showGroupInfo) {
            if let conv = conversation {
                CloudGroupInfoSheet(conversation: conv)
            }
        }
    }

    private func bubbleRow(_ msg: CloudMessage) -> some View {
        let isMine = msg.isMine(currentUserId: cloud.currentUser?.id)
        return HStack(alignment: .top, spacing: 8) {
            if isMine {
                Spacer(minLength: 46)
                bubbleContent(msg, isMine: true)
            } else {
                ZStack {
                    Theme.orangeSoft
                    Text(msg.senderEmoji).font(.system(size: 17))
                }
                .frame(width: 34, height: 34).clipShape(Circle())
                bubbleContent(msg, isMine: false)
                Spacer(minLength: 46)
            }
        }
    }

    private func bubbleContent(_ msg: CloudMessage, isMine: Bool) -> some View {
        VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
            if !isMine, conversation?.isGroup == true {
                Text(msg.senderName).font(.system(size: 11, weight: .medium)).foregroundColor(Theme.muted)
            }
            Text(msg.body)
                .font(.system(size: 14.5))
                .foregroundColor(isMine ? .white : Theme.ink)
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(isMine ? AnyShapeStyle(LinearGradient(colors: [Theme.coral, Theme.orange], startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(Color.white))
                .clipShape(RoundedRectangle(cornerRadius: 17))
            Text(msg.formattedTime).font(.system(size: 10)).foregroundColor(Theme.muted)
        }
        .accessibilityIdentifier(isMine ? "cloud-msg-mine" : "cloud-msg-other")
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("发条消息...", text: $draft)
                .font(.system(size: 14.5)).padding(.horizontal, 15).frame(height: 40)
                .background(Color(hex: "F3F0EA")).clipShape(Capsule())
                .submitLabel(.send)
                .onSubmit { sendDraft() }
                .accessibilityIdentifier("cloud-chat-input")
            Button(action: sendDraft) {
                Group {
                    if sending {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "paperplane.fill").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                    }
                }
                .frame(width: 40, height: 40).background(draft.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.muted.opacity(0.5) : Theme.orange).clipShape(Circle())
            }
            .disabled(sending || draft.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityIdentifier("cloud-chat-send")
        }
        .padding(.horizontal, 14).padding(.vertical, 10).background(.white)
    }

    private func sendDraft() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, !sending else { return }
        sending = true
        Task {
            let ok = await cloud.sendMessage(conversationId: conversationId, body: text)
            if ok {
                draft = ""
                app.track("sendChat")
            }
            sending = false
        }
    }
}

struct CloudGroupInfoSheet: View {
    @Environment(\.dismiss) var dismiss
    let conversation: CloudConversation

    var body: some View {
        NavigationStack {
            List {
                Section("群聊信息") {
                    HStack {
                        Text("群名称")
                        Spacer()
                        Text(conversation.title).foregroundColor(Theme.muted)
                    }
                    HStack {
                        Text("群成员")
                        Spacer()
                        Text("\(conversation.memberCount) 人").foregroundColor(Theme.muted)
                    }
                }
                Section("成员列表") {
                    ForEach(conversation.members) { m in
                        HStack(spacing: 12) {
                            GradientAvatar(emoji: m.avatarEmoji, colors: ["FFD08A", "FF9A5B"], size: 36)
                            Text(m.nickname).font(.system(size: 14.5)).foregroundColor(Theme.ink)
                            if m.id == conversation.ownerId {
                                Text("群主").font(.system(size: 11)).foregroundColor(Theme.orangeDeep)
                                    .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.orangeSoft).clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            .navigationTitle("群聊详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
