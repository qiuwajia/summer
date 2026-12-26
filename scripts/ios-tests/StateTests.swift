import Foundation

func expect(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(("✘ " + message + "\n").data(using: .utf8)!)
        exit(1)
    }
    print("✔ " + message)
}

@main
@MainActor
struct StateTests {
    static func main() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("summer-state-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // 1. 旧版 JSON 迁移：真实编码后删除 v0.3 新增字段与 Walk.visibility，模拟 v0.2 存量文件
        var legacyData = SeedData.makeAppData()
        legacyData.joinedMine = ["legacy_w1"]
        legacyData.quest.xp = 90
        legacyData.quest.levelShown = 2
        let fullObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacyData)) as! [String: Any]
        var stripped = fullObject
        for key in ["myDogs", "hostedMine", "privacy", "notifications", "activityLog", "selectedArea", "walkFilter"] {
            stripped.removeValue(forKey: key)
        }
        if var walks = stripped["walks"] as? [[String: Any]] {
            for i in walks.indices { walks[i].removeValue(forKey: "visibility") }
            stripped["walks"] = walks
        }
        let legacyFile = tmpDir.appendingPathComponent("legacy.json")
        try JSONSerialization.data(withJSONObject: stripped).write(to: legacyFile)
        let legacyLoaded = LocalRepository(fileURL: legacyFile).load()
        expect(legacyLoaded.joinedMine == ["legacy_w1"] && legacyLoaded.quest.xp == 90 && legacyLoaded.walks.first?.visibility == "公开",
               "v0.1/v0.2 旧 JSON 平滑迁移（保留报名与经验，补默认值）")
        expect(legacyLoaded.myDogs.count == 2 && legacyLoaded.privacy.blurDistance == false && legacyLoaded.hostedMine.isEmpty,
               "旧数据迁移后新增档案/隐私/发起列表默认正确")

        // 1b. 损坏文件自动备份再回退种子
        let corruptURL = tmpDir.appendingPathComponent("corrupt.json")
        try Data("not-json".utf8).write(to: corruptURL)
        let corruptLoaded = LocalRepository(fileURL: corruptURL).load()
        expect(corruptLoaded.walks.count == SeedData.walks.count &&
               FileManager.default.fileExists(atPath: tmpDir.appendingPathComponent("corrupt.corrupted.json").path),
               "损坏的本地 JSON 自动备份并回退初始数据")

        // 2. 自定义狗狗增删与持久化、跨 AppState 实例保留
        let repo = InMemoryRepository()
        let app = AppState(repository: repo, enablePush: false)
        expect(app.hostedWalks.isEmpty, "种子活动 host 含“家长”不再被误算为“我发起的活动”")
        let added = app.addDog(name: "布丁", breed: "柯基", age: "1岁", tags: ["短腿", "社牛"], emoji: "🐶")
        expect(added && app.myDogs.count == 3 && repo.stored?.myDogs.count == 3, "添加自定义狗狗档案并立即持久化")
        let newApp = AppState(repository: repo, enablePush: false)
        expect(newApp.myDogs.contains(where: { $0.name == "布丁" && $0.breed == "柯基" }), "重启（新实例）后自定义狗狗仍在档案中")
        let lastId = app.myDogs[0].id
        app.deleteDog(app.myDogs[1].id)
        app.deleteDog(lastId)
        expect(app.myDogs.count == 1 && app.deleteDog(app.myDogs[0].id) == false && app.myDogs.count == 1,
               "删除自定义档案生效，且至少保留一只狗狗")
        _ = app.addDog(name: "布丁", breed: "柯基", age: "1岁", tags: ["短腿"], emoji: "🐶")

        // 3. 发布可见性、家庭隐私圈默认值、我发起的删除
        let customDog = app.myDogs.last!
        app.publishWalk(title: "私密遛狗测试", dog: customDog, place: SeedData.places[0],
                        timeText: "今天 18:00", max: 5, desc: "", typeLabel: "一起遛弯", visibility: "私密")
        expect(app.hostedWalks.count == 1 && app.hostedWalks.first?.visibility == "私密" &&
               app.data.joinedMine.contains(app.hostedWalks[0].id), "发起私密活动后正确进入 hostedMine 与 joinedMine")
        var p = app.data.privacy
        p.familyCircleDefault = true
        app.updatePrivacy(p)
        app.publishWalk(title: "默认好友圈活动", dog: customDog, place: SeedData.places[1],
                        timeText: "周六 10:00", max: 8, desc: "", typeLabel: "撒欢放电", visibility: "公开")
        expect(app.hostedWalks.first?.visibility == "仅好友" && app.hostedWalks.first?.tags.contains("仅好友") == true,
               "隐私偏好 familyCircleDefault 自动将公开转为仅好友并打标签")
        let otherPrivate = Walk(
            id: "other_secret", title: "他人私密局", dog: "可乐", dogAvatar: .emoji("🐶"), host: "小满", hostAvatar: .emoji("🐶"),
            hostInfo: "柯基", status: "soon", statusText: "即将开始", place: "世纪公园", time: "今天 19:00", dist: "0.5km",
            people: 1, max: 4, joined: [], tags: [], desc: "", placeEmoji: "🌿", visibility: "私密"
        )
        app.data.walks.append(otherPrivate)
        expect(!app.discoverableWalks.contains(where: { $0.id == "other_secret" }) &&
               app.hostedWalks.count == 2, "他人私密活动不出现在公开发现流")
        let hostId = app.hostedWalks[0].id
        app.deleteHostedWalk(hostId)
        expect(!app.hostedWalks.contains(where: { $0.id == hostId }) &&
               !app.data.joinedMine.contains(hostId), "删除我发起的活动同步清理报名记录")

        // 4. 报名/取消与活动通知中心未读
        let beforeUnread = app.unreadNoticeCount
        app.toggleJoin("w2")
        expect(app.isJoined("w2") && app.unreadNoticeCount > beforeUnread, "报名活动生成未读活动通知")
        app.markAllNoticesRead()
        expect(app.unreadNoticeCount == 0, "通知中心一键全部已读")
        app.toggleJoin("w2")
        expect(!app.isJoined("w2"), "再次点击取消报名同步状态")

        // 5. 隐私距离模糊与陌生人打招呼开关
        expect(app.displayDistance("0.3km") == "0.3km", "未开启模糊距离时显示原始距离")
        p.blurDistance = true
        app.updatePrivacy(p)
        expect(app.displayDistance("0.3km") == "约 1km 内" && app.displayDistance("2.4km") == "约 3km 内",
               "开启模糊距离后精确小数距离变为模糊公里区间")
        p.allowStrangerGreet = false
        app.updatePrivacy(p)
        app.greetFriend("f3")
        expect(app.data.quest.greeted["f3"] != true, "关闭陌生人打招呼后打招呼被拦截且不计任务")

        // 6. 搜索与筛选纯逻辑
        expect(DiscoveryLogic.searchWalks(SeedData.walks, query: "滨江").contains(where: { $0.id == "w1" }), "活动关键词搜索命中")
        expect(DiscoveryLogic.searchPlaces(SeedData.places, query: "咖啡").count == 1, "场所关键词搜索命中")
        expect(DiscoveryLogic.searchFriends(SeedData.friends, query: "柯基").first?.id == "f1", "狗友品种搜索命中")
        var filter = WalkFilter.standard
        filter.maxDistanceKm = 1
        expect(DiscoveryLogic.visibleWalks(SeedData.walks, hostedMine: [], filter: filter, area: "全部区域").map { $0.id } == ["w1"],
               "最大距离筛选生效")
        filter = WalkFilter(maxDistanceKm: 10, timeFilter: "weekend", sizeFilter: "smallMedium")
        expect(DiscoveryLogic.visibleWalks(SeedData.walks, hostedMine: [], filter: filter, area: "全部区域").map { $0.id } == ["w3"],
               "周末 + 中小型犬筛选组合生效")
        expect(DiscoveryLogic.visibleWalks(SeedData.walks, hostedMine: [], filter: .standard, area: "愚园路").map { $0.id } == ["w3"],
               "区域切换筛选生效")

        // 7. 任务事件追踪（修复前 viewWalk / viewPlace 在原生端从未触发）
        let questApp = AppState(repository: InMemoryRepository(), enablePush: false)
        questApp.track("viewWalk")
        questApp.track("viewPlace")
        expect(questApp.data.quest.onboardClaimed["ob1"] == true && questApp.data.quest.onboardClaimed["ob3"] == true,
               "viewWalk / viewPlace 事件能够完成对应新手任务并发放经验")
        questApp.track("viewMap"); questApp.track("viewMap"); questApp.track("viewMap")
        expect((questApp.data.quest.stats["viewMap"] ?? 0) >= 3, "地图查看次数可累计并驱动任务")

        // 8. 通知时间纯函数解析
        var comps = DateComponents()
        comps.year = 2026; comps.month = 12; comps.day = 26; comps.hour = 10; comps.minute = 0
        let now = Calendar.current.date(from: comps)!
        let r1 = NotificationService.reminderDate(for: "今天 17:30", from: now)
        let r2 = NotificationService.reminderDate(for: "12月27日 09:00", from: now)
        expect(r1.map { Calendar.current.component(.hour, from: $0) == 17 && Calendar.current.component(.minute, from: $0) == 0 } == true,
               "「今天 17:30」提醒时间解析为 17:00（提前 30 分钟）")
        expect(r2.map { Calendar.current.component(.day, from: $0) == 27 && Calendar.current.component(.hour, from: $0) == 8 } == true,
               "「12月27日 09:00」跨日提醒解析为 27 日 08:30")
        expect(NotificationService.reminderDate(for: "随时出发", from: now) == nil, "无明确时间文本返回 nil 走兜底提醒")

        // 9. 导出与重置
        let exportURL = app.exportDataURL()
        expect(exportURL != nil && FileManager.default.fileExists(atPath: exportURL!.path), "本地数据可导出为 JSON 备份文件")
        app.resetDemoData()
        expect(app.myDogs.count == 2 && app.hostedWalks.isEmpty && app.data.activityLog.isEmpty, "恢复初始演示数据清空用户增量内容")

        print("全部原生状态层与业务逻辑测试通过 ✅")
    }
}
