# Summer · 找个狗友一起遛狗

[![CI](https://github.com/qiuwajia/summer/actions/workflows/ci.yml/badge.svg)](https://github.com/qiuwajia/summer/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/qiuwajia/summer)](https://github.com/qiuwajia/summer/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Summer 是一个面向狗主人的遛狗社交产品原型：发现附近遛狗局、探索宠物友好场所、发起或加入约遛、与狗友沟通，并通过游戏化任务帮助新人快速融入圈子。

> **当前状态**：产品原型 / 演示阶段。数据为本地内置演示数据，不包含真实多人在线后端。请勿将演示数据视为真实用户或真实场所信息。

## 仓库结构

本仓库同时包含 Web 演示版与 iPhone 原生版：

| 目录 | 版本 | 技术栈 | 持久化 |
|---|---|---|---|
| [`pawpal/`](pawpal/) | Web / PWA | HTML、CSS、原生 JavaScript | `localStorage`（key：`summer_state_v1`） |
| [`pawpal-ios/`](pawpal-ios/) | iPhone 原生版 | SwiftUI、MapKit，iOS 17+ | App Documents 下的 JSON 文件 |

> 目录名 `pawpal/` 是项目早期命名留下的内部路径，产品名称统一为 **Summer**；为减少历史链接和脚本失效，暂不强制迁移目录。

## 核心功能

- **发现**：附近遛狗局、一键报名、推荐遛狗场所、附近狗友打招呼
- **地图**：原生版使用 MapKit 展示狗狗与场所标注
- **搜索与筛选**：按关键词搜索活动/场所/狗友，按区域、距离、时间与犬型筛选活动并持久化
- **发起**：选择狗狗、活动类型、地点、时间、人数与可见性（公开/仅好友/私密/家庭圈默认均真实生效）
- **消息**：会话列表与聊天演示
- **我的**：狗狗档案（可新增/删除狗狗并持久化）、我发起的/我报名的活动列表、隐私/通知/通用设置、本地通知中心与数据导出/重置
- **任务系统**：5 步新手任务链、按日期种子抽取的每日任务、等级、徽章、连续天数与升级弹窗
- **我和狗狗 · 足迹**：从「我的」进入，本地读取照片 EXIF 拍摄位置与时间，在足迹轨迹图 / MapKit 真地图上连线标记；支持关联豆包/麻糬、手动补点、逆地理编码地名（原生）、高德跳转与示例数据
  - 隐私默认“仅自己”；“好友可见”与“同城公开·模糊”可选，公开足迹在卡片、地图标注和外部跳转中统一模糊到约 1km 坐标
  - 原图与原始 EXIF 不上传，仅本地保存压缩缩略图（重绘 JPEG 不携带 EXIF）与位置元数据；微信保存图/截图无位置信息时可手动补点

## 快速开始

### Web / PWA 版

```bash
cd pawpal
python3 -m http.server 8000
```

浏览器访问 <http://localhost:8000>。添加到 iPhone 主屏幕后将以独立窗口形态运行。

### iPhone 原生版

环境要求：Xcode 16+（本机使用 Xcode 27 验证，CI 使用 `macos-14` 做兼容构建；项目最低部署目标为 iOS 17.0）。

```bash
open pawpal-ios/Summer.xcodeproj
```

在 Xcode 中选择 iPhone 模拟器后按 `⌘ + R`。详细架构与后端接入点见 [`pawpal-ios/README.md`](pawpal-ios/README.md)。

命令行构建：

```bash
cd pawpal-ios
xcodebuild -project Summer.xcodeproj -scheme Summer \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## 架构与后端扩展

两个版本当前均使用本地数据层。原生版通过 `Repository` 协议隔离读写；接入真实后端时，应把接口升级为按业务领域读写的异步方法（创建活动、报名、查询会话、发送消息等），避免多人场景下整包覆盖数据。

真实多人在线版本还需要：账号认证、权限隔离、活动/报名/消息同步、推送通知、内容安全审核、举报与拉黑，以及线下活动安全机制。

## 项目维护

- 贡献规范：[`CONTRIBUTING.md`](CONTRIBUTING.md)
- 维护、版本与发布流程：[`docs/MAINTENANCE.md`](docs/MAINTENANCE.md)
- 版本变更记录：[`CHANGELOG.md`](CHANGELOG.md)
- 安全问题报告：[`SECURITY.md`](SECURITY.md)
- 行为准则：[`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md)

提交代码前请运行本地检查（PR 会自动运行 Web 检查）：

```bash
node --check pawpal/js/data.js
node --check pawpal/js/app.js
node --check pawpal/js/footprints.js
node scripts/validate-web.mjs

# macOS：额外验证原生 ImageIO EXIF 读取、坐标模糊、本地存储与业务状态
bash scripts/test-ios-exif.sh
bash scripts/test-ios-state.sh

# 可选：端到端 UI 测试（需已启动或指定 iOS 模拟器 UDID，会卸载重装 App 清空数据）
bash scripts/test-ios-ui.sh <模拟器UDID>

# 可选：向模拟器相册导入 3 张带真实 EXIF GPS 的狗狗照片，便于手动测试「从照片生成足迹」
bash scripts/seed-sim-photos.sh <模拟器UDID>
```

涉及 iOS 的改动还必须在本地 Mac 跑通上面的 `xcodebuild`；仓库另提供手动触发的 `iOS Build (manual)` 工作流（`workflow_dispatch`）作为远端补充验证。当前账号的托管 macOS job 在调度层未分配 runner 就被取消，因此不将其伪装成已通过检查或设为自动阻断项。

## 素材与许可

演示图片由 AI 生成，仅用于产品演示。代码与文档采用 [MIT License](LICENSE) 开源；开源代码不构成对真实社交服务安全性或审核合规性的保证。
