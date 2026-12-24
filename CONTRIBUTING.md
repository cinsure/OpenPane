# 贡献指南 (Contributing to OpenPane)

感谢你对 **OpenPane** 的关注！欢迎提交 Issue、改进文档、补充测试或发起 Pull Request。

## 开发环境要求

- macOS 14.0+
- Xcode 15+（Swift 5.10+）

## 本地开发与验证

```bash
# 1. 运行单元测试
swift test

# 2. 快速运行 Debug 版本
swift run OpenPane

# 3. 构建并打包 Release .app
chmod +x scripts/build-app.sh
./scripts/build-app.sh release

# 4. 校验打包产物
plutil -lint dist/OpenPane.app/Contents/Info.plist
codesign --verify --deep --strict dist/OpenPane.app
```

也可以直接用 Xcode 打开根目录下的 `Package.swift` 进行调试与测试。

## 工程规范

请遵循仓库中的 [AGENTS.md](AGENTS.md) 约定：

1. **零第三方依赖优先**：优先使用 Apple 原生框架（`AppKit`、`SwiftUI`、`PDFKit`、`Quartz`、`QuickLookThumbnailing` 等）。
2. **自适应系统浅色 / 深色模式**：不要硬编码明暗背景色或文字色，始终使用语义色（如 `.windowBackgroundColor`、`.textBackgroundColor`、`.labelColor`、`.primary`、`.secondary`）。
3. **主线程与并发安全**：状态 Store（`WorkspaceStore`、`PaneController`、`AppSettings`、`ClipboardService`）保持 `@MainActor`，所有磁盘 I/O、递归搜索、压缩包命令行调用与文件预览读取放到后台（`Task.detached`）。
4. **快捷键安全**：全局文件快捷键（`⌘C`、`⌘X`、`⌘V`、`⌘Z`、`⌘A` 等）不得在 `NSTextView` / `NSTextField` 处于第一响应者时抢占按键。
5. **可撤销性**：涉及文件系统修改的操作应记录 `UndoRecord` 至 `WorkspaceStore.undoStack`。
6. **测试覆盖**：新增核心业务逻辑或修复 Bug 时，请在 `Tests/OpenPaneTests/` 中补充对应的单元测试。

## 提交规范

推荐使用 [Conventional Commits](https://www.conventionalcommits.org/) 风格：

- `feat: ...` 新功能
- `fix: ...` 问题修复
- `test: ...` 测试补充或调整
- `refactor: ...` 重构
- `docs: ...` 文档更新
- `chore: ...` 构建与工程配置

## Pull Request 流程

1. Fork 本仓库并从 `main` 创建特性分支（如 `feat/quick-jump` 或 `fix/rename-bug`）。
2. 完成开发并确保 `swift test` 与 `./scripts/build-app.sh release` 全部通过。
3. 提交 PR 并按模板说明变更内容与验证方式。

## 联系方式

- 作者：**Cinsure**
- 联系邮箱：Cinsure@126.com
