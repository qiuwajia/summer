## 改动说明

<!-- 用 2-5 句话说明：为什么改、怎么改、影响哪些模块 -->

## 关联 Issue

Closes #

## 改动类型

- [ ] Bug 修复（不兼容既有行为的变更请在下方注明）
- [ ] 新功能
- [ ] 文档/仓库维护
- [ ] 重构或性能优化

## 验证结果

<!-- 粘贴实际执行过的命令和结果，不要只勾选未执行的项 -->

- [ ] `node --check pawpal/js/data.js`
- [ ] `node --check pawpal/js/app.js`
- [ ] `node scripts/validate-web.mjs`
- [ ] iOS 模拟器构建通过（macOS / iOS 改动必填）
- [ ] 未执行项已写明原因：

## 截图或录屏

<!-- UI 改动建议提供改动前后对比；iOS 截图注明机型与系统版本 -->

## 检查清单

- [ ] 无密钥、token、真实个人信息或敏感位置数据
- [ ] 本地存储 key 或数据格式变更已考虑旧数据迁移
- [ ] 新增 Swift 文件时已重新运行 `python3 pawpal-ios/generate_project.py`
- [ ] 已更新 `CHANGELOG.md` 的 `Unreleased`（纯维护改动可选）
