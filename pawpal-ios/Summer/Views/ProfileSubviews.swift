import SwiftUI
import UserNotifications

// MARK: - 添加狗狗档案

struct AddDogSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var breed = ""
    @State private var age = "2岁"
    @State private var tagsText = "亲人, 爱跑"
    @State private var emoji = "🐕"
    private let emojis = ["🐕", "🐶", "🦮", "🐩", "🐺", "🦊"]

    var body: some View {
        NavigationStack {
            Form {
                Section("基础信息") {
                    TextField("狗狗名字（必填）", text: $name)
                        .accessibilityIdentifier("adddog-name")
                    TextField("品种（如 金毛 / 柯基 / 边牧）", text: $breed)
                        .accessibilityIdentifier("adddog-breed")
                    TextField("年龄（如 2岁）", text: $age)
                    TextField("性格标签（用逗号分隔）", text: $tagsText)
                }
                Section("头像表情") {
                    HStack(spacing: 14) {
                        ForEach(emojis, id: \.self) { item in
                            Button(action: { emoji = item }) {
                                Text(item).font(.system(size: 26))
                                    .frame(width: 42, height: 42)
                                    .background(emoji == item ? Theme.orangeSoft : Color.clear)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("我的狗狗档案") {
                    ForEach(app.myDogs) { dog in
                        HStack(spacing: 12) {
                            AvatarView(avatar: dog.avatar, size: 40, corner: 12)
                            VStack(alignment: .leading) {
                                Text(dog.name).font(.system(size: 14, weight: .semibold))
                                Text("\(dog.breed) · \(dog.age)").font(.system(size: 12)).foregroundColor(Theme.muted)
                            }
                            Spacer()
                            if app.myDogs.count > 1 {
                                Button(role: .destructive) {
                                    app.deleteDog(dog.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                    Text("档案保存在本机，会立即出现在发起遛狗和「我和狗狗 · 足迹」的狗狗选择中。至少保留一只。")
                        .font(.system(size: 11)).foregroundColor(Theme.muted)
                }
            }
            .navigationTitle("添加狗狗档案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        if app.addDog(name: name, breed: breed, age: age,
                                      tags: tagsText.components(separatedBy: CharacterSet(charactersIn: ",，")),
                                      emoji: emoji) {
                            dismiss()
                        }
                    }.bold().accessibilityIdentifier("adddog-save")
                }
            }
        }
    }
}

// MARK: - 我发起的 / 我报名的活动

enum WalkListMode: Identifiable {
    case hosted, joined
    var id: String { self == .hosted ? "hosted" : "joined" }
}

struct MyWalksSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let mode: WalkListMode
    @State private var detailWalk: Walk?

    private var list: [Walk] {
        mode == .hosted ? app.hostedWalks : app.joinedWalks
    }

    var body: some View {
        NavigationStack {
            Group {
                if list.isEmpty {
                    ContentUnavailableView(
                        mode == .hosted ? "还没有发起过遛狗局" : "还没有报名活动",
                        systemImage: "pawprint",
                        description: Text(mode == .hosted ? "点击底部「发起」创建第一场属于你和狗狗的约遛。" : "在「发现」或「地图」找到感兴趣的局，点击「我也去」报名。")
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 14) {
                            ForEach(list) { walk in
                                VStack(spacing: 8) {
                                    WalkCard(walk: walk, onTap: { detailWalk = walk })
                                        .environmentObject(app)
                                    if mode == .hosted {
                                        HStack {
                                            Label(walk.visibility, systemImage: "lock.shield")
                                                .font(.system(size: 11)).foregroundColor(Theme.muted)
                                            Spacer()
                                            Button(role: .destructive) {
                                                app.deleteHostedWalk(walk.id)
                                            } label: {
                                                Text("取消并删除这场活动").font(.system(size: 12, weight: .semibold))
                                            }
                                        }
                                        .padding(.horizontal, 8)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 14)
                    }
                    .background(Theme.bg)
                }
            }
            .navigationTitle(mode == .hosted ? "我发起的活动" : "我报名的活动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.accessibilityIdentifier("mywalks-close")
                }
            }
            .sheet(item: $detailWalk) { walk in
                WalkDetailSheet(walk: walk, onOpenChat: { detailWalk = nil }).environmentObject(app)
            }
        }
    }
}

// MARK: - 隐私设置（真实作用于距离显示、打招呼权限与发布可见性默认值）

struct PrivacySettingsSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("位置与可见性") {
                    Toggle("模糊距离展示", isOn: privacyBinding(\.blurDistance))
                    Text("开启后，遛狗卡片、详情页和附近狗友的距离不再显示精确小数公里（如 0.3km 显示为「约 1km 内」）。")
                        .font(.system(size: 11)).foregroundColor(Theme.muted)
                    Toggle("默认发布到好友圈", isOn: privacyBinding(\.familyCircleDefault))
                    Text("开启后，在发起页选择「公开」的活动会自动标记为「仅好友」。")
                        .font(.system(size: 11)).foregroundColor(Theme.muted)
                }
                Section("社交边界") {
                    Toggle("允许陌生人打招呼", isOn: privacyBinding(\.allowStrangerGreet))
                    Text("关闭后，「发现」页的打招呼按钮不会发出招呼，也不会计入任务进度。")
                        .font(.system(size: 11)).foregroundColor(Theme.muted)
                }
                Section("照片足迹隐私") {
                    Text("「我和狗狗 · 足迹」的照片原图与 EXIF 仅在本地读取，默认仅自己可见；标记为「同城公开·模糊」的足迹统一使用约 1km 模糊坐标。")
                        .font(.system(size: 12)).foregroundColor(Theme.ink2)
                }
            }
            .navigationTitle("隐私与安全")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }

    private func privacyBinding(_ keyPath: WritableKeyPath<PrivacySettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { app.data.privacy[keyPath: keyPath] },
            set: { newValue in
                var updated = app.data.privacy
                updated[keyPath: keyPath] = newValue
                app.updatePrivacy(updated)
            }
        )
    }
}

// MARK: - 通知设置（UNUserNotificationCenter 真实权限与本地推送）

struct NotificationSettingsSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var statusLabel = "检查中…"
    @State private var feedback: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("系统通知权限") {
                    LabeledContent("当前状态", value: statusLabel)
                    Button("请求 / 检查系统通知权限") {
                        Task {
                            let granted = await NotificationService.requestAccess()
                            feedback = granted ? "已获得系统通知权限 ✅" : "未开启权限，可在 iOS 设置 → Summer → 通知 中开启"
                            await refreshStatus()
                        }
                    }
                    Button("发送一条测试通知（3 秒后到达）") {
                        Task {
                            _ = await NotificationService.requestAccess()
                            do {
                                try await NotificationService.scheduleTestNotification()
                                feedback = "测试通知已安排，约 3 秒后弹出 🔔"
                            } catch {
                                feedback = "通知发送失败：\(error.localizedDescription)"
                            }
                        }
                    }
                    if let feedback {
                        Text(feedback).font(.system(size: 12)).foregroundColor(Theme.green)
                    }
                }
                Section("提醒偏好") {
                    Toggle("报名后发送遛狗出行提醒", isOn: notificationBinding(\.walkReminder))
                    Text("开启后报名会自动安排出行提醒：若活动开场时间在未来，提前 30 分钟提醒；时间已过或为短文本时间，10 秒后发送出行提示。")
                        .font(.system(size: 11)).foregroundColor(Theme.muted)
                    Toggle("每日 9:00 任务刷新提醒", isOn: notificationBinding(\.dailyQuest))
                }
            }
            .navigationTitle("消息通知")
            .navigationBarTitleDisplayMode(.inline)
            .task { await refreshStatus() }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }

    private func notificationBinding(_ keyPath: WritableKeyPath<NotificationSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { app.data.notifications[keyPath: keyPath] },
            set: { newValue in
                var updated = app.data.notifications
                updated[keyPath: keyPath] = newValue
                app.updateNotifications(updated)
            }
        )
    }

    private func refreshStatus() async {
        switch await NotificationService.authorizationStatus() {
        case .authorized: statusLabel = "已允许"
        case .provisional: statusLabel = "临时允许（静默送达）"
        case .denied: statusLabel = "已拒绝"
        case .notDetermined: statusLabel = "尚未请求"
        case .ephemeral: statusLabel = "临时会话"
        @unknown default: statusLabel = "未知状态"
        }
    }
}

