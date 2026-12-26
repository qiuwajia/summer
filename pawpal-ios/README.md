# Summer · iPhone 原生 App（SwiftUI）

这是「Summer · 找个狗友一起遛狗」的原生 iOS 版本，用 SwiftUI 编写，最低支持 iOS 17。

## 当前状态（务必先读）

**已完成完整构建与运行时验证：**

- `xcodebuild` 模拟器构建：**BUILD SUCCEEDED**，零错误
- `xcodebuild` 真机构建（不签名）：**BUILD SUCCEEDED**，零错误
- iPhone 17 Pro 模拟器（iOS 26.2）：安装 → 启动 → 首页正常渲染，无 crash log
- `scripts/test-ios-state.sh`：30 项业务/状态/持久化断言全部通过
- `scripts/test-ios-ui.sh`：`SummerUITests` 在模拟器中真实点击完成自定义档案、足迹、搜索与任务跳转端到端测试（TEST SUCCEEDED）

Xcode 许可已同意，项目可直接在 Xcode 中打开运行。自 v0.3.0 起，原生版的狗狗档案、活动、足迹等核心本地业务不再只弹 Toast；自 v0.4.0 起，「消息」Tab 已接入真实自建聊天后端（`../server/`），支持邮箱密码登录、加好友、单聊/群聊与 WebSocket 实时互发。

### 曾经的"一打开就闪退"问题及修复

原因是脚本生成的 `project.pbxproj` 缺少两类关键信息，Xcode 加载工程时就内部断言崩溃（并非 App 本身崩溃）：

1. 每个 `XCBuildConfiguration` 缺少 `name` 字段 → `XCConfigurationList buildConfigurationNames` 拿到 nil 后断言
2. Swift 文件的 `path` 被扁平化到 `Summer/` 根目录，实际源文件在 `Models/`、`Views/` 等子目录 → 构建期找不到输入文件

`generate_project.py` 已修正这两处，并用真实 `xcodebuild` 验证通过。若日后新增/删除 `.swift` 文件，重新运行 `python3 generate_project.py` 即可同步工程文件。

## 如何运行

### 第一步：打开项目

```
open /Users/qiuwajia/WorkBuddy/2026-11-17-16-48-20/pawpal-ios/Summer.xcodeproj
```

或在 Finder 中双击 `Summer.xcodeproj`。

### 第二步：选设备并运行

在 Xcode 顶部设备选择器中选一个 iPhone 模拟器（或连接你的 iPhone），按 `⌘ + R` 运行。

- 真机运行：需要用你的 Apple ID 登录 Xcode（Xcode → Settings → Accounts → Add Apple ID），在 Signing 里选你的 Personal Team。免费 Apple ID 可在真机调试，安装包约 7 天过期，适合验证，但不能上架。
- 上架 App Store：需要加入 Apple Developer Program（¥688/年），另需隐私清单、隐私政策、年龄分级问卷等材料。

## 项目结构

```
Summer/
├── Info.plist                   手工维护的 Info.plist（含 summer URL Scheme）
├── SummerApp.swift              App 入口
├── Models/
│   ├── Models.swift             Dog/Walk（含 visibility）/Place/Friend/Chat 数据模型
│   ├── QuestModels.swift        任务/等级/徽章定义与容错解码状态
│   ├── SeedData.swift           初始种子数据
│   ├── EXIFReader.swift         ImageIO 解析照片 GPS 与拍摄时间
│   ├── FootprintModels.swift    足迹模型与独立本地存储（坐标模糊）
│   ├── DiscoveryFilter.swift    搜索/筛选/区域/隐私/通知模型与纯函数逻辑
│   ├── NotificationService.swift 本地推送提醒调度与提醒时间解析
│   └── CloudModels.swift        云端用户/会话/消息/好友申请 DTO、WS 事件解析与按 id 去重合并器
├── Repositories/
│   ├── Repository.swift         本地业务存储协议、AppData 与 InMemoryRepository
│   └── LocalRepository.swift    本地 JSON 持久化（损坏文件自动备份）
├── Services/
│   ├── KeychainTokenStore.swift Keychain 读写会话 token
│   ├── CloudAPIClient.swift     HTTP REST 客户端与服务器地址解析（区分模拟器/真机默认地址）
│   └── RealtimeSocketClient.swift URLSessionWebSocketTask 长连接、重连与心跳
├── ViewModels/
│   ├── AppState.swift           本地业务全局状态、业务闭环与通知/深链状态
│   ├── QuestEngine.swift        任务引擎
│   └── CloudChatStore.swift     云端社交状态机（登录、好友、会话、消息缓存与 WS 事件）
└── Views/
    ├── ContentView.swift        TabBar（含消息未读/申请角标）、深链分发与全局弹窗路由
    ├── DiscoverView.swift       发现页（搜索/筛选/区域/通知入口）
    ├── DiscoverySheets.swift    搜索、筛选、区域选择弹窗
    ├── MapView.swift            地图页（MapKit 原生）
    ├── PostView.swift           发起遛狗局（支持预填地点与可见性）
    ├── MessagesView.swift       消息主页（云端会话/好友/申请列表与服务器设置入口）
    ├── CloudChatView.swift      实时单聊/群聊气泡页与群信息弹窗
    ├── CloudSocialViews.swift   登录注册页、搜索加好友、建群弹窗与服务器地址设置
    ├── ProfileView.swift        个人中心
    ├── ProfileSubviews.swift    档案管理、我的活动、隐私/通知/通用设置、通知中心
    ├── FootprintsView.swift     「我和狗狗 · 足迹」（地图轨迹、PhotosPicker、手动补点）
    ├── QuestCenterView.swift    任务中心（支持跳转目标页面）
    ├── WalkDetailSheet.swift    活动详情
    └── PlaceDetailSheet.swift   场所详情（在 ContentView.swift 内）
SummerUITests/
├── SummerUITests.swift          本地业务 XCUITest 端到端测试
└── CloudChatUITests.swift       纯 UI 实时社交聊天 XCUITest（对端由 Mac 端编排器扮演）
```

