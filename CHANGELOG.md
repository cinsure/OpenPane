# Changelog

All notable changes to **OpenPane** will be documented in this file.

## [0.3.0] - 2026-12-24
### Added
- **侧边栏自定义目录树**：
  - 在「目录树」标题栏新增 `+` 自定义菜单，支持一键勾选常用目录（如桌面 Desktop、文稿、下载、应用程序、iCloud 云盘等）、通过系统选择面板添加任意目录、添加当前窗格目录以及一键恢复默认目录树。
  - 支持直接将文件夹拖入「目录树」区域添加为根目录，并在快速访问、文件列表/网格、目录空白处与目录树节点右键菜单中均提供「添加到目录树 / 从目录树移除」操作。
  - 支持目录树根节点上移/下移排序、悬停查看完整路径、缺失路径友好提示，并通过 `UserDefaults` 自动持久化。
- **内置原生「使用帮助」窗口 (`⌘?`) 与离线手册 (`HELP.md`)**：
  - 接入 macOS 顶部「帮助」菜单（OpenPane 使用帮助、快捷键一览、自定义目录树指南、关于 OpenPane），内置可搜索的 8 大主题使用手册，完全自适应系统浅色/深色模式。
  - 仓库根目录新增 [HELP.md](HELP.md) 并在 README 中提供入口链接。
- **单元测试扩展**：新增自定义目录树配置持久化与帮助目录检索测试，总测试数达到 34 项。

## [0.2.0] - 2026-12-24
### Added
- **右侧实时预览与详情面板 (`⌥⌘P`)**：支持图片预览与像素尺寸、原生 `PDFKit` 滚动预览、文本/代码片段预览、QuickLook 缩略图、文件夹异步体积与内容预览、多选快捷批量操作。
- **压缩包免解压浏览 & 压缩/解压**：支持不解压直接浏览 `.zip` / `.tar` / `.tar.gz` / `.tgz` 等归档内容、搜索包内文件、双击或点击单文件 QuickLook 预览；右键支持「压缩为 ZIP」「解压到同名文件夹」「解压到当前目录」。
- **智能批量重命名 (`⇧⌘R`)**：支持查找替换（含正则/大小写选项）、前后缀、编号序列、大小写/下划线/短横线转换；带实时前后对比、冲突检测、两阶段安全换名与 `⌘Z` 一键撤销。
- **文件暂存架 (`⌥⌘B`)**：支持拖入或右键加入暂存架，跨目录聚合文件后一键复制或移动到当前窗格。
- **工作区快照**：支持将当前分屏布局与各窗格标签页保存为命名工作区，并在工具栏一键切换。
- **单元测试套件 (`OpenPaneTests`)**：覆盖 `FileSystemService`、`BatchRenameService`、`ArchiveService`、`AboutInfo` 与 `AppSettings` / `PaneController` / `WorkspaceStore` 共 32 项单元测试，并接入 GitHub Actions CI。
- **关于 OpenPane 作者信息**：新增原生「关于 OpenPane」面板信息，展示 `power by Cinsure` 及可点击联系邮箱 `Cinsure@126.com`。
- **GitHub 开源工程化配置**：补充 `AGENTS.md`、`ROADMAP.md`、`CHANGELOG.md`、`CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md`、Issue/PR 模板与 CI / Tag 自动发版工作流（ZIP + DMG + SHA256）。

### Fixed
- 修复 `ArchiveService` 解析 `zipinfo -T` 输出列数偏移导致部分 ZIP 归档条目无法列出的问题。
- 修复 `BatchRenameService` 中下划线 (`snake`) 与短横线 (`kebab`) 命名转换正则语法失效的问题。
- 增强 `FileItem.from(url:)` 对 LaunchServices 类型描述查询的容错，避免在受限或无头环境下误丢文件项。

## [0.1.0] - 2026-12-24
### Added
- 初始 MVP 发布：多窗格分屏、独立标签页、左侧目录树、可编辑地址栏、Windows 风格剪切/复制/粘贴/重命名、QuickLook 预览、双向原生拖放、实时目录监听与右键菜单增强。
