import Foundation

/// 数据存储协议。当前由 LocalRepository 实现；
/// 接入云端时只需新增 CloudRepository 遵守此协议，在 AppState 中替换即可，界面层无需改动。
protocol Repository {
    func load() -> AppData
    func save(_ data: AppData)
}

struct AppData: Codable {
    var walks: [Walk]
    var chats: [Chat]
    var joinedMine: [String]
    var quest: QuestState
    var myDogs: [Dog]
    var hostedMine: [String]
    var privacy: PrivacySettings
    var notifications: NotificationSettings
    var activityLog: [ActivityNotice]
    var selectedArea: String
    var walkFilter: WalkFilter

    init(walks: [Walk], chats: [Chat], joinedMine: [String], quest: QuestState,
         myDogs: [Dog] = SeedData.myDogs, hostedMine: [String] = [], privacy: PrivacySettings = .standard,
         notifications: NotificationSettings = .standard, activityLog: [ActivityNotice] = [],
         selectedArea: String = "全部区域", walkFilter: WalkFilter = .standard) {
        self.walks = walks
        self.chats = chats
        self.joinedMine = joinedMine
        self.quest = quest
        self.myDogs = myDogs
        self.hostedMine = hostedMine
        self.privacy = privacy
        self.notifications = notifications
        self.activityLog = activityLog
        self.selectedArea = selectedArea
        self.walkFilter = walkFilter
    }

    /// 自定义解码保证 v0.1/v0.2 已存 JSON 在升级后平滑迁移，不因缺少新字段而整包回退种子数据。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            walks: try c.decodeIfPresent([Walk].self, forKey: .walks) ?? SeedData.walks,
            chats: try c.decodeIfPresent([Chat].self, forKey: .chats) ?? SeedData.chats,
            joinedMine: try c.decodeIfPresent([String].self, forKey: .joinedMine) ?? [],
            quest: try c.decodeIfPresent(QuestState.self, forKey: .quest) ?? QuestState(),
            myDogs: try c.decodeIfPresent([Dog].self, forKey: .myDogs) ?? SeedData.myDogs,
            hostedMine: try c.decodeIfPresent([String].self, forKey: .hostedMine) ?? [],
            privacy: try c.decodeIfPresent(PrivacySettings.self, forKey: .privacy) ?? .standard,
            notifications: try c.decodeIfPresent(NotificationSettings.self, forKey: .notifications) ?? .standard,
            activityLog: try c.decodeIfPresent([ActivityNotice].self, forKey: .activityLog) ?? [],
            selectedArea: try c.decodeIfPresent(String.self, forKey: .selectedArea) ?? "全部区域",
            walkFilter: try c.decodeIfPresent(WalkFilter.self, forKey: .walkFilter) ?? .standard
        )
    }
}

final class InMemoryRepository: Repository {
    var stored: AppData?

    init(stored: AppData? = nil) { self.stored = stored }

    func load() -> AppData { stored ?? SeedData.makeAppData() }
    func save(_ data: AppData) { stored = data }
}