## 本地测试与验证脚本

在仓库根目录执行：

```bash
# 1. EXIF 读取与足迹存储测试（无需模拟器）
bash scripts/test-ios-exif.sh

# 2. AppState 业务闭环、旧 JSON 迁移与筛选通知逻辑测试（无需模拟器）
bash scripts/test-ios-state.sh

# 3. XCUITest 模拟器端到端测试（自动清数据重装，保证可重复）
bash scripts/test-ios-ui.sh <模拟器UDID>

# 4. 云端聊天模型、WS 事件解析与 URL 地址解析测试（无需模拟器）
bash scripts/test-ios-cloud.sh

# 5. 云端好友申请 -> 实时私聊 -> 建群发消息的端到端测试（自起独立测试后端与 Bob WS 探针）
bash scripts/test-ios-cloud-ui.sh <模拟器UDID>

# 6. 向模拟器相册导入 3 张带真实 EXIF GPS 的照片，用于手动测试「从照片生成足迹」
bash scripts/seed-sim-photos.sh <模拟器UDID>
```

在本机 WorkBuddy 沙箱终端直接运行 `xcodebuild` 时如遇宏插件沙箱报错，可附加 `OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox'`；脚本内已处理。

## URL Scheme 深链

`Info.plist` 已注册 `summer://`：

- `summer://discover` / `summer://map` / `summer://post` / `summer://messages` / `summer://profile`：切换对应 Tab
- `summer://footprints?sample=1`：打开「我的」并弹出足迹页，可自动载入示例

在模拟器外部执行 `xcrun simctl openurl <UDID> "summer://footprints?sample=1"` 时，iOS 会弹出「在 Summer 中打开？」确认框，点击「打开」即可（沙箱内 `simctl` 无法自动点确认，因此自动化测试走 XCUITest 真实点击路径）。

## 已实现功能

- **发现**：附近遛狗局、一键报名（安排本地出行提醒）、推荐场所、附近狗友打招呼（受隐私开关控制）；搜索（活动/场所/狗友）、距离/时间/犬型筛选、区域切换均真实生效并持久化
- **地图**：原生 MapKit，狗狗与场所标注、附近活动卡片、发起入口
- **发起**：选狗狗/类型/地点/时间/人数/可见性（公开/仅好友/私密真实生效），支持场所详情预填地点发起，发布后写入本地
- **消息**：接入真实聊天后端（启动 `../server/` 即可）：邮箱密码注册登录、服务器地址可配置、搜索狗友发好友申请、WebSocket 实时申请角标、同意后自动建单聊、双向实时私聊、勾选好友建群与群成员查看、未读数与 Tab 角标、发送消息继续触发 `sendChat` 任务；历史演示 `Chat` 不再作为消息主页数据源
- **我的**：新增/删除狗狗档案（至少保留 1 只）、我发起的/我报名的活动列表（取消/删除）、通知中心、隐私设置、本地通知设置（含系统权限与测试通知）、通用设置（导出 JSON、重置数据）
- **任务系统**：5 步新手引导链、每日随机 3 任务（按日期种子）、等级、徽章、连续天数、完成飞入提示、升级弹窗；任务按钮跳转对应 Tab/页面
- **我和狗狗 · 足迹**：读取照片 EXIF 生成地图轨迹与时间线，支持手动补点、关联我的狗狗与可见范围模糊

`AppData` 通过 `LocalRepository` 存到 App Documents 目录的 JSON 中，足迹通过 `FootprintStore` 独立存储在 `summer_footprints_v1.json`，重启后保留；旧版本 JSON 缺少新字段时按字段回退默认值，不会整包丢失进度。

## 后端接入现状与后续扩展点

- **社交与聊天已接真后端**：`SummerApp` 同时注入本地业务 `AppState`（`@StateObject app`）与云端社交 `CloudChatStore`（`@StateObject cloud`）。聊天数据独立走 `CloudAPIClient`（HTTP 写入）+ `RealtimeSocketClient`（WebSocket 推送）+ `KeychainTokenStore`（凭证存储），不经过本地 JSON 整包读写。后端实现与部署说明见 [`../server/README.md`](../server/README.md)。
- **本地业务仍走 `Repository`**：狗狗档案、遛狗局/报名、隐私/通知偏好仍由 `AppState` 通过 `LocalRepository` 存本地 JSON；若要实现多机同步活动，可扩展 `Repository` 为异步接口或新增云端 ActivityStore。
- **上线还需要**：APNs 远程推送（App 退到后台时收消息）、内容安全审核与举报/拉黑、活动数据云端同步。

## 与网页版的差异

原生版使用真实 MapKit（网页版是手绘 SVG），并具备后续接入推送、相机、定位、Apple 登录的能力——这些正是通过 App Store 审核指南 4.2（"不能只是重新包装的网站"）所需要的原生特性。

## 素材说明

图片沿用网页版的 3 张（横幅、金毛、柴犬），已放入 Asset Catalog。其余头像用 emoji 与渐变实现，无需额外素材。
