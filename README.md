# OpenPane

![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple)
![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white)
[![Build & Test](https://github.com/cinsure/OpenPane/actions/workflows/build.yml/badge.svg)](https://github.com/cinsure/OpenPane/actions/workflows/build.yml)
![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)

一个轻量、现代、原生 Swift 编写的 **macOS 多窗格文件管理器**（开源替代访达 / QSpace 风格，融合 Windows 资源管理器操作直觉），零第三方依赖。

## 核心特性 (v0.3.0)

- **现代简洁外观 & 自适应深浅色**：原生 AppKit + SwiftUI 打造，外观配色完全跟随 macOS 系统浅色 / 深色模式。
- **灵活多窗格 & 多标签页**：支持单窗格、左右双栏、上下双栏、三窗格、四宫格（2×2），分隔条可自由拖拽（双击恢复 50/50），每个窗格支持独立多标签页。
- **Windows 资源管理器习惯**：
  - 左侧常驻**快速访问、磁盘容量条、可自定义目录树**（支持点击 `+` 一键勾选桌面/常用目录、选择任意文件夹、拖拽添加、排序与持久化）
  - 顶部**面包屑路径 ↔ 可编辑地址栏**（点击空白处或按 `⌘L` 直接编辑跳转，支持 `~` 展开）
  - **文件夹始终置顶**（可在排序菜单自由开关）
  - 原生 **`⌘X` 剪切（带半透明置灰反馈）/ `⌘C` 复制 / `⌘V` 粘贴**，并与访达系统剪贴板双向互通
  - **回车打开、`F2` 行内智能重命名（自动避开扩展名）、`Backspace` 返回上一级、`⌘⌫` / `Delete` 移到废纸篓、`⌘Z` 撤销操作**
- **右侧实时预览与详情面板 (`⌥⌘P`)**：
  - 选中文件实时预览：图片（含像素尺寸）、PDF（原生滚动预览）、代码/Markdown/文本片段、QuickLook 缩略图、文件夹异步体积统计与内容预览；多选时提供快捷批量操作栏。
- **压缩包免解压浏览 & 一键压缩/解压**：
  - 免解压直接浏览 `.zip` / `.tar` / `.tar.gz` / `.tgz` 等归档内容、包内搜索、单文件 QuickLook 预览；右键一键「压缩为 ZIP」或「解压到同名文件夹」。
- **智能批量重命名 (`⇧⌘R`)**：
  - 支持查找替换（含正则表达式）、添加前后缀、编号序列、大小写/命名风格转换，实时预览前后对比与冲突检测，支持 `⌘Z` 一键撤销。
- **文件暂存架 (`⌥⌘B`) & 工作区快照**：
  - 跨目录收集文件到暂存架后一键复制或移动；支持将当前多窗格布局与所有标签页保存为命名工作区，随时一键切换。
- **原生系统能力 & 内置使用帮助**：
  - 空格键调用 macOS 原生 **QuickLook 快速查看**、双向原生拖放、实时目录监听、右键新建常用文件、动态「打开方式」、自动识别 Ghostty / Warp / iTerm2 / Terminal 打开终端、内联实时过滤与递归搜子目录；菜单栏「帮助 (`⌘?`)」内置可搜索使用手册。

## 常用快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘X` / `⌘C` / `⌘V` | 剪切 / 复制 / 粘贴 |
| `Enter` | 打开文件夹或文件 |
| `F2` | 行内重命名 |
| `⇧⌘R` | 智能批量重命名 |
| `Space` | QuickLook 快速查看 |
| `⌥⌘P` | 显示/隐藏右侧实时预览面板 |
| `⌥⌘B` | 显示/隐藏文件暂存架 |
| `Backspace` / `⌘↑` | 返回上一级目录 |
| `⌘[` / `⌘]` | 后退 / 前进 |
| `⌘L` | 编辑地址栏路径 |
| `⌘F` | 当前目录实时过滤 |
| `⌘T` / `⌘W` | 新建 / 关闭标签页 |
| `⇧⌘N` | 新建文件夹 |
| `⌘D` | 创建副本 |
| `⌘⌫` / `Delete` | 移到废纸篓 |
| `⌘Z` | 撤销上一次文件操作 |
| `⇧⌘.` | 显示/隐藏隐藏文件 |
| `⌥⌘1` ~ `⌥⌘5` | 切换 1 / 2(左右) / 2(上下) / 3 / 4 窗格布局 |
| `Tab` / `⌃Tab` | 切换活动窗格 |
| `⌥⌘S` | 显示/隐藏侧边栏 |
| `⇧⌘K` | 在终端中打开当前目录 |

## 编译与运行

环境要求：macOS 14.0+、Xcode 15+（Swift 5.10+）

```bash
# 方式 1：打包成完整的 OpenPane.app（含图标）
chmod +x scripts/build-app.sh
./scripts/build-app.sh release
open dist/OpenPane.app

# 方式 2：使用 SwiftPM 直接编译运行
swift run OpenPane

# 运行单元测试
swift test
```

也可以直接用 Xcode 打开 `Package.swift` 进行开发和调试。更多文档请参见：
- 使用帮助：[HELP.md](HELP.md)
- 贡献指南：[CONTRIBUTING.md](CONTRIBUTING.md)
- 版本变更：[CHANGELOG.md](CHANGELOG.md)
- 演进路线：[ROADMAP.md](ROADMAP.md)
- 架构规范：[AGENTS.md](AGENTS.md)
- 安全策略：[SECURITY.md](SECURITY.md)

## 关于与联系

- **power by Cinsure**
- 联系邮箱：Cinsure@126.com

## License

[MIT](LICENSE) © 2026 Cinsure
