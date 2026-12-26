# Changelog

本文件遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 的格式；版本号采用 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## [Unreleased]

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

[Unreleased]: https://github.com/qiuwajia/summer/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/qiuwajia/summer/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/qiuwajia/summer/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/qiuwajia/summer/releases/tag/v0.1.0