// MARK: - 通用设置（备份导出 / 重置）

struct GeneralSettingsSheet: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var footprints: FootprintStore
    @Environment(\.dismiss) private var dismiss
    @State private var exportURL: URL?
    @State private var showResetConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("数据管理") {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("导出本地数据 JSON 备份", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("恢复初始演示数据（清空新增档案、足迹和任务进度）", role: .destructive) {
                        showResetConfirm = true
                    }
                }
                Section("关于") {
                    LabeledContent("产品", value: "Summer · 找个狗友一起遛狗")
                    LabeledContent("原生版本", value: "v0.3.0 (iOS 17+)")
                    LabeledContent("开源协议", value: "MIT License")
                    Text("当前为本地持久化单机版本，数据保存在本 App 沙盒 Documents 目录。接入云端账号前，卸载 App 会清除本地数据，重要记录请先用上方导出备份。")
                        .font(.system(size: 11)).foregroundColor(Theme.muted)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("确定恢复初始数据？", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("全部重置", role: .destructive) {
                    app.resetDemoData()
                    footprints.clearAll()
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear { exportURL = app.exportDataURL() }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

// MARK: - 活动通知中心（供首页铃铛使用）

struct NotificationsCenterSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if app.data.activityLog.isEmpty {
                    ContentUnavailableView("还没有活动通知", systemImage: "bell.slash",
                        description: Text("报名、发布活动、添加狗狗或解锁徽章后，记录会出现在这里。"))
                } else {
                    List(app.data.activityLog) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Text(item.icon).font(.system(size: 24))
                                .frame(width: 40, height: 40).background(Theme.orangeSoft).clipShape(RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.title).font(.system(size: 14, weight: .bold))
                                    if !item.isRead { Circle().fill(Theme.orange).frame(width: 7, height: 7) }
                                }
                                Text(item.body).font(.system(size: 12)).foregroundColor(Theme.ink2)
                                Text(item.createdAt, style: .relative).font(.system(size: 10.5)).foregroundColor(Theme.muted)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("活动通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !app.data.activityLog.isEmpty {
                        Button("全部已读") { app.markAllNoticesRead() }.font(.system(size: 13))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } }
            }
            .onDisappear { app.markAllNoticesRead() }
        }
    }
}
