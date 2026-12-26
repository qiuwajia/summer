# Changelog

本文件遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 的格式；版本号采用 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## [Unreleased]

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

[Unreleased]: https://github.com/qiuwajia/summer/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/qiuwajia/summer/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/qiuwajia/summer/releases/tag/v0.1.0
