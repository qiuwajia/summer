# Changelog

本文件遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 的格式；版本号采用 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## [Unreleased]

## [0.5.1] - 2026-12-26

> 版本号约定：自本版本起，版本号各段避开数字 `4`（如遇 `4` 顺延加一），故原拟 `0.4.1` 直接顺延为 `0.5.1`。

### Fixed

- 修复 iOS 原生「地图」页没有真实定位的问题（Issue #11）：此前地图写死上海徐汇滨江坐标，右下角定位按钮仅重置镜头；现接入 `CoreLocation`（新增 `LocationManager`）请求使用期间定位权限，地图上显示用户位置蓝点（`UserAnnotation`），并采用 MapKit 原生 `MapCameraPosition.userLocation` 相机模式实现蓝点自动居中与平滑跟随，点击右下角定位按钮可随时回到蓝点居中追踪状态；权限被拒或定位异常时给出非阻塞提示与「去设置」跳转，保留默认区域兜底。
- `Info.plist` 补充 `NSLocationWhenInUseUsageDescription`，版本号升至 `0.5.1`。

## [0.4.0] - 2026-12-26

### Added

- 自建实时社交聊天后端（`server/`，Issue #9）：
  - Node.js 22 内置 `node:sqlite`（WAL 持久化）+ 单一第三方依赖 `ws@8.23.4`，无需外部云服务配额，本地运行成本 ¥0。
  - 邮箱 + 密码注册登录（`crypto.scrypt` 加盐哈希 + 常量时间比较）、30 天会话令牌、注销与当前用户查询；支持同一账号多设备同时在线。
  - 好友系统：搜索用户、发送申请、实时收到申请、同意/拒绝；双向同时申请自动互加好友；非好友禁止发起单聊。
  - 会话与消息：单聊（防重复 `direct_key`）、群聊（创建群、邀请好友入群、群成员查询）、历史消息分页上限、已读上报与未读计数、发送者昵称与头像冗余展示。
  - WebSocket `/ws` 实时推送（`new_message`、`friend_request`、`friend_request_update`、`friend_accepted`、`conversation_added`、`ready`/`pong`），支持 `?token=` 或 Bearer 头认证，非群成员读写一律 403。
  - 内置网页聊天测试台（`server/public/index.html`）与一键启动脚本 `scripts/start-summer-server.sh`；支持 `PORT`/`HOST`/`DB_PATH` 环境变量。
- iOS 原生版接入真实社交后端（`pawpal-ios/`）：
  - 新增 `CloudModels`、`CloudAPIClient`（自动补协议、默认区分模拟器 `127.0.0.1` 与真机局域网 IP）、`RealtimeSocketClient`（原生 `URLSessionWebSocketTask`、指数退避重连、20s 心跳）、`KeychainTokenStore` 与 `@MainActor CloudChatStore`。
  - 消息 Tab 重构为云端会话 / 好友 / 申请三段列表：未登录显示邮箱密码登录/注册页（可切换注册与登录），支持搜索狗友发申请、实时申请角标、同意后自动进入私聊、右上角 `+` 菜单发起私聊/建群、群信息弹窗、未读红点与底部 Tab 角标。
  - 聊天页实时气泡（对方昵称与头像、自己右侧渐变气泡）、发送消息继续触发 `sendChat` 任务追踪（新手任务 `ob5` 与每日任务 `dq_chat` 正常完成）。
  - 聊天服务器地址可在 App 内随时修改并持久化；`Info.plist` 补充本地网络权限说明与局域网 HTTP ATS 配置；版本号升至 `0.4.0`。
  - 新增测试：`scripts/test-ios-cloud.sh`（11 项模型/事件/去重/URL 断言）、`scripts/test-ios-cloud-ui.sh` 与 `server/test/ui-test-harness.mjs`（纯 UI XCUITest + Mac 端 Bob 真实 WebSocket 端到端校验）；后端 `server/test/chat.test.mjs` 4 组集成测试纳入 PR 门禁 `web-check`。

### Fixed

- 修复会话列表接口 `lastMessage` 未关联用户表导致缺少 `senderName`/`senderEmoji`、客户端解码失败从而刷新不到会话与群标题的问题。
- 修复私聊/建群返回的会话未立即写入本地列表、以及建群弹窗关闭后立即 push 导航产生竞态的问题（即时本地 upsert + 关弹窗收键盘后延迟跳转）。

## [0.3.0] - 2026-12-26

### Added

