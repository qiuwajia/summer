# 仓库维护、版本与发布规范

本文定义 Summer 的常规维护方式，使维护不依赖“想到什么就改什么”的临时状态。

## 1. 分支与合并

- `main` 是唯一长期集成分支，受保护：禁止直接强推和删除，变更走 PR。
- 常规合并使用 **Squash Merge**，保持 `main` 历史清晰。
- 紧急安全修复也从独立分支发起 PR，CI 必须通过；如主分支保护规则必须管理员介入，在合并说明中记录原因。
- 工作分支合并后及时删除，避免仓库堆积大量过期分支。

## 2. 标签与 Issue 分诊

固定标签体系：

| 标签 | 用途 |
|---|---|
| `bug` | 已确认或待确认的缺陷 |
| `enhancement` | 新功能或体验改进 |
| `triage` | 新创建、尚待维护者分诊的 Issue |
| `p0-critical` / `p1-high` / `p2-normal` | 优先级 |
| `area:web` / `area:ios` / `area:backend` / `area:ci` | 模块归属 |
| `dependencies` / `ci` | Dependabot 与持续集成 |
| `security` | 安全相关修复（漏洞细节仍只在私密 advisory 中讨论） |
| `wontfix` / `duplicate` | 关闭原因标签 |

建议维护节奏：

1. 新 Issue 先核对复现信息与重复项，打上 `area:*`、优先级，并移除 `triage`。
2. `p0-critical`（安全、数据丢失、主流程完全不可用）优先处理；`p1-high` 进入下一版本；`p2-normal` 按里程碑排期。
3. 长期没有复现信息的 Issue，在请求补充信息后可标记等待；不要无记录关闭。
4. 每个发布周期开始前整理里程碑，把完成事项反映在 `CHANGELOG.md`。

## 3. CI 质量门禁

自动化门禁分两部分：

- **`CI / web-check`（每个 PR 与 push 到 `main` 自动运行、必过）**：JS 语法检查、`manifest.json` 合法性、种子数据结构/唯一性校验、HTML 本地资源引用检查、核心任务纯函数确定性测试。
- **`iOS Build (manual)`（手动触发的补充构建）**：运行 `generate_project.py` 检查工程文件是否同步，并用 `xcodebuild` 做模拟器构建（不签名）。共享 Scheme 位于 `Summer.xcodeproj/xcshareddata/`。

**iOS 改动的合并前硬性要求**仍是在本地 Mac 跑通 `xcodebuild`（命令见 `CONTRIBUTING.md`），并在 PR 描述中写明结果，因为当前账号的 GitHub 托管 macOS job 曾在**未分配 runner、无执行日志**的情况下被取消；本机验证已证实源码和工程文件能构建。设置 `main` 分支保护时只把实际能稳定运行的 `web-check` 作为必需远端检查。待获得稳定 self-hosted Mac runner 或托管 runner 恢复后，再把 `ios-build` 改回 PR 自动触发并加入必需检查。

合并规则：`web-check` 状态检查通过、涉及 iOS 改动时已提供本地 `xcodebuild` 验证结果、对话全部解决；`main` 历史保持线性。

## 4. 版本号与发布

遵循 Semantic Versioning，但 0.x 原型阶段按以下口径：

- `v0.1.0`：初始公开原型。
- `v0.MINOR.PATCH` 中，`MINOR` 用于有可见功能或明显体验变化；`PATCH` 用于缺陷修复、仓库维护与兼容性改进。
- **避开数字 `4`（维护者约定，自 `v0.5.1` 起生效）**：版本号 `MAJOR.MINOR.PATCH` 各段不使用数字 `4`；某段递增后会等于 `4` 时顺延加一（例如 `0.4.1` 顺延为 `0.5.1`，patch 为 `3` 后需进位到 `4` 时直接跳为 `5`，即 `0.5.5`）。历史已发布的 `v0.4.0` 保留不改。
- 一旦开始面向真实用户运营，破坏性数据格式/接口变更需单独评估并写迁移说明。

标准发布步骤：

1. 确认里程碑内 Issue/PR 状态，CI 最近一次为绿。
2. 在分支中更新 `CHANGELOG.md`：把 `Unreleased` 内容整理到新版本号下，并更新底部比较链接；提交 PR。
3. PR 合并后，在 `main` 最新提交上打带注释的 tag（如 `v0.1.1`）并推送。
4. 使用 GitHub Releases 创建 Release，正文从 `CHANGELOG.md` 生成，标明已知限制与升级/迁移注意事项。

## 5. 依赖与安全维护

- Dependabot 每周一检查 GitHub Actions 引用更新；更新 PR 仍需通过 CI。
- 新增 npm、Swift Package 等第三方依赖前说明必要性、许可证与维护活跃度；能使用系统框架解决的不额外引入依赖。
- `SECURITY.md` 指定私密漏洞报告渠道；收到报告后，修复与公告优先于常规功能排期。
- 定期清理已失效的构建产物、临时脚本和无主文档，确保根 README 与实际路径一致。

## 6. 持续维护的边界

仓库中的 CI、模板、Dependabot 与保护规则属于**自动维护机制**，会随 GitHub 工作持续执行。产品层面的需求排期、代码审查与安全响应需要维护者持续决策，不会因文件存在而自动完成。
