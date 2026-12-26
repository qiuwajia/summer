# Summer · 找个狗友一起遛狗

[![CI](https://github.com/qiuwajia/summer/actions/workflows/ci.yml/badge.svg)](https://github.com/qiuwajia/summer/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/qiuwajia/summer)](https://github.com/qiuwajia/summer/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Summer 是一个面向狗主人的遛狗社交产品原型：发现附近遛狗局、探索宠物友好场所、发起或加入约遛、与狗友沟通，并通过游戏化任务帮助新人快速融入圈子。

> **当前状态**：iOS 原生版的**好友与聊天**自 v0.4.0 起已接入真实自建后端（邮箱密码账号、加好友、单聊、群聊、WebSocket 实时收发、SQLite 持久化），支持多台手机/模拟器实时互聊；狗狗档案、活动报名、足迹等业务数据仍保存在本机。Web / PWA 版仍为纯本地演示版。

## 仓库结构

本仓库包含 Web 演示版、iPhone 原生版与自建聊天后端：

| 目录 | 模块 | 技术栈 | 持久化 |
|---|---|---|---|
| [`pawpal/`](pawpal/) | Web / PWA 演示版 | HTML、CSS、原生 JavaScript | `localStorage`（key：`summer_state_v1`） |
| [`pawpal-ios/`](pawpal-ios/) | iPhone 原生版 | SwiftUI、MapKit、URLSessionWebSocketTask，iOS 17+ | 本地业务：JSON；聊天账号/令牌：后端 SQLite + Keychain |
| [`server/`](server/) | 实时社交聊天后端 | Node.js 22 `node:sqlite` + `ws` | SQLite（`server/data/summer.sqlite`） |

> 目录名 `pawpal/` 是项目早期命名留下的内部路径，产品名称统一为 **Summer**；为减少历史链接和脚本失效，暂不强制迁移目录。

## 核心功能

- **发现**：附近遛狗局、一键报名、推荐遛狗场所、附近狗友打招呼
- **地图**：原生版使用 MapKit 展示狗狗与场所标注
- **搜索与筛选**：按关键词搜索活动/场所/狗友，按区域、距离、时间与犬型筛选活动并持久化
- **发起**：选择狗狗、活动类型、地点、时间、人数与可见性（公开/仅好友/私密/家庭圈默认均真实生效）
- **消息（iOS 原生版真后端）**：邮箱 + 密码注册登录（令牌存 Keychain）、搜索用户发好友申请、实时申请角标、同意自动建单聊、好友私聊、从好友中选人建群与群成员查看、未读红点与 Tab 角标、WebSocket 实时收发 + 断线指数退避重连；「消息」页右上角可修改服务器地址，登录后仍联动「打开话匣」任务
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

### 实时聊天后端（本地免费、两台手机互通）

```bash
# Node.js >= 22.5；启动后监听 0.0.0.0:8787 并打印局域网访问地址
bash scripts/start-summer-server.sh
```

- Mac 浏览器打开 `http://127.0.0.1:8787/` 可直接使用内置网页聊天测试台与手机互聊。
- 模拟器默认连 `http://127.0.0.1:8787`；同一 Wi-Fi 下的真机默认连开发机局域网 IP（也可在 App「消息 → 右上角齿轮」手动改服务器地址）。
- 异地公网部署、HTTPS/WSS 反代与完整接口文档见 [`server/README.md`](server/README.md)。

命令行构建：

```bash
cd pawpal-ios
xcodebuild -project Summer.xcodeproj -scheme Summer \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## 架构与后端扩展

原生版的社交聊天已走独立的真实后端链路（`CloudAPIClient` HTTP 写入 + `RealtimeSocketClient` WebSocket 推送 + `CloudChatStore` 状态合并，SQLite 落库并做群成员/好友权限隔离）；狗狗档案、活动、报名与足迹仍通过本地 `Repository` / 文件持久化。

后续若要实现全业务多人在线，还需要：活动/报名云端同步、APNs 远程推送通知、内容安全审核、举报与拉黑，以及线下活动安全机制。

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

# 聊天后端 API / WebSocket 集成测试（Node >= 22.5）
(cd server && npm ci && npm test)

# macOS：额外验证原生 ImageIO EXIF 读取、坐标模糊、本地存储与业务状态、云端聊天模型
bash scripts/test-ios-exif.sh
bash scripts/test-ios-state.sh
bash scripts/test-ios-cloud.sh

# 可选：离线业务端到端 UI 测试（需已启动或指定 iOS 模拟器 UDID，会卸载重装 App 清空数据）
bash scripts/test-ios-ui.sh <模拟器UDID>

# 可选：云端好友/私聊/群聊端到端测试（脚本自起独立后端 + Bob 真实 WebSocket 编排器）
bash scripts/test-ios-cloud-ui.sh <模拟器UDID>

# 可选：向模拟器相册导入 3 张带真实 EXIF GPS 的狗狗照片，便于手动测试「从照片生成足迹」
bash scripts/seed-sim-photos.sh <模拟器UDID>
```

涉及 iOS 的改动还必须在本地 Mac 跑通上面的 `xcodebuild`；仓库另提供手动触发的 `iOS Build (manual)` 工作流（`workflow_dispatch`）作为远端补充验证。当前账号的托管 macOS job 在调度层未分配 runner 就被取消，因此不将其伪装成已通过检查或设为自动阻断项。

## 素材与许可

演示图片由 AI 生成，仅用于产品演示。代码与文档采用 [MIT License](LICENSE) 开源；开源代码不构成对真实社交服务安全性或审核合规性的保证。
