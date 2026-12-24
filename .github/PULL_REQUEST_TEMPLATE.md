## 变更说明 / Summary

<!-- 请简述本次 PR 解决的问题或新增的功能，如关联 Issue 请写 Closes #123 -->

## 变更类型 / Type of Change

- [ ] Bug 修复 (Bug fix)
- [ ] 新功能 (New feature)
- [ ] 重构 / 性能优化 (Refactor / Performance)
- [ ] 文档 / 工程配置更新 (Docs / Chore)
- [ ] 测试补充 (Tests)

## 检查清单 / Checklist

- [ ] `swift test` 全部单元测试通过
- [ ] `./scripts/build-app.sh release` 打包成功，无新增编译警告或错误
- [ ] UI 仅使用系统语义色，已兼顾 macOS 浅色与深色模式
- [ ] 新增全局快捷键不会抢占输入框（`NSTextField` / `NSTextView`）焦点
- [ ] 涉及文件变更的操作已接入 `WorkspaceStore.undoStack` 支持撤销（如适用）
- [ ] 已保持零第三方依赖原则（或已充分说明引入理由）