- iOS 原生版去演示化（Issue #7）：
  - 狗狗档案支持新增与删除（至少保留 1 只）并持久化，关联狗狗、发布选狗全部改用 `app.myDogs`。
  - 「我发起的活动」改为按 `hostedMine` 记录精确统计（不再误算种子活动），支持查看我报名的活动、取消报名与删除自己发起的活动。
  - 活动可见性（公开 / 仅好友 / 私密）与「默认家庭圈」隐私设置真实写入数据模型，非本人的私密活动在发现与搜索中隐藏；距离模糊开关统一作用于卡片与详情。
  - 发现页新增实时搜索（活动 / 场所 / 狗友）、距离 / 时间 / 犬型筛选与区域切换并持久化；通知中心记录业务事件并支持未读角标与全部已读。
  - 设置页新增隐私设置、本地通知设置（真实系统权限查询、请求权限、3 秒测试通知、活动前 30 分钟提醒与每日 9:00 任务提醒）、数据 JSON 导出与一键重置演示数据。
  - 支持 URL Scheme `summer://` 深链（`discover`、`map`、`post`、`messages`、`profile`、`footprints?sample=1`）。
  - 新增 `SummerUITests` UI 测试 Target 及脚本 `scripts/test-ios-state.sh`（30 项状态断言）、`scripts/test-ios-ui.sh`（模拟器端到端测试）、`scripts/seed-sim-photos.sh`（向相册注入带 EXIF 的测试照片）。

### Fixed

- 修复新手任务 `viewWalk`、`viewPlace` 事件从未触发导致对应任务无法完成的问题；任务中心未完成按钮改为跳转对应页面而非仅弹提示。
- 修复活动详情「聊天」与场所详情「在这里发起遛狗局」仅关闭弹窗的断链问题，分别跳转到消息 Tab 与预填该场所的发起页。
- 修复旧版本 JSON 存档缺少新增字段时自动合成 `Decodable` 抛错导致数据回退种子的问题（`AppData`、`QuestState`、`Walk` 改为字段级容错解码）；损坏的本地存档在回退前自动备份为 `.corrupted.json`。
- `Info.plist` 改为手工维护（`GENERATE_INFOPLIST_FILE = NO`）以确保 `CFBundleURLTypes` 写入构建产物。
- 修复多狗狗卡片单行挤压变形（改为两列网格）、足迹关联狗狗选择器溢出与占位缩略图重叠等布局问题。

## [0.2.0] - 2026-12-26

### Added

- 「我和狗狗」照片地理足迹（Web/PWA 与 SwiftUI 原生版）：本地解析照片 EXIF 经纬度与拍摄时间，地图足迹标记与按时间连线、时间线卡片、关联豆包/麻糬。
- 原生版使用 `PhotosPicker` 多选、`ImageIO` 读取 EXIF、`MapKit` 真地图轨迹与逆地理编码地名；Web 版使用 canvas 压缩缩略图与本地 `localStorage` 持久化。
- 隐私控制：默认“仅自己”，支持“好友可见”和“同城公开·模糊”（公开坐标在展示、地图与跳转链接中统一模糊到约 1km）；手动补点、改名、删除与示例数据。
- 新增原生 EXIF 与足迹存储测试脚本 `scripts/test-ios-exif.sh` 及 ImageIO JPEG 合成测试。
- 建立 GitHub 社区健康文件、Issue/PR 模板、贡献指南、安全政策与维护流程文档。
- 新增 Web 数据完整性检查脚本与 iOS 构建 CI，并纳入共享 Xcode Scheme。

### Fixed

- 修复 `generate_project.py` 混用相对路径与绝对目录计算 `os.path.relpath`，在非 `pawpal-ios` 工作目录执行时生成错误 `../../Summer/...` 文件路径的问题，并新增生成路径存在性断言。
- 修复 Web 足迹摘要在存在非私密足迹时只统计非私密条目的问题。

## [0.1.0] - 2026-11-18

### Added

- Summer Web / PWA 演示版：发现、地图、发起、消息、个人中心与聊天。
- 游戏化任务系统：5 步新手任务、每日随机任务、等级、徽章、连续完成天数与升级弹窗。
- iPhone 原生 SwiftUI 版（iOS 17+），MapKit 地图与本地 JSON Repository 持久化。

### Fixed

- 修复 Web 版狗头像撑破卡片、聊天页底部 TabBar 透出、任务连续完成判定顺序问题。
- 修复 iOS 工程生成脚本的构建配置 `name` 缺失与源文件路径扁平化问题；模拟器及未签名真机均构建成功。

[Unreleased]: https://github.com/qiuwajia/summer/compare/v0.5.1...HEAD
[0.5.1]: https://github.com/qiuwajia/summer/compare/v0.4.0...v0.5.1
[0.4.0]: https://github.com/qiuwajia/summer/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/qiuwajia/summer/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/qiuwajia/summer/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/qiuwajia/summer/releases/tag/v0.1.0
