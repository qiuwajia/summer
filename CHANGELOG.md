# Changelog

本文件遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 的格式；版本号采用 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## [Unreleased]

### Added

- 建立 GitHub 社区健康文件、Issue/PR 模板、贡献指南、安全政策与维护流程文档。
- 新增 Web 数据完整性检查脚本与 iOS 构建 CI，并纳入共享 Xcode Scheme。

## [0.1.0] - 2026-11-18

### Added

- Summer Web / PWA 演示版：发现、地图、发起、消息、个人中心与聊天。
- 游戏化任务系统：5 步新手任务、每日随机任务、等级、徽章、连续完成天数与升级弹窗。
- iPhone 原生 SwiftUI 版（iOS 17+），MapKit 地图与本地 JSON Repository 持久化。

### Fixed

- 修复 Web 版狗头像撑破卡片、聊天页底部 TabBar 透出、任务连续完成判定顺序问题。
- 修复 iOS 工程生成脚本的构建配置 `name` 缺失与源文件路径扁平化问题；模拟器及未签名真机均构建成功。

[Unreleased]: https://github.com/qiuwajia/summer/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/qiuwajia/summer/releases/tag/v0.1.0
