# 参与贡献

感谢参与 Summer。本仓库采用 **Issue → 分支 → Pull Request → CI → Squash Merge** 的协作方式，避免未经检查直接提交到 `main`。

## 提交 Issue

- Bug 请使用 Bug Report 模板，写明平台（Web / iOS）、环境、复现步骤、期望结果和实际结果。
- 新功能请使用 Feature Request 模板，先说明用户场景与验收标准，不要只写一句标题。
- 安全漏洞不要公开提交 Issue，按 [`SECURITY.md`](SECURITY.md) 私密报告。

## 开发环境

- Web：Node.js 22+（CI 使用 Node 22）、Python 3（仅本地静态服务器）
- iOS：macOS + Xcode 27+；最低部署目标 iOS 17.0

## 分支与提交规范

- 分支命名：
  - `feat/简短描述`
  - `fix/简短描述`
  - `chore/简短描述`
  - `docs/简短描述`
- 提交信息采用 Conventional Commits 风格：
  - `feat: 增加活动筛选`
  - `fix: 修复任务 streak 计算延迟`
  - `chore: 更新 CI 工作流`
- 一个 PR 聚焦一件事，避免把格式化、重构、功能改动混在一起。

## 本地检查

```bash
# Web 语法与数据完整性
node --check pawpal/js/data.js
node --check pawpal/js/app.js
node --check pawpal/js/footprints.js
node scripts/validate-web.mjs

# 聊天后端集成测试（Node.js >= 22.5）
(cd server && npm ci && npm test)

# iOS 核心逻辑测试与构建（macOS）
bash scripts/test-ios-exif.sh
bash scripts/test-ios-state.sh
bash scripts/test-ios-cloud.sh
cd pawpal-ios
xcodebuild -project Summer.xcodeproj -scheme Summer \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## iOS 工程文件约定

`pawpal-ios/Summer.xcodeproj/project.pbxproj` 由 `pawpal-ios/generate_project.py` 生成：

- 新增或删除 `.swift` 文件后，运行 `python3 pawpal-ios/generate_project.py` 并提交生成结果。
- 手工修改 pbxproj 时注意 `XCBuildConfiguration` 必须保留 `name` 字段，文件 `path` 必须相对 `Summer/` 分组保留子目录；这两处曾经导致工程无法加载或编译失败。
- `project.pbxproj` 能通过 `plutil -lint` 不代表 Xcode 能加载（生成脚本已内置 `validate_openstep` 词法/文法自检），最终仍以 `xcodebuild` 实际构建与 UI 测试为准。

## Pull Request 验收清单

- [ ] PR 描述说明改动原因、方案和影响范围
- [ ] 已完成本地检查并在描述中写明结果
- [ ] Web 改动验证桌面浏览器和移动端尺寸
- [ ] iOS 改动通过模拟器构建与 `scripts/test-ios-state.sh`；涉及核心流程时运行 `scripts/test-ios-ui.sh` 并附截图；涉及聊天/好友后端时运行 `(cd server && npm test)` 与 `scripts/test-ios-cloud-ui.sh`
- [ ] 不提交 `server/data/*.sqlite*`、`.env` 或任何真实用户凭证
- [ ] 新增或修改任务/数据结构时补充验证
- [ ] 更新 `CHANGELOG.md` 的 `Unreleased` 部分（纯文档/仓库维护改动可选）
- [ ] CI 全部通过后使用 Squash Merge 合并

## 代码与隐私

- 不要提交真实用户数据、手机号、精确住址、位置轨迹、密钥或 token。
- 演示种子数据放在明确的 seed/data 文件里，不和用户隐私数据混在一起。
- 本地状态格式变更时需要考虑旧版本数据迁移（参考 `summer_state_v1` 对旧 key 的兼容处理）。
