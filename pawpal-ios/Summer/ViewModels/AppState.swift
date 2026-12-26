import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var data: AppData
    @Published var toast: String?
    @Published var feedback: QuestFeedback?
    @Published var showLevelUp: Level?
    /// 供深链 summer://footprints 请求打开「我和狗狗 · 足迹」
    @Published var openFootprintsRequested = false

    private let repository: Repository
    private let enablePush: Bool

    init(repository: Repository = LocalRepository(), enablePush: Bool = true) {
        self.repository = repository
        self.enablePush = enablePush
        self.data = repository.load()
        QuestEngine.ensureDaily(&self.data.quest)
        // 保证旧版本写入的数据里所有狗狗 ID 不重复且非空
        if self.data.myDogs.isEmpty { self.data.myDogs = SeedData.myDogs }
        repository.save(self.data)
    }

    func persist() { repository.save(data) }

    var myDogs: [Dog] { data.myDogs }

    var hostedWalks: [Walk] {
        data.walks.filter { data.hostedMine.contains($0.id) }
    }

    var joinedWalks: [Walk] {
        data.walks.filter { data.joinedMine.contains($0.id) }
    }

    var discoverableWalks: [Walk] {
        DiscoveryLogic.visibleWalks(data.walks, hostedMine: data.hostedMine, filter: data.walkFilter, area: data.selectedArea)
    }

    var unreadNoticeCount: Int { data.activityLog.filter { !$0.isRead }.count }

    func displayDistance(_ text: String) -> String {
        DiscoveryLogic.blurredDistance(text, enabled: data.privacy.blurDistance)
    }

    // MARK: - 行为追踪入口

    func track(_ event: String) {
        let fb = QuestEngine.track(event: event, state: &data.quest, placeCount: SeedData.places.count)
        for badge in fb.unlockedBadges {
            logNotice(icon: badge.icon, title: "解锁徽章「\(badge.name)」", body: badge.desc)
        }
        if let level = fb.leveledUpTo {
            logNotice(icon: level.icon, title: "等级提升到 Lv.\(level.lv) \(level.name)", body: "继续带狗狗探索附近圈子吧")
        }
        persist()
        if fb.hasContent {
            feedback = fb
            if let level = fb.leveledUpTo { showLevelUp = level }
        }
    }

    func showToast(_ message: String) {
        toast = message
    }

    // MARK: - 狗狗档案

    @discardableResult
    func addDog(name: String, breed: String, age: String, tags: [String], emoji: String) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBreed = breed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanBreed.isEmpty else {
            showToast("请填写狗狗名字和品种")
            return false
        }
        let cleanTags = tags.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let dog = Dog(
            id: "dog_\(UUID().uuidString.prefix(8))",
            name: cleanName,
            breed: cleanBreed,
            age: age.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "年龄未知" : age.trimmingCharacters(in: .whitespacesAndNewlines),
            avatar: .emoji(emoji.isEmpty ? "🐕" : emoji),
            tags: cleanTags.isEmpty ? ["活泼"] : Array(cleanTags.prefix(4))
        )
        data.myDogs.append(dog)
        logNotice(icon: "🐕", title: "新成员加入：\(dog.name)", body: "\(dog.breed) · \(dog.age) 已加入档案，可在发起遛狗和足迹中选择")
        persist()
        showToast("已添加 \(dog.name) 的档案 🐾")
        return true
    }

    @discardableResult
    func deleteDog(_ id: String) -> Bool {
        guard data.myDogs.count > 1 else {
            showToast("至少需要保留一只狗狗档案")
            return false
        }
        guard data.myDogs.contains(where: { $0.id == id }) else { return false }
        data.myDogs.removeAll { $0.id == id }
        persist()
        return true
    }

    // MARK: - 遛狗局

    func isJoined(_ id: String) -> Bool { data.joinedMine.contains(id) }

    func toggleJoin(_ id: String) {
        guard let walk = data.walks.first(where: { $0.id == id }) else { return }
        if let i = data.joinedMine.firstIndex(of: id) {
            data.joinedMine.remove(at: i)
            logNotice(icon: "↩️", title: "已取消报名", body: "「\(walk.title)」· \(walk.place)")
            if enablePush { NotificationService.cancelWalkReminder(walkId: id) }
            showToast("已取消报名")
        } else {
            data.joinedMine.append(id)
            logNotice(icon: "🐾", title: "报名成功", body: "「\(walk.title)」· \(walk.time) · \(walk.place)")
            if enablePush && data.notifications.walkReminder {
                NotificationService.scheduleWalkReminder(walkId: id, title: walk.title, place: walk.place, timeText: walk.time)
            }
            showToast("🐾 报名成功！去和 \(walk.dog) 一起玩吧")
            track("joinWalk")
        }
        persist()
    }

    func publishWalk(title: String, dog: Dog, place: Place, timeText: String, max: Int, desc: String,
                     typeLabel: String, visibility: String = "公开") {
        let effectiveVisibility = (data.privacy.familyCircleDefault && visibility == "公开") ? "仅好友" : visibility
        var tags = [typeLabel, dog.tags.contains("大型犬") ? "大型犬友好" : "中小型犬友好"]
        if effectiveVisibility != "公开" { tags.append(effectiveVisibility) }
        let id = "w_\(UUID().uuidString.prefix(8))"
        let newWalk = Walk(
            id: id,
            title: title, dog: dog.name, dogAvatar: dog.avatar,
            host: "\(dog.name)的家长", hostAvatar: dog.avatar,
            hostInfo: "\(dog.breed) · \(dog.tags.first ?? "")",
            status: "soon", statusText: "刚刚发布", place: place.name,
            time: timeText, dist: "0.0km", people: 0, max: max, joined: [],
            tags: tags,
            desc: desc.isEmpty ? "欢迎大家一起来！" : desc,
            placeEmoji: place.emoji,
            visibility: effectiveVisibility
        )
        data.walks.insert(newWalk, at: 0)
        data.hostedMine.insert(id, at: 0)
        if !data.joinedMine.contains(id) { data.joinedMine.append(id) }
        logNotice(icon: "📢", title: "遛狗局发布成功", body: "「\(newWalk.title)」· \(newWalk.place) · \(effectiveVisibility)")
        track("publish")
        persist()
        showToast("🎉 遛狗局发布成功！")
    }

    func deleteHostedWalk(_ id: String) {
        guard data.hostedMine.contains(id) else { return }
        data.walks.removeAll { $0.id == id }
        data.hostedMine.removeAll { $0 == id }
        data.joinedMine.removeAll { $0 == id }
        if enablePush { NotificationService.cancelWalkReminder(walkId: id) }
        persist()
        showToast("已取消并删除我发起的遛狗局")
    }

    // MARK: - 隐私 / 通知 / 设置

    func updatePrivacy(_ newValue: PrivacySettings) {
        data.privacy = newValue
        persist()
    }

    func updateNotifications(_ newValue: NotificationSettings) {
        data.notifications = newValue
        persist()
        if enablePush {
            if newValue.dailyQuest {
                Task {
                    if await NotificationService.requestAccess() {
                        await NotificationService.scheduleDailyQuestReminder()
                    }
                }
            } else {
                NotificationService.cancelDailyQuestReminder()
            }
        }
    }

    func markAllNoticesRead() {
        for i in data.activityLog.indices { data.activityLog[i].isRead = true }
        persist()
    }

    func resetDemoData() {
        data = SeedData.makeAppData()
        persist()
        showToast("已恢复初始演示数据")
    }

    /// 导出当前完整状态 JSON 到临时目录，供 ShareLink 分享或备份。
    func exportDataURL() -> URL? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let bytes = try? encoder.encode(data) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("summer_state_export.json")
        do {
            try bytes.write(to: url, options: [.atomic])
            return url
        } catch {
            return nil
        }
    }

    private func logNotice(icon: String, title: String, body: String) {
        let notice = ActivityNotice(
            id: "n_\(UUID().uuidString.prefix(10))",
            icon: icon, title: title, body: body, createdAt: Date(), isRead: false
        )
        data.activityLog.insert(notice, at: 0)
        if data.activityLog.count > 50 {
            data.activityLog = Array(data.activityLog.prefix(50))
        }
    }

    // MARK: - 狗友打招呼（每日去重 + 隐私开关）

    func greetFriend(_ id: String) {
        guard let friend = SeedData.friends.first(where: { $0.id == id }) else { return }
        guard data.privacy.allowStrangerGreet else {
            showToast("已在隐私设置中关闭陌生人打招呼，请先在「我的 → 隐私与安全」开启")
            return
        }
        if data.quest.greeted[id] == true {
            showToast("你已经和 \(friend.dog) 打过招呼啦 🐾")
            return
        }
        data.quest.greeted[id] = true
        showToast("已向 \(friend.dog) 发送打招呼 🐾")
        track("greet")
        persist()
    }

    // MARK: - 消息

    func sendMessage(chatID: String, text: String) {
        guard let i = data.chats.firstIndex(where: { $0.id == chatID }) else { return }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        data.chats[i].msgs.append(
            ChatMessage(id: "m\(Int(Date().timeIntervalSince1970))", from: "me", text: text, time: f.string(from: Date()))
        )
        data.chats[i].time = f.string(from: Date())
        track("sendChat")
        persist()
    }

    func markRead(_ chatID: String) {
        guard let i = data.chats.firstIndex(where: { $0.id == chatID }) else { return }
        data.chats[i].unread = 0
        persist()
    }

    // MARK: - 任务导航

    func questProgress(_ def: QuestDef) -> (value: Int, done: Bool) {
        let isDaily = data.quest.dailyIds.contains(def.id)
        let value = isDaily ? (data.quest.daily[def.id] ?? 0) : (data.quest.onboard[def.id] ?? 0)
        return (value, value >= def.target)
    }

    var nextQuest: (def: QuestDef, isDaily: Bool, progress: Int)? {
        if let def = QuestDefs.onboard.first(where: { data.quest.onboardClaimed[$0.id] != true }) {
            return (def, false, data.quest.onboard[def.id] ?? 0)
        }
        if let def = QuestDefs.dailyPool.first(where: {
            data.quest.dailyIds.contains($0.id) && data.quest.dailyClaimed[$0.id] != true
        }) {
            return (def, true, data.quest.daily[def.id] ?? 0)
        }
        return nil
    }
}
